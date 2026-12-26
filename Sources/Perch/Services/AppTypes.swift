import Foundation
import AppKit

/// The four kinds of app Screen Time groups time into.
enum AppType: String, CaseIterable, Identifiable {
    case work, entertainment, social, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .work: "Work"
        case .entertainment: "Entertainment"
        case .social: "Social"
        case .other: "Other"
        }
    }
    var symbol: String {
        switch self {
        case .work: "briefcase.fill"
        case .entertainment: "play.tv.fill"
        case .social: "bubble.left.and.bubble.right.fill"
        case .other: "square.grid.2x2.fill"
        }
    }
}

/// Where an app's type came from.
enum AppTypeSource: Equatable {
    case yours            // the user's choice
    case browser          // Perch's browser list
    case app(String)      // the app's own category (raw value)
    case perchList        // the rest of Perch's built-in list
    case none             // nothing matched: Other

    /// The word shown after "Automatic: Work" ("from the app", "browser", "Perch's list", "").
    var words: String {
        switch self {
        case .yours: "yours"
        case .browser: "browser"
        case .app: "from the app"
        case .perchList: "Perch's list"
        case .none: ""
        }
    }
}

enum AppTypes {
    private static let prefix = "public.app-category."

    /// Apple's category (suffix after `public.app-category.`) to a Perch type. Categories
    /// not listed here count as "no category".
    static let categories: [String: AppType] = {
        var t: [String: AppType] = [:]
        for k in ["productivity", "business", "developer-tools", "graphics-design", "finance", "education", "reference"] { t[k] = .work }
        for k in ["entertainment", "games", "music", "video", "sports", "news",
                  "action-games", "adventure-games", "arcade-games", "board-games", "card-games", "casino-games",
                  "dice-games", "educational-games", "family-games", "kids-games", "music-games", "puzzle-games",
                  "racing-games", "role-playing-games", "simulation-games", "sports-games", "strategy-games",
                  "trivia-games", "word-games"] { t[k] = .entertainment }
        t["social-networking"] = .social
        return t
    }()

    /// Lowercased and trimmed; any "-games" suffix is Entertainment; nil when absent or not in the table.
    static func type(forCategory raw: String?) -> AppType? {
        guard var c = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !c.isEmpty else { return nil }
        if c.hasPrefix(prefix) { c = String(c.dropFirst(prefix.count)) }
        if let t = categories[c] { return t }
        return c.hasSuffix("-games") ? .entertainment : nil
    }

    static let browsers: Set<String> = MediaKind.browsers.union([
        "org.torproject.torbrowser", "com.google.Chrome.canary", "com.google.Chrome.beta",
        "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "com.microsoft.edgemac.Beta",
        "com.duckduckgo.macos.browser",
    ])

    static let builtIn: [String: AppType] = {
        var t: [String: AppType] = [:]
        let work = [
            // terminals
            "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
            "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper",
            // editors and developer tools
            "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed",
            "com.sublimetext.4", "com.sublimetext.3", "com.panic.Nova", "com.barebones.bbedit", "com.apple.dt.Xcode",
            "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm", "com.google.android.studio",
            "com.apple.ScriptEditor2", "com.github.GitHubClient", "com.figma.Desktop", "notion.id", "md.obsidian",
            "com.linear",
            // work chat and calls
            "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "us.zoom.xos",
        ]
        let social = [
            "com.hnc.Discord", "ru.keepcoder.Telegram", "org.telegram.desktop", "net.whatsapp.WhatsApp",
            "desktop.WhatsApp", "org.whispersystems.signal-desktop", "com.facebook.archon", "com.apple.MobileSMS",
            "com.apple.FaceTime",
        ]
        let fun = [
            "com.apple.TV", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc",
            "com.netflix.Netflix", "com.firecore.infuse", "tv.plex.desktop",
            "com.spotify.client", "com.apple.Music", "com.apple.podcasts", "com.tidal.desktop",
            "com.valvesoftware.steam",
        ]
        for id in work { t[id] = .work }
        for id in social { t[id] = .social }
        for id in fun { t[id] = .entertainment }
        return t
    }()

    /// The whole order from REQ-2: your choice, browser list, the app's category, Perch's list, Other.
    static func resolve(_ id: String, override: String?, category: String?) -> (type: AppType, source: AppTypeSource) {
        if let o = override, let t = AppType(rawValue: o) { return (t, .yours) }
        return automatic(id, category: category)
    }

    /// The same without the user's choice: what "Automatic" means for this app.
    static func automatic(_ id: String, category: String?) -> (type: AppType, source: AppTypeSource) {
        if browsers.contains(id) { return (.other, .browser) }
        if let t = type(forCategory: category) { return (t, .app(category ?? "")) }
        if let t = builtIn[id] { return (t, .perchList) }
        return (.other, .none)
    }

    /// The overrides after a choice: nil removes the entry (Automatic). A choice equal to the
    /// automatic type is still stored.
    static func applying(_ type: AppType?, for id: String, to overrides: [String: String]) -> [String: String] {
        var o = overrides
        if let type { o[id] = type.rawValue } else { o.removeValue(forKey: id) }
        return o
    }

    /// Apps Settings lists: used in the last 7 days (not ignored, at least 60 s), most used first,
    /// then any app with a user choice that isn't already listed, by bundle id.
    static func settingsApps(_ usage: [String: [String: [Int: Double]]], overrides: [String: String],
                             ignored: Set<String> = UsageStore.ignoredApps, now: Date = Date(),
                             calendar: Calendar = .current) -> [String] {
        var totals: [String: Double] = [:]
        let start = calendar.startOfDay(for: now)
        for back in 0..<7 {
            guard let d = calendar.date(byAdding: .day, value: -back, to: start) else { continue }
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            let k = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            for (id, hours) in usage[k] ?? [:] where !ignored.contains(id) {
                totals[id, default: 0] += hours.values.reduce(0, +)
            }
        }
        let used = totals.filter { $0.value >= 60 }.keys
            .sorted { totals[$0]! == totals[$1]! ? $0 < $1 : totals[$0]! > totals[$1]! }
        let extra = overrides.keys.filter { !used.contains($0) }.sorted()
        return used + extra
    }
}

/// Reads each app's category once per launch and keeps it, including "none".
final class AppTypeLookup {
    static let shared = AppTypeLookup()
    private let read: (String) -> String?
    private let lock = NSLock()
    private var cache: [String: String?] = [:]
    private var readCount = 0

    init(read: @escaping (String) -> String? = AppTypeLookup.readCategory) { self.read = read }

    /// How many times `read` ran (for tests).
    var reads: Int { lock.lock(); defer { lock.unlock() }; return readCount }

    func category(of id: String) -> String? {
        lock.lock()
        if let hit = cache[id] { lock.unlock(); return hit }
        lock.unlock()
        let value = read(id)
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[id] { return hit }
        cache[id] = .some(value)
        readCount += 1
        return value
    }

    func type(of id: String, overrides: [String: String]) -> AppType { explain(id, overrides: overrides).type }

    func explain(_ id: String, overrides: [String: String]) -> (type: AppType, source: AppTypeSource) {
        if let o = overrides[id], AppType(rawValue: o) != nil { return AppTypes.resolve(id, override: o, category: nil) }
        return AppTypes.resolve(id, override: nil, category: category(of: id))
    }

    func automatic(_ id: String) -> (type: AppType, source: AppTypeSource) {
        AppTypes.automatic(id, category: category(of: id))
    }

    /// The app's own LSApplicationCategoryType. Local only.
    static func readCategory(_ id: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              let bundle = Bundle(url: url) else { return nil }
        return bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
    }
}
