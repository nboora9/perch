import Testing
import AppKit
@testable import Perch

@Suite("Quit on last window: delivery and window counting")
struct QuitOnLastWindowFixTests {
    private func cg(_ pid: pid_t, id: Int, on: Bool, w: CGFloat = 500, h: CGFloat = 500, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
        [kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: id, kCGWindowLayer as String: layer,
         kCGWindowIsOnscreen as String: on, kCGWindowAlpha as String: alpha,
         kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": w, "Height": h]]
    }

    // REQ-13: the observer's source is on the main run loop (a GCD worker's loop never runs,
    // so a source there would never deliver a window-closed notification).
    @Test func AC11_observerSourceIsOnMainRunLoop() {
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, _, _ in }
        guard AXObserverCreate(ProcessInfo.processInfo.processIdentifier, cb, &obs) == .success, let obs else {
            return   // cannot create an observer in this environment
        }
        let source = AXObserverGetRunLoopSource(obs)
        QuitOnLastWindow.attach(obs)
        #expect(CFRunLoopContainsSource(CFRunLoopGetMain(), source, .commonModes))
        QuitOnLastWindow.detach(obs)
        #expect(!CFRunLoopContainsSource(CFRunLoopGetMain(), source, .commonModes))
    }

    private func tracker() -> QuitOnLastWindow.WindowTracker<Int> { .init(same: ==) }
    private let app = "com.example.x"
    /// What the quit check sees: the tracker plus Accessibility's count and the on-screen count.
    private func quits(_ t: QuitOnLastWindow.WindowTracker<Int>, ax: Int? = 0, cgInfo: [[String: Any]] = [], pid: pid_t = 7) -> Bool {
        QuitOnLastWindow.shouldQuit(bundleID: app, tracker: t, ax: ax, cgOnScreen: QuitOnLastWindow.cgOnScreenCount(pid, in: cgInfo))
    }

    // AC-11: open a document, close it: nothing live, nothing on screen, AX says 0 -> quits.
    @Test func AC11_openThenDestroyQuits() {
        let t = tracker(); t.add(1)
        #expect(!quits(t, ax: 1, cgInfo: [cg(7, id: 1, on: true, w: 800, h: 600)]))
        t.remove(1)
        #expect(quits(t))
    }

    // AC-11: two documents, one closed: the other keeps the app open.
    @Test func AC11_twoDocumentsCloseOneNoQuit() {
        let t = tracker(); t.add(1); t.add(2)
        t.remove(1)
        #expect(!quits(t, ax: 1, cgInfo: [cg(7, id: 2, on: true, w: 800, h: 600)]))
        #expect(!quits(t, ax: 0))   // even if AX hiccups, the tracked window keeps it open
    }

    // AC-11: a window created on another Space (AX lists nothing for it) keeps the app open
    // when the visible window closes.
    @Test func AC11_otherSpaceWindowKeepsAppOpen() {
        let t = tracker(); t.add(1); t.add(2)   // 2 lives on another Space
        t.remove(1)
        #expect(!quits(t, ax: 0, cgInfo: [cg(7, id: 2, on: false, w: 800, h: 600)]))
        t.remove(2)
        #expect(quits(t, ax: 0, cgInfo: [cg(7, id: 2, on: false, w: 800, h: 600)]))
    }

    // AC-11 (the TextEdit bug): the closed window stays in Core Graphics' list, off screen, with
    // the same number, plus hidden helpers. None of that keeps the app open.
    @Test func AC11_closedWindowStillListedOffScreenQuits() {
        let t = tracker(); t.add(1)
        let onScreen = [cg(7, id: 1, on: true, w: 800, h: 600)]
        #expect(!quits(t, ax: 1, cgInfo: onScreen))
        t.remove(1)
        let after = [cg(7, id: 1, on: false, w: 280, h: 168), cg(7, id: 2, on: false), cg(7, id: 3, on: false, w: 1470, h: 33),
                     cg(7, id: 4, on: false, w: 740, h: 64)]
        #expect(quits(t, ax: 0, cgInfo: after))
    }

    // AC-11: a window visibly on screen (>= 100 pt) vetoes the quit even if everything else says empty.
    @Test func AC11_onScreenWindowVetoesQuit() {
        let t = tracker(); t.add(1); t.remove(1)
        #expect(!quits(t, ax: 0, cgInfo: [cg(7, id: 9, on: true, w: 400, h: 300)]))
        #expect(quits(t, ax: 0, cgInfo: [cg(7, id: 9, on: true, w: 99, h: 300)]))
    }

    // AC-26 (REQ-29): Accessibility unknown (error or timeout) never quits; an app that never had a window never quits.
    @Test func AC26_accessibilityUnknownNeverQuits() {
        let t = tracker(); t.add(1); t.remove(1)
        #expect(!quits(t, ax: nil))
        #expect(!QuitOnLastWindow.shouldQuit(bundleID: app, tracker: tracker(), ax: 0, cgOnScreen: 0))
    }

    @Test func AC11_trackerIgnoresDuplicatesAndUnknownRemovals() {
        let t = tracker(); t.add(1); t.add(1); t.remove(5)
        #expect(t.count == 1)
        t.remove(1)
        #expect(t.count == 0 && t.everHadWindow)
        t.reset()
        #expect(!t.everHadWindow)
    }

    @Test func AC11_invisibleAndTinyWindowsDoNotCount() {
        let info = [cg(9, id: 20, on: true, alpha: 0), cg(9, id: 21, on: true, w: 30, h: 30), cg(9, id: 22, on: true, layer: 3)]
        #expect(QuitOnLastWindow.cgOnScreenCount(9, in: info) == 0)
    }
}
