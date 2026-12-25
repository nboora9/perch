import XCTest
@testable import Perch

/// W-10: no Perch window takes a click outside the island's visible shape, and the hover
/// reach never extends into the menu-bar strip beside the notch.
final class ClickThroughTests: XCTestCase {
    // 1470 x 956 screen, window 1470 x 420 (top edge = screen top), notch 179 x 38.
    private let window = CGSize(width: 1470, height: 420)
    private let notch = CGSize(width: 179, height: 38)

    /// Screen point (top-left origin) to window-local (bottom-left origin).
    private func local(_ x: CGFloat, _ yFromTop: CGFloat) -> CGPoint { CGPoint(x: x, y: window.height - yFromTop) }

    /// The island's hit region for a shape of this size, as NotchController.updateHitRegion builds it.
    private func hit(_ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: (window.width - w) / 2 - 4, y: window.height - h - 4, width: w + 8, height: h + 8)
    }

    private let outside: [(String, CGPoint)] = [
        ("menu 560", CGPoint(x: 560, y: 408)), ("menu 600", CGPoint(x: 600, y: 408)),
        ("menu 900", CGPoint(x: 900, y: 408)), ("menu 1200", CGPoint(x: 1200, y: 408)),
        ("traffic light", CGPoint(x: 70, y: 375)),
    ]

    private func states() -> [(String, CGRect, Bool, Bool)] { // name, hit, dragCatch, steppedAside
        [("collapsed", hit(187, 38), false, false), ("peek", hit(370, 42), false, false),
         ("open", hit(640, 220), false, false), ("notice", hit(640, 90), false, false),
         ("after drag", hit(187, 38), false, false), ("stepped aside", hit(187, 38), false, true)]
    }

    // AC-2, AC-5: outside the shape every island state lets the click through, even in the menu-bar strip.
    func test_AC2_AC5_islandIgnoresEveryPointOutsideItsShapeInEachState() {
        for (name, rect, drag, aside) in states() {
            for (label, p) in outside where !rect.contains(p) {
                let input = ClickThrough.Input(kind: .island, hit: rect, steppedAside: aside, dragCatch: drag)
                XCTAssertTrue(ClickThrough.shouldIgnore(p, input), "\(name) must ignore \(label)")
            }
        }
    }

    func test_AC2_islandTakesClicksInsideItsShape() {
        let input = ClickThrough.Input(kind: .island, hit: hit(187, 38))
        XCTAssertFalse(ClickThrough.shouldIgnore(local(735, 12), input))
        XCTAssertTrue(ClickThrough.shouldIgnore(local(735, 12), ClickThrough.Input(kind: .island, hit: hit(187, 38), steppedAside: true)))
    }

    // AC-3: during a drag near the island the window takes the drop; after it ends it ignores again.
    func test_AC3_dragCatchOnlyWhileDragging() {
        let p = local(600, 12)
        XCTAssertFalse(ClickThrough.shouldIgnore(p, ClickThrough.Input(kind: .island, hit: hit(187, 38), dragCatch: true)))
        XCTAssertTrue(ClickThrough.shouldIgnore(p, ClickThrough.Input(kind: .island, hit: hit(187, 38), dragCatch: false)))
    }

    // AC-3 (S2): the drag click-catch needs the pointer near the island, not just a drag near it.
    func test_AC3_dragCatchNeedsPointerNearIsland() {
        let p = local(300, 100)
        XCTAssertTrue(ClickThrough.shouldIgnore(p, ClickThrough.Input(kind: .island, hit: hit(187, 38), dragCatch: true, pointerNearIsland: false)))
        XCTAssertFalse(ClickThrough.shouldIgnore(p, ClickThrough.Input(kind: .island, hit: hit(187, 38), dragCatch: true, pointerNearIsland: true)))
    }

    // AC-4 (N6): in the strip a hover-opened Glance stays open only over the notch itself.
    func test_AC4_glanceInStripStaysOnlyOverNotch() {
        XCTAssertTrue(ClickThrough.stripKeepsGlance(local(735, 12), windowSize: window, notch: notch))
        XCTAssertFalse(ClickThrough.stripKeepsGlance(local(600, 12), windowSize: window, notch: notch))
        XCTAssertFalse(ClickThrough.stripKeepsGlance(local(880, 12), windowSize: window, notch: notch))
        XCTAssertTrue(ClickThrough.stripKeepsGlance(local(600, 60), windowSize: window, notch: notch))
    }

    // AC-4 (N6): the collapse decision. A hover-opened Glance does not count the pointer as inside in the
    // strip beside the notch, even over its body; below the strip, or over the notch, or when not hover-opened, it does.
    func test_AC4_pointerCountsInsideDecision() {
        let body = CGRect(x: 550, y: window.height - 120, width: 362, height: 120)  // Glance body, window coords (origin bottom-left)
        func inside(_ p: CGPoint, hover: Bool, near: Bool = false) -> Bool {
            ClickThrough.pointerCountsInside(p, interactive: body, inNearZone: near,
                                             windowSize: window, notch: notch, hoverOpenedGlance: hover)
        }
        XCTAssertFalse(inside(local(600, 12), hover: true))               // strip beside the notch, over the body
        XCTAssertFalse(inside(local(880, 12), hover: true, near: true))   // also not via the near zone
        XCTAssertTrue(inside(local(735, 12), hover: true))                // over the notch
        XCTAssertTrue(inside(local(600, 60), hover: true))                // below the strip, over the body
        XCTAssertFalse(inside(local(600, 200), hover: true))              // off the body
        XCTAssertTrue(inside(local(600, 200), hover: true, near: true))   // near zone
        XCTAssertTrue(inside(local(600, 12), hover: false))               // click/keyboard-opened: unchanged
    }

    // AC-4 (R1): a 300 pt collapsed island (music wings): the pointer on a wing keeps the Glance, beyond it does not.
    func test_AC4_wideCollapsedIslandKeepsGlanceOverWing() {
        let span: ClosedRange<CGFloat> = (735 - 150)...(735 + 150)
        XCTAssertTrue(ClickThrough.stripKeepsGlance(local(600, 12), windowSize: window, notch: notch, span: span))
        XCTAssertTrue(ClickThrough.stripKeepsGlance(local(870, 12), windowSize: window, notch: notch, span: span))
        XCTAssertFalse(ClickThrough.stripKeepsGlance(local(900, 12), windowSize: window, notch: notch, span: span))
        XCTAssertFalse(ClickThrough.stripKeepsGlance(local(560, 12), windowSize: window, notch: notch, span: span))
        // A span narrower than the notch never shrinks it.
        XCTAssertTrue(ClickThrough.stripKeepsGlance(local(735, 12), windowSize: window, notch: notch, span: 730...740))
        let body = CGRect(x: 550, y: window.height - 120, width: 362, height: 120)
        XCTAssertTrue(ClickThrough.pointerCountsInside(local(600, 12), interactive: body, inNearZone: false,
                                                       windowSize: window, notch: notch, hoverOpenedGlance: true, span: span))
    }

    // AC-4 (R2): only a hover that opens a collapsed island counts as hover-opened.
    func test_AC4_hoverOpenedFlagLogic() {
        XCTAssertTrue(ClickThrough.glanceOpenedByHover(isHover: true, wasCollapsed: true, nowPeek: true))
        XCTAssertFalse(ClickThrough.glanceOpenedByHover(isHover: false, wasCollapsed: true, nowPeek: true))
        XCTAssertFalse(ClickThrough.glanceOpenedByHover(isHover: true, wasCollapsed: false, nowPeek: true))
        XCTAssertFalse(ClickThrough.glanceOpenedByHover(isHover: true, wasCollapsed: true, nowPeek: false))
    }

    // AC-3 (S1): the lock re-check runs whenever a lock is believed or shown, independent of sharing.
    func test_AC3_lockReconcileNeededIndependentOfSharing() {
        XCTAssertTrue(ClickThrough.needsLockReconcile(isScreenLocked: true, lockShown: false))
        XCTAssertTrue(ClickThrough.needsLockReconcile(isScreenLocked: false, lockShown: true))
        XCTAssertFalse(ClickThrough.needsLockReconcile(isScreenLocked: false, lockShown: false))
    }

    // AC-2, AC-3: the lock-screen copy takes clicks only while shown AND the Mac is really locked.
    func test_AC2_AC3_lockWindowIgnoresUnlessReallyLocked() {
        let rect = hit(187, 38)
        for (_, p) in outside + [("notch", local(735, 12))] {
            func ignore(_ shown: Bool, _ locked: Bool) -> Bool {
                ClickThrough.shouldIgnore(p, ClickThrough.Input(kind: .lock, hit: rect, lockShown: shown, reallyLocked: locked))
            }
            XCTAssertFalse(ignore(true, true))
            XCTAssertTrue(ignore(true, false), "stale shown lock copy on an unlocked Mac must not block clicks")
            XCTAssertTrue(ignore(false, true))
            XCTAssertTrue(ignore(false, false))
        }
    }

    // AC-4: the hover reach never covers the menu-bar strip beside the notch.
    func test_AC4_hoverZoneExcludesMenuStripBesideNotch() {
        for margin: CGFloat in [0, 18, 40] {
            let zone = ClickThrough.hoverZone(hit: hit(187, 38), barHeight: notch.height,
                                              windowSize: window, margin: margin)
            for x in stride(from: CGFloat(560), through: 630, by: 10) { XCTAssertFalse(zone.contains(local(x, 12)), "left \(x) m\(margin)") }
            for x in stride(from: CGFloat(840), through: 920, by: 10) { XCTAssertFalse(zone.contains(local(x, 12)), "right \(x) m\(margin)") }
            XCTAssertTrue(zone.contains(local(735, 12)), "the notch itself still opens")
        }
    }

    func test_AC4_hoverReachStillWorksBelowTheStrip() {
        for margin: CGFloat in [18, 40] {
            let zone = ClickThrough.hoverZone(hit: hit(187, 38), barHeight: notch.height,
                                              windowSize: window, margin: margin)
            XCTAssertTrue(zone.contains(local(735, 50)))
            XCTAssertTrue(zone.contains(local(630, 50)))
            XCTAssertFalse(zone.contains(local(300, 50)))
        }
    }

    func test_AC4_pillScreenSameRule() {
        // Non-notched screen: 190 x 32 pill, bar 32.
        let pill = CGRect(x: (window.width - 190) / 2 - 4, y: window.height - 32 - 4, width: 198, height: 40)
        let zone = ClickThrough.hoverZone(hit: pill, barHeight: 32, windowSize: window, margin: 40)
        XCTAssertFalse(zone.contains(local(600, 10)))
        XCTAssertFalse(zone.contains(local(880, 10)))
        XCTAssertTrue(zone.contains(local(735, 10)))
        XCTAssertTrue(zone.contains(local(735, 55)))
    }

    // AC-3: the real lock state comes from CGSession; unknown means not locked (fail toward click-through).
    func test_AC3_sessionLockReading() {
        XCTAssertTrue(SessionLock.isLocked { ["CGSSessionScreenIsLocked": true] })
        XCTAssertTrue(SessionLock.isLocked { ["kCGSSessionOnConsoleKey": false] })
        XCTAssertFalse(SessionLock.isLocked { ["kCGSSessionOnConsoleKey": true] })
        XCTAssertFalse(SessionLock.isLocked { ["CGSSessionScreenIsLocked": false, "kCGSSessionOnConsoleKey": true] })
        XCTAssertFalse(SessionLock.isLocked { [:] })
        XCTAssertFalse(SessionLock.isLocked { nil })
    }
}
