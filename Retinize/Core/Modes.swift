import Foundation

/// What Retinize needs to know about one display mode (mirrors CGDisplayMode).
struct ModeInfo: Equatable, Sendable {
    var width: Int          // points
    var height: Int
    var pixelWidth: Int     // backing store
    var pixelHeight: Int
    var refreshRate: Double
    var isNativeFlag = false   // kDisplayModeNativeFlag: the panel's own resolution
    var isUsable = true        // CGDisplayModeIsUsableForDesktopGUI

    var points: Size { Size(width, height) }
    var pixels: Size { Size(pixelWidth, pixelHeight) }
    var isHiDPI: Bool { pixelWidth == width * 2 && pixelHeight == height * 2 }
    var isOneToOne: Bool { pixelWidth == width && pixelHeight == height }
}

enum DisplayState: Equatable, Sendable {
    case hiDPI(Size)
    case native        // the panel's own resolution at 1×
    case other         // any other 1× or scaled mode

    var isHiDPI: Bool { hiDPISize != nil }

    var hiDPISize: Size? {
        if case .hiDPI(let size) = self { return size }
        return nil
    }
}

enum Modes {
    /// The panel's own resolution: the mode flagged native, else the largest 1× mode.
    static func panelSize(_ modes: [ModeInfo]) -> Size? {
        if let native = modes.first(where: { $0.isNativeFlag && $0.isOneToOne }) {
            return native.pixels
        }
        return modes.filter(\.isOneToOne)
            .max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }?.pixels
    }

    /// HiDPI "looks like" sizes the display offers, largest first, limited to
    /// sizes that fit the panel and are at least half of it.
    static func hiDPISizes(_ modes: [ModeInfo], panel: Size) -> [Size] {
        var result: [Size] = []
        for m in modes where m.isHiDPI && m.isUsable && m.points.fits(in: panel)
            && m.width * 2 >= panel.width && !result.contains(m.points)
        {
            result.append(m.points)
        }
        return result.sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }

    static func state(of mode: ModeInfo, panel: Size) -> DisplayState {
        if mode.isHiDPI { return .hiDPI(mode.points) }
        if mode.isOneToOne && mode.pixels == panel { return .native }
        return .other
    }

    /// Index of the best mode among those that match: highest refresh rate,
    /// then the native-flagged one.
    private static func best(_ modes: [ModeInfo], where match: (ModeInfo) -> Bool) -> Int? {
        modes.indices
            .filter { match(modes[$0]) && modes[$0].isUsable }
            .max { a, b in
                let ma = modes[a], mb = modes[b]
                if ma.refreshRate != mb.refreshRate { return ma.refreshRate < mb.refreshRate }
                return !ma.isNativeFlag && mb.isNativeFlag
            }
    }

    static func hiDPIMode(_ size: Size, in modes: [ModeInfo]) -> Int? {
        best(modes) { $0.isHiDPI && $0.points == size }
    }

    static func nativeMode(panel: Size, in modes: [ModeInfo]) -> Int? {
        best(modes) { $0.isOneToOne && $0.pixels == panel }
    }
}

/// Whether a Retinize override exists for a display model and macOS has read it.
enum OverrideStatus: Equatable, Sendable {
    case notInstalled
    case pendingRestart   // installed after the last boot: macOS reads overrides only at startup
    case active

    static func of(_ record: InstalledOverride?, bootTime: Date?) -> OverrideStatus {
        guard let record else { return .notInstalled }
        if let bootTime, record.installedAt > bootTime { return .pendingRestart }
        return .active
    }
}

/// What a click on the menu bar icon should do.
enum ToggleAction: Equatable, Sendable {
    case setMode(Int)        // index into the display's modes
    case installOverride     // no HiDPI mode for the wanted size and no override yet
    case restartNeeded       // override installed after the last boot
    case noHiDPIModes        // override active, but macOS offers none of its sizes
    case unavailable         // no native mode found
}

enum Toggle {
    /// The size to turn HiDPI on with: the user's choice, else the panel's own size
    /// (same UI size as 1×, sharpest).
    static func targetSize(preferred: Size?, panel: Size) -> Size {
        preferred ?? panel
    }

    /// Left click: HiDPI → native 1×; anything else → HiDPI at the target size.
    static func plan(modes: [ModeInfo], current: ModeInfo?, preferred: Size?,
                     override: OverrideStatus) -> ToggleAction
    {
        guard let panel = Modes.panelSize(modes) else { return .unavailable }
        if let current, current.isHiDPI {
            return Modes.nativeMode(panel: panel, in: modes).map(ToggleAction.setMode) ?? .unavailable
        }
        if let index = Modes.hiDPIMode(targetSize(preferred: preferred, panel: panel), in: modes) {
            return .setMode(index)
        }
        switch override {
        case .notInstalled:
            return .installOverride
        case .pendingRestart:
            return .restartNeeded
        case .active:
            // The chosen size is gone (e.g. the override was reinstalled): take the largest.
            guard let first = Modes.hiDPISizes(modes, panel: panel).first,
                  let index = Modes.hiDPIMode(first, in: modes) else { return .noHiDPIModes }
            return .setMode(index)
        }
    }

    /// After reconnect, wake or launch: the mode to switch to so the display matches
    /// the remembered state, or nil to leave it alone. Never prompts.
    static func restore(enabled: Bool, size: Size?, modes: [ModeInfo], current: ModeInfo?) -> Int? {
        guard let panel = Modes.panelSize(modes), let current else { return nil }
        let state = Modes.state(of: current, panel: panel)
        if enabled {
            let target = targetSize(preferred: size, panel: panel)
            if state == .hiDPI(target) { return nil }
            return Modes.hiDPIMode(target, in: modes)
        }
        if case .hiDPI = state { return Modes.nativeMode(panel: panel, in: modes) }
        return nil
    }
}
