import AppKit

/// "About Retinize": icon, version, author. A small floating panel, the same as in MicMute.
@MainActor
final class AboutWindow: NSObject, NSWindowDelegate {
    private var panel: NSPanel?

    func show() {
        let p = panel ?? makePanel()
        panel = p
        NSApp.activate()
        p.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { panel = nil }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        p.title = "About Retinize"
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.delegate = self

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 80),
            icon.heightAnchor.constraint(equalToConstant: 80),
        ])

        let name = NSTextField(labelWithString: "Retinize")
        name.font = .systemFont(ofSize: 16, weight: .semibold)

        let version = NSTextField(labelWithString: "Version \(Self.versionString)")
        version.font = .systemFont(ofSize: 12)
        version.textColor = .secondaryLabelColor

        let copyright = NSTextField(labelWithString: Self.copyrightString)
        copyright.font = .systemFont(ofSize: 12)
        copyright.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [icon, name, version, copyright])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 3
        stack.setCustomSpacing(10, after: icon)
        stack.setCustomSpacing(12, after: version)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 28, bottom: 20, right: 28)

        let size = stack.fittingSize
        p.setContentSize(NSSize(width: max(size.width, 260), height: size.height))
        p.contentView = stack
        p.center()
        return p
    }

    /// "0.3 (202612082130)": the version and the build number build.sh stamps.
    private static var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?) where s != b: return "\(s) (\(b))"
        case let (s?, _): return s
        case let (nil, b?): return b
        default: return "dev"
        }
    }

    /// `NSHumanReadableCopyright` from Retinize/Info.plist.
    private static var copyrightString: String {
        if let s = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String, !s.isEmpty {
            return s
        }
        let year = Calendar.current.component(.year, from: Date())
        return "\u{00A9} \(year) Ilia Deriugin"
    }
}
