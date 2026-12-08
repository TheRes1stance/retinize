import AppKit
import CoreGraphics

/// An external display that is connected right now.
struct ConnectedDisplay {
    let id: CGDirectDisplayID
    let identity: DisplayIdentity
}

/// CoreGraphics access, public API only.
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

    /// All modes, including the HiDPI duplicates macOS hides by default.
    static func modes(of id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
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

    /// Switches the mode and keeps it across logins and reboots.
    @discardableResult
    static func setMode(_ mode: CGDisplayMode, on id: CGDirectDisplayID) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
        let result = CGCompleteDisplayConfiguration(config, .permanently)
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
