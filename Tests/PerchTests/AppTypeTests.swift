import Testing
import Foundation
@testable import Perch

@Suite("App types")
struct AppTypeTests {
    private func src(_ name: String) -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return (try? String(contentsOf: root.appendingPathComponent("Sources/Perch/Services/\(name)"), encoding: .utf8)) ?? ""
    }
    private func p(_ s: String) -> String { "public.app-category.\(s)" }

    // AC-2
    @Test func categoryTable() {
        #expect(AppTypes.type(forCategory: p("productivity")) == .work)
        #expect(AppTypes.type(forCategory: p("developer-tools")) == .work)
        #expect(AppTypes.type(forCategory: p("social-networking")) == .social)
        #expect(AppTypes.type(forCategory: p("video")) == .entertainment)
        #expect(AppTypes.type(forCategory: p("board-games")) == .entertainment)
        #expect(AppTypes.type(forCategory: " Public.App-Category.Music ") == .entertainment)
        for c in ["utilities", "lifestyle", "photography", "healthcare-fitness", "medical", "travel", "weather", "nonsense", ""] {
            #expect(AppTypes.type(forCategory: p(c)) == nil)
        }
        #expect(AppTypes.type(forCategory: nil) == nil)
    }

    // AC-2
    @Test func sourceOrder() {
        let w = AppTypes.resolve("x.unknown", override: nil, category: p("productivity"))
        #expect(w.type == .work)
        #expect(w.source == .app(p("productivity")))
        // No category, or one outside the table: Perch's list, then Other.
        for c in [nil, p("utilities"), p("nonsense")] {
            let t = AppTypes.resolve("com.apple.Terminal", override: nil, category: c)
            #expect(t.type == .work && t.source == .perchList)
            let o = AppTypes.resolve("x.unknown", override: nil, category: c)
            #expect(o.type == .other && o.source == .none)
        }
        // Browsers beat the category.
        for id in ["com.apple.Safari", "org.torproject.torbrowser"] {
            let b = AppTypes.resolve(id, override: nil, category: p("productivity"))
            #expect(b.type == .other && b.source == .browser)
        }
        // The user's choice beats everything; an unknown value is ignored.
        #expect(AppTypes.resolve("com.apple.Safari", override: "work", category: nil) == (.work, .yours))
        #expect(AppTypes.resolve("x", override: "bogus", category: p("video")).source == .app(p("video")))
    }

    // AC-3
    @Test func choiceWins() {
        let r = AppTypes.resolve("x.app", override: "entertainment", category: p("productivity"))
        #expect(r.type == .entertainment && r.source == .yours)
        let l = AppTypeLookup(read: { _ in self.p("productivity") })
        #expect(l.type(of: "x.app", overrides: [:]) == .work)
        #expect(l.type(of: "x.app", overrides: ["x.app": "entertainment"]) == .entertainment)
    }

    // AC-4
    @Test func builtInListCoversCommonApps() {
        let expected: [String: AppType] = [
            "com.apple.Terminal": .work, "com.googlecode.iterm2": .work, "com.microsoft.VSCode": .work,
            "dev.zed.Zed": .work, "com.tinyspeck.slackmacgap": .work, "com.hnc.Discord": .social,
            "net.whatsapp.WhatsApp": .social, "org.videolan.vlc": .entertainment,
            "com.colliderli.iina": .entertainment, "com.spotify.client": .entertainment,
        ]
        for (id, t) in expected {
            let r = AppTypes.automatic(id, category: nil)
            #expect(r.type == t && r.source == .perchList, "\(id)")
        }
        #expect(AppTypes.browsers.isDisjoint(with: Set(AppTypes.builtIn.keys)))
        for id in MediaKind.browsers { #expect(AppTypes.browsers.contains(id)) }
    }

    // AC-5
    @Test func browsersAreOther() {
        for id in AppTypes.browsers { #expect(AppTypes.automatic(id, category: p("productivity")).type == .other) }
    }

    // AC-12
    @Test func categoryReadOnce() {
        var calls: [String: Int] = [:]
        let l = AppTypeLookup(read: { id in calls[id, default: 0] += 1; return id == "a" ? "public.app-category.video" : nil })
        for _ in 0..<3 {
            _ = l.type(of: "a", overrides: [:]); _ = l.type(of: "b", overrides: [:]); _ = l.automatic("b")
        }
        #expect(calls == ["a": 1, "b": 1])
        #expect(l.reads == 2)
        #expect(l.explain("a", overrides: [:]).type == .entertainment)
    }

    // AC-6: Preferences is a singleton on the user's defaults, so the storage rules are tested
    // on the pure helper it uses, plus the encode and decode the defaults round trip does.
    @Test func choiceSurvivesReload() {
        var o = AppTypes.applying(.social, for: "x.app", to: [:])
        #expect(o == ["x.app": "social"])
        let saved = o as NSDictionary
        o = saved as? [String: String] ?? [:]
        #expect(AppTypes.resolve("x.app", override: o["x.app"], category: nil).type == .social)
        // A choice equal to the automatic type is still stored.
        o = AppTypes.applying(.work, for: "com.apple.Terminal", to: o)
        #expect(o["com.apple.Terminal"] == "work")
        // Automatic removes it and the automatic type returns.
        o = AppTypes.applying(nil, for: "com.apple.Terminal", to: o)
        #expect(o["com.apple.Terminal"] == nil)
        #expect(AppTypes.resolve("com.apple.Terminal", override: o["com.apple.Terminal"], category: nil).source == .perchList)
    }

    @Test func settingsAppsListsRecentUseThenChoices() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12))!
        let usage: [String: [String: [Int: Double]]] = [
            "2026-12-17": ["a": [9: 600], "b": [9: 100], "com.apple.dock": [9: 5000], "tiny": [9: 20]],
            "2026-12-15": ["b": [9: 900]],
            "2026-12-01": ["old": [9: 9000]],
        ]
        let list = AppTypes.settingsApps(usage, overrides: ["z": "work", "a": "social"], now: now, calendar: cal)
        #expect(list == ["b", "a", "z"])
    }

    // AC-11
    @Test func noNetwork() {
        let s = src("AppTypes.swift")
        #expect(!s.isEmpty)
        for w in ["URLSession", "URLRequest", "NWConnection", "http"] { #expect(!s.contains(w), "\(w)") }
    }

    // AC-12
    @Test func noNewTimers() {
        for f in ["AppTypes.swift", "ScreenTimeStats.swift"] {
            let s = src(f)
            #expect(!s.isEmpty)
            for w in ["Timer", "asyncAfter", "DispatchSource", "addObserver", "TimelineView", "publisher("] { #expect(!s.contains(w), "\(f) \(w)") }
        }
    }
}
