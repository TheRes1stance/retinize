import Foundation

func overrideTests() {
    test("paths use lowercase hex without padding") {
        expectEqual(Override.path(vendor: 0x2D94, product: 0x0A1F),
                    "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-2d94/DisplayProductID-a1f")
    }

    test("scale-resolutions entry is 2× width, 2× height, HiDPI flag, big-endian") {
        expectEqual([UInt8](Override.entry(Size(2560, 1440))),
                    [0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x0B, 0x40, 0x00, 0x00, 0x00, 0x01])
    }

    test("plist round trip") {
        let sizes = [Size(2560, 1440), Size(1920, 1080), Size(1440, 900)]
        let data = try Override.plist(vendor: 0x2D94, product: 0x0A1F, name: "Mi Monitor", sizes: sizes)
        expectEqual(Override.sizes(inPlist: data), sizes)
        let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        expectEqual(dict?["DisplayVendorID"] as? Int, 0x2D94)
        expectEqual(dict?["DisplayProductID"] as? Int, 0x0A1F)
        expectEqual(dict?["DisplayProductName"] as? String, "Mi Monitor")
        expect(String(decoding: data, as: UTF8.self).hasPrefix("<?xml"))
    }

    test("plist without a name leaves DisplayProductName out") {
        let data = try Override.plist(vendor: 1, product: 2, name: "", sizes: [Size(1280, 720)])
        let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        expect(dict?["DisplayProductName"] == nil)
    }

    test("reads other tools' 16-byte entries and skips non-HiDPI ones") {
        var hidpi = Override.entry(Size(1920, 1080))
        hidpi.append(contentsOf: [0x00, 0x20, 0x00, 0x00])
        var plain = Data([0x00, 0x00, 0x0F, 0x00, 0x00, 0x00, 0x08, 0x70, 0x00, 0x00, 0x00, 0x00])
        plain.append(contentsOf: [0, 0, 0, 0])
        let dict: [String: Any] = ["scale-resolutions": [hidpi, plain, Data([1, 2])]]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        expectEqual(Override.sizes(inPlist: data), [Size(1920, 1080)])
        expect(Override.sizes(inPlist: Data("not a plist".utf8)) == nil)
    }

    test("shell quoting") {
        expectEqual(Script.shellQuote("a b"), "'a b'")
        expectEqual(Script.shellQuote("it's"), "'it'\\''s'")
    }

    test("AppleScript string escaping") {
        expectEqual(Script.appleScriptString(#"say "hi" \ bye"#), #""say \"hi\" \\ bye""#)
        expectEqual(Script.administrator("true", prompt: "Why"),
                    #"do shell script "true" with prompt "Why" with administrator privileges"#)
    }

    test("install script") {
        expectEqual(Script.install(from: "/tmp/x y.plist", vendor: 0x2D94, product: 0xA1F),
                    "/bin/mkdir -p '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-2d94'"
                    + " && /usr/bin/install -m 644 '/tmp/x y.plist' '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-2d94/DisplayProductID-a1f'"
                    + " && /usr/bin/defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool YES")
    }

    test("uninstall script removes, or restores the backup") {
        expectEqual(Script.uninstall(vendor: 0x10, product: 0x20, restoring: nil),
                    "/bin/rm -f '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-10/DisplayProductID-20'"
                    + " && { /bin/rmdir '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-10' 2>/dev/null || true; }")
        expectEqual(Script.uninstall(vendor: 0x10, product: 0x20, restoring: "/Users/me/b.plist"),
                    "/usr/bin/install -m 644 '/Users/me/b.plist' '/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-10/DisplayProductID-20'")
    }
}
