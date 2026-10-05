import AppKit
// topcrop in out height maxWidth — keeps the top `height` pixels, then scales to maxWidth, JPEG.
let a = CommandLine.arguments
let img = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let h = min(Int(a[3])!, img.height)
let top = img.cropping(to: CGRect(x: 0, y: 0, width: img.width, height: h))!   // CGImage rows start at the top
let scale = min(1, Double(a[4])! / Double(img.width))
let w2 = Int(Double(img.width) * scale), h2 = Int(Double(h) * scale)
let ctx = CGContext(data: nil, width: w2, height: h2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.interpolationQuality = .high
ctx.draw(top, in: CGRect(x: 0, y: 0, width: w2, height: h2))
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.82])!.write(to: URL(fileURLWithPath: a[2]))
