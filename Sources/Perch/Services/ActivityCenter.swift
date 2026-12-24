import AppKit
import Combine

/// A button a Live Activity offers on the open island (Mute, Leave, Go to call).
struct LiveAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var destructive = false
    let perform: () -> Void
}

/// What the Pomodoro just did, for services that react to it (Focus).
enum PomodoroEvent: Equatable {
    case focusStarted(round: Int)
    case focusCompleted(round: Int, minutes: Int)
    case stopped(duringFocus: Bool)
}

/// One thing happening right now that deserves a place on the island, the way the
/// Dynamic Island hosts Live Activities: a timer, a download, a screen recording.
struct LiveActivity: Identifiable, Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case recording, timer, pomodoro, download, airdrop
        /// A call in progress. Governed by Meeting mode, not by the Live list in Settings,
        /// so it is left out of `allCases`.
        case call
        static var allCases: [Kind] { [.recording, .timer, .pomodoro, .download, .airdrop] }
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recording: return "Screen recording"
            case .timer: return "Timers"
            case .pomodoro: return "Pomodoro"
            case .download: return "Downloads"
            case .airdrop: return "AirDrop"
            case .call: return "Calls"
            }
        }
        var symbol: String {
            switch self {
            case .recording: return "record.circle"
            case .timer: return "timer"
            case .pomodoro: return "brain.head.profile"
            case .download: return "arrow.down.circle"
            case .airdrop: return "dot.radiowaves.up.forward"
            case .call: return "phone.fill"
            }
        }
        /// Which one wins the island when several are running.
        var priority: Int {
            switch self {
            case .recording: return 100
            case .call: return 90
            case .timer: return 80
            case .pomodoro: return 70
            case .airdrop: return 60
            case .download: return 50
            }
        }
    }

    let id: String
    let kind: Kind
    var title: String
    var symbol: String
    var tint: Transient.TintColor
    /// 0…1 when it's known (a timer, a download with a size), nil otherwise.
    var progress: Double?
    /// The short live value for the trailing wing: "12:04", "45%", "3.2 MB".
    var value: String
    var detail: String?
    var paused = false
    /// Buttons for the open island.
    var actions: [LiveAction] = []
    /// Personal content (a call's title, mic state): hidden while the screen is shared.
    var personal = false

    static func == (a: LiveActivity, b: LiveActivity) -> Bool {
        a.id == b.id && a.kind == b.kind && a.title == b.title && a.symbol == b.symbol && a.tint == b.tint
            && a.progress == b.progress && a.value == b.value && a.detail == b.detail && a.paused == b.paused
            && a.personal == b.personal && a.actions.map(\.id) == b.actions.map(\.id)
    }
}

/// Collects every running Live Activity — timers and Pomodoro Perch runs itself, plus
/// downloads, AirDrop transfers and screen recordings it notices — and keeps them ticking.
final class ActivityCenter: ObservableObject {
    static let shared = ActivityCenter()

    @Published private(set) var activities: [LiveActivity] = []
    /// Something finished (a timer ran out, a download landed) — the controller shows it.
    var onFinish: (LiveActivity, String) -> Void = { _, _ in }

    /// The activity that owns the island right now.
    var top: LiveActivity? { shown.max { $0.kind.priority < $1.kind.priority } }
    var others: Int { max(shown.count - 1, 0) }

    /// What the user's Live list allows. Calls are governed by Meeting mode instead.
    private var shown: [LiveActivity] {
        let kinds = Preferences.shared.liveActivityKinds
        return activities.filter { $0.kind == .call || kinds.contains($0.kind.rawValue) }
    }

    // MARK: providers and events

    /// Pomodoro starts, completions and stops, for services that react to them.
    let pomodoroEvents = PassthroughSubject<PomodoroEvent, Never>()

    private var providers: [(id: String, make: () -> LiveActivity?)] = []

    /// Another service supplies an activity (a call). Replaces a provider with the same id.
    func register(provider id: String, _ make: @escaping () -> LiveActivity?) {
        providers.removeAll { $0.id == id }
        providers.append((id, make))
        providersChanged()
    }

    func unregister(provider id: String) {
        providers.removeAll { $0.id == id }
        providersChanged()
    }

    /// A provider's state changed: rebuild now.
    func providersChanged() {
        refresh()
        schedule()
    }

    private var tick: Timer?
    private var downloadsWatch: DispatchSourceFileSystemObject?
    /// ~/Downloads changed since it was last listed.
    private var downloadsDirty = true
    private var lastDownloads: [LiveActivity] = []
    private var downloadsFD: CInt = -1
    private var seenDownloads: Set<String> = []

    // MARK: timers

    private struct RunningTimer { var end: Date; var total: TimeInterval; var remainingWhenPaused: TimeInterval?; var label: String }
    private var timer: RunningTimer?

    enum PomodoroPhase: String { case focus, rest }
    private struct Pomodoro { var phase: PomodoroPhase; var end: Date; var total: TimeInterval; var round: Int; var remainingWhenPaused: TimeInterval? }
    private var pomodoro: Pomodoro?

    func startTimer(minutes: Double, label: String = "Timer") {
        let total = minutes * 60
        timer = RunningTimer(end: Date().addingTimeInterval(total), total: total, remainingWhenPaused: nil, label: label)
        refresh()
        schedule()
    }

    func addMinute() {
        guard var t = timer else { return }
        if let r = t.remainingWhenPaused { t.remainingWhenPaused = r + 60 } else { t.end.addTimeInterval(60) }
        t.total += 60
        timer = t
        refresh()
    }

    func toggleTimerPause() {
        guard var t = timer else { return }
        if let r = t.remainingWhenPaused {
            t.end = Date().addingTimeInterval(r)
            t.remainingWhenPaused = nil
        } else {
            t.remainingWhenPaused = max(t.end.timeIntervalSinceNow, 0)
        }
        timer = t
        refresh()
    }

    func cancelTimer() { timer = nil; refresh() }

    func startPomodoro() {
        let focus = Preferences.shared.pomodoroFocusMinutes * 60
        pomodoro = Pomodoro(phase: .focus, end: Date().addingTimeInterval(focus), total: focus, round: 1)
        pomodoroEvents.send(.focusStarted(round: 1))
        refresh()
        schedule()
    }

    func togglePomodoroPause() {
        guard var p = pomodoro else { return }
        if let r = p.remainingWhenPaused {
            p.end = Date().addingTimeInterval(r)
            p.remainingWhenPaused = nil
        } else {
            p.remainingWhenPaused = max(p.end.timeIntervalSinceNow, 0)
        }
        pomodoro = p
        refresh()
    }

    func skipPomodoroPhase() { advancePomodoro(announce: false) }
    func stopPomodoro() {
        let was = pomodoro
        pomodoro = nil
        if let was { pomodoroEvents.send(.stopped(duringFocus: was.phase == .focus)) }
        refresh()
    }

    var hasTimer: Bool { timer != nil }
    var hasPomodoro: Bool { pomodoro != nil }

    private func advancePomodoro(announce: Bool) {
        guard var p = pomodoro else { return }
        let prefs = Preferences.shared
        if p.phase == .focus {
            // Ran out: a completed block. Skipped early: it ended without counting.
            pomodoroEvents.send(announce ? .focusCompleted(round: p.round, minutes: Int((p.total / 60).rounded()))
                                         : .stopped(duringFocus: true))
            p.phase = .rest
            p.total = prefs.pomodoroBreakMinutes * 60
        } else {
            p.phase = .focus
            p.round += 1
            p.total = prefs.pomodoroFocusMinutes * 60
            pomodoroEvents.send(.focusStarted(round: p.round))
        }
        p.end = Date().addingTimeInterval(p.total)
        p.remainingWhenPaused = nil
        pomodoro = p
        if announce, let a = activities.first(where: { $0.kind == .pomodoro }) {
            onFinish(a, p.phase == .rest ? "Focus done · \(Int(prefs.pomodoroBreakMinutes)) min break" : "Back to focus · round \(p.round)")
        }
        refresh()
    }

    // MARK: lifecycle

    func start() {
        watchDownloads()
        refresh()
        schedule()
    }

    /// Every second while something is counting or moving; every 3 s otherwise (only to
    /// notice a screen recording starting — downloads and AirDrop arrive by file event).
    private func schedule() {
        tick?.invalidate()
        let busy = timer != nil || pomodoro != nil || !activities.isEmpty
        let t = Timer(timeInterval: busy ? 1 : 3, repeats: false) { [weak self] _ in
            self?.refresh()
            self?.schedule()
        }
        t.tolerance = busy ? 0.1 : 0.5
        RunLoop.main.add(t, forMode: .common)
        tick = t
    }

    func stop() {
        tick?.invalidate()
        downloadsWatch?.cancel()
    }

    /// Rebuilds the list from the timers and from what's happening on the Mac.
    private func refresh() {
        var list: [LiveActivity] = []

        if let t = timer {
            let left = t.remainingWhenPaused ?? t.end.timeIntervalSinceNow
            if left <= 0 && t.remainingWhenPaused == nil {
                let done = LiveActivity(id: "timer", kind: .timer, title: t.label, symbol: "timer", tint: .yellow,
                                        progress: 1, value: "0:00", detail: nil)
                timer = nil
                let length = t.total < 60 ? "\(Int(t.total)) sec" : "\(Int((t.total / 60).rounded())) min"
                onFinish(done, "\(t.label) done · \(length)")
            } else {
                list.append(LiveActivity(id: "timer", kind: .timer, title: t.label, symbol: "timer", tint: .yellow,
                                         progress: 1 - max(left, 0) / max(t.total, 1), value: Self.clock(left),
                                         detail: t.remainingWhenPaused != nil ? "Paused" : "Ends at \(t.end.formatted(date: .omitted, time: .shortened))",
                                         paused: t.remainingWhenPaused != nil))
            }
        }

        if let p = pomodoro {
            let left = p.remainingWhenPaused ?? p.end.timeIntervalSinceNow
            if left <= 0 && p.remainingWhenPaused == nil {
                advancePomodoro(announce: true)
                return
            }
            list.append(LiveActivity(id: "pomodoro", kind: .pomodoro,
                                     title: p.phase == .focus ? "Focus" : "Break",
                                     symbol: p.phase == .focus ? "brain.head.profile" : "cup.and.saucer.fill",
                                     tint: p.phase == .focus ? .red : .green,
                                     progress: 1 - max(left, 0) / max(p.total, 1), value: Self.clock(left),
                                     detail: p.remainingWhenPaused != nil ? "Round \(p.round) · paused"
                                        : "Round \(p.round) · until \(p.end.formatted(date: .omitted, time: .shortened))",
                                     paused: p.remainingWhenPaused != nil))
        }

        if let rec = ScreenRecordingWatch.current() {
            list.append(LiveActivity(id: "recording", kind: .recording, title: "Recording", symbol: "record.circle",
                                     tint: .red, progress: nil, value: Self.clock(Date().timeIntervalSince(rec)), detail: nil))
        }

        // ~/Downloads is watched for changes, so it's only listed when it changed or while a
        // download is in progress (a growing file doesn't change the folder).
        if downloadsDirty || !inFlight.isEmpty || downloadsWatch == nil {
            downloadsDirty = false
            lastDownloads = downloadActivities()
        }
        list += lastDownloads
        list += airdropActivities()
        list += providers.compactMap { $0.make() }

        if list != activities { activities = list }
    }

    // MARK: downloads and AirDrop

    private var downloadsDir: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// Kicks a refresh whenever ~/Downloads changes, so finished downloads land at once.
    private func watchDownloads() {
        downloadsFD = open(downloadsDir.path, O_EVTONLY)
        guard downloadsFD >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: downloadsFD, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.downloadsChanged() }
        source.setCancelHandler { [weak self] in if let fd = self?.downloadsFD, fd >= 0 { close(fd) } }
        source.resume()
        downloadsWatch = source
        seenDownloads = Set((try? FileManager.default.contentsOfDirectory(atPath: downloadsDir.path)) ?? [])
    }

    private var inFlight: [String: (name: String, started: Date)] = [:]   // started = last seen
    private var airdrops: [String: Date] = [:]

    private func downloadsChanged() {
        downloadsDirty = true
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: downloadsDir.path)) ?? [])
        let added = names.subtracting(seenDownloads)
        seenDownloads = names
        for name in added where !Self.isPartial(name) && !name.hasPrefix(".") {
            let url = downloadsDir.appendingPathComponent(name)
            // A finished download replaces its partial file; an AirDrop arrives whole,
            // tagged by sharingd in its quarantine record.
            if Self.quarantineAgent(url)?.lowercased().contains("sharingd") == true {
                airdrops[name] = Date()
                if let a = airdropActivities().first(where: { $0.id == "airdrop:\(name)" }) {
                    onFinish(a, "AirDrop · \(name)")
                }
            } else if inFlight.values.contains(where: { $0.name == name }) {
                let done = LiveActivity(id: "download:\(name)", kind: .download, title: name, symbol: "arrow.down.circle.fill",
                                        tint: .blue, progress: 1, value: "Done", detail: nil)
                onFinish(done, "Downloaded · \(name)")
            }
        }
        refresh()
    }

    static func isPartial(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasSuffix(".download") || n.hasSuffix(".crdownload") || n.hasSuffix(".part") || n.hasSuffix(".partial")
            || n.hasSuffix(".opdownload") || n.hasSuffix(".fdmdownload")
    }

    private func downloadActivities() -> [LiveActivity] {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: downloadsDir.path)) ?? []
        var out: [LiveActivity] = []
        var live: Set<String> = []
        for raw in names where Self.isPartial(raw) {
            let url = downloadsDir.appendingPathComponent(raw)
            let name = Self.finalName(raw)
            live.insert(raw)
            inFlight[raw] = (name, Date())   // last seen in flight
            var progress: Double?
            var bytes: Int64 = Self.size(of: url)
            // Safari keeps the expected size in the .download bundle's Info.plist.
            let info = url.appendingPathComponent("Info.plist")
            if let dict = NSDictionary(contentsOf: info) {
                let total = (dict["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.doubleValue ?? 0
                let sofar = (dict["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.doubleValue ?? 0
                if total > 0 { progress = min(sofar / total, 1); bytes = Int64(sofar) }
            }
            out.append(LiveActivity(id: "download:\(raw)", kind: .download, title: name, symbol: "arrow.down.circle",
                                    tint: .blue, progress: progress,
                                    value: progress.map { "\(Int($0 * 100))%" } ?? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file),
                                    detail: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)))
        }
        // Kept a few seconds after the partial file goes, so the finished file is recognised.
        inFlight = inFlight.filter { live.contains($0.key) || $0.value.started.timeIntervalSinceNow > -10 }
        return out
    }

    private func airdropActivities() -> [LiveActivity] {
        airdrops = airdrops.filter { $0.value.timeIntervalSinceNow > -6 }
        return airdrops.keys.sorted().map { name in
            LiveActivity(id: "airdrop:\(name)", kind: .airdrop, title: name, symbol: "dot.radiowaves.up.forward", tint: .blue,
                         progress: 1, value: "Received", detail: "AirDrop")
        }
    }

    static func finalName(_ partial: String) -> String {
        var n = partial
        for ext in [".download", ".crdownload", ".part", ".partial", ".opdownload", ".fdmdownload"] where n.lowercased().hasSuffix(ext) {
            n = String(n.dropLast(ext.count))
        }
        return n
    }

    static func size(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0 }
        var total: Int64 = 0
        for case let f as URL in fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) ?? FileManager.DirectoryEnumerator() {
            total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    /// The app that wrote a file, from its quarantine record ("0083;…;sharingd;…").
    static func quarantineAgent(_ url: URL) -> String? {
        let size = getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard getxattr(url.path, "com.apple.quarantine", &buf, size, 0, 0) > 0 else { return nil }
        let parts = String(decoding: buf, as: UTF8.self).components(separatedBy: ";")
        return parts.count > 2 ? parts[2] : nil
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(Int(seconds.rounded(.up)), 0)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Notices a screen recording in progress: macOS puts a stop button in the menu bar
/// (owned by screencaptureui) for ⌘⇧5 recordings, and QuickTime shows its own.
enum ScreenRecordingWatch {
    private static var since: Date?

    static func current() -> Date? {
        // One cheap question first: is anything capturing the screen at all? Only then is it
        // worth listing every window to find the ⌘⇧5 recording control.
        if QuietWatch.captureCheckAvailable, !QuietWatch.screenIsBeingCaptured() {
            since = nil
            return nil
        }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let recording = windows.contains { w in
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            return owner == "screencaptureui" && layer >= 24 && layer <= 26
        }
        if recording { since = since ?? Date() } else { since = nil }
        return since
    }

    /// Stops a ⌘⇧5 recording the way its menu-bar button does (⌃⌘⎋).
    static func stop() {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)
            e?.flags = [.maskCommand, .maskControl]
            e?.post(tap: .cghidEventTap)
        }
    }
}
