import AppKit
import CoreGraphics

/// A display mode Retinize can switch to: one CoreGraphics lists, or one only the
/// private CGS API lists (see `Displays.modes(of:)`).
enum DisplayModeHandle {
    case listed(CGDisplayMode)
    case hidden(Int32)   // CGS mode number
}

/// An external display that is connected right now.
struct ConnectedDisplay {
    let id: CGDirectDisplayID
    let identity: DisplayIdentity
}

/// CoreGraphics access. Public API, except for hidden modes (CGS, declared in PrivateAPI.h).
@MainActor
enum Displays {
    private static let nativeFlag: UInt32 = 0x0200_0000   // kDisplayModeNativeFlag (IOGraphicsTypes.h)

    static func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// Connected external displays, in the system's order.
    static func externals() -> [ConnectedDisplay] {
        online()
            .filter { CGDisplayIsBuiltin($0) == 0 }
            .map { id in
                ConnectedDisplay(id: id, identity: DisplayIdentity(
                    vendor: CGDisplayVendorNumber(id),
                    product: CGDisplayModelNumber(id),
                    serial: CGDisplaySerialNumber(id),
                    name: name(of: id)))
            }
    }

    static func name(of id: CGDirectDisplayID) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let screen = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }) {
            return screen.localizedName
        }
        return "Display \(Override.hex(CGDisplayVendorNumber(id))):\(Override.hex(CGDisplayModelNumber(id)))"
    }

    private static func listedModes(of id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
    }

    /// All modes: the ones CoreGraphics lists (with the HiDPI duplicates it hides by
    /// default), plus HiDPI modes only the private CGS list has. macOS adds its own
    /// HiDPI modes for mirroring to every display, marks them "valid for mirroring" and
    /// leaves them out of the public list. On M1 and M2 one of them is the only way to get
    /// looks like 2560×1440 rendered at 5120×2880 on a 1440p monitor. Switching to one
    /// works like any other mode (BetterDisplay and displayplacer do the same).
    static func modes(of id: CGDirectDisplayID) -> [(handle: DisplayModeHandle, info: ModeInfo)] {
        let listed = listedModes(of: id)
        var result = listed.map { (handle: DisplayModeHandle.listed($0), info: info($0)) }
        let listedIDs = Set(listed.map(\.ioDisplayModeID))
        // Only hidden modes of the panel's shape: the 4:3 ones would be letterboxed.
        guard let panel = Modes.panelSize(result.map(\.info)) else { return result }

        var count: Int32 = 0
        CGSGetNumberOfDisplayModes(id, &count)
        let length = Int32(MemoryLayout<CGSDisplayModeDescription>.size)
        for index in 0..<max(count, 0) {
            var mode = CGSDisplayModeDescription()
            CGSGetDisplayModeDescriptionOfLength(id, index, &mode, length)
            guard mode.density == 2, mode.width > 0, mode.height > 0, mode.flags & 1 != 0,   // kDisplayModeValidFlag
                  Int(mode.width) * panel.height == Int(mode.height) * panel.width,
                  !listedIDs.contains(Int32(bitPattern: mode.mode))
            else { continue }
            let info = ModeInfo(width: Int(mode.width), height: Int(mode.height),
                                pixelWidth: Int(mode.width) * 2, pixelHeight: Int(mode.height) * 2,
                                refreshRate: Double(mode.freq),
                                isNativeFlag: mode.flags & nativeFlag != 0, isUsable: true)
            result.append((handle: .hidden(Int32(bitPattern: mode.mode)), info: info))
        }
        return result
    }

    static func info(_ mode: CGDisplayMode) -> ModeInfo {
        ModeInfo(width: mode.width, height: mode.height,
                 pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                 refreshRate: mode.refreshRate,
                 isNativeFlag: mode.ioFlags & nativeFlag != 0,
                 isUsable: mode.isUsableForDesktopGUI())
    }

    static func currentMode(of id: CGDirectDisplayID) -> ModeInfo? {
        CGDisplayCopyDisplayMode(id).map(info)
    }

    /// One display configuration transaction.
    @discardableResult
    static func configure(_ option: CGConfigureOption, _ body: (CGDisplayConfigRef?) -> Void) -> CGError {
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success else { return begin }
        body(config)
        return CGCompleteDisplayConfiguration(config, option)
    }

    /// Switches the mode and keeps it across logins and reboots.
    @discardableResult
    static func setMode(_ mode: DisplayModeHandle, on id: CGDirectDisplayID) -> Bool {
        let result = configure(.permanently) { config in
            switch mode {
            case .listed(let mode): CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
            case .hidden(let number): CGSConfigureDisplayMode(config, id, number)
            }
        }
        if result != .success { NSLog("Retinize: mode switch failed, CGError \(result.rawValue)") }
        return result == .success
    }

    /// The built-in display's current "looks like" size (e.g. 1440×900 on a 13" Air).
    static func builtinLooksLike() -> Size? {
        guard let id = online().first(where: { CGDisplayIsBuiltin($0) != 0 }),
              let mode = CGDisplayCopyDisplayMode(id) else { return nil }
        return Size(mode.width, mode.height)
    }
}
