import AppKit
// trim in out [pad] — crops to the pixels that are clearly visible (alpha > 60), plus padding.
let a = CommandLine.arguments
let img = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let w = img.width, h = img.height, pad = a.count > 3 ? Int(a[3])! : 24
var data = [UInt8](repeating: 0, count: w * h * 4)
let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
var minX = w, minY = h, maxX = 0, maxY = 0
for y in 0..<h { for x in 0..<w where data[(y * w + x) * 4 + 3] > 60 {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
guard maxX > minX else { print("empty", a[1]); exit(1) }
// data rows run top-down here
let r = CGRect(x: max(minX - pad, 0), y: max(minY - pad, 0), width: min(maxX - minX + 2 * pad, w), height: min(maxY - minY + 2 * pad, h))
let cropped = ctx.makeImage()!.cropping(to: r)!
try! NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
print(a[2].split(separator: "/").last!, cropped.width, "x", cropped.height)
