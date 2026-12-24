import Foundation
import Combine

/// A small activity log of Perch's own lines (W-8 REQ-14..17).
///
/// Every line is a time plus fixed words chosen in Perch's source. The public API takes only
/// `StaticString` and numbers, so text from outside (titles, URLs, file names, clipboard) cannot
/// reach it. The one dynamic part is a setting's key name, which is Perch's own identifier; its
/// value is never read. Lines stay in memory, are pruned to the last 10 minutes and 100 KB, and
/// are written to disk in batches (at most once every 30 s, plus once at quit). No timer is used.
final class PerchLog {
    static let shared = PerchLog()
    static let window: TimeInterval = 600
    static let cap = 100_000
    static let writeGap: TimeInterval = 30

    static var defaultFolder: URL {
        #if ENERGY_PROBE
        // The energy probe never writes into the real Perch's log.
        let name = "Perch/Logs-probe"
        #else
        let name = "Perch/Logs"
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name, isDirectory: true)
    }

    /// Settings keys the app writes by itself, not choices the person made.
    private static let excludedKeys: Set<String> = []

    private struct Line { let time: Date; let words: String }

    private let folder: URL
    private let defaults: UserDefaults
    private let now: () -> Date
    private let lock = NSLock()
    private var lines: [Line] = []
    private var bytes = 0
    private var lastWrite = Date.distantPast
    private var dirty = false
    private var watchers: [KeyWatcher] = []
    private var cancellables = Set<AnyCancellable>()

    /// Energy probe only: when false, nothing is recorded.
    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set { lock.lock(); _enabled = newValue; lock.unlock() }
    }
    var writeCount: Int { lock.lock(); defer { lock.unlock() }; return _writeCount }
    private var _enabled = true
    private var _writeCount = 0

    init(folder: URL = PerchLog.defaultFolder, now: @escaping () -> Date = Date.init,
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.folder = folder
        self.now = now
    }

    private var file: URL { folder.appendingPathComponent("activity.log") }

    // MARK: API (fixed words only)

    func note(_ words: StaticString) { append("\(words)") }
    func note(_ words: StaticString, _ number: Int) { append("\(words) \(number)") }
    func error(_ words: StaticString) { append("error: \(words)") }

    /// Island opened, closed or changed page. A peek (hover) is skipped.
    ///
    /// A page is logged by its feature key (a Perch identifier), found when the line is written
    /// because page order can change later. `pageFeature` returns that key for a page index.
    func watch(_ state: IslandState, pageFeature: @escaping (Int) -> String? = PerchLog.featureKey(forPage:)) {
        state.$mode.dropFirst().removeDuplicates().sink { [weak self, weak state] mode in
            guard let self else { return }
            switch mode {
            case .peek: break
            case .collapsed: self.note("island closed")
            case .expanded:
                if let key = pageFeature(state?.page ?? 0) { self.append("island opened page: \(key)") }
                else { self.note("island opened") }
            case .controls: self.note("controls opened")
            case .activity: self.note("activity opened")
            case .agents: self.note("agents opened")
            }
        }.store(in: &cancellables)
        state.$page.dropFirst().removeDuplicates().sink { [weak self, weak state] page in
            guard let self, let state, state.mode == .expanded else { return }
            if let key = pageFeature(page) { self.append("island page: \(key)") }
            else { self.note("island page changed") }
        }.store(in: &cancellables)
    }

    /// The feature that owns a page of the island (Preferences' shown pages), as its raw key.
    static func featureKey(forPage page: Int) -> String? {
        let pages = Preferences.shared.shownPages
        guard pages.indices.contains(page) else { return nil }
        for placement in pages[page].placements {
            if let f = Feature.owning(placement.item) { return f.rawValue }
        }
        return nil
    }

    func start() {
        let current = now()
        lock.lock()
        let kept = Self.parse((try? String(contentsOf: file, encoding: .utf8)) ?? "")
            .filter { current.timeIntervalSince($0.time) <= Self.window }
        lines = kept
        bytes = kept.reduce(0) { $0 + Self.size($1) }
        if kept.isEmpty { try? FileManager.default.removeItem(at: file) }
        lastWrite = current   // the first write waits for the batch gap
        lock.unlock()

        append("started version \(UpdateService.currentVersion) build \(UpdateService.currentBuild)")
        observeSettings()
    }

    func flushAtQuit() {
        note("quit")
        lock.lock(); defer { lock.unlock() }
        writeLocked(at: now())
    }

    /// The last 10 minutes, cap applied: what a report attaches.
    func text() -> String {
        lock.lock(); defer { lock.unlock() }
        pruneLocked(at: now())
        return lines.map(Self.render).joined()
    }

    /// The last 10 minutes, cap applied, as entries: what a report renders in its own words.
    func entries() -> [LogEntry] {
        lock.lock(); defer { lock.unlock() }
        pruneLocked(at: now())
        return lines.map { LogEntry(time: $0.time, words: $0.words) }
    }

    // MARK: internals

    private func append(_ words: String) {
        lock.lock(); defer { lock.unlock() }
        guard _enabled else { return }
        let t = now()
        lines.append(Line(time: t, words: words))
        bytes += Self.size(lines[lines.count - 1])
        dirty = true
        pruneLocked(at: t)
        if t.timeIntervalSince(lastWrite) >= Self.writeGap { writeLocked(at: t) }
    }

    private func pruneLocked(at t: Date) {
        var drop = 0
        while drop < lines.count, t.timeIntervalSince(lines[drop].time) > Self.window {
            bytes -= Self.size(lines[drop]); drop += 1
        }
        while drop < lines.count, bytes > Self.cap {
            bytes -= Self.size(lines[drop]); drop += 1
        }
        if drop > 0 { lines.removeFirst(drop) }
    }

    private func writeLocked(at t: Date) {
        guard dirty else { return }
        pruneLocked(at: t)
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        let data = Data(lines.map(Self.render).joined().utf8)
        if (try? data.write(to: file, options: .atomic)) != nil {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        lastWrite = t
        _writeCount += 1
        dirty = false
    }

    private static func render(_ l: Line) -> String { "\(stamp(l.time)) \(l.words)\n" }
    private static func size(_ l: Line) -> Int { render(l).utf8.count }

    private static func stamp(_ d: Date) -> String {
        d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private static func parse(_ text: String) -> [Line] {
        text.split(separator: "\n").compactMap { raw in
            guard let space = raw.firstIndex(of: " "),
                  let time = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                    .parse(String(raw[..<space])) else { return nil }
            return Line(time: time, words: String(raw[space...].dropFirst()))
        }
    }

    // MARK: setting names (never values)

    private func observeSettings() {
        guard watchers.isEmpty else { return }
        let keys = Mirror(reflecting: Preferences.shared).children.compactMap { child -> String? in
            guard var name = child.label else { return nil }
            if name.hasPrefix("_") { name.removeFirst() }
            return name
        }
        for key in keys where !Self.excludedKeys.contains(key) {
            let watcher = KeyWatcher(key: key) { [weak self] in self?.append("setting changed: \(key)") }
            defaults.addObserver(watcher, forKeyPath: key, options: [], context: nil)
            watchers.append(watcher)
        }
    }

    deinit {
        for w in watchers { defaults.removeObserver(w, forKeyPath: w.key) }
    }
}

/// Fires when one defaults key changes. It never reads the value.
private final class KeyWatcher: NSObject {
    let key: String
    private let fire: () -> Void
    init(key: String, fire: @escaping () -> Void) { self.key = key; self.fire = fire }
    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) { fire() }
}
