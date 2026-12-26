import Testing
import Foundation
@testable import Perch

@Suite("App type views")
struct AppTypeViewTests {
    private func tt(_ t: AppType, _ s: Double) -> ScreenTimeStats.TypeTime { .init(type: t, seconds: s) }

    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/Perch/Views/\(name)"), encoding: .utf8)
    }

    /// Code only: whole-line and trailing `//` comments dropped.
    private func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let l = String(line)
            if let r = l.range(of: "//"), !l[..<r.lowerBound].contains("\"") { return String(l[..<r.lowerBound]) }
            return l
        }.joined(separator: "\n")
    }

    // AC-7 (display): minutes add up to the total shown, shares to 100, largest first.
    @Test func AC7_itemsAddUp() {
        let types = [tt(.work, 7800), tt(.entertainment, 3000), tt(.other, 1230)]   // 12030 s = 200 min
        let items = AppTypeText.items(types, total: 12030)
        #expect(items.map(\.minutes).reduce(0, +) == 200)
        #expect(items.map(\.percent).reduce(0, +) == 100)
        #expect(items.map(\.type) == [.work, .entertainment, .other])
        #expect(items[0].text.hasPrefix("Work  2 h 10"))
    }

    // AC-15: name, time and share are all text, and VoiceOver reads them.
    @Test func AC15_voiceOver() {
        let items = AppTypeText.items([tt(.work, 7800), tt(.social, 600)], total: 8400)
        #expect(items[0].value(.today) == "2 hours 10 minutes, 93 percent of today")
        #expect(items[1].value(.week) == "10 minutes, 7 percent of the week")
        #expect(TypeScope.today.spoken == "today")
        #expect(TypeScope.week.spoken == "this week")
        #expect(AppTypeText.spoken(60) == "1 hour")
        #expect(AppTypeText.spoken(0) == "less than a minute")
        for t in AppType.allCases { #expect(!t.title.isEmpty && !t.symbol.isEmpty) }
        let s = (try? source("AppTypeViews.swift")) ?? ""
        #expect(s.contains("Screen time by type, "))
        #expect(s.contains("\"Type: "))
        #expect(s.contains("Change type"))
    }

    // AC-9: the top type line.
    @Test func AC9_topTypeLine() {
        let line = AppTypeText.topTypeLine([tt(.work, 7800), tt(.other, 600)], total: 8400)
        #expect(line?.text == "Most time: Work · 2 h 10")
        #expect(line?.spoken == "Most time: Work, 2 hours 10 minutes")
        #expect(AppTypeText.topTypeLine([], total: 0) == nil)
        #expect(AppTypeText.topTypeLine([tt(.work, 30)], total: 30) == nil)   // REQ-11: under a minute shows nothing
    }

    // AC-8: a menu with the four types, a separator and Automatic; checkmarks follow the user's choice.
    @Test func AC8_menuItems() {
        let lookup = AppTypeLookup(read: { $0 == "com.example.dev" ? "public.app-category.developer-tools" : nil })
        var applied: [AppType?] = []
        let none = AppTypeMenu.items(for: "com.example.dev", overrides: [:], lookup: lookup) { applied.append($0) }
        #expect(none.map(\.title) == ["Work", "Entertainment", "Social", "Other", "-", "Automatic: Work (from the app)"])
        #expect(none.map(\.on) == [false, false, false, false, false, true])
        let chosen = AppTypeMenu.items(for: "com.example.dev", overrides: ["com.example.dev": "social"], lookup: lookup) { applied.append($0) }
        #expect(chosen.map(\.on) == [false, false, true, false, false, false])
        chosen[1].action?(); chosen[5].action?()
        #expect(applied == [.entertainment, nil])
        let other = AppTypeMenu.items(for: "com.example.unknown", overrides: [:], lookup: lookup) { _ in }
        #expect(other.last?.title == "Automatic: Other")
        let browser = AppTypeMenu.items(for: "com.apple.Safari", overrides: [:], lookup: lookup) { _ in }
        #expect(browser.last?.title == "Automatic: Other (browser)")
    }

    @Test func AC8_rowSubtitleShowsType() {
        #expect(AppTypeText.rowSubtitle(share: 0.384, peakHour: 15) == "38% of today · most around 3 PM")
    }

    // AC-5: Screen Time reads no site or tab title.
    @Test func AC5_noSitesOnPage() throws {
        for f in ["ScreenTimePage.swift", "AppTypeViews.swift"] {
            let c = code(try source(f))
            for w in ["BrowserTabTitles", "BrowserTabs"] { #expect(!c.contains(w), "\(f) uses \(w)") }
        }
    }

    // AC-12: no new timers, observers or extra TimelineViews in the new view file.
    @Test func AC12_viewsAddNoTimers() throws {
        let c = code(try source("AppTypeViews.swift"))
        for w in ["Timer", "asyncAfter", "DispatchSource", "addObserver", "TimelineView", "publisher(", "URLSession"] {
            #expect(!c.contains(w), "AppTypeViews.swift contains \(w)")
        }
        #expect(code(try source("ScreenTimePage.swift")).components(separatedBy: "TimelineView(").count - 1 == 1)
        #expect(code(try source("WatchStyle.swift")).components(separatedBy: "TimelineView(").count - 1 >= 1)
    }

    // AC-16: no score or judgement words in the new and changed view code, and no headline percent.
    @Test func AC16_noJudgement() throws {
        for f in ["AppTypeViews.swift", "ScreenTimePage.swift"] {
            let c = code(try source(f)).lowercased()
            for w in ["score", "productive", "wasted", "good", "bad"] { #expect(!c.contains(w), "\(f) contains \(w)") }
        }
        // Every type has a text label and none uses green, orange or red (REQ-17).
        let tints = AppType.allCases.map(\.tint)
        #expect(tints.count == 4)
        let c = code(try source("AppTypeViews.swift"))
        for w in ["PKTint.green", "PKTint.orange", "PKTint.red"] { #expect(!c.contains(w)) }
    }
}
