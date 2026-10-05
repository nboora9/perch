import AppKit
import AVFoundation

// makevideo scenes.json out.mp4 — 1920×1080, 30 fps: each scene a title, a caption and a
// real screenshot on a light backdrop, with a slow push-in and crossfades; narration underneath.
struct Scene: Decodable { let title: String; let caption: String; let image: String; let audio: String; let duration: Double }
let args = CommandLine.arguments
let scenes = try! JSONDecoder().decode([Scene].self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let out = URL(fileURLWithPath: args[2])
let W = 1920, H = 1080, fps: Int32 = 30, fade = 0.45
let space = CGColorSpaceCreateDeviceRGB()

func ctx() -> CGContext {
    CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}

func drawText(_ c: CGContext, _ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, y: CGFloat) {
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let attr = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: para])
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    attr.draw(in: NSRect(x: 120, y: y, width: CGFloat(W) - 240, height: size * 1.5))
    NSGraphicsContext.restoreGraphicsState()
}

// The backdrop: a soft, cool gradient, like a light desktop.
let backdrop: CGImage = {
    let c = ctx()
    let g = CGGradient(colorsSpace: space, colors: [NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.98, alpha: 1).cgColor,
                                                    NSColor(calibratedRed: 0.84, green: 0.88, blue: 0.95, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [])
    return c.makeImage()!
}()

// Each scene's still layers: text drawn once; the screenshot drawn per frame (push-in).
struct Prepared { let text: CGImage; let shot: CGImage; let rect: CGRect }
let prepared: [Prepared] = scenes.map { s in
    let t = ctx()
    t.clear(CGRect(x: 0, y: 0, width: W, height: H))
    drawText(t, s.title, size: 64, weight: .bold, color: NSColor(white: 0.08, alpha: 1), y: CGFloat(H) - 170)
    drawText(t, s.caption, size: 30, weight: .regular, color: NSColor(white: 0.32, alpha: 1), y: CGFloat(H) - 230)
    let shot = NSImage(contentsOfFile: s.image)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let boxW = 1500.0, boxH = 720.0
    let r = min(boxW / Double(shot.width), boxH / Double(shot.height), 2.2)
    let w = Double(shot.width) * r, h = Double(shot.height) * r
    let rect = CGRect(x: (Double(W) - w) / 2, y: (Double(H) - 260 - h) / 2 + 20, width: w, height: h)
    return Prepared(text: t.makeImage()!, shot: shot, rect: rect)
}

func frame(_ i: Int, progress p: Double) -> CGImage {
    let c = ctx()
    c.interpolationQuality = .high
    c.draw(backdrop, in: CGRect(x: 0, y: 0, width: W, height: H))
    let s = prepared[i]
    let zoom = 1.0 + 0.035 * p
    let r = s.rect
    let zr = CGRect(x: r.midX - r.width * zoom / 2, y: r.midY - r.height * zoom / 2, width: r.width * zoom, height: r.height * zoom)
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: NSColor(white: 0, alpha: 0.22).cgColor)
    c.draw(s.shot, in: zr)
    c.setShadow(offset: .zero, blur: 0, color: nil)
    c.draw(s.text, in: CGRect(x: 0, y: 0, width: W, height: H))
    return c.makeImage()!
}

func pixelBuffer(_ img: CGImage, pool: CVPixelBufferPool) -> CVPixelBuffer {
    var pb: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    let c = CGContext(data: CVPixelBufferGetBaseAddress(pb!), width: W, height: H, bitsPerComponent: 8,
                      bytesPerRow: CVPixelBufferGetBytesPerRow(pb!), space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H))
    CVPixelBufferUnlockBaseAddress(pb!, [])
    return pb!
}

// 1. Silent video.
let silent = out.deletingLastPathComponent().appendingPathComponent("silent.mov")
try? FileManager.default.removeItem(at: silent)
let writer = try! AVAssetWriter(outputURL: silent, fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
                                                                     AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_800_000]])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
writer.add(input)
writer.startWriting(); writer.startSession(atSourceTime: .zero)
var n: Int64 = 0
var starts: [Double] = []
var t0 = 0.0
for (i, s) in scenes.enumerated() {
    starts.append(t0)
    let frames = Int(s.duration * Double(fps))
    for f in 0..<frames {
        let p = Double(f) / Double(max(frames - 1, 1))
        var img = frame(i, progress: p)
        // Crossfade into the next scene over its last `fade` seconds.
        let remaining = Double(frames - f) / Double(fps)
        if remaining < fade, i + 1 < scenes.count {
            let a = 1 - remaining / fade
            let c = ctx(); c.draw(img, in: CGRect(x: 0, y: 0, width: W, height: H)); c.setAlpha(a)
            c.draw(frame(i + 1, progress: 0), in: CGRect(x: 0, y: 0, width: W, height: H)); img = c.makeImage()!
        }
        while !input.isReadyForMoreMediaData { usleep(2000) }
        adaptor.append(pixelBuffer(img, pool: adaptor.pixelBufferPool!), withPresentationTime: CMTime(value: n, timescale: fps))
        n += 1
    }
    t0 += Double(frames) / Double(fps)
}
input.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()

// 2. Narration under it, then export as MP4.
let comp = AVMutableComposition()
let vAsset = AVURLAsset(url: silent)
let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
let sem = DispatchSemaphore(value: 0)
Task {
    let src = try! await vAsset.loadTracks(withMediaType: .video)[0]
    let dur = try! await vAsset.load(.duration)
    try! vTrack.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: src, at: .zero)
    let aTrack = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    for (i, s) in scenes.enumerated() {
        let a = AVURLAsset(url: URL(fileURLWithPath: s.audio))
        let at = try! await a.loadTracks(withMediaType: .audio)[0]
        let ad = try! await a.load(.duration)
        try! aTrack.insertTimeRange(CMTimeRange(start: .zero, duration: ad), of: at, at: CMTime(seconds: starts[i] + 0.35, preferredTimescale: 600))
    }
    try? FileManager.default.removeItem(at: out)
    let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetPassthrough)!
    try! await ex.export(to: out, as: .mp4)
    try? FileManager.default.removeItem(at: silent)
    print("wrote", out.path, String(format: "%.0f s", dur.seconds))
    sem.signal()
}
sem.wait()
