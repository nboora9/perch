import AppKit
import Carbon.HIToolbox
import SwiftUI

/// ⌥Tab lists every open window (⌘Tab lists only apps), newest first. Keep holding ⌥ and
/// press Tab to move down (⇧ to move up), let go of ⌥ to switch, ⌥Esc to cancel. Window
/// titles come from Accessibility; there are no live previews, which would need Screen
/// Recording. Only the two shortcuts are registered until the list is showing.
final class WindowSwitcher: ObservableObject {
    struct Entry: Identifiable, Equatable {
        let id: String
        let pid: pid_t
        let app: String
        var title: String
        var minimized: Bool
        /// nil when Accessibility has not (or could not) answer for this window.
        var element: AXUIElement?
        var frame: CGRect? = nil
        /// An app row (no window known) for an app with nothing on screen: another desktop.
        var otherDesktop = false
        static func == (a: Entry, b: Entry) -> Bool { a.id == b.id }
    }

    /// Orders windows by the on-screen stack (front first), then the rest (minimized, hidden
    /// or on other Spaces). Each window is matched to its place in the stack by app and
    /// frame. Pure, for tests: returns indices into `windows`.
    static func order(stack: [(pid: pid_t, frame: CGRect)], windows: [(pid: pid_t, frame: CGRect?)]) -> [Int] {
        var used = Set<Int>(), result: [Int] = []
        for s in stack {
            if let i = windows.indices.first(where: { i in
                !used.contains(i) && windows[i].pid == s.pid && windows[i].frame.map { Self.close($0, s.frame) } == true
            }) {
                used.insert(i); result.append(i)
            }
        }
        result += windows.indices.filter { !used.contains($0) }
        return result
    }

    static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    /// The next selection, wrapping round. Pure, for tests.
    static func step(_ index: Int, count: Int, forward: Bool) -> Int {
        guard count > 0 else { return 0 }
        return (index + (forward ? 1 : -1) + count) % count
    }

    private(set) var isOn = false
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var selection = 0
    private var ids: [UInt32] = []
    private var escID: UInt32?
    private var releaseTimer: Timer?
    private var panel: NSPanel?
    private var icons: [pid_t: NSImage] = [:]
    private var generation = 0

    var isShowing: Bool { panel != nil }

    func start() {
        guard !isOn else { return }
        isOn = true
        let opt = HotKeys.option
        ids = [HotKeys.shared.register(key: kVK_Tab, modifiers: opt) { [weak self] in self?.press(forward: true) },
               HotKeys.shared.register(key: kVK_Tab, modifiers: opt | HotKeys.shift) { [weak self] in self?.press(forward: false) }]
            .compactMap { $0 }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        cancel()
        HotKeys.shared.unregister(ids)
        ids = []
    }

    // MARK: the list

    func icon(for pid: pid_t) -> NSImage {
        if let i = icons[pid] { return i }
        let i = NSRunningApplication(processIdentifier: pid)?.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)!
        icons[pid] = i
        return i
    }

    /// One window as Core Graphics lists it (every Space, minimized and hidden included).
    struct CGWin: Equatable {
        let id: UInt32, pid: pid_t, frame: CGRect, title: String, onScreen: Bool
    }

    /// Every normal-layer window of the regular apps, in Core Graphics' front-to-back order.
    /// Needs no Screen Recording permission (the title is usually empty without it).
    static func cgWindows() -> [CGWin] {
        let me = ProcessInfo.processInfo.processIdentifier
        let regular = Set(runningApps().map(\.processIdentifier))
        let info = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return info.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  pid != me, regular.contains(pid), let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            if let alpha = w[kCGWindowAlpha as String] as? Double, alpha <= 0 { return nil }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            guard r.width > 40, r.height > 40 else { return nil }
            let on = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            // Off-screen helper surfaces are tiny or bar-shaped; a real hidden window is larger.
            if !on, r.width < 100 || r.height < 100 { return nil }
            return CGWin(id: (w[kCGWindowNumber as String] as? UInt32) ?? 0, pid: pid, frame: r,
                         title: w[kCGWindowName as String] as? String ?? "", onScreen: on)
        }
    }

    private static func runningApps() -> [NSRunningApplication] {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated }
    }

    /// Same window within a few points (rounding, shadow, title bar): used to collapse the
    /// duplicate surfaces one app can have at one place.
    static func nearly(_ a: CGRect, _ b: CGRect, _ tol: CGFloat) -> Bool {
        abs(a.minX - b.minX) <= tol && abs(a.minY - b.minY) <= tol && abs(a.width - b.width) <= tol && abs(a.height - b.height) <= tol
    }

    /// Pairs each AX window with at most one Core Graphics window of the same app, one to one,
    /// in three passes of falling strictness (frame within 6 pt, same non-empty title, frame
    /// within 40 pt). Returns, per AX index, the matched CG index in `cg`.
    static func pair(ax: [Int], cg: [Int], axFrame: @escaping (Int) -> CGRect?, axTitle: @escaping (Int) -> String,
                     cgFrame: @escaping (Int) -> CGRect, cgTitle: @escaping (Int) -> String) -> [Int: Int] {
        var out: [Int: Int] = [:], taken = Set<Int>()
        let passes: [(Int, Int) -> Bool] = [
            { a, c in axFrame(a).map { nearly($0, cgFrame(c), 6) } == true },
            { a, c in !cgTitle(c).isEmpty && axTitle(a) == cgTitle(c) },
            { a, c in axFrame(a).map { nearly($0, cgFrame(c), 40) } == true },
        ]
        for ok in passes {
            for a in ax where out[a] == nil {
                if let c = cg.first(where: { !taken.contains($0) && ok(a, $0) }) { out[a] = c; taken.insert(c) }
            }
        }
        return out
    }

    /// Merges Core Graphics' list (front to back) with what Accessibility told us.
    ///
    /// Core Graphics also lists surfaces that are not windows (hidden helper, bar and buffer
    /// windows of layer 0, never on screen), and without Screen Recording their titles are
    /// empty, so size cannot tell a real window from a helper. So:
    /// - An app Accessibility did not answer for (another Space, timed out, or the quick first
    ///   list) gets exactly ONE row, id `app<pid>`, titled by the app; choosing it activates
    ///   the app and macOS switches to its Space. `otherDesktop` is set when none of its
    ///   windows is on screen.
    /// - An app Accessibility answered for is authoritative: one row per AX window, paired
    ///   one-to-one with a CG window (for order and id) by frame, then title, then a wide
    ///   frame tolerance. Of its unpaired CG windows only on-screen ones of at least 100x100 are kept (near-equal
    ///   frames collapsed); off-screen ones are dropped.
    /// Order: on-screen CG order first, then the rest; AX windows with no CG pair sit right
    /// after their app's first row. Pure, for tests.
    static func merge(cg: [CGWin], ax: [Gathered], names: [pid_t: String]) -> [Entry] {
        let ordered = cg.filter(\.onScreen) + cg.filter { !$0.onScreen }
        let answered = Set(ax.map(\.pid))
        var rows: [(Double, Entry)] = []
        var firstKey: [pid_t: Double] = [:]
        for (n, w) in ordered.enumerated() where firstKey[w.pid] == nil { firstKey[w.pid] = Double(n) }

        // Apps AX did not answer for: one row each.
        for (pid, key) in firstKey where !answered.contains(pid) {
            let app = names[pid] ?? ""
            rows.append((key, Entry(id: "app\(pid)", pid: pid, app: app, title: app, minimized: false, element: nil,
                                    frame: nil, otherDesktop: !ordered.contains { $0.pid == pid && $0.onScreen })))
        }

        for pid in answered {
            let a = ax.indices.filter { ax[$0].pid == pid }
            let c = ordered.indices.filter { ordered[$0].pid == pid }
            let pairs = pair(ax: a, cg: c, axFrame: { ax[$0].frame }, axTitle: { ax[$0].title },
                             cgFrame: { ordered[$0].frame }, cgTitle: { ordered[$0].title })
            var extra = 0.0
            for i in a {
                let g = ax[i]
                if let ci = pairs[i] {
                    let w = ordered[ci]
                    let t = g.title.isEmpty ? w.title : g.title
                    rows.append((Double(ci), Entry(id: "cg\(w.id)", pid: pid, app: g.app, title: t.isEmpty ? g.app : t,
                                                   minimized: g.minimized, element: g.element, frame: g.frame ?? w.frame)))
                } else {
                    extra += 0.001
                    rows.append(((firstKey[pid] ?? Double(ordered.count)) + 0.5 + extra,
                                 Entry(id: "ax\(pid)-\(g.title)-\(i)", pid: pid, app: g.app, title: g.title.isEmpty ? g.app : g.title,
                                       minimized: g.minimized, element: g.element, frame: g.frame)))
                }
            }
            // On-screen CG windows AX did not pair (after pairing): kept, near-equal ones once.
            let paired = Set(pairs.values)
            var seen: [CGRect] = []
            for ci in c where !paired.contains(ci) {
                let w = ordered[ci]
                guard w.onScreen, w.frame.width >= 100, w.frame.height >= 100, !seen.contains(where: { nearly($0, w.frame, 4) }) else { continue }
                seen.append(w.frame)
                rows.append((Double(ci), Entry(id: "cg\(w.id)", pid: pid, app: names[pid] ?? ax[a[0]].app,
                                               title: w.title.isEmpty ? (names[pid] ?? ax[a[0]].app) : w.title,
                                               minimized: false, element: nil, frame: w.frame)))
            }
        }
        return rows.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Where the highlight goes when the list is replaced: on the same window (by id) if it is
    /// still there, otherwise the nearest valid row. Pure, for tests.
    static func reselect(old: [Entry], selection: Int, new: [Entry]) -> Int {
        if old.indices.contains(selection) {
            let o = old[selection]
            if let i = new.firstIndex(where: { $0.id == o.id }) { return i }
            // An app row that became real windows: the app's first window.
            if o.id.hasPrefix("app"), let i = new.firstIndex(where: { $0.pid == o.pid }) { return i }
        }
        return min(selection, max(new.count - 1, 0))
    }

    /// Splits a list for the panel: at most 12 rows, and how many more there are.
    static func shown(_ entries: [Entry]) -> (rows: [Entry], more: Int) {
        (Array(entries.prefix(12)), max(entries.count - 12, 0))
    }

    /// Reads Accessibility for every app that has a window (the front apps first). Slow; run
    /// it off the main thread.
    static func gatherAll(cg: [CGWin]) -> [Gathered] {
        var pids: [pid_t] = []
        for w in cg where !pids.contains(w.pid) { pids.append(w.pid) }
        let names = Dictionary(runningApps().map { ($0.processIdentifier, $0.localizedName ?? "") }, uniquingKeysWith: { a, _ in a })
        return gather(apps: pids.map { ($0, names[$0] ?? "") })
    }

    static func names() -> [pid_t: String] {
        Dictionary(runningApps().map { ($0.processIdentifier, $0.localizedName ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    /// Every switchable window, front first (blocking; for the debug channel).
    static func windows() -> [Entry] {
        let cg = cgWindows()
        return merge(cg: cg, ax: gatherAll(cg: cg), names: names())
    }

    typealias Gathered = (pid: pid_t, frame: CGRect?, title: String, minimized: Bool, element: AXUIElement, app: String)

    /// Longest the whole list may spend reading windows (a read that is already running can
    /// finish its own 0.25 s timeout after this).
    static let totalBudget: TimeInterval = 0.5

    /// Reads every app's windows through Accessibility, stopping an app at its first read
    /// that doesn't answer, and everything once `budget` is used up (what was gathered by
    /// then is shown). Order is the order of `apps`.
    static func gather(apps: [(pid: pid_t, name: String)], budget: TimeInterval = totalBudget,
                       clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) -> [Gathered] {
        let end = clock() + budget
        var all: [Gathered] = []
        for app in apps {
            guard clock() < end else { break }
            guard case .value(let windows) = AX.elements(AX.app(app.pid), kAXWindowsAttribute) else { continue }
            for w in windows {
                guard clock() < end else { break }
                guard case .value(let sub) = AX.read(w, kAXSubroleAttribute) else { break }   // no answer: skip the rest of this app
                guard QuitOnLastWindow.countsAsWindow(subrole: sub as? String) else { continue }
                guard clock() < end else { break }
                var stalled = false
                func get(_ attr: String) -> AnyObject? {
                    switch AX.read(w, attr) {
                    case .value(let v): return v
                    case .absent: return nil
                    case .unknown: stalled = true; return nil
                    }
                }
                let title = get(kAXTitleAttribute) as? String ?? ""
                let minimized = stalled ? false : (get(kAXMinimizedAttribute) as? Bool ?? false)
                let p = stalled ? nil : get(kAXPositionAttribute), sz = stalled ? nil : get(kAXSizeAttribute)
                if stalled { break }
                let frame = p.flatMap { p in sz.flatMap { AX.rect(position: p, size: $0) } }
                all.append((app.pid, frame, title, minimized, w, app.name))
            }
        }
        return all
    }

    // MARK: showing and choosing

    private func press(forward: Bool) {
        if !isShowing {
            // The list appears at once from Core Graphics; titles and minimized marks are filled
            // in from Accessibility on a background queue and swapped in when they arrive.
            let cg = Self.cgWindows(), names = Self.names()
            entries = Self.merge(cg: cg, ax: [], names: names)
            guard !entries.isEmpty else { return }
            generation += 1
            let mine = generation
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let ax = Self.gatherAll(cg: cg)
                DispatchQueue.main.async {
                    guard let self, self.generation == mine, self.isShowing else { return }
                    let fresh = Self.merge(cg: cg, ax: ax, names: names)
                    self.selection = Self.reselect(old: self.entries, selection: self.selection, new: fresh)
                    self.entries = fresh   // same ids for the same windows, so the rows don't flicker
                }
            }
            // The window you're on is first; ⌥Tab once goes to the one before it.
            selection = entries.count > 1 ? (forward ? 1 : entries.count - 1) : 0
            show()
        } else {
            selection = Self.step(selection, count: entries.count, forward: forward)
        }
    }

    func show() {
        let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let host = NSHostingView(rootView: SwitcherView(switcher: self))
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        panel.contentView = host
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        let f = screen.visibleFrame
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2 + f.height * 0.08,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        escID = HotKeys.shared.register(key: kVK_Escape, modifiers: HotKeys.option) { [weak self] in self?.cancel() }
        // Let go of ⌥ to switch. Checked 30 times a second, only while the list shows.
        releaseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            if !NSEvent.modifierFlags.contains(.option) { self?.commit() }
        }
    }

    func cancel() {
        generation += 1
        releaseTimer?.invalidate(); releaseTimer = nil
        HotKeys.shared.unregister(escID); escID = nil
        panel?.orderOut(nil); panel = nil
        icons = [:]
    }

    func choose(_ index: Int) { selection = index; commit() }

    private func commit() {
        let chosen = entries.indices.contains(selection) ? entries[selection] : nil
        cancel()
        if let chosen { Self.focus(chosen) }
    }

    static func focus(_ e: Entry) {
        var e = e
        if e.element == nil, let f = e.frame {
            // Accessibility had not answered yet: find the window by its frame now.
            e.element = AX.windows(e.pid).first { w in AX.frame(w).map { close($0, f) } == true }
            if let el = e.element, case .value(let m) = AX.read(el, kAXMinimizedAttribute) { e.minimized = (m as? Bool) ?? false }
        }
        if e.minimized, let el = e.element { AX.set(el, kAXMinimizedAttribute, kCFBooleanFalse) }
        AX.set(AX.app(e.pid), kAXFrontmostAttribute, kCFBooleanTrue)
        if let el = e.element {
            AX.perform(el, kAXRaiseAction)
            AX.set(el, kAXMainAttribute, kCFBooleanTrue)
        }
        NSRunningApplication(processIdentifier: e.pid)?.activate()
    }

    #if DEBUG
    /// For the test channel: fill the list and show it without the keys.
    /// Same cgWindows -> gatherAll -> merge path as `press`, run synchronously so the channel
    /// sees the list the user ends up with.
    func debugShow() { generation += 1; entries = Self.windows(); selection = min(1, max(entries.count - 1, 0)); if !entries.isEmpty { show() } }
    var debugPanel: NSPanel? { panel }
    #endif
}

/// The list itself: the app's icon, the window's title and the app's name.
struct SwitcherView: View {
    @ObservedObject var switcher: WindowSwitcher

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(WindowSwitcher.shown(switcher.entries).rows.enumerated()), id: \.element.id) { i, e in
                let on = i == switcher.selection
                HStack(spacing: 10) {
                    Image(nsImage: switcher.icon(for: e.pid)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(e.minimized ? "\(e.app) · minimized" : e.otherDesktop ? "\(e.app) · on another desktop" : e.app)
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(on ? 0.85 : 0.55)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? Color.accentColor : .clear))
                .contentShape(Rectangle())
                .onTapGesture { switcher.choose(i) }
            }
            if WindowSwitcher.shown(switcher.entries).more > 0 {
                Text("and \(WindowSwitcher.shown(switcher.entries).more) more").font(.caption).foregroundStyle(.white.opacity(0.5)).padding(.leading, 10)
            }
        }
        .padding(8)
        .frame(width: 460)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 0.1).opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.1)))
    }
}
