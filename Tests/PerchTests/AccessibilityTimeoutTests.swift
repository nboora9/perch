import Testing
import AppKit
@testable import Perch

/// A stand-in Accessibility backend. Stuck elements copy the real timing: they wait
/// min(the timeout set on that element, 6 s if none was set) and then answer .cannotComplete.
private final class FakeAX: @unchecked Sendable {
    /// Other suites' background queues can call AX while this fake is installed, so the
    /// tables are guarded. (Sleeping happens outside the lock.)
    private let lock = NSLock()
    private func locked<R>(_ f: () -> R) -> R { lock.lock(); defer { lock.unlock() }; return f() }
    var timeouts: [pid_t: Float] = [:]
    var stuck: Set<pid_t> = []
    var answers: [pid_t: [String: (AXError, AnyObject?)]] = [:]
    var reads: [pid_t: Int] = [:]

    func totalReads(of pids: [pid_t]) -> Int { locked { pids.reduce(0) { $0 + (reads[$1] ?? 0) } } }

    static func pid(_ el: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(el, &p); return p }

    var backend: AXBackend {
        AXBackend(
            setTimeout: { [self] el, t in let p = Self.pid(el); locked { timeouts[p] = t } },
            copy: { [self] el, attr in
                let p = Self.pid(el)
                let (isStuck, wait, answer): (Bool, Float, (AXError, AnyObject?)?) = locked {
                    reads[p, default: 0] += 1
                    return (stuck.contains(p), min(timeouts[p] ?? 6, 6), answers[p]?[attr])
                }
                if isStuck {
                    Thread.sleep(forTimeInterval: Double(wait))
                    return (.cannotComplete, nil)
                }
                return answer ?? (.noValue, nil)
            },
            set: { _, _, _ in .success },
            perform: { _, _ in .success })
    }
}

@Suite("Accessibility timeouts", .serialized)
struct AccessibilityTimeoutTests {
    private func withFake(_ body: (FakeAX) -> Void) {
        let fake = FakeAX()
        let saved = AX.backend
        AX.backend = fake.backend
        defer { AX.backend = saved }
        body(fake)
    }

    private func el(_ pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid) }

    // AC-26
    @Test func accessibilityErrorMeansDontQuit() {
        withFake { fake in
            fake.answers[90001] = [kAXWindowsAttribute: (.failure, nil)]
            #expect(AX.documentWindowCount(90001) == nil)
            #expect(!QuitOnLastWindow.shouldQuit(bundleID: "com.example.x", windowsLeft: AX.documentWindowCount(90001), hadWindows: true))
        }
    }

    // AC-26
    @Test func accessibilityTimeoutMeansDontQuit() {
        withFake { fake in
            fake.stuck = [90001]
            #expect(AX.documentWindowCount(90001) == nil)
            #expect(!QuitOnLastWindow.shouldQuit(bundleID: "com.example.x", windowsLeft: nil, hadWindows: true))
        }
    }

    // AC-26
    @Test func noValueForWindowsIsUnknownNotZero() {
        withFake { fake in
            fake.answers[90001] = [kAXWindowsAttribute: (.noValue, nil)]
            #expect(AX.documentWindowCount(90001) == nil)
        }
    }

    // AC-26
    @Test func definiteEmptyListMeansQuit() {
        withFake { fake in
            fake.answers[90001] = [kAXWindowsAttribute: (.success, [] as NSArray)]
            let n = AX.documentWindowCount(90001)
            #expect(n == 0)
            #expect(QuitOnLastWindow.shouldQuit(bundleID: "com.example.x", windowsLeft: n, hadWindows: true))
        }
    }

    // AC-26
    @Test func goneWindowDoesNotCountAndUnknownSubroleIsUnknown() {
        withFake { fake in
            fake.answers[90001] = [kAXWindowsAttribute: (.success, [el(90002), el(90003)] as NSArray)]
            fake.answers[90002] = [kAXSubroleAttribute: (.invalidUIElement, nil)]
            fake.answers[90003] = [kAXSubroleAttribute: (.success, kAXStandardWindowSubrole as NSString)]
            #expect(AX.documentWindowCount(90001) == 1)
            fake.answers[90002] = [kAXSubroleAttribute: (.cannotComplete, nil)]
            #expect(AX.documentWindowCount(90001) == nil)
        }
    }

    // AC-26 / REQ-29: Accessibility says no windows but Core Graphics still sees one (another
    // Space): unknown, so no quit. Only both saying 0 is "empty".
    @Test func axAndCoreGraphicsDisagreeingMeansDontQuit() {
        #expect(QuitOnLastWindow.windowsLeft(tracked: 0, ax: 0, cgOnScreen: 1) == 1)
        #expect(!QuitOnLastWindow.shouldQuit(bundleID: "com.example.x", windowsLeft: QuitOnLastWindow.windowsLeft(tracked: 0, ax: 0, cgOnScreen: 1), hadWindows: true))
        #expect(QuitOnLastWindow.windowsLeft(tracked: 0, ax: 0, cgOnScreen: nil) == nil)
        #expect(QuitOnLastWindow.windowsLeft(tracked: 0, ax: nil, cgOnScreen: 0) == nil)
        #expect(QuitOnLastWindow.windowsLeft(tracked: 0, ax: 1, cgOnScreen: 0) == 1)
        #expect(QuitOnLastWindow.windowsLeft(tracked: 1, ax: 0, cgOnScreen: 0) == 1)
        #expect(QuitOnLastWindow.windowsLeft(tracked: 0, ax: 0, cgOnScreen: 0) == 0)
        #expect(QuitOnLastWindow.shouldQuit(bundleID: "com.example.x", windowsLeft: QuitOnLastWindow.windowsLeft(tracked: 0, ax: 0, cgOnScreen: 0), hadWindows: true))
    }

    // REQ-13: the Core Graphics veto counts only on-screen layer-0 windows of the pid, 100 pt or more.
    @Test func coreGraphicsCountIgnoresOtherAppsAndPalettes() {
        func w(_ pid: pid_t, layer: Int, _ width: CGFloat, _ height: CGFloat) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowIsOnscreen as String: true, kCGWindowNumber as String: Int(pid) * 100 + Int(width),
             kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": width, "Height": height]]
        }
        let info = [w(10, layer: 0, 800, 600), w(10, layer: 0, 20, 20), w(10, layer: 0, 99, 600), w(10, layer: 25, 800, 600), w(11, layer: 0, 800, 600)]
        #expect(QuitOnLastWindow.cgOnScreenCount(10, in: info) == 1)
        #expect(QuitOnLastWindow.cgOnScreenCount(12, in: info) == 0)
    }

    // REQ-13: a splash, palette or tiny window doesn't count as "had a window".
    @Test func splashAndPaletteAreNotWindows() {
        #expect(QuitOnLastWindow.isRealWindow(subrole: kAXStandardWindowSubrole, size: CGSize(width: 800, height: 600)))
        #expect(!QuitOnLastWindow.isRealWindow(subrole: kAXFloatingWindowSubrole, size: CGSize(width: 800, height: 600)))
        #expect(!QuitOnLastWindow.isRealWindow(subrole: "AXSystemDialog", size: CGSize(width: 800, height: 600)))
        #expect(!QuitOnLastWindow.isRealWindow(subrole: kAXStandardWindowSubrole, size: CGSize(width: 60, height: 40)))
        #expect(!QuitOnLastWindow.isRealWindow(subrole: kAXStandardWindowSubrole, size: nil))
        #expect(!QuitOnLastWindow.isRealWindow(subrole: nil, size: CGSize(width: 800, height: 600)))
    }

    // REQ-30: registering for a window's destroy notification adopts the element (0.25 s timeout) first.
    @Test func observerRegistrationAdoptsTheElement() {
        withFake { fake in
            var registered: [String] = []
            var b = fake.backend
            b.observe = { _, _, name, _ in registered.append(name); return .success }
            let saved = AX.backend
            AX.backend = b
            defer { AX.backend = saved }
            var obs: AXObserver?
            AXObserverCreate(getpid(), { _, _, _, _ in }, &obs)
            guard let obs else { Issue.record("no observer"); return }
            #expect(AX.observe(obs, el(90010), kAXUIElementDestroyedNotification, nil))
            #expect(fake.timeouts[90010] == AX.timeout)
            #expect(registered == [kAXUIElementDestroyedNotification])
        }
    }

    // AC-27 / REQ-13: a slow AX backend can't hold the switcher's list: an app stops at its first
    // timeout, and the whole list stops at the budget.
    @Test func switcherListHasATotalTimeCap() {
        withFake { fake in
            // Four apps, each answers a window list and then stalls on every window read.
            let pids: [pid_t] = [91001, 91002, 91003, 91004]
            for p in pids {
                fake.answers[p] = [kAXWindowsAttribute: (.success, [el(p + 100), el(p + 200), el(p + 300)] as NSArray)]
            }
            fake.stuck = Set(pids.flatMap { [$0 + 100, $0 + 200, $0 + 300] })
            // A fake clock that advances by the timeout of every stuck read, so the budget is
            // judged on simulated time and a loaded machine can't change the outcome.
            let clock: () -> TimeInterval = { Double(fake.totalReads(of: pids.map { $0 + 100 })) * Double(AX.timeout) }
            let start = Date()
            let list = WindowSwitcher.gather(apps: pids.map { ($0, "App \($0)") }, budget: 0.5, clock: clock)
            let took = Date().timeIntervalSince(start)
            #expect(list.isEmpty)
            // First read of each app times out (0.25 s) and that app is skipped; two apps use
            // up the 0.5 s budget, so the other two are never read.
            #expect(fake.reads[91001 + 100] == 1 && fake.reads[91001 + 200] == nil)
            #expect(fake.reads[91002 + 100] == 1)
            #expect(fake.reads[91003 + 100] == nil && fake.reads[91004 + 100] == nil)
            // Uncapped it would take 4 x 0.25 s of real waiting; generous bound for a busy machine.
            #expect(took < 5, "took \(took)")
        }
    }

    // AC-27 / REQ-13: windows that answer are listed in app order.
    @Test func switcherListsAnsweringWindows() {
        withFake { fake in
            fake.answers[91010] = [kAXWindowsAttribute: (.success, [el(91011)] as NSArray)]
            fake.answers[91011] = [kAXSubroleAttribute: (.success, kAXStandardWindowSubrole as NSString),
                                   kAXTitleAttribute: (.success, "Doc" as NSString)]
            let list = WindowSwitcher.gather(apps: [(91010, "Fake")])
            #expect(list.count == 1 && list[0].title == "Doc" && list[0].app == "Fake")
        }
    }

    // AC-27
    @Test func childElementCallsTimeOut() {
        withFake { fake in
            fake.answers[90001] = [kAXWindowsAttribute: (.success, [el(90002)] as NSArray)]
            fake.stuck = [90002]
            let start = Date()
            #expect(AX.documentWindowCount(90001) == nil)
            #expect(Date().timeIntervalSince(start) < 3)   // un-adopted would wait 6 s
            #expect(fake.timeouts[90002] == AX.timeout)

            // Reading a child through element() is adopted too.
            fake.answers[90001] = [kAXFocusedUIElementAttribute: (.success, el(90002))]
            guard case .value(let child) = AX.element(el(90001), kAXFocusedUIElementAttribute) else {
                Issue.record("child not returned"); return
            }
            let t = Date()
            if case .unknown = AX.read(child, kAXSubroleAttribute) {} else { Issue.record("expected unknown") }
            #expect(Date().timeIntervalSince(t) < 3)
        }
    }

    // AC-27
    @Test func everyElementGetsTheTimeout() {
        withFake { fake in
            _ = AX.app(90005)
            #expect(fake.timeouts[90005] == 0.25)
            AX.set(el(90006), kAXMainAttribute, kCFBooleanTrue)
            #expect(fake.timeouts[90006] == 0.25)
            AX.perform(el(90007), kAXRaiseAction)
            #expect(fake.timeouts[90007] == 0.25)
        }
    }

    // AC-27, AC-10
    @Test func unknownEditingStatePassesKeysThrough() {
        withFake { fake in
            fake.stuck = [90001]
            let editing = AX.isEditingText(pid: 90001)
            #expect(editing == nil)
            let d = FinderCut.decide(key: 7, flags: .maskCommand, editingText: editing ?? true,
                                     cutPending: false, clipboardUnchanged: true)
            #expect(d == .pass)

            fake.stuck = []
            fake.answers[90001] = [kAXFocusedUIElementAttribute: (.noValue, nil)]
            #expect(AX.isEditingText(pid: 90001) == false)
            fake.answers[90001] = [kAXFocusedUIElementAttribute: (.success, el(90002))]
            fake.answers[90002] = [kAXRoleAttribute: (.success, kAXTextFieldRole as NSString)]
            #expect(AX.isEditingText(pid: 90001) == true)
        }
    }

    // AC-27
    @Test func noAddOnCallsAccessibilityDirectly() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [root.appendingPathComponent("scripts/check-ax-timeouts.sh").path]
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }
}
