import Foundation

/// A per-model display override. macOS reads these at boot; a `scale-resolutions`
/// list adds 2× ("HiDPI") modes for an external display, Apple Silicon included.
enum Override {
    static let base = "/Library/Displays/Contents/Resources/Overrides"

    static func hex(_ value: UInt32) -> String { String(value, radix: 16) }

    static func directory(vendor: UInt32) -> String {
        "\(base)/DisplayVendorID-\(hex(vendor))"
    }

    static func path(vendor: UInt32, product: UInt32) -> String {
        "\(directory(vendor: vendor))/DisplayProductID-\(hex(product))"
    }

    /// One `scale-resolutions` entry: 2× backing width, height and the HiDPI flag,
    /// each a big-endian UInt32.
    static func entry(_ size: Size) -> Data {
        var data = Data()
        for value in [UInt32(size.width * 2), UInt32(size.height * 2), 1] {
            withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// The override plist (XML) for a display model.
    static func plist(vendor: UInt32, product: UInt32, name: String?, sizes: [Size]) throws -> Data {
        var dict: [String: Any] = [
            "DisplayVendorID": Int(vendor),
            "DisplayProductID": Int(product),
            "scale-resolutions": sizes.map(entry),
        ]
        if let name, !name.isEmpty { dict["DisplayProductName"] = name }
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    /// "Looks like" sizes listed in an override plist, in file order. Nil if the data
    /// is not a plist dictionary. Entries without the HiDPI flag are skipped.
    static func sizes(inPlist data: Data) -> [Size]? {
        guard let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let entries = dict["scale-resolutions"] as? [Data] ?? []
        return entries.compactMap { entry in
            let bytes = [UInt8](entry)
            guard bytes.count >= 8 else { return nil }
            func be32(_ i: Int) -> Int {
                Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            }
            let w = be32(0), h = be32(4)
            if bytes.count >= 12, be32(8) & 1 == 0 { return nil }
            guard w > 0, h > 0, w % 2 == 0, h % 2 == 0 else { return nil }
            return Size(w / 2, h / 2)
        }
    }
}

/// Shell and AppleScript quoting for the one privileged step (writing the override).
enum Script {
    /// Single-quoted for /bin/sh.
    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// A double-quoted AppleScript string literal.
    static func appleScriptString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// AppleScript that runs `command` as root after the system password prompt.
    static func administrator(_ command: String, prompt: String) -> String {
        "do shell script \(appleScriptString(command)) with prompt \(appleScriptString(prompt)) with administrator privileges"
    }

    /// Copies a prepared plist into place and lets WindowServer use extra resolutions.
    static func install(from tempFile: String, vendor: UInt32, product: UInt32) -> String {
        let dir = shellQuote(Override.directory(vendor: vendor))
        let file = shellQuote(Override.path(vendor: vendor, product: product))
        return [
            "/bin/mkdir -p \(dir)",
            "/usr/bin/install -m 644 \(shellQuote(tempFile)) \(file)",
            "/usr/bin/defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool YES",
        ].joined(separator: " && ")
    }

    /// Removes Retinize's override, or puts back the override it replaced.
    static func uninstall(vendor: UInt32, product: UInt32, restoring backup: String?) -> String {
        let dir = shellQuote(Override.directory(vendor: vendor))
        let file = shellQuote(Override.path(vendor: vendor, product: product))
        if let backup {
            return "/usr/bin/install -m 644 \(shellQuote(backup)) \(file)"
        }
        return "/bin/rm -f \(file) && { /bin/rmdir \(dir) 2>/dev/null || true; }"
    }
}
