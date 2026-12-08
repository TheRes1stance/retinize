import Foundation

/// A "looks like" size in points. In a HiDPI mode macOS renders it at 2× pixels
/// and the display hardware scales the result to the panel.
struct Size: Hashable, Codable, Sendable, CustomStringConvertible {
    var width: Int
    var height: Int

    init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    var description: String { "\(width)×\(height)" }

    /// The 2× backing store macOS renders for this size.
    var backing: Size { Size(width * 2, height * 2) }

    func fits(in panel: Size) -> Bool { width <= panel.width && height <= panel.height }

    /// The 2× backing store maps onto the panel at the same integer ratio in both
    /// directions, so nothing is resampled (e.g. 2560×1440 or 1280×720 on a 1440p panel).
    func isPixelExact(on panel: Size) -> Bool {
        let b = backing
        guard panel.width > 0, panel.height > 0,
              b.width * panel.height == b.height * panel.width else { return false }
        return b.width % panel.width == 0 || panel.width % b.width == 0
    }
}

/// The "looks like" sizes Retinize writes into a display override.
enum Ladder {
    /// 16:9 sizes whose height is a whole number of points.
    static let widths16x9 = [3840, 3200, 2880, 2560, 2304, 2048, 1920, 1680, 1600, 1440, 1280, 1024]
    /// Scale factors for panels that are not 16:9.
    static let factors = [1.0, 0.8, 0.75, 0.625, 0.5]

    /// Sizes for a panel, largest first: from the panel's own size down to half of it,
    /// plus `extra` sizes (e.g. the built-in display's "looks like" size) that fit.
    static func sizes(panel: Size, extra: [Size] = []) -> [Size] {
        guard panel.width > 0, panel.height > 0 else { return [] }
        var candidates: [Size]
        if panel.width * 9 == panel.height * 16 {
            candidates = widths16x9.map { Size($0, $0 * 9 / 16) }
        } else {
            candidates = factors.map { f in
                Size(Int((Double(panel.width) * f / 2).rounded()) * 2,
                     Int((Double(panel.height) * f / 2).rounded()) * 2)
            }
        }
        let minWidth = panel.width / 2
        var result: [Size] = []
        for size in candidates where size.fits(in: panel) && size.width >= minWidth && !result.contains(size) {
            result.append(size)
        }
        for size in extra where size.width > 0 && size.height > 0 && size.fits(in: panel) && !result.contains(size) {
            result.append(size)
        }
        return result.sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }
}
