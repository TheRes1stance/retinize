import Foundation

/// A monitor as Retinize remembers it: EDID vendor, product and serial number.
struct DisplayIdentity: Codable, Hashable, Sendable {
    var vendor: UInt32
    var product: UInt32
    var serial: UInt32
    var name: String

    /// Key for per-display settings. The name is not part of it: macOS may rename the
    /// display once an override is installed.
    var key: String { "\(Override.hex(vendor))-\(Override.hex(product))-\(Override.hex(serial))" }

    var modelKey: String { "\(Override.hex(vendor))-\(Override.hex(product))" }

    func isSameDevice(_ other: DisplayIdentity) -> Bool {
        vendor == other.vendor && product == other.product && serial == other.serial
    }

    func isSameModel(_ other: DisplayIdentity) -> Bool {
        vendor == other.vendor && product == other.product
    }

    /// Which of the connected displays is the remembered one: the same device first,
    /// then the same model (some monitors report no or changing serials). With nothing
    /// remembered, the only external display is taken.
    static func pick(remembered: DisplayIdentity?, among connected: [DisplayIdentity]) -> Int? {
        guard let remembered else { return connected.count == 1 ? 0 : nil }
        return connected.firstIndex(where: remembered.isSameDevice)
            ?? connected.firstIndex(where: remembered.isSameModel)
    }
}

/// Remembered HiDPI state of one display.
struct DisplaySettings: Codable, Equatable, Sendable {
    var enabled = false
    var size: Size?
}

/// An override Retinize installed, and the file it replaced (if any).
struct InstalledOverride: Codable, Equatable, Sendable {
    var vendor: UInt32
    var product: UInt32
    var sizes: [Size]
    var backupPath: String?
    var installedAt: Date
}

/// Preferences in UserDefaults (JSON-encoded values).
final class Store {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func load<T: Decodable>(_ key: String, as _: T.Type) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    var target: DisplayIdentity? {
        get { load("target", as: DisplayIdentity.self) }
        set { save(newValue, "target") }
    }

    /// Nil until Retinize has seen or set a state for this display.
    func settings(for display: DisplayIdentity) -> DisplaySettings? {
        load("settings", as: [String: DisplaySettings].self)?[display.key]
    }

    func setSettings(_ settings: DisplaySettings, for display: DisplayIdentity) {
        var all = load("settings", as: [String: DisplaySettings].self) ?? [:]
        all[display.key] = settings
        save(all, "settings")
    }

    func installedOverride(for display: DisplayIdentity) -> InstalledOverride? {
        load("overrides", as: [String: InstalledOverride].self)?[display.modelKey]
    }

    func setInstalledOverride(_ value: InstalledOverride?, for display: DisplayIdentity) {
        var all = load("overrides", as: [String: InstalledOverride].self) ?? [:]
        all[display.modelKey] = value
        save(all, "overrides")
    }
}
