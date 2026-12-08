import Foundation

func sizeTests() {
    let panel = Size(2560, 1440)

    test("pixel-exact sizes on a 1440p panel") {
        expect(Size(2560, 1440).isPixelExact(on: panel))   // 5120×2880 → 2:1
        expect(Size(1280, 720).isPixelExact(on: panel))    // 2560×1440 → 1:1
        expect(!Size(1920, 1080).isPixelExact(on: panel))  // 1.5:1
        expect(!Size(1440, 900).isPixelExact(on: panel))   // other aspect ratio
        expect(!Size(2560, 1440).isPixelExact(on: Size(0, 0)))
    }

    test("16:9 ladder for a 1440p panel, plus the MacBook size") {
        expectEqual(Ladder.sizes(panel: panel, extra: [Size(1440, 900)]), [
            Size(2560, 1440), Size(2304, 1296), Size(2048, 1152), Size(1920, 1080),
            Size(1680, 945), Size(1600, 900), Size(1440, 900), Size(1440, 810), Size(1280, 720),
        ])
    }

    test("ladder skips sizes larger than the panel or below half of it") {
        let sizes = Ladder.sizes(panel: Size(1920, 1080), extra: [Size(3000, 2000), Size(1920, 1080)])
        expectEqual(sizes, [Size(1920, 1080), Size(1680, 945), Size(1600, 900), Size(1440, 810),
                            Size(1280, 720), Size(1024, 576)])
    }

    test("non-16:9 panels use scale factors with even sizes") {
        expectEqual(Ladder.sizes(panel: Size(3440, 1440)), [
            Size(3440, 1440), Size(2752, 1152), Size(2580, 1080), Size(2150, 900), Size(1720, 720),
        ])
        expectEqual(Ladder.sizes(panel: Size(1920, 1200)), [
            Size(1920, 1200), Size(1536, 960), Size(1440, 900), Size(1200, 750), Size(960, 600),
        ])
    }

    test("empty panel gives no sizes") {
        expectEqual(Ladder.sizes(panel: Size(0, 0)), [])
    }

    test("description") {
        expectEqual(Size(2560, 1440).description, "2560×1440")
        expectEqual(Size(1280, 720).backing, Size(2560, 1440))
    }
}
