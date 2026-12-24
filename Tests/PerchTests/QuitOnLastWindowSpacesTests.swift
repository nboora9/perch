import Testing
import AppKit
@testable import Perch

/// Incident: an app whose windows are only on other desktops was quit. These drive the whole
/// decision (QuitOnLastWindow.shouldQuit with pid and Core Graphics list) with plain values.
@Suite("Quit on last window: other desktops, full screen, unsure matches")
struct QuitOnLastWindowSpacesTests {
    private let pid: pid_t = 7
    private let app = "com.example.x"
    private func cg(_ id: Int, on: Bool, x: CGFloat = 0, w: CGFloat = 800, h: CGFloat = 600) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: id, kCGWindowLayer as String: 0,
         kCGWindowIsOnscreen as String: on, kCGWindowAlpha as String: 1.0,
         kCGWindowBounds as String: ["X": x, "Y": 0, "Width": w, "Height": h]]
    }
    private func tracker() -> QuitOnLastWindow.WindowTracker<Int> { .init(same: ==) }
    private func quits(_ t: QuitOnLastWindow.WindowTracker<Int>, ax: Int? = 0, _ info: [[String: Any]]?) -> Bool {
        QuitOnLastWindow.shouldQuit(bundleID: app, pid: pid, tracker: t, ax: ax, cgInfo: info)
    }

    // AC-11 (REQ-13): TextEdit, one document, closed -> still quits (the closed window stays
    // listed off screen with its number).
    @Test func AC11_textEditOneDocClosedQuits() {
        let t = tracker(); t.add(1, number: 10)
        t.observe(pid: pid, in: [cg(10, on: true)])
        t.remove(1)
        #expect(quits(t, [cg(10, on: false, w: 280, h: 168)]))
    }

    // AC-11: Notes has a window on another desktop (seen on screen earlier, this session); a
    // different window on this desktop closes -> no quit.
    @Test func AC11_windowOnOtherDesktopKeepsAppOpen() {
        let t = tracker(); t.add(1, number: 10)   // this desktop
        // Desktop 2's window (number 20) was on screen when the user visited it: not tracked.
        t.observe(pid: pid, in: [cg(20, on: true, x: 100)])
        t.observe(pid: pid, in: [cg(10, on: true)])
        t.remove(1)
        #expect(!quits(t, [cg(10, on: false), cg(20, on: false, x: 100)]))
    }

    // AC-11: a desktop switch lets AX see the window, then the user switches away: no destroy
    // notification, so nothing is checked; and even if the app's other window then closes, the
    // seen window still vetoes.
    @Test func AC11_desktopVisitedThenLeftNoQuit() {
        let t = tracker(); t.add(1, number: 10)
        t.observe(pid: pid, in: [cg(10, on: true)])
        t.observe(pid: pid, in: [cg(20, on: true)])        // visit desktop 2
        // Back on desktop 1: AX says 1 window, window 20 is off screen again.
        #expect(!quits(t, ax: 1, [cg(10, on: true), cg(20, on: false)]))
        t.remove(1)                                          // window 10 closes
        #expect(!quits(t, ax: 0, [cg(10, on: false), cg(20, on: false)]))
    }

    // AC-11: a window moved to full screen: destroy fires for the old element, the window is off
    // screen during the transition, then a new element for it appears -> never quits.
    @Test func AC11_fullScreenMoveNoQuit() {
        let t = tracker(); t.add(1, number: 10)
        t.observe(pid: pid, in: [cg(10, on: true)])
        t.remove(1)                                          // destroy during the transition
        #expect(!quits(t, [cg(10, on: false), cg(11, on: true, w: 1470, h: 900)]))   // new one on screen
        t.add(2, number: 11)                                 // created on the full-screen Space
        #expect(!quits(t, ax: 0, [cg(10, on: false), cg(11, on: false, w: 1470, h: 900)]))   // user switched away
    }

    // AC-26 (REQ-29): the close was of a window whose Core Graphics match was unsure -> no quit.
    @Test func AC26_unmatchedCloseNeverQuits() {
        let t = tracker(); t.add(1)   // no number
        t.remove(1)
        #expect(!quits(t, [cg(10, on: false)]))
        #expect(!quits(t, nil))       // Core Graphics unknown
    }

    // AC-26: a destroy for an element that was never tracked is not a close at all.
    @Test func AC26_untrackedDestroyIgnored() {
        let t = tracker(); t.add(1, number: 10)
        #expect(!t.remove(99))
        #expect(t.count == 1)
    }

    // AC-11: matching an Accessibility window to its Core Graphics number needs one clear match.
    @Test func AC11_frameMatchNeedsExactlyOneVisibleWindow() {
        let f = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(QuitOnLastWindow.cgNumber(forFrame: f, pid: pid, in: [cg(10, on: true)], excluding: []) == 10)
        #expect(QuitOnLastWindow.cgNumber(forFrame: f, pid: pid, in: [cg(10, on: true), cg(11, on: true)], excluding: []) == nil)
        #expect(QuitOnLastWindow.cgNumber(forFrame: f, pid: pid, in: [cg(10, on: true), cg(11, on: true)], excluding: [11]) == 10)
        #expect(QuitOnLastWindow.cgNumber(forFrame: f, pid: pid, in: [cg(10, on: false)], excluding: []) == nil)
        #expect(QuitOnLastWindow.cgNumber(forFrame: f, pid: pid, in: [cg(10, on: true, x: 50)], excluding: []) == nil)
    }

    // AC-11: an app already running at start with a window on another desktop (never seen on
    // screen by Perch): a different window closing leaves it running.
    @Test func AC11_preRunningAppOffScreenWindowKeepsAppOpen() {
        let t = tracker()
        let before = [cg(10, on: true), cg(20, on: false, x: 100)]
        t.observe(pid: pid, in: before); t.seedAll(pid: pid, in: before)
        t.add(1, number: 10)
        t.remove(1)
        #expect(!quits(t, [cg(10, on: false), cg(20, on: false, x: 100)]))
    }

    // AC-11: documented missed quit: a pre-running app with only a hidden 500x500 helper never
    // quits (until relaunched); the bar-shaped 1470x33 window is skipped.
    @Test func AC11_preRunningAppWithOnlyHelperMissesQuit() {
        let t = tracker()
        let before = [cg(10, on: true), cg(30, on: false, w: 500, h: 500), cg(31, on: false, w: 1470, h: 33)]
        t.observe(pid: pid, in: before); t.seedAll(pid: pid, in: before)
        t.add(1, number: 10); t.remove(1)
        #expect(!quits(t, [cg(10, on: false), cg(30, on: false, w: 500, h: 500)]))
        let t2 = tracker()   // only the bar: still quits
        let bar = [cg(10, on: true), cg(31, on: false, w: 1470, h: 33)]
        t2.observe(pid: pid, in: bar); t2.seedAll(pid: pid, in: bar)
        t2.add(1, number: 10); t2.remove(1)
        #expect(quits(t2, [cg(10, on: false), cg(31, on: false, w: 1470, h: 33)]))
    }

    // AC-11: an app launched after the add-on started: only on-screen windows veto, so TextEdit
    // with its hidden helpers quits when its one document closes.
    @Test func AC11_launchedAfterStartTextEditQuits() {
        let t = tracker()
        t.observe(pid: pid, in: [cg(10, on: true)])
        t.add(1, number: 10); t.remove(1)
        #expect(quits(t, [cg(10, on: false), cg(30, on: false, w: 500, h: 500)]))
    }

    // AC-11: full screen re-registers its window 1 s after the destroy: no quit.
    @Test func AC11_fullScreenReRegisterAtOneSecondNoQuit() {
        let t = tracker(); t.add(1, number: 10)
        t.observe(pid: pid, in: [cg(10, on: true)])
        let t0 = Date()
        t.remove(1, at: t0)
        #expect(quits(t, [cg(10, on: false)]))   // before anything is created it would quit
        t.noteCreated(at: t0.addingTimeInterval(1.0))
        #expect(!quits(t, [cg(10, on: false)]))
    }
}
