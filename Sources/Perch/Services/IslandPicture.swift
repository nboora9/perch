import AppKit

/// W-8 (REQ-7): a picture of Perch's own island view, drawn by the view itself.
/// It never reads the screen, so macOS has nothing to ask permission for.
enum IslandPicture {
    static func capture(view: NSView, rect: CGRect) -> NSImage? {
        guard rect.width > 0, rect.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        let image = NSImage(size: rect.size)
        image.addRepresentation(rep)
        return image
    }

    static func png(view: NSView, rect: CGRect) -> Data? {
        guard rect.width > 0, rect.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
