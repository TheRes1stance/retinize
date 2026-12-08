import Foundation

func mode(_ w: Int, _ h: Int, x scale: Int = 1, _ hz: Double = 60, native: Bool = false,
          usable: Bool = true) -> ModeInfo
{
    ModeInfo(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale,
             refreshRate: hz, isNativeFlag: native, isUsable: usable)
}

/// A 2560×1440 165 Hz monitor with Retinize's override installed.
let withOverride: [ModeInfo] = [
    mode(2560, 1440, 60, native: true),      // 0
    mode(2560, 1440, 165, native: true),     // 1
    mode(1920, 1080, 165),                   // 2  1×, below native
    mode(2560, 1440, x: 2, 60),              // 3  HiDPI, pixel-exact
    mode(1920, 1080, x: 2, 60),              // 4
    mode(1920, 1080, x: 2, 120),             // 5
    mode(1280, 720, x: 2, 165),              // 6  HiDPI, 1:1
    mode(1024, 576, x: 2, 60),               // 7  below half of the panel
    mode(1680, 945, x: 2, 60, usable: false),// 8
]

/// The same monitor before the override: macOS offers only a small HiDPI mode.
let withoutOverride: [ModeInfo] = [
    mode(2560, 1440, 165, native: true),     // 0
    mode(1920, 1080, 165),                   // 1
    mode(1280, 720, x: 2, 165),              // 2
]

func modeTests() {
    let panel = Size(2560, 1440)

    test("panel size comes from the native flag") {
        expectEqual(Modes.panelSize(withOverride), panel)
        // A monitor that accepts a 4K signal: the larger 1× mode is not the panel.
        expectEqual(Modes.panelSize([mode(3840, 2160, 60), mode(2560, 1440, 60, native: true)]), panel)
    }

    test("panel size falls back to the largest 1× mode") {
        expectEqual(Modes.panelSize([mode(1920, 1080), mode(2560, 1440), mode(1280, 720, x: 2)]), panel)
        expect(Modes.panelSize([mode(1280, 720, x: 2)]) == nil)
    }

    test("HiDPI sizes: usable, fitting, at least half the panel, largest first") {
        expectEqual(Modes.hiDPISizes(withOverride, panel: panel),
                    [Size(2560, 1440), Size(1920, 1080), Size(1280, 720)])
    }

    test("state of the current mode") {
        expectEqual(Modes.state(of: withOverride[1], panel: panel), .native)
        expectEqual(Modes.state(of: withOverride[2], panel: panel), .other)
        expectEqual(Modes.state(of: withOverride[4], panel: panel), .hiDPI(Size(1920, 1080)))
        expect(DisplayState.hiDPI(panel).isHiDPI)
        expect(!DisplayState.native.isHiDPI)
        expectEqual(DisplayState.hiDPI(panel).hiDPISize, panel)
        expect(DisplayState.other.hiDPISize == nil)
    }

    test("best mode prefers the highest refresh rate") {
        expectEqual(Modes.hiDPIMode(Size(1920, 1080), in: withOverride), 5)
        expectEqual(Modes.nativeMode(panel: panel, in: withOverride), 1)
        expect(Modes.hiDPIMode(Size(1680, 945), in: withOverride) == nil)   // not usable
        expect(Modes.hiDPIMode(Size(1600, 900), in: withOverride) == nil)
    }
}
