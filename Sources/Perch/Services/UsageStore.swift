import AppKit
import Combine

/// Watches how the Mac and Perch are used — which app is in front and when, what
/// gestures and commands run, where volume and brightness get set — and learns simple
/// patterns from it. Everything stays in ~/Library/Application Support/Perch/Usage on
/// this Mac. Learning can be switched off and the history cleared in Settings › Insights.
final class UsageStore: ObservableObject {
    static let shared = UsageStore()

    struct Event: Codable {
        let date: Date
        let kind: String        // "action", "level", "voice"
        let name: String        // action raw value, "volume"/"brightness"/"keyboard", or the spoken text
        var source: String?     // gesture name, "voice", "claude", "key", "control"
        var value: Double?
        var app: String?        // frontmost bundle id at the time
    }

    struct Suggestion: Equatable {
        let bundleID: String
        let name: String
        let url: URL
        var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
    }

    struct Insight: Identifiable {
        enum Automation { case eveningBrightness(level: Double, fromHour: Int), appVolume(bundleID: String, name: String, level: Double) }
        let id = UUID()
        let symbol: String
        let title: String
        let detail: String
        var automation: Automation?
    }

    @Published private(set) var suggestion: Suggestion?
    @Published private(set) var insights: [Insight] = []
    /// day key ("2026-10-01") → bundle id → hour → seconds in front.
    @Published private(set) var appUsage: [String: [String: [Int: Double]]] = [:]
    @Published private(set) var events: [Event] = []
    private(set) var appNames: [String: String] = [:]

    private let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Perch/Usage", isDirectory: true)
    private var current: (bundleID: String, since: Date)?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var lastLevelLog: [String: Date] = [:]
    private var lastManualBrightness: Date = .distantPast

    private var prefs: Preferences { .shared }

    // MARK: lifecycle

    func start() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
        if let app = NSWorkspace.shared.frontmostApplication { begin(app) }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.switched(to: app)
        })
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flushCurrent()
        })
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        relearn()
    }

    func stop() {
        flushCurrent()
        save()
        timer?.invalidate()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    // MARK: recording

    /// Debug test commands drive the island like a person would; nothing they cause until
    /// this moment counts as use, so Insights reflect only the real person.
    static var ignoreUntil = Date.distantPast
    private var recording: Bool { prefs.learnFromUsage && Date() >= Self.ignoreUntil }

    func record(_ action: PerchAction, source: String) {
        guard recording, action != .none, action != .peek else { return }
        append(Event(date: Date(), kind: "action", name: action.rawValue, source: source, app: current?.bundleID))
    }

    func recordVoice(_ text: String, handledBy: String) {
        guard recording else { return }
        append(Event(date: Date(), kind: "voice", name: text, source: handledBy, app: current?.bundleID))
    }

    /// Volume/brightness/keyboard levels the user chose — at most one sample per 20 s each.
    func recordLevel(_ name: String, _ value: Double, source: String) {
        guard recording else { return }
        if name == "brightness" { lastManualBrightness = Date() }
        if let last = lastLevelLog[name], Date().timeIntervalSince(last) < 20 { return }
        lastLevelLog[name] = Date()
        append(Event(date: Date(), kind: "level", name: name, source: source, value: value, app: current?.bundleID))
    }

    private func append(_ e: Event) {
        events.append(e)
        if let data = try? JSONEncoder().encode(e), let handle = try? FileHandle(forWritingTo: eventsURL) {
            handle.seekToEndOfFile()
            handle.write(data + Data("\n".utf8))
            try? handle.close()
        } else if let data = try? JSONEncoder().encode(e) {
            try? (data + Data("\n".utf8)).write(to: eventsURL)
        }
    }

    // MARK: app time

    /// System processes that take the foreground without being "an app you used":
    /// the lock screen, password and permission prompts, notification alerts.
    static let ignoredApps: Set<String> = [
        "com.apple.loginwindow", "com.apple.UserNotificationCenter", "com.apple.SecurityAgent",
        "com.apple.coreautha", "com.apple.ScreenSaver.Engine", "com.apple.dock", "com.apple.systemuiserver",
        "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.Spotlight",
    ]

    /// App names as people read them (some carry invisible direction marks, e.g. "\u{200E}WhatsApp").
    static func cleanName(_ name: String) -> String {
        name.unicodeScalars.filter { !CharacterSet(charactersIn: "\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{2066}\u{2067}\u{2068}\u{2069}").contains($0) }
            .map(String.init).joined().trimmingCharacters(in: .whitespaces)
    }

    private func begin(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, !Self.ignoredApps.contains(id) else { current = nil; return }
        appNames[id] = Self.cleanName(app.localizedName ?? id)
        current = (id, Date())
    }

    private func switched(to app: NSRunningApplication) {
        flushCurrent()
        begin(app)
        applyAppVolume(for: app.bundleIdentifier)
        refreshSuggestion()
    }

    /// Adds the time since the last flush to the front app's hour buckets.
    private func flushCurrent() {
        guard prefs.learnFromUsage, let cur = current else { return }
        var start = cur.since
        let end = Date()
        let cal = Calendar.current
        while start < end {
            let hourEnd = cal.dateInterval(of: .hour, for: start)?.end ?? end
            let chunkEnd = min(hourEnd, end)
            let day = Self.dayKey(start), hour = cal.component(.hour, from: start)
            appUsage[day, default: [:]][cur.bundleID, default: [:]][hour, default: 0] += chunkEnd.timeIntervalSince(start)
            start = chunkEnd
        }
        current = (cur.bundleID, end)
    }

    private func tick() {
        flushCurrent()
        save()
        refreshSuggestion()
        applyEveningBrightness()
        if Calendar.current.component(.minute, from: Date()) % 15 == 0 { relearn() }
    }

    // MARK: learning

    /// The app you most often use at this hour over the last two weeks (on at least
    /// three different days), if it isn't already in front.
    func refreshSuggestion() {
        guard prefs.learnFromUsage else { suggestion = nil; return }
        let hour = Calendar.current.component(.hour, from: Date())
        var seconds: [String: Double] = [:], days: [String: Int] = [:]
        for (day, apps) in appUsage where Self.isRecent(day, days: 14) {
            for (id, hours) in apps {
                let s = (hours[hour] ?? 0) + (hours[(hour + 1) % 24] ?? 0) * 0.5
                if s > 120 { seconds[id, default: 0] += s; days[id, default: 0] += 1 }
            }
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let pick = seconds
            .filter { (days[$0.key] ?? 0) >= 3 && $0.key != front && $0.key != Bundle.main.bundleIdentifier }
            .max { $0.value < $1.value }
        guard let id = pick?.key, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            if suggestion != nil { suggestion = nil }
            return
        }
        let s = Suggestion(bundleID: id, name: appNames[id] ?? url.deletingPathExtension().lastPathComponent, url: url)
        if s != suggestion { suggestion = s }
    }

    func launch(_ s: Suggestion) {
        NSWorkspace.shared.openApplication(at: s.url, configuration: .init())
        record(.none, source: "suggestion")
    }

    /// Turns the raw history into a handful of readable patterns, some of which Perch
    /// can act on for you.
    func relearn() {
        var found: [Insight] = []
        let recent = events.filter { $0.date > Date().addingTimeInterval(-21 * 86_400) }
        let cal = Calendar.current

        // Evening brightness.
        let bright = recent.filter { $0.kind == "level" && $0.name == "brightness" }
        let day = bright.filter { (9..<18).contains(cal.component(.hour, from: $0.date)) }.compactMap(\.value)
        let night = bright.filter { cal.component(.hour, from: $0.date) >= 20 }.compactMap(\.value)
        if day.count >= 4, night.count >= 4 {
            let d = day.reduce(0, +) / Double(day.count), n = night.reduce(0, +) / Double(night.count)
            if d - n > 0.15 {
                found.append(Insight(symbol: "moon.stars.fill",
                                     title: "You dim the screen in the evening",
                                     detail: "Around \(Int(n * 100))% after 8 pm, versus \(Int(d * 100))% in the day.",
                                     automation: .eveningBrightness(level: n, fromHour: 20)))
            }
        }

        // Volume habits per app.
        let vols = recent.filter { $0.kind == "level" && $0.name == "volume" }
        let overall = vols.compactMap(\.value)
        if overall.count >= 6 {
            let mean = overall.reduce(0, +) / Double(overall.count)
            let byApp = Dictionary(grouping: vols.filter { $0.app != nil }, by: { $0.app! })
            for (id, list) in byApp where list.count >= 4 {
                let values = list.compactMap(\.value)
                let m = values.reduce(0, +) / Double(values.count)
                let spread = sqrt(values.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(values.count))
                if spread < 0.1, abs(m - mean) > 0.15 {
                    let name = appNames[id] ?? id
                    found.append(Insight(symbol: "speaker.wave.2.fill",
                                         title: "\(name) gets its own volume",
                                         detail: "You keep it near \(Int(m * 100))% there, \(m > mean ? "louder" : "quieter") than usual.",
                                         automation: .appVolume(bundleID: id, name: name, level: m)))
                }
            }
        }

        // Favourite gestures and commands.
        let actions = recent.filter { $0.kind == "action" }
        if let top = Dictionary(grouping: actions, by: \.name).max(by: { $0.value.count < $1.value.count }),
           let action = PerchAction(rawValue: top.key), top.value.count >= 5 {
            found.append(Insight(symbol: action.symbol, title: "Most used: \(action.title)",
                                 detail: "\(top.value.count) times in the last three weeks."))
        }
        let voice = recent.filter { $0.kind == "voice" }
        if voice.count >= 3 {
            found.append(Insight(symbol: "waveform", title: "\(voice.count) voice commands lately",
                                 detail: "Latest: “\(voice.last!.name)”"))
        }
        if let s = suggestion {
            found.append(Insight(symbol: "sparkles", title: "You usually open \(s.name) around now",
                                 detail: "Add the Suggested app part to the island to launch it in one click."))
        }
        insights = found
    }

    // MARK: automations

    private func applyEveningBrightness() {
        guard prefs.autoEveningBrightness, BrightnessService.isAvailable,
              Date().timeIntervalSince(lastManualBrightness) > 600 else { return }
        for case .eveningBrightness(let level, let from)? in insights.map(\.automation) {
            let hour = Calendar.current.component(.hour, from: Date())
            if hour >= from, BrightnessService.brightness > level + 0.08 {
                BrightnessService.setBrightness(level)
            }
        }
    }

    private func applyAppVolume(for bundleID: String?) {
        guard prefs.autoAppVolume, let bundleID else { return }
        for case .appVolume(let id, _, let level)? in insights.map(\.automation) where id == bundleID {
            VolumeService.setVolume(level)
        }
    }

    // MARK: summaries for Insights

    func appTotals(days: Int) -> [(name: String, minutes: Double)] {
        var totals: [String: Double] = [:]
        for (day, apps) in appUsage where Self.isRecent(day, days: days) {
            for (id, hours) in apps where !Self.ignoredApps.contains(id) { totals[id, default: 0] += hours.values.reduce(0, +) }
        }
        return totals.map { (Self.cleanName(appNames[$0.key] ?? $0.key.components(separatedBy: ".").last ?? $0.key), $0.value / 60) }
            .sorted { $0.minutes > $1.minutes }
    }

    func hourlyMinutes(days: Int) -> [(hour: Int, minutes: Double)] {
        var byHour = [Int: Double]()
        for (day, apps) in appUsage where Self.isRecent(day, days: days) {
            for (id, hours) in apps where !Self.ignoredApps.contains(id) { for (h, s) in hours { byHour[h, default: 0] += s } }
        }
        return (0..<24).map { ($0, (byHour[$0] ?? 0) / 60 / Double(max(days, 1))) }
    }

    func actionCounts(days: Int) -> [(action: PerchAction, count: Int)] {
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        let grouped = Dictionary(grouping: events.filter { $0.kind == "action" && $0.date > since }, by: \.name)
        return grouped.compactMap { k, v in PerchAction(rawValue: k).map { ($0, v.count) } }.sorted { $0.count > $1.count }
    }

    func clear() {
        events = []
        appUsage = [:]
        insights = []
        suggestion = nil
        try? FileManager.default.removeItem(at: eventsURL)
        try? FileManager.default.removeItem(at: usageURL)
        if let app = NSWorkspace.shared.frontmostApplication { begin(app) }
    }

    // MARK: storage

    private var eventsURL: URL { dir.appendingPathComponent("events.jsonl") }
    private var usageURL: URL { dir.appendingPathComponent("apps.json") }

    private struct Saved: Codable {
        var usage: [String: [String: [Int: Double]]]
        var names: [String: String]
    }

    private func save() {
        // Keep 60 days.
        appUsage = appUsage.filter { Self.isRecent($0.key, days: 60) }
        if let data = try? JSONEncoder().encode(Saved(usage: appUsage, names: appNames)) {
            try? data.write(to: usageURL, options: .atomic)
        }
    }

    private func load() {
        if let data = try? Data(contentsOf: usageURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            appUsage = saved.usage
            appNames = saved.names
        }
        if let text = try? String(contentsOf: eventsURL, encoding: .utf8) {
            let cutoff = Date().addingTimeInterval(-60 * 86_400)
            events = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Event.self, from: Data($0.utf8)) }
                .filter { $0.date > cutoff }
        }
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Day keys are "yyyy-MM-dd", which sort by date as plain text, so a day is recent when its
    /// key comes after the cut-off day's: no date parsing (a DateFormatter per key was the
    /// most expensive thing Perch did at rest).
    static func isRecent(_ key: String, days: Int, now: Date = Date()) -> Bool {
        // Only a real "yyyy-MM-dd" key: anything else would sort after every date.
        guard key.utf8.count == 10, key.utf8.enumerated().allSatisfy({ i, c in i == 4 || i == 7 ? c == 45 : (48...57).contains(c) })
        else { return false }
        return key > dayKey(now.addingTimeInterval(-Double(days) * 86_400))
    }
}
