import Foundation

func toggleTests() {
    let panel = Size(2560, 1440)

    test("HiDPI on → native at the highest refresh rate") {
        expectEqual(Toggle.plan(modes: withOverride, current: withOverride[4], preferred: nil, override: .active),
                    .setMode(1))
    }

    test("off → HiDPI at the panel's own size when nothing was chosen") {
        expectEqual(Toggle.plan(modes: withOverride, current: withOverride[1], preferred: nil, override: .active),
                    .setMode(3))
    }

    test("off → HiDPI at the chosen size") {
        expectEqual(Toggle.plan(modes: withOverride, current: withOverride[2], preferred: Size(1920, 1080),
                                override: .active),
                    .setMode(5))
    }

    test("no override yet: offer to install instead of jumping to a tiny mode") {
        expectEqual(Toggle.plan(modes: withoutOverride, current: withoutOverride[0], preferred: nil, override: .notInstalled),
                    .installOverride)
    }

    test("override installed after the last boot: restart") {
        expectEqual(Toggle.plan(modes: withoutOverride, current: withoutOverride[0], preferred: nil,
                                override: .pendingRestart),
                    .restartNeeded)
    }

    test("override active but macOS offers none of its sizes") {
        expectEqual(Toggle.plan(modes: [mode(2560, 1440, native: true)], current: nil, preferred: nil,
                                override: .active),
                    .noHiDPIModes)
    }

    test("a hidden mode for the panel's own size works without the override") {
        // macOS's own mirroring mode (looks like 2560×1440 at 2×), read from the CGS list.
        let modes = withoutOverride + [mode(2560, 1440, x: 2, 165)]
        expectEqual(Toggle.plan(modes: modes, current: modes[0], preferred: nil, override: .notInstalled),
                    .setMode(3))
    }

    test("override status from the install time and the boot time") {
        let boot = Date(timeIntervalSince1970: 1_000_000)
        func record(_ t: TimeInterval) -> InstalledOverride {
            InstalledOverride(vendor: 1, product: 2, sizes: [], backupPath: nil,
                              installedAt: Date(timeIntervalSince1970: t))
        }
        expectEqual(OverrideStatus.of(nil, bootTime: boot), .notInstalled)
        expectEqual(OverrideStatus.of(record(1_000_500), bootTime: boot), .pendingRestart)
        expectEqual(OverrideStatus.of(record(999_000), bootTime: boot), .active)
        expectEqual(OverrideStatus.of(record(1_000_500), bootTime: nil), .active)
    }

    test("chosen size no longer offered: largest available") {
        expectEqual(Toggle.plan(modes: withOverride, current: withOverride[1], preferred: Size(1366, 768),
                                override: .active),
                    .setMode(3))
    }

    test("no modes at all") {
        expectEqual(Toggle.plan(modes: [], current: nil, preferred: nil, override: .notInstalled), .unavailable)
    }

    test("target size") {
        expectEqual(Toggle.targetSize(preferred: nil, panel: panel), panel)
        expectEqual(Toggle.targetSize(preferred: Size(1600, 900), panel: panel), Size(1600, 900))
    }

    test("restore: turns HiDPI back on with the remembered size") {
        expectEqual(Toggle.restore(enabled: true, size: Size(1920, 1080), modes: withOverride, current: withOverride[1]), 5)
    }

    test("restore: leaves a matching or unavailable state alone") {
        expect(Toggle.restore(enabled: true, size: Size(1920, 1080), modes: withOverride, current: withOverride[5]) == nil)
        expect(Toggle.restore(enabled: true, size: nil, modes: withoutOverride, current: withoutOverride[0]) == nil)
        expect(Toggle.restore(enabled: false, size: nil, modes: withOverride, current: withOverride[2]) == nil)
        expect(Toggle.restore(enabled: true, size: nil, modes: withOverride, current: nil) == nil)
    }

    test("restore: turns HiDPI off when it was off") {
        expectEqual(Toggle.restore(enabled: false, size: nil, modes: withOverride, current: withOverride[3]), 1)
    }
}
