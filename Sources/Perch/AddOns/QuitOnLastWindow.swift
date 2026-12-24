import AppKit

/// Closing an app's last window quits it, as on Windows. Perch asks the app to quit the
/// normal way, so unsaved work still asks to be saved. Finder and the media players are left
/// alone (closing Music's window mustn't stop the music). Accessibility notifications tell
/// Perch when windows close: nothing is polled.
final class QuitOnLastWindow {
    /// Apps that stay open with no windows on purpose.
    static let leftAlone: Set<String> = [
        FrontAppWatch.finder, "com.apple.Music", "com.spotify.client", "com.apple.podcasts", "com.apple.TV",
        "com.apple.iTunes", "com.apple.systempreferences", "com.apple.ActivityMonitor",
    ]

    /// Pure, so it can be tested: quit only an app that had windows, now has none, and isn't
    /// one of the apps left alone.
    static func shouldQuit(bundleID: String?, windowsLeft: Int?, hadWindows: Bool) -> Bool {
        guard let bundleID, hadWindows, windowsLeft == 0 else { return false }
        return !leftAlone.contains(bundleID) && bundleID != Bundle.main.bundleIdentifier
    }

    /// Only real document windows count; a leftover palette or toolbar doesn't keep an app open.
    static func countsAsWindow(subrole: String?) -> Bool {
        subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }

    /// Only a standard or dialog window of a real size counts as "had a window": a splash
    /// screen, palette or floating panel doesn't (it can close before the main window opens).
    /// Unknown size (nil) doesn't count either.
    static func isRealWindow(subrole: String?, size: CGSize?) -> Bool {
        guard countsAsWindow(subrole: subrole), let size else { return false }
        return size.width >= minWindowSide && size.height >= minWindowSide
    }

    static let minWindowSide: CGFloat = 100

    /// The live real windows of one app, as Perch has seen them. A window is added when it is
    /// found (first scan) or created, and removed the moment it is destroyed, so a closed window
    /// can never keep an app open. Generic so tests can use plain values for windows; the live
    /// code uses Accessibility elements compared with CFEqual. Windows on other Spaces that were
    /// created while Perch watched are in here (create and destroy notifications fire on every
    /// Space), which is how they keep the app open.
    final class WindowTracker<Element> {
        private let lock = NSLock()
        /// Each live window with the Core Graphics window number it was matched to at add time
        /// (nil = the match was unsure).
        private var live: [(element: Element, number: Int?)] = []
        private var ever = false
        private var seen = Set<Int>()      // numbers of real windows seen on screen in this session
        private var closed = Set<Int>()    // numbers of tracked windows whose destroy notification matched
        private var closeSure = false
        private var closedAt: Date?
        private var createdAt: Date?
        private let same: (Element, Element) -> Bool
        init(same: @escaping (Element, Element) -> Bool) { self.same = same }
        func add(_ e: Element, number: Int? = nil) {
            lock.lock(); defer { lock.unlock() }
            if let i = live.firstIndex(where: { same($0.element, e) }) {
                if live[i].number == nil { live[i].number = number }
            } else {
                live.append((e, number))
            }
            ever = true
        }
        /// Fills in the Core Graphics number of a tracked window that had none yet.
        func setNumber(_ e: Element, _ number: Int) {
            lock.lock(); defer { lock.unlock() }
            if let i = live.firstIndex(where: { same($0.element, e) }), live[i].number == nil { live[i].number = number }
        }
        func contains(_ e: Element) -> Bool { lock.lock(); defer { lock.unlock() }; return live.contains { same($0.element, e) } }
        /// The numbers already claimed by tracked windows.
        var claimedNumbers: Set<Int> { lock.lock(); defer { lock.unlock() }; return Set(live.compactMap(\.number)) }
        /// Drops a window. True only if it was a tracked window; its number (if the match was
        /// sure) is then remembered as closed, and "the last close was sure" is recorded.
        @discardableResult
        func remove(_ e: Element, at now: Date = Date()) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard let i = live.firstIndex(where: { same($0.element, e) }) else { return false }
            let number = live[i].number
            live.remove(at: i)
            if let number { closed.insert(number) }
            closeSure = number != nil
            closedAt = now
            return true
        }
        /// A kAXWindowCreated arrived for this app (any window, tracked or not).
        func noteCreated(at now: Date = Date()) { lock.lock(); createdAt = now; lock.unlock() }
        /// A new window appeared after the last close (full screen re-registers its window).
        var newWindowSinceClose: Bool {
            lock.lock(); defer { lock.unlock() }
            guard let c = createdAt, let k = closedAt else { return false }
            return c >= k
        }
        /// For an app already running when the add-on started: every real window it has, on
        /// screen or not, counts as seen, so one on another desktop vetoes until it is closed
        /// and tracked. Skips full-width bars (height under 60).
        func seedAll(pid: pid_t, in info: [[String: Any]]) {
            let all = QuitOnLastWindow.realWindows(pid, in: info).filter { $0.bounds.height >= 60 }.map(\.number)
            lock.lock(); seen.formUnion(all); lock.unlock()
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return live.count }
        /// True once any real window was ever tracked ("had a window").
        var everHadWindow: Bool { lock.lock(); defer { lock.unlock() }; return ever }
        /// The window that closed last was tracked AND matched to a Core Graphics number.
        var lastCloseWasSure: Bool { lock.lock(); defer { lock.unlock() }; return closeSure }
        func reset() { lock.lock(); ever = false; closeSure = false; lock.unlock() }

        /// Remembers every real window on screen right now (layer 0, >= 100 pt, visible).
        func observe(pid: pid_t, in info: [[String: Any]]) {
            let on = QuitOnLastWindow.realWindows(pid, in: info).filter(\.onScreen).map(\.number)
            lock.lock(); seen.formUnion(on); lock.unlock()
        }
        /// A window seen on screen earlier in this session that still exists (on screen or not,
        /// so it could be on another desktop) and did not close through a matched destroy.
        func hasSeenWindowStillListed(pid: pid_t, in info: [[String: Any]]) -> Bool {
            let all = QuitOnLastWindow.realWindows(pid, in: info).map(\.number)
            lock.lock(); defer { lock.unlock() }
            return all.contains { seen.contains($0) && !closed.contains($0) }
        }
    }

    struct CGWin { let number: Int; let onScreen: Bool; let bounds: CGRect }

    /// The app's Core Graphics windows that could be real: layer 0, not transparent, at least
    /// 100 pt each way. Includes off-screen ones (another Space, or closed and ordered out).
    static func realWindows(_ pid: pid_t, in info: [[String: Any]]) -> [CGWin] {
        info.compactMap { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
                  let n = w[kCGWindowNumber as String] as? Int else { return nil }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha <= 0 { return nil }
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) >= minWindowSide, (b["Height"] ?? 0) >= minWindowSide else { return nil }
            let on = (w[kCGWindowIsOnscreen as String] as? Bool) ?? ((w[kCGWindowIsOnscreen as String] as? Int) == 1)
            return CGWin(number: n, onScreen: on, bounds: CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0))
        }
    }

    /// Maps an Accessibility window to its Core Graphics number by pid and frame: exactly one
    /// visible window with that frame (within 2 pt) that no other tracked window claimed.
    /// Anything else is unsure (nil), and an unsure window never lets the app quit.
    static func cgNumber(forFrame f: CGRect, pid: pid_t, in info: [[String: Any]], excluding claimed: Set<Int>) -> Int? {
        let hits = realWindows(pid, in: info).filter { w in
            w.onScreen && !claimed.contains(w.number)
                && abs(w.bounds.minX - f.minX) <= 2 && abs(w.bounds.minY - f.minY) <= 2
                && abs(w.bounds.width - f.width) <= 2 && abs(w.bounds.height - f.height) <= 2
        }
        return hits.count == 1 ? hits[0].number : nil
    }

    /// Windows left, from three independent views: Perch's live set, Accessibility's current
    /// count, and Core Graphics' on-screen windows (a veto only). 0 only when all three say 0.
    /// Accessibility unknown (nil: error or timeout) or Core Graphics unknown is unknown, never 0
    /// (REQ-29). Pure, for tests.
    static func windowsLeft(tracked: Int, ax: Int?, cgOnScreen: Int?) -> Int? {
        guard let ax, let cgOnScreen else { return nil }
        return tracked == 0 && ax == 0 && cgOnScreen == 0 ? 0 : max(tracked, ax, cgOnScreen, 1)
    }

    /// Real, visible windows Core Graphics shows for the app now: layer 0, on screen, not
    /// transparent, at least 100 pt each way. Core Graphics (.optionAll) also keeps listing a
    /// CLOSED window, ordered out, with the same number (TextEdit shows its closed document
    /// forever), so a window that is not on screen is never counted: this is only a veto for
    /// windows visibly open that Accessibility might not list. Needs no Screen Recording.
    static func cgOnScreenCount(_ pid: pid_t) -> Int? {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return cgOnScreenCount(pid, in: info)
    }

    static func cgOnScreenCount(_ pid: pid_t, in info: [[String: Any]]) -> Int {
        info.filter { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid, (w[kCGWindowLayer as String] as? Int) == 0 else { return false }
            guard (w[kCGWindowIsOnscreen as String] as? Bool) ?? ((w[kCGWindowIsOnscreen as String] as? Int) == 1) else { return false }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha <= 0 { return false }
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return true }   // can't tell: counts
            return (b["Width"] ?? 0) >= minWindowSide && (b["Height"] ?? 0) >= minWindowSide
        }.count
    }

    /// The count part of the decision, pure for tests: quit only an app that had a window and
    /// whose tracked, Accessibility and on-screen counts are all a definite 0.
    static func shouldQuit<E>(bundleID: String?, tracker: WindowTracker<E>, ax: Int?, cgOnScreen: Int?) -> Bool {
        shouldQuit(bundleID: bundleID, windowsLeft: windowsLeft(tracked: tracker.count, ax: ax, cgOnScreen: cgOnScreen),
                   hadWindows: tracker.everHadWindow)
    }

    /// The whole quit decision (what the live code uses). On top of the counts: the window that
    /// just closed must have been a tracked window matched to a Core Graphics number, and no
    /// window of the app seen on screen earlier in this session may still exist (it may be on
    /// another desktop, or just moved to full screen). A closed window keeps its number in Core
    /// Graphics, ordered out, so it is told apart by its destroy notification having matched.
    /// Any doubt means no quit.
    static func shouldQuit<E>(bundleID: String?, pid: pid_t, tracker: WindowTracker<E>, ax: Int?, cgInfo: [[String: Any]]?) -> Bool {
        guard let cgInfo else { return false }
        tracker.observe(pid: pid, in: cgInfo)
        guard tracker.lastCloseWasSure, !tracker.newWindowSinceClose, !tracker.hasSeenWindowStillListed(pid: pid, in: cgInfo) else { return false }
        return shouldQuit(bundleID: bundleID, tracker: tracker, ax: ax, cgOnScreen: cgOnScreenCount(pid, in: cgInfo))
    }

    /// All Core Graphics windows (off-screen ones included); nil = unknown.
    static func cgList() -> [[String: Any]]? {
        CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    }

    /// The two counters, replaceable so tests never touch a real app.
    var axCount: (pid_t) -> Int? = { AX.documentWindowCount($0) }
    var cgInfo: () -> [[String: Any]]? = { QuitOnLastWindow.cgList() }

    /// Puts an observer's source on the main run loop, the one loop that is always running.
    /// (A source on a dispatch worker's loop would never deliver: nothing runs that loop.)
    static func attach(_ observer: AXObserver) {
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
    static func detach(_ observer: AXObserver) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    /// Accessibility work (reads and observer registration) runs here, never on the main thread.
    private static let axQueue = DispatchQueue(label: "perch.addon.quit-ax", qos: .utility)

    private(set) var isOn = false
    #if DEBUG
    private(set) var quitCount = 0
    private(set) var lastQuit = ""
    #endif

    /// One watched app.
    final class Watched {
        let pid: pid_t
        let observer: AXObserver
        let tracker = WindowTracker<AXUIElement>(same: { CFEqual($0, $1) })
        var pending: DispatchWorkItem?
        weak var owner: QuitOnLastWindow?
        private let lock = NSLock()
        private var stopped = false
        /// Set when the app is no longer watched; AX work in flight gives up.
        var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
        func stop() { lock.lock(); stopped = true; lock.unlock() }
        init(pid: pid_t, observer: AXObserver) { self.pid = pid; self.observer = observer }
    }

    private var watched: [pid_t: Watched] = [:]
    private var tokens: [NSObjectProtocol] = []

    func start() {
        guard !isOn else { return }
        isOn = true
        let nc = NSWorkspace.shared.notificationCenter
        tokens.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                // Give a just-launched app a moment to make its first window.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.watch(app, preRunning: false) }
            }
        })
        tokens.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.unwatch(app.processIdentifier) }
        })
        // A desktop switch is the moment windows of other desktops come on screen: remember
        // them (one Core Graphics read per switch, nothing polled), so they can veto a quit.
        tokens.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.noteWindowsOnScreen()
        })
        // Each app is set up on the Accessibility queue, one after another, never on main.
        NSWorkspace.shared.runningApplications.forEach { watch($0, preRunning: true) }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        tokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        tokens = []
        Array(watched.keys).forEach(unwatch)
    }

    var watchedCount: Int { watched.count }

    #if DEBUG || ENERGY_PROBE
    /// Tests limit it to their own apps, so nobody's real windows are touched. In the energy
    /// probe it is always on ("app.perch.test.") and cannot be turned off.
    #if ENERGY_PROBE
    static let probePrefix = "app.perch.test."
    private static var storedPrefix: String? = probePrefix
    static var onlyBundlePrefix: String? {
        get { storedPrefix }
        set { if let newValue, newValue != "off", !newValue.isEmpty { storedPrefix = newValue } }
    }
    #else
    static var onlyBundlePrefix: String?
    #endif
    #endif

    private func watch(_ app: NSRunningApplication, preRunning: Bool = false) {
        guard isOn, app.activationPolicy == .regular, !app.isTerminated, watched[app.processIdentifier] == nil,
              let id = app.bundleIdentifier, !Self.leftAlone.contains(id), id != Bundle.main.bundleIdentifier else { return }
        #if DEBUG || ENERGY_PROBE
        if let only = Self.onlyBundlePrefix, !id.hasPrefix(only) { return }
        #endif
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, refcon in
            guard let refcon else { return }
            let w = Unmanaged<Watched>.fromOpaque(refcon).takeUnretainedValue()
            w.owner?.event(notification as String, element: element, in: w)
        }
        guard AXObserverCreate(app.processIdentifier, callback, &observer) == .success, let observer else { return }
        let w = Watched(pid: app.processIdentifier, observer: observer)
        w.owner = self
        watched[w.pid] = w
        Self.attach(observer)
        // Registering and reading windows wait on the app, so they run off the main thread, with
        // a time cap per app; an app that stops answering is skipped.
        let pid = w.pid
        Self.axQueue.async { [weak self, w] in
            guard let self, !w.isStopped else { return }
            let ref = Unmanaged.passUnretained(w).toOpaque()
            let deadline = Date().addingTimeInterval(Self.scanBudget)
            guard AX.observe(observer, AX.app(pid), kAXWindowCreatedNotification, ref) else { return }
            guard case .value(let windows) = AX.elements(AX.app(pid), kAXWindowsAttribute) else { return }
            if let info = self.cgInfo() {
                w.tracker.observe(pid: pid, in: info)
                if preRunning { w.tracker.seedAll(pid: pid, in: info) }
            }
            for window in windows {
                guard !w.isStopped, Date() < deadline else { break }
                self.track(window, in: w, attempt: 0)
            }
        }
    }

    /// Tracks a real window once its destroy notification is registered (so every tracked window
    /// is removed when it closes), then matches it to its Core Graphics number by pid and frame.
    /// Runs on the Accessibility queue.
    private func track(_ window: AXUIElement, in w: Watched, attempt: Int) {
        if attempt == 0 {
            guard isRealWindow(window) == true,
                  AX.observe(w.observer, window, kAXUIElementDestroyedNotification, Unmanaged.passUnretained(w).toOpaque()) else { return }
            w.tracker.add(window)
        }
        guard !w.isStopped, w.tracker.contains(window) else { return }
        if let info = cgInfo() {
            w.tracker.observe(pid: w.pid, in: info)
            if let f = AX.frame(window),
               let n = Self.cgNumber(forFrame: f, pid: w.pid, in: info, excluding: w.tracker.claimedNumbers) {
                w.tracker.setNumber(window, n)
                return
            }
        }
        // Core Graphics may not list a brand-new window yet; try again shortly, then give up
        // (an unmatched window never lets the app quit).
        if attempt < 3 {
            Self.axQueue.asyncAfter(deadline: .now() + 0.2) { [weak self, weak w] in
                guard let self, let w else { return }
                self.track(window, in: w, attempt: attempt + 1)
            }
        }
    }

    private func noteWindowsOnScreen() {
        let list = Array(watched.values)
        guard !list.isEmpty else { return }
        let cg = cgInfo
        Self.axQueue.async {
            guard let info = cg() else { return }
            for w in list where !w.isStopped { w.tracker.observe(pid: w.pid, in: info) }
        }
    }

    /// Time one app's first look may take.
    static let scanBudget: TimeInterval = 1.0

    /// nil = unknown (the app didn't answer): never counts.
    private func isRealWindow(_ el: AXUIElement) -> Bool? {
        guard case .value(let sub) = AX.read(el, kAXSubroleAttribute) else { return nil }
        guard case .value(let p) = AX.read(el, kAXPositionAttribute), case .value(let s) = AX.read(el, kAXSizeAttribute) else { return nil }
        return Self.isRealWindow(subrole: sub as? String, size: AX.rect(position: p, size: s)?.size)
    }

    private func unwatch(_ pid: pid_t) {
        guard let w = watched.removeValue(forKey: pid) else { return }
        w.pending?.cancel()
        w.stop()
        Self.detach(w.observer)
    }

    private func event(_ name: String, element: AXUIElement, in w: Watched) {
        if name == kAXWindowCreatedNotification {
            w.tracker.noteCreated()
            // Off the main thread: the app may be busy opening that window.
            Self.axQueue.async { [weak self, weak w] in
                guard let self, let w, !w.isStopped else { return }
                self.track(element, in: w, attempt: 0)
            }
        } else if name == kAXUIElementDestroyedNotification {
            // The window is gone: drop it from the live set now (a closed window must never
            // keep the app open), then look twice, half a second apart: a window being
            // replaced (full screen, tabs merging) leaves the app briefly with none.
            // Only a tracked window's close counts: anything else never leads to a quit.
            guard w.tracker.remove(element) else { return }
            w.pending?.cancel()
            let id = NSRunningApplication(processIdentifier: w.pid)?.bundleIdentifier
            let work = DispatchWorkItem { [weak self, weak w] in
                guard let self, let w else { return }
                self.verdict(w, id: id) { quit in
                    guard quit else { return }   // unknown or any doubt is not "quit"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self, weak w] in
                        guard let self, let w else { return }
                        self.quitIfEmpty(w)
                    }
                }
            }
            w.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    /// The full quit decision, read off the main thread; the answer comes back on main.
    private func verdict(_ w: Watched, id: String?, _ done: @escaping (Bool) -> Void) {
        let ax = axCount, cg = cgInfo, pid = w.pid
        Self.axQueue.async { [weak w] in
            let quit = w.map { Self.shouldQuit(bundleID: id, pid: pid, tracker: $0.tracker, ax: ax(pid), cgInfo: cg()) } ?? false
            DispatchQueue.main.async { done(quit) }
        }
    }

    private func quitIfEmpty(_ w: Watched) {
        guard isOn, let app = NSRunningApplication(processIdentifier: w.pid), !app.isTerminated else { return }
        #if DEBUG || ENERGY_PROBE
        if let only = Self.onlyBundlePrefix, !(app.bundleIdentifier ?? "").hasPrefix(only) { return }
        #endif
        let id = app.bundleIdentifier
        verdict(w, id: id) { [weak self, weak w] quit in
            guard let self, let w, self.isOn, !app.isTerminated, quit else { return }
            w.tracker.reset()
            app.terminate()
            #if DEBUG
            self.quitCount += 1
            self.lastQuit = id ?? ""
            #endif
        }
    }
}
