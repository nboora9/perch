import AppKit
import Carbon.HIToolbox

/// Window snapping from the keyboard, like Windows' Win+Arrow: ⌃⌥← and ⌃⌥→ fill the left or
/// right half of the screen the window is on, ⌃⌥↑ and ⌃⌥↓ the top or bottom half, ⌃⌥↩ the
/// whole screen. Hot keys only: Perch hears these five shortcuts and nothing else.
final class WindowSnap {
    enum Snap: String, CaseIterable { case left, right, top, bottom, full }

    /// Where a window goes, inside a screen's usable area (both in Accessibility
    /// coordinates: origin top-left of the main display, y downwards). Pure, for tests.
    static func frame(for snap: Snap, in visible: CGRect) -> CGRect {
        let v = visible.integral
        let halfW = (v.width / 2).rounded(.down), halfH = (v.height / 2).rounded(.down)
        switch snap {
        case .left: return CGRect(x: v.minX, y: v.minY, width: halfW, height: v.height)
        case .right: return CGRect(x: v.minX + halfW, y: v.minY, width: v.width - halfW, height: v.height)
        case .top: return CGRect(x: v.minX, y: v.minY, width: v.width, height: halfH)
        case .bottom: return CGRect(x: v.minX, y: v.minY + halfH, width: v.width, height: v.height - halfH)
        case .full: return v
        }
    }

    /// A screen's usable area (no menu bar, no Dock) in Accessibility coordinates.
    static func axVisibleFrame(of screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let f = screen.visibleFrame
        return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
    }

    /// The screen holding most of a window (by its centre), in Accessibility coordinates.
    static func screen(for windowFrame: CGRect) -> NSScreen? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let centre = CGPoint(x: windowFrame.midX, y: primaryHeight - windowFrame.midY)
        return NSScreen.screens.first { $0.frame.contains(centre) } ?? NSScreen.main
    }

    private(set) var isOn = false
    private(set) var ids: [UInt32] = []
    #if DEBUG
    private(set) var lastSnap = ""
    #endif

    func start() {
        guard !isOn else { return }
        isOn = true
        let mods = HotKeys.control | HotKeys.option
        let keys: [(Int, Snap)] = [(kVK_LeftArrow, .left), (kVK_RightArrow, .right), (kVK_UpArrow, .top),
                                   (kVK_DownArrow, .bottom), (kVK_Return, .full)]
        ids = keys.compactMap { key, snap in HotKeys.shared.register(key: key, modifiers: mods) { [weak self] in self?.snap(snap) } }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        HotKeys.shared.unregister(ids)
        ids = []
    }

    /// Snaps the focused window. Returns whether it moved.
    @discardableResult
    func snap(_ snap: Snap, window: AXUIElement? = nil) -> Bool {
        guard let window = window ?? AX.focusedWindow(), let current = AX.frame(window),
              let screen = Self.screen(for: current) else { return false }
        let target = Self.frame(for: snap, in: Self.axVisibleFrame(of: screen))
        let ok = AX.setFrame(window, target)
        #if DEBUG
        lastSnap = "\(snap.rawValue) \(ok) \(Int(target.minX)),\(Int(target.minY)) \(Int(target.width))x\(Int(target.height))"
        #endif
        return ok
    }
}
