import AppKit

// Renders the iconset for AppIcon.icns: a monitor showing "2×" on a blue tile.
// Not part of the app itself; build.sh runs it when Retinize/Resources/AppIcon.icns
// is missing. By hand (from the repository root):
//   swiftc Retinize/Tools/make_icon.swift -o build/make_icon
//   build/make_icon build/AppIcon.iconset
//   iconutil -c icns build/AppIcon.iconset -o Retinize/Resources/AppIcon.icns
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(px) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: k, y: k)

    // Tile (macOS icon grid: 824 in 1024) with a top-to-bottom blue gradient.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.18, green: 0.47, blue: 0.98, alpha: 1),
               ending: NSColor(srgbRed: 0.33, green: 0.22, blue: 0.86, alpha: 1))!
        .draw(in: tile, angle: -90)

    // Monitor: screen outline and stand.
    NSColor.white.setStroke()
    NSColor.white.setFill()
    let screen = NSBezierPath(roundedRect: CGRect(x: 232, y: 352, width: 560, height: 380), xRadius: 44, yRadius: 44)
    screen.lineWidth = 40
    screen.stroke()
    NSBezierPath(rect: CGRect(x: 482, y: 262, width: 60, height: 92)).fill()
    NSBezierPath(roundedRect: CGRect(x: 362, y: 236, width: 300, height: 40), xRadius: 20, yRadius: 20).fill()

    // "2×" in the middle of the screen.
    let text = NSAttributedString(string: "2×", attributes: [
        .font: NSFont.systemFont(ofSize: 220, weight: .heavy),
        .foregroundColor: NSColor.white,
    ])
    let size = text.size()
    text.draw(at: CGPoint(x: 512 - size.width / 2, y: 542 - size.height / 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    if base == 512 { continue }   // skip the 1024px variant to keep the app small
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
