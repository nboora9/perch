import CoreGraphics
import Foundation

/// The one rule that decides whether a Perch window takes a click or lets it fall through
/// to the app underneath. Pure: no AppKit state, so every island state can be unit-tested.
/// Coordinates are window-local, AppKit bottom-left origin; the window is the screen's
/// full width and 420 pt tall with its top edge at the top of the screen.
enum ClickThrough {
    enum Kind { case island, lock }

    struct Input {
        var kind: Kind
        /// The island's own hit region (its visible shape plus padding).
        var hit: CGRect
        var steppedAside = false
        /// A file drag is active and near this island: the window must be able to take the drop.
        var dragCatch = false
        /// The pointer is within the island's drag catch zone right now (not just "a drag is near").
        var pointerNearIsland = true
        /// The lock-screen copy is showing.
        var lockShown = false
        /// macOS really has the session locked (CGSession), not just "a lock signal arrived".
        var reallyLocked = false
    }

    /// True when the window must let the click through at `p`.
    static func shouldIgnore(_ p: CGPoint, _ s: Input) -> Bool {
        switch s.kind {
        case .island:
            return (s.dragCatch && s.pointerNearIsland) ? false : (s.steppedAside || !s.hit.contains(p))
        case .lock:
            // Click-through unless the Mac is really locked and the copy is up.
            return !(s.lockShown && s.reallyLocked)
        }
    }

    /// Where resting the pointer opens the Glance: the island's own region, plus the hover
    /// reach `margin` around it but only below the menu-bar strip. Inside the strip only the
    /// island itself (the notch) counts, so the menus beside the notch are never grabbed.
    struct HoverZone {
        let rects: [CGRect]
        func contains(_ p: CGPoint) -> Bool { rects.contains { $0.contains(p) } }
    }

    static func hoverZone(hit: CGRect, barHeight: CGFloat,
                          windowSize: CGSize, margin: CGFloat) -> HoverZone {
        var grown = CGRect(x: hit.minX - margin, y: hit.minY - margin, width: hit.width + margin * 2, height: hit.height + margin)
        let stripBottom = windowSize.height - barHeight
        grown.size.height = max(0, min(grown.maxY, stripBottom) - grown.minY)
        return HoverZone(rects: [hit, grown])
    }

    /// A hover-opened Glance stays open while the pointer is below the menu-bar strip, or in the
    /// strip over the notch itself; in the strip beside the notch it does not.
    /// `span` is the collapsed island's horizontal extent when hover opened the Glance (wings
    /// included); the strip keeps the Glance over it, and never over less than the notch.
    static func stripKeepsGlance(_ p: CGPoint, windowSize: CGSize, notch: CGSize,
                                 span: ClosedRange<CGFloat>? = nil) -> Bool {
        guard p.y > windowSize.height - notch.height else { return true }
        if abs(p.x - windowSize.width / 2) <= notch.width / 2 { return true }
        return span?.contains(p.x) ?? false
    }

    /// Whether a gesture left a hover-opened Glance: only a hover that took a collapsed island to peek.
    static func glanceOpenedByHover(isHover: Bool, wasCollapsed: Bool, nowPeek: Bool) -> Bool {
        isHover && wasCollapsed && nowPeek
    }

    /// Whether the pointer counts as being on the island, for folding a Glance away. A hover-opened
    /// Glance never counts it while the pointer is in the menu-bar strip beside the notch, even over
    /// the Glance body; otherwise over the island, or (for a near-opened Glance) in the near zone.
    static func pointerCountsInside(_ p: CGPoint, interactive: CGRect, inNearZone: Bool,
                                    windowSize: CGSize, notch: CGSize, hoverOpenedGlance: Bool,
                                    span: ClosedRange<CGFloat>? = nil) -> Bool {
        if hoverOpenedGlance, !stripKeepsGlance(p, windowSize: windowSize, notch: notch, span: span) { return false }
        return interactive.contains(p) || inNearZone
    }

    /// The lock safety re-check is needed while a lock is believed or shown. Runs on the
    /// existing watch tick whatever the sharing setting is.
    static func needsLockReconcile(isScreenLocked: Bool, lockShown: Bool) -> Bool { isScreenLocked || lockShown }
}

/// Whether macOS really has this session locked, read from CGSession. A missing dictionary
/// counts as not locked: failing open means click-through, never a blocked menu bar.
enum SessionLock {
    static func isLocked(_ read: () -> [String: Any]? = { CGSessionCopyCurrentDictionary() as? [String: Any] }) -> Bool {
        guard let d = read() else { return false }
        if (d["CGSSessionScreenIsLocked"] as? Bool) == true { return true }
        if (d["kCGSSessionOnConsoleKey"] as? Bool) == false { return true }
        return false
    }
}
