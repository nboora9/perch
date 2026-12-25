import AppKit
import Foundation

/// Decides when the island should step aside (P1-17, P1-18): while the front app fills a
/// screen, and while anything is capturing the screen (sharing in a call, recording).
///
/// Full screen is caught by events (app switches and Space changes, since full-screen apps
/// get their own Space). Capture has no event, so it's checked every few seconds while that
/// setting is on: one cheap system call.
final class QuietWatch {
    /// Called with, for each screen, whether it should be quiet and why.
    var onChange: () -> Void = {}
    /// Called on every timer tick whatever the sharing setting (cheap safety re-checks).
    var onTick: () -> Void = {}

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private let prefs = Preferences.shared

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // The Space animation finishes a moment after the notification.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.onChange() }
            })
        }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.onTick()
            guard self.prefs.quietWhileSharing else { return }
            self.onChange()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        timer?.invalidate()
    }

    /// The quiet state for one screen right now.
    #if DEBUG
    /// Test channel override: "quiet:sharing", "quiet:fullscreen", "quiet:off" (back to real).
    static var forced: IslandState.Quiet??
    #endif

    func quiet(for screen: NSScreen) -> IslandState.Quiet? {
        #if DEBUG
        if let forced = Self.forced { return forced }
        #endif
        if prefs.quietWhileSharing, Self.screenIsBeingCaptured() { return .sharing }
        // Only a screen without a notch: on a notched Mac, full-screen apps leave the notch's
        // band black, so the island there covers nothing and never needs to step aside.
        if prefs.quietInFullScreen, !Self.hasNotch(screen), let front = NSWorkspace.shared.frontmostApplication,
           !prefs.quietExceptions.contains(front.bundleIdentifier ?? ""),
           front.bundleIdentifier != Bundle.main.bundleIdentifier,
           Self.app(front, fills: screen) {
            return .fullScreen
        }
        return nil
    }

    static func hasNotch(_ screen: NSScreen) -> Bool { screen.safeAreaInsets.top > 0 }

    /// Whether the pointer at `point` is reaching for a stepped-aside island: pressed against the
    /// top edge of its screen, within reach of the island's middle (a generous zone, like the
    /// full-screen menu bar's).
    static func reaches(_ point: CGPoint, screen: CGRect, islandMidX: CGFloat, halfWidth: CGFloat) -> Bool {
        point.y >= screen.maxY - 2 && point.y <= screen.maxY + 1
            && abs(point.x - islandMidX) <= halfWidth + 60
    }

    /// True when another process is capturing the screen: a shared screen in Zoom, Meet or
    /// Teams, a recording, QuickTime. Private CoreGraphics call, looked up at runtime; if
    /// it's ever missing, ⌘⇧5 recordings are still caught by their menu-bar control.
    static func screenIsBeingCaptured() -> Bool {
        if let watcher = screenWatcher { return watcher() }
        return ScreenRecordingWatch.current() != nil   // fallback: listing windows costs more
    }

    private typealias WatcherFn = @convention(c) () -> Bool
    private static let screenWatcher: WatcherFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(sym, to: WatcherFn.self)
    }()
    static var captureCheckAvailable: Bool { screenWatcher != nil }

    /// Whether `app` has an ordinary window covering the whole of `screen`.
    static func app(_ app: NSRunningApplication, fills screen: NSScreen) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        // Window bounds are top-left based on the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let f = screen.frame
        let target = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            return abs(r.minX - target.minX) < 1 && abs(r.minY - target.minY) < 1
                && abs(r.width - target.width) < 1 && abs(r.height - target.height) < 1
        }
    }

    /// "3 alerts while you were sharing": one line for what waited (P1-19).
    static func summary(of held: [Transient], reason: IslandState.Quiet) -> Transient? {
        let titles: [String] = held.compactMap {
            switch $0.kind {
            case .alert(_, let title, _, _): return title
            case .device(let name, _, _): return name
            case .charging: return "Charging"
            default: return nil
            }
        }
        guard !titles.isEmpty else { return nil }
        let while_ = reason == .sharing ? "while you were sharing" : "while you were in full screen"
        let title = titles.count == 1 ? titles[0] : "\(titles.count) alerts \(while_)"
        let detail = titles.count == 1 ? while_.replacingOccurrences(of: "while you were", with: "while") : titles.last
        return Transient(kind: .alert(symbol: "tray.full.fill", title: title, detail: detail, tint: .blue), duration: 3.5)
    }
}
