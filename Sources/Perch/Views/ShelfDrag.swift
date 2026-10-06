import AppKit
import SwiftUI

/// While a drag from the Shelf is in flight, and whether it landed back on the island (which
/// doesn't count as "dropped somewhere else").
enum ShelfDragging {
    static var active = false
    static var droppedOnIsland = false
}

/// The mouse on one Shelf item, handled by AppKit: click to select (⌘ adds or removes, ⇧ a
/// range), double-click to open, drag to carry every selected item at once (a three-finger
/// drag works too), right-click for the menu. A real dragging session, so Perch learns where
/// the items landed.
struct ShelfMouse: NSViewRepresentable {
    var onClick: (NSEvent.ModifierFlags) -> Void
    var onDoubleClick: () -> Void
    var onHover: (Bool) -> Void
    /// What a drag starting here carries: the selection if this item is in it, else this item.
    var dragItems: () -> [ShelfItem]
    /// `landed`: dropped somewhere that took it (not back on the island, not cancelled).
    var onDragEnded: (_ items: [ShelfItem], _ landed: Bool) -> Void
    var menu: () -> [(title: String, destructive: Bool, action: () -> Void)]

    func makeNSView(context: Context) -> ShelfMouseView { ShelfMouseView() }
    func updateNSView(_ view: ShelfMouseView, context: Context) { view.handlers = self }
}

final class ShelfMouseView: NSView, NSDraggingSource {
    var handlers: ShelfMouse?
    private var down: NSEvent?
    private var dragged: [ShelfItem] = []

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { handlers?.onHover(true) }
    override func mouseExited(with event: NSEvent) { handlers?.onHover(false) }

    override func mouseDown(with event: NSEvent) {
        down = event
        if event.clickCount == 2 { handlers?.onDoubleClick(); down = nil }
    }

    override func mouseUp(with event: NSEvent) {
        if down != nil { handlers?.onClick(event.modifierFlags) }
        down = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down, let handlers else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x, dy = event.locationInWindow.y - down.locationInWindow.y
        guard hypot(dx, dy) > 3 else { return }
        self.down = nil
        dragged = handlers.dragItems()
        guard !dragged.isEmpty else { return }
        let start = convert(down.locationInWindow, from: nil)
        let items: [NSDraggingItem] = dragged.enumerated().map { i, item in
            let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let offset = CGFloat(min(i, 4)) * 5
            drag.setDraggingFrame(NSRect(x: start.x - 21 + offset, y: start.y - 21 - offset, width: 42, height: 42), contents: item.icon)
            return drag
        }
        ShelfDragging.active = true
        ShelfDragging.droppedOnIsland = false
        let session = beginDraggingSession(with: items, event: down, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let landed = operation != [] && !ShelfDragging.droppedOnIsland
        ShelfDragging.active = false
        handlers?.onDragEnded(dragged, landed)
        dragged = []
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let entries = handlers?.menu(), !entries.isEmpty else { return nil }
        let menu = NSMenu()
        for entry in entries {
            if entry.title == "-" { menu.addItem(.separator()); continue }
            let item = ClosureMenuItem(title: entry.title, action: entry.action)
            if entry.destructive, #available(macOS 14.4, *) { item.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil) }
            menu.addItem(item)
        }
        return menu
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}
