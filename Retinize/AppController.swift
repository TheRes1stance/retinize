import AppKit
import CoreGraphics
import ServiceManagement

/// Called by CoreGraphics on the main thread for every display change.
private func displayReconfigured(_ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags,
                                 _ userInfo: UnsafeMutableRawPointer?)
{
    guard !flags.contains(.beginConfigurationFlag) else { return }
    let added = flags.contains(.addFlag) || flags.contains(.enabledFlag)
    Task { @MainActor in AppController.shared?.displaysChanged(added: added) }
}

/// Menu bar icon: left click toggles HiDPI on the remembered external display,
/// right click (or Control/Option-click) opens the menu.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppController?

    private let store = Store()
    private lazy var installer = OverrideInstaller(store: store)
    private let about = AboutWindow()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var busy = false   // an install or removal is waiting for the password prompt
    private var restoreTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    /// Mode changes right after a connect or wake come from macOS, not the user: don't remember them.
    private var syncSuppressedUntil = Date.distantPast

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        menu.autoenablesItems = false
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imageScaling = .scaleProportionallyDown
        }
        CGDisplayRegisterReconfigurationCallback(displayReconfigured, nil)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
        updateIcon()
        scheduleRestore(after: 1)
    }

    // MARK: - The display

    private struct Snapshot {
        let display: ConnectedDisplay
        let handles: [DisplayModeHandle]   // parallel to `modes`
        let modes: [ModeInfo]
        let current: ModeInfo?
        let panel: Size?

        var identity: DisplayIdentity { display.identity }
        var name: String { display.identity.name }
        var state: DisplayState? {
            guard let current, let panel else { return nil }
            return Modes.state(of: current, panel: panel)
        }
        var hiDPISizes: [Size] { panel.map { Modes.hiDPISizes(modes, panel: $0) } ?? [] }
    }

    /// The remembered display, if connected. With nothing remembered, the only external
    /// display is taken and remembered.
    private func targetDisplay() -> ConnectedDisplay? {
        let externals = Displays.externals()
        guard let index = DisplayIdentity.pick(remembered: store.target, among: externals.map(\.identity))
        else { return nil }
        let display = externals[index]
        if let old = store.target, old != display.identity {
            // Same model with another serial, or a new name: carry the settings over.
            if store.settings(for: display.identity) == nil, let settings = store.settings(for: old) {
                store.setSettings(settings, for: display.identity)
            }
        }
        if store.target != display.identity { store.target = display.identity }
        return display
    }

    private func snapshot() -> Snapshot? {
        guard let display = targetDisplay() else { return nil }
        let all = Displays.modes(of: display.id)
        let modes = all.map(\.info)
        return Snapshot(display: display, handles: all.map(\.handle), modes: modes,
                        current: Displays.currentMode(of: display.id), panel: Modes.panelSize(modes))
    }

    // MARK: - Clicks

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        // The relayed event's modifierFlags may be empty, so also check the live keyboard state.
        let mods = NSEvent.modifierFlags.union(event?.modifierFlags ?? [])
        if event?.type == .rightMouseUp || mods.contains(.control) || mods.contains(.option) {
            showMenu()
        } else {
            toggle()
        }
    }

    @objc private func toggle() {
        guard !busy else { return }
        guard let snap = snapshot() else { return showMenu() }
        let action = Toggle.plan(modes: snap.modes, current: snap.current,
                                 preferred: store.settings(for: snap.identity)?.size,
                                 override: installer.status(for: snap.identity))
        switch action {
        case .setMode(let index):
            apply(index, on: snap)
        case .installOverride:
            offerInstall(for: snap)
        case .restartNeeded:
            showAlert("Restart your Mac",
                      "The HiDPI override for \(snap.name) is installed, but macOS reads overrides only at startup. Restart to get the HiDPI sizes.")
        case .noHiDPIModes:
            showAlert("No HiDPI sizes for \(snap.name)",
                      "The override is installed, but macOS offers none of its sizes for this display. Try reinstalling it from the menu, then restart.")
        case .unavailable:
            showAlert("Can't switch \(snap.name)", "macOS lists no native mode for this display.")
        }
    }

    private func apply(_ index: Int, on snap: Snapshot) {
        guard snap.handles.indices.contains(index) else { return }
        let mode = snap.modes[index]
        guard Displays.setMode(snap.handles[index], on: snap.display.id) else {
            showAlert("Can't switch \(snap.name)", "macOS refused the \(mode.points) mode.")
            return
        }
        var settings = store.settings(for: snap.identity) ?? DisplaySettings()
        settings.enabled = mode.isHiDPI
        if mode.isHiDPI { settings.size = mode.points }
        store.setSettings(settings, for: snap.identity)
        updateIcon()
    }

    @objc private func chooseSize(_ item: NSMenuItem) {
        guard !busy, let snap = snapshot() else { return }
        let size = Size(item.tag / 100_000, item.tag % 100_000)
        var settings = store.settings(for: snap.identity) ?? DisplaySettings()
        settings.size = size
        store.setSettings(settings, for: snap.identity)
        if let index = Modes.hiDPIMode(size, in: snap.modes) { apply(index, on: snap) }
    }

    @objc private func chooseDisplay(_ item: NSMenuItem) {
        let externals = Displays.externals()
        guard externals.indices.contains(item.tag) else { return }
        store.target = externals[item.tag].identity
        updateIcon()
    }

    // MARK: - Override

    @objc private func installFromMenu() {
        guard let snap = snapshot() else { return }
        offerInstall(for: snap)
    }

    private func offerInstall(for snap: Snapshot) {
        guard !busy, let panel = snap.panel else { return }
        let identity = snap.identity
        let sizes = Ladder.sizes(panel: panel, extra: Displays.builtinLooksLike().map { [$0] } ?? [])
        let reinstall = store.installedOverride(for: identity) != nil
        let foreign = !reinstall && OverrideInstaller.fileExists(for: identity)

        var text = "After a restart macOS can offer these HiDPI sizes for this monitor model:\n"
            + sizes.map(\.description).joined(separator: ", ")
            + "\n\nmacOS can drop some of them (M1 and M2 drop looks like \(panel) rendered at \(panel.backing)), "
            + "but often has its own hidden mode for the monitor's own size, which Retinize uses."
            + "\n\nRetinize writes one file to \(Override.base) and asks for your administrator password."
        if foreign {
            text += "\n\nAnother override for this model already exists (BetterDisplay or a similar tool may have written it). Retinize keeps a copy and puts it back if you remove Retinize's override."
        }
        guard confirm(reinstall ? "Reinstall the HiDPI override for \(snap.name)?"
                                : "Install the HiDPI override for \(snap.name)?",
                      text, button: reinstall ? "Reinstall…" : "Install…") else { return }

        busy = true
        updateIcon()
        Task {
            let outcome = await installer.install(for: identity, sizes: sizes)
            busy = false
            updateIcon()
            switch outcome {
            case .done:
                showAlert("Restart your Mac",
                          "The override is installed. After a restart, click the Retinize icon to turn HiDPI on.")
            case .cancelled:
                break
            case .failed(let message):
                showAlert("Could not install the override", message)
            }
        }
    }

    @objc private func uninstallFromMenu() {
        guard !busy, let snap = snapshot() else { return }
        let identity = snap.identity
        let restores = store.installedOverride(for: identity)?.backupPath != nil
        guard confirm("Remove the HiDPI override for \(snap.name)?",
                      (restores ? "The override that was there before Retinize's is put back. " : "")
                          + "HiDPI sizes disappear after a restart. Retinize asks for your administrator password.",
                      button: "Remove…") else { return }
        // Leave HiDPI first, so the display isn't stuck in a mode that is about to go away.
        if snap.state?.isHiDPI == true, let panel = snap.panel,
           let index = Modes.nativeMode(panel: panel, in: snap.modes)
        {
            apply(index, on: snap)
        }
        busy = true
        updateIcon()
        Task {
            let outcome = await installer.uninstall(for: identity)
            busy = false
            updateIcon()
            if case .failed(let message) = outcome {
                showAlert("Could not remove the override", message)
            }
        }
    }

    // MARK: - Keeping the state

    func displaysChanged(added: Bool) {
        if added {
            scheduleRestore(after: 1.5)
        } else {
            syncTask?.cancel()
            syncTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.rememberSystemState()
            }
        }
    }

    @objc private func didWake(_ notification: Notification) {
        scheduleRestore(after: 2)
    }

    private func scheduleRestore(after seconds: Double) {
        syncSuppressedUntil = max(syncSuppressedUntil, Date().addingTimeInterval(seconds + 4))
        restoreTask?.cancel()
        restoreTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.restore()
        }
    }

    /// Put the display back into the remembered state (after connect, wake or launch).
    private func restore() {
        defer { updateIcon() }
        guard !busy, let snap = snapshot(), let settings = store.settings(for: snap.identity),
              let index = Toggle.restore(enabled: settings.enabled, size: settings.size,
                                         modes: snap.modes, current: snap.current),
              snap.handles.indices.contains(index)
        else { return }
        Displays.setMode(snap.handles[index], on: snap.display.id)
    }

    /// The user changed the resolution elsewhere (e.g. System Settings): remember it.
    private func rememberSystemState() {
        defer { updateIcon() }
        guard Date() >= syncSuppressedUntil, !busy, let snap = snapshot(), let state = snap.state else { return }
        var settings = store.settings(for: snap.identity) ?? DisplaySettings()
        if let size = state.hiDPISize {
            settings.enabled = true
            settings.size = size
        } else {
            settings.enabled = false
        }
        if settings != store.settings(for: snap.identity) { store.setSettings(settings, for: snap.identity) }
    }

    // MARK: - Icon

    private static func symbol(_ names: [String], _ description: String) -> NSImage? {
        for name in names {
            if let image = NSImage(systemSymbolName: name, accessibilityDescription: description) {
                image.isTemplate = true
                return image
            }
        }
        return nil
    }

    private static let onIcon = symbol(["sparkles.tv", "tv.fill"], "HiDPI on")
    private static let offIcon = symbol(["tv"], "HiDPI off")

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let snap = snapshot()
        let state = snap?.state
        button.image = state?.isHiDPI == true ? Self.onIcon : Self.offIcon
        button.appearsDisabled = snap == nil || busy
        if let snap {
            button.toolTip = "\(snap.name): " + Self.describe(snap)
        } else {
            button.toolTip = "Retinize: no external display"
        }
    }

    /// E.g. "HiDPI on, looks like 2304×1296, rendered at 4608×2592".
    private static func describe(_ snap: Snapshot) -> String {
        let rendered = snap.current.map { ", rendered at \($0.pixels)" } ?? ""
        switch snap.state {
        case .hiDPI(let size)?: return "HiDPI on, looks like \(size)" + rendered
        case .native?: return "HiDPI off" + rendered
        default:
            let looks = snap.current.map { ", looks like \($0.points)" } ?? ""
            return "HiDPI off" + looks + rendered
        }
    }

    // MARK: - Menu

    private func showMenu() {
        rebuildMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)   // opens the menu anchored to the item
    }

    func menuDidClose(_ menu: NSMenu) {
        // Detach so the next left click goes to our action instead of opening the menu.
        statusItem.menu = nil
    }

    private func item(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        item.isEnabled = action != nil
        return item
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let externals = Displays.externals()
        let snap = snapshot()

        if let snap {
            menu.addItem(item("\(snap.name): " + Self.describe(snap), nil))
            menu.addItem(.separator())
            let on = snap.state?.isHiDPI == true
            menu.addItem(item(on ? "Turn HiDPI Off" : "Turn HiDPI On", busy ? nil : #selector(toggle)))
            menu.addItem(sizeMenu(for: snap))
        } else {
            menu.addItem(item(externals.isEmpty ? "No external display" : "Choose a display:", nil))
        }

        if !externals.isEmpty {
            let displays = NSMenu()
            for (index, display) in externals.enumerated() {
                let entry = item(display.identity.name, #selector(chooseDisplay(_:)))
                entry.tag = index
                entry.state = display.id == snap?.display.id ? .on : .off
                displays.addItem(entry)
            }
            if snap == nil {
                for entry in displays.items {
                    displays.removeItem(entry)
                    menu.addItem(entry)
                }
            } else {
                let parent = item("Display", nil)
                parent.isEnabled = true
                parent.submenu = displays
                menu.addItem(parent)
            }
        }

        if let snap {
            menu.addItem(.separator())
            let status = installer.status(for: snap.identity)
            if status != .notInstalled {
                if status == .pendingRestart {
                    menu.addItem(item("Override installed: restart to use it", nil))
                }
                menu.addItem(item("Reinstall HiDPI Override…", busy ? nil : #selector(installFromMenu)))
                menu.addItem(item("Remove HiDPI Override…", busy ? nil : #selector(uninstallFromMenu)))
            } else {
                menu.addItem(item("Install HiDPI Override…", busy ? nil : #selector(installFromMenu)))
            }
        }

        menu.addItem(.separator())
        let login = item("Launch at Login", #selector(toggleLogin))
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : .off
        if status == .requiresApproval { login.title = "Launch at Login (approve in System Settings)" }
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("About", #selector(showAbout)))
        menu.addItem(item("Quit", #selector(NSApplication.terminate(_:)), key: "q"))
        menu.items.last?.target = NSApp
    }

    private func sizeMenu(for snap: Snapshot) -> NSMenuItem {
        let parent = item("Size", nil)
        parent.isEnabled = true
        let sizes = NSMenu()
        guard let panel = snap.panel, !snap.hiDPISizes.isEmpty else {
            sizes.addItem(item("No HiDPI sizes yet: install the override", nil))
            parent.submenu = sizes
            return parent
        }
        let chosen = snap.state?.hiDPISize
            ?? Toggle.targetSize(preferred: store.settings(for: snap.identity)?.size, panel: panel)
        for size in snap.hiDPISizes {
            let entry = item("Looks like \(size), rendered at \(size.backing)", busy ? nil : #selector(chooseSize(_:)))
            entry.tag = size.width * 100_000 + size.height
            entry.state = size == chosen ? .on : .off
            sizes.addItem(entry)
        }
        parent.submenu = sizes
        return parent
    }

    @objc private func showAbout() { about.show() }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            showAlert("Launch at Login", error.localizedDescription)
        }
    }

    // MARK: - Alerts

    private func showAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        _ = alert.runModal()
    }

    private func confirm(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
