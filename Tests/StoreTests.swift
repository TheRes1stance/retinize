import Foundation

func storeTests() {
    let mi = DisplayIdentity(vendor: 0x2D94, product: 0x0A1F, serial: 7, name: "Mi Monitor")
    let miOther = DisplayIdentity(vendor: 0x2D94, product: 0x0A1F, serial: 8, name: "Mi Monitor")
    let dell = DisplayIdentity(vendor: 0x10AC, product: 0x4242, serial: 1, name: "DELL U2723QE")

    test("pick: the same device first, then the same model") {
        expectEqual(DisplayIdentity.pick(remembered: mi, among: [dell, miOther, mi]), 2)
        expectEqual(DisplayIdentity.pick(remembered: mi, among: [dell, miOther]), 1)
        expect(DisplayIdentity.pick(remembered: mi, among: [dell]) == nil)
    }

    test("pick: nothing remembered takes the only external display") {
        expectEqual(DisplayIdentity.pick(remembered: nil, among: [dell]), 0)
        expect(DisplayIdentity.pick(remembered: nil, among: [dell, mi]) == nil)
        expect(DisplayIdentity.pick(remembered: nil, among: []) == nil)
    }

    test("keys ignore the name") {
        var renamed = mi
        renamed.name = "HiDPI Display"
        expectEqual(renamed.key, mi.key)
        expectEqual(mi.key, "2d94-a1f-7")
        expectEqual(mi.modelKey, miOther.modelKey)
    }

    test("store round trip") {
        let suite = "com.theres1stance.retinize.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return expect(false, "no defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = Store(defaults: defaults)

        expect(store.target == nil)
        store.target = mi
        expectEqual(store.target, mi)

        expect(store.settings(for: mi) == nil)
        store.setSettings(DisplaySettings(enabled: true, size: Size(1920, 1080)), for: mi)
        store.setSettings(DisplaySettings(enabled: false, size: nil), for: dell)
        expectEqual(store.settings(for: mi), DisplaySettings(enabled: true, size: Size(1920, 1080)))
        expectEqual(store.settings(for: dell), DisplaySettings(enabled: false, size: nil))
        expect(store.settings(for: miOther) == nil)

        let record = InstalledOverride(vendor: mi.vendor, product: mi.product,
                                       sizes: [Size(2560, 1440)], backupPath: "/tmp/b.plist",
                                       installedAt: Date(timeIntervalSince1970: 1_800_000_000))
        store.setInstalledOverride(record, for: mi)
        expectEqual(store.installedOverride(for: miOther), record)   // per model
        store.setInstalledOverride(nil, for: mi)
        expect(store.installedOverride(for: mi) == nil)

        store.target = nil
        expect(store.target == nil)
    }
}
