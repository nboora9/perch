import AppKit
import SwiftUI

/// A hosting view that only accepts clicks inside the island itself, so the rest of the
/// menu bar keeps working normally.
final class HitTestHostingView<Content: View>: NSHostingView<Content> {
    /// In this view's own (bottom-left origin) coordinates.
    var interactiveFrame: CGRect = .zero

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveFrame.contains(point) else { return nil }
        return super.hitTest(point)
    }

    /// Perch is a background app, so its window is almost never the active one. Without
    /// this, AppKit spends the first click on activating the window and only the second
    /// reaches the island — the "needs a tap first" feel after leaving it alone a while.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Whether a drag carries something the Shelf can keep that isn't a plain file:
    /// a file promise (a screenshot's thumbnail, Photos) or bare image data.
    static func isPromise(_ pb: NSPasteboard) -> Bool {
        if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return false }
        return pb.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil)
            || pb.canReadObject(forClasses: [NSImage.self], options: nil)
    }
}

/// Borderless, non-activating panel pinned over the notch of one screen.
final class NotchWindow: NSPanel {
    init(screen: NSScreen, content: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.contentView = content
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        // Starts click-through; NotchController flips this on/off as the cursor
        // crosses the island's hit region so the rest of the screen stays usable.
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Accept dragged files even though we never become the key window.
        registerForDraggedTypes([.fileURL])
        reposition(on: screen)
    }

    /// The lock-screen copy never takes the keyboard: the password field keeps it.
    var isLockScreenIsland = false
    override var canBecomeKey: Bool { !isLockScreenIsland }
    override var canBecomeMain: Bool { false }

    /// Covers the full width of the screen and enough height for the widest expansion,
    /// so the SwiftUI content can animate freely without ever resizing the window.
    func reposition(on screen: NSScreen) {
        let f = screen.frame
        let height: CGFloat = 420
        setFrame(NSRect(x: f.minX, y: f.maxY - height, width: f.width, height: height), display: false)
    }
}

/// Measures the physical notch (if any) of a screen.
enum NotchGeometry {
    static func notchSize(for screen: NSScreen, prefs: Preferences) -> (size: CGSize, physical: Bool) {
        if #available(macOS 12.0, *) {
            let top = screen.safeAreaInsets.top
            if top > 0,
               let left = screen.auxiliaryTopLeftArea,
               let right = screen.auxiliaryTopRightArea {
                let width = screen.frame.width - left.width - right.width
                if width > 40 {
                    return (CGSize(width: width, height: top), true)
                }
            }
        }
        // No notch: draw a pill the same shape a notch would be.
        return (CGSize(width: 190, height: 32), false)
    }
}
