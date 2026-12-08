import Foundation

/// Installs and removes the display override. The only step that needs the
/// administrator password; it runs through osascript's system password prompt.
enum Outcome: Sendable {
    case done
    case cancelled
    case failed(String)
}

@MainActor
struct OverrideInstaller {
    let store: Store

    private static var backupDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Retinize/Backups", isDirectory: true)
    }

    /// When the Mac last started (kern.boottime).
    static func bootTime() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &time, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
    }

    func status(for display: DisplayIdentity) -> OverrideStatus {
        OverrideStatus.of(store.installedOverride(for: display), bootTime: Self.bootTime())
    }

    /// True if an override file exists for the display's model (Retinize's or another tool's).
    static func fileExists(for display: DisplayIdentity) -> Bool {
        FileManager.default.fileExists(atPath: Override.path(vendor: display.vendor, product: display.product))
    }

    func install(for display: DisplayIdentity, sizes: [Size]) async -> Outcome {
        let fm = FileManager.default
        let target = Override.path(vendor: display.vendor, product: display.product)
        let previous = store.installedOverride(for: display)

        // Keep the first override we replace (it may be another tool's) so removal can put it back.
        var backupPath = previous?.backupPath
        if previous == nil, fm.fileExists(atPath: target) {
            do {
                try fm.createDirectory(at: Self.backupDirectory, withIntermediateDirectories: true)
                let backup = Self.backupDirectory
                    .appendingPathComponent("DisplayVendorID-\(Override.hex(display.vendor))-DisplayProductID-\(Override.hex(display.product)).plist")
                if !fm.fileExists(atPath: backup.path) {
                    try fm.copyItem(atPath: target, toPath: backup.path)
                }
                backupPath = backup.path
            } catch {
                return .failed("Could not back up the existing override: \(error.localizedDescription)")
            }
        }

        let temp = fm.temporaryDirectory.appendingPathComponent("retinize-override-\(UUID().uuidString).plist")
        do {
            let data = try Override.plist(vendor: display.vendor, product: display.product,
                                          name: display.name, sizes: sizes)
            try data.write(to: temp)
        } catch {
            return .failed("Could not write the override: \(error.localizedDescription)")
        }
        defer { try? fm.removeItem(at: temp) }

        let outcome = await Self.runAsAdministrator(
            Script.install(from: temp.path, vendor: display.vendor, product: display.product),
            prompt: "Retinize wants to install a HiDPI display override for \(display.name).")
        if case .done = outcome {
            store.setInstalledOverride(InstalledOverride(vendor: display.vendor, product: display.product,
                                                         sizes: sizes, backupPath: backupPath,
                                                         installedAt: Date()),
                                       for: display)
        }
        return outcome
    }

    func uninstall(for display: DisplayIdentity) async -> Outcome {
        let record = store.installedOverride(for: display)
        let backup = record?.backupPath.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
        let outcome = await Self.runAsAdministrator(
            Script.uninstall(vendor: display.vendor, product: display.product, restoring: backup),
            prompt: "Retinize wants to remove the HiDPI display override for \(display.name).")
        if case .done = outcome {
            store.setInstalledOverride(nil, for: display)
            if let backup { try? FileManager.default.removeItem(atPath: backup) }
        }
        return outcome
    }

    private static func runAsAdministrator(_ command: String, prompt: String) async -> Outcome {
        let script = Script.administrator(command, prompt: prompt)
        return await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let errors = Pipe()
            process.standardError = errors
            process.standardOutput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return Outcome.failed(error.localizedDescription)
            }
            process.waitUntilExit()
            let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if process.terminationStatus == 0 { return Outcome.done }
            if message.contains("(-128)") { return Outcome.cancelled }
            return Outcome.failed(message.isEmpty ? "osascript exited with \(process.terminationStatus)" : message)
        }.value
    }
}
