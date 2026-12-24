import Foundation

// W-8 Feedback sender (REQ-19..23): the readable report. Pure: no I/O, no globals.
// Every sentence is fixed wording chosen here. Text from outside (titles, URLs, file names,
// setting values) is never echoed: unknown input falls back to a generic sentence.

/// One line of Perch's own activity log, as the log keeps it (fixed words only).
struct LogEntry: Equatable {
    var time: Date
    var words: String
}

enum ReportText {
    static let nothingUnusual = "Nothing unusual"

    // MARK: Times (REQ-21)

    private static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    /// 08:43:14, on the given zone's clock.
    static func clock(_ date: Date, _ tz: TimeZone) -> String { formatter("HH:mm:ss", tz).string(from: date) }

    /// "Sent Wednesday 1 July 2026, 08:43:14 (British Summer Time, BST)".
    static func sentLine(_ date: Date, _ tz: TimeZone) -> String {
        let day = formatter("EEEE d MMMM yyyy", tz).string(from: date)
        let name = tz.localizedName(for: tz.isDaylightSavingTime(for: date) ? .daylightSaving : .standard,
                                    locale: Locale(identifier: "en_US_POSIX"))
        let abbr = abbreviation(date, tz)
        let zone = [name, abbr].compactMap { $0 }.joined(separator: ", ")
        return "Sent \(day), \(clock(date, tz))" + (zone.isEmpty ? "" : " (\(zone))")
    }

    /// "BST", "IST": the first fixed English locale that has a real abbreviation for the zone,
    /// else "GMT+5:30" style text. Never depends on the Mac's own language settings.
    static func abbreviation(_ date: Date, _ tz: TimeZone) -> String? {
        let style: NSTimeZone.NameStyle = tz.isDaylightSavingTime(for: date) ? .shortDaylightSaving : .shortStandard
        for id in ["en_GB", "en_IN", "en_AU", "en_NZ", "en_ZA", "en_CA", "en_US"] {
            if let n = tz.localizedName(for: style, locale: Locale(identifier: id)),
               !n.hasPrefix("GMT"), !n.hasPrefix("UTC") { return n }
        }
        return tz.abbreviation(for: date)
    }

    /// report.json `sent`: a local offset, no milliseconds, never "Z".
    static func isoLocal(_ date: Date, _ tz: TimeZone) -> String {
        formatter("yyyy-MM-dd'T'HH:mm:ssxxx", tz).string(from: date)
    }

    // MARK: Titles

    static func title(_ kind: FeedbackKind) -> String {
        switch kind {
        case .bug: return "Perch bug report"
        case .glitch: return "Perch glitch"
        case .idea: return "Perch idea"
        }
    }

    // MARK: Closed tables (REQ-22, REQ-15)

    /// Preferences keys to the label a person sees in Settings. Values are never read.
    static let settingNames: [String: String] = [
        "showNowPlaying": "Now Playing", "showVisualizer": "Audio visualizer", "liveVisualizer": "Live visualizer",
        "openToLastPage": "Open to last page", "keepMusicWhenPaused": "Music controls while paused",
        "nowPlayingSources": "Now Playing sources", "hideNowPlayingInFullScreen": "Now Playing in full screen",
        "replaceVolumeHUD": "Volume HUD", "replaceBrightnessHUD": "Brightness HUD",
        "batteryAlerts": "Battery warnings", "bluetoothAlerts": "Bluetooth alerts", "focusAlerts": "Focus alerts",
        "chargingAnimation": "Charging animation", "deviceAnimation": "Device animation",
        "idlePresence": "Idle presence", "virtualIslandOnAllScreens": "Island on all screens",
        "expandOnHover": "Open on hover", "cornerRadius": "Corner radius", "hapticFeedback": "Haptics",
        "theme": "Appearance", "showBorder": "Edge highlight", "showShadow": "Shadow", "showSeconds": "Show seconds",
        "skinMoments": "Skin animations", "hoverSpeed": "Hover speed", "momentSpeed": "Animation speed",
        "pageEffect": "Page change", "swipeToChangePage": "Swipes to change page", "swipeRightForNext": "Swipe direction",
        "swipeSensitivity": "Swipe sensitivity", "scrollToOpen": "Scroll to open", "hoverDelay": "Hover delay",
        "hoverGrace": "Hover grace", "glassTint": "Glass tint", "lingerTime": "Linger time", "glanceWidth": "Glance width",
        "quietInFullScreen": "Quiet in full screen", "quietWhileSharing": "Quiet while sharing",
        "activitySounds": "Timer sounds", "spokenReplies": "Spoken replies", "claudeEnabled": "Claude",
        "claudeModel": "Claude model", "claudeEffort": "Claude effort", "claudeAllowScripts": "Claude scripts",
        "voiceHotkey": "Voice hotkey", "controlsHotkey": "Controls hotkey", "vitalsHistoryDays": "Vitals history",
        "screenTimeGoal": "Screen Time goal", "shelfLimit": "Shelf size", "clipboardLimit": "Clipboard size",
        "openShelfAfterDrop": "Open Shelf after drop", "dragCatchDistance": "Drag distance",
    ]

    /// Maps the exact words `PerchLog` writes to a fixed sentence. Only literals (and names from
    /// closed tables) are returned; the input is never echoed.
    static func sentence(for words: String) -> String {
        switch words {
        case "quit": return "Perch quit"
        case "island closed": return "Closed the island"
        case "island opened", "island opened page": return "Opened the island"
        case "island page changed": return "Moved to another page"
        case "controls opened": return "Opened the controls"
        case "activity opened": return "Opened the activity view"
        case "agents opened": return "Opened the agents view"
        case "settings opened": return "Opened Settings"
        case "feedback window opened": return "Opened Send feedback"
        case "feedback sent": return "You sent feedback"
        case "error: update check failed": return "Checking for updates failed"
        case "error: update install failed": return "Installing an update failed"
        default: break
        }
        if words.hasPrefix("started version ") { return "Perch started" }
        if words.hasPrefix("island opened page: ") {
            let key = String(words.dropFirst("island opened page: ".count))
            if let f = Feature(rawValue: key) { return "Opened the island on the \(f.title) page" }
            return "Opened the island"
        }
        if words.hasPrefix("island page: ") {
            let key = String(words.dropFirst("island page: ".count))
            if let f = Feature(rawValue: key) { return "Moved to the \(f.title) page" }
            return "Moved to another page"
        }
        if words.hasPrefix("island opened page ") { return "Opened the island" }   // older builds: a number
        if words.hasPrefix("island page ") { return "Moved to another page" }
        if words.hasPrefix("setting changed: ") {
            let key = String(words.dropFirst("setting changed: ".count))
            if let name = settingNames[key] { return "Changed the \(name) setting" }
            return "Changed a setting"
        }
        if words.hasPrefix("error: ") { return "Something went wrong inside Perch" }
        return "Perch noted something"
    }

    static func isError(_ e: LogEntry) -> Bool { e.words.hasPrefix("error: ") }

    /// "08:43:14 · You sent feedback".
    static func line(_ e: LogEntry, _ tz: TimeZone) -> String { "\(clock(e.time, tz)) · \(sentence(for: e.words))" }

    static func crashSentence(_ neutralName: String) -> String { "Perch quit unexpectedly (\(neutralName))" }

    /// One line per recorded error (with its time), then one per crash file. Never empty.
    /// A crash file left out for size is still named, with fixed wording.
    static func noticed(errors: [String], crashNames: [String], leftOutCrashNames: [String] = []) -> [String] {
        let all = errors + crashNames.map(crashSentence)
            + leftOutCrashNames.map { "Perch quit unexpectedly (\($0), left out: too big)" }
        return all.isEmpty ? [nothingUnusual] : all
    }

    // MARK: The report

    /// report.txt, the email body and the preview. `text` is inserted as is.
    static func build(kind: FeedbackKind, text: String, sent: String, noticed: [String], mac: String,
                      timeline: [String]?, attached: [String], leftOut: [String]) -> String {
        var out = "\(title(kind))\n\(sent)\n\nWhat you said\n\(text)\n\nWhat Perch noticed\n"
        out += noticed.joined(separator: "\n")
        out += "\n\nThis Mac\n\(mac)"
        if let timeline, !timeline.isEmpty {
            out += "\n\nTimeline (last 10 minutes)\n" + timeline.joined(separator: "\n")
        }
        if !attached.isEmpty { out += "\n\nAttached\n" + attached.joined(separator: "\n") }
        if !leftOut.isEmpty { out += "\n\nLeft out\n" + leftOut.joined(separator: "\n") }
        return out
    }
}
