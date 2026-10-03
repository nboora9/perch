// Draws Perch's app icon: the same mark as the Settings header (a black squircle with a
// white pill sitting where the notch is) on Apple's 1024 pt icon grid.
//
//   swift scripts/make-icon.swift      → Resources/AppIcon.icns
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    // Apple's macOS grid: an 824 pt body centred on the 1024 canvas, corner radius ≈ 185.
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    // The drop shadow every macOS icon carries.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 10 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    NSColor.black.setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()
    // A faint top-down sheen so the black reads as a surface, not a hole.
    NSGradient(colors: [NSColor(white: 0.16, alpha: 1), NSColor(white: 0.0, alpha: 1)])!
        .draw(in: squircle, angle: -90)
    NSColor(white: 1, alpha: 0.08).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 1.5 * s, dy: 1.5 * s), xRadius: 184 * s, yRadius: 184 * s)
    rim.lineWidth = 3 * s
    rim.stroke()
    // The pill, in the Settings proportions (26 × 8 on a 54 body, raised by 8).
    let k = 824.0 / 54.0
    let w = 26 * k * s, h = 8 * k * s
    let pill = NSRect(x: 512 * s - w / 2, y: 512 * s - h / 2 + 8 * k * s, width: w, height: h)
    NSColor(white: 1, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: pill, xRadius: h / 2, yRadius: h / 2).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    try! draw(pt).write(to: set.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try! draw(pt * 2).write(to: set.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
