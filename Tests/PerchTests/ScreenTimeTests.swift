import Testing
import Foundation
@testable import Perch

@Suite("Screen Time page")
struct ScreenTimeTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    /// Wednesday 17 December 2026, 14:30 UTC.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 14, minute: 30))! }

    private func key(_ back: Int) -> String {
        let d = cal.date(byAdding: .day, value: -back, to: now)!
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    @Test func todayIsSummedByHourAndAppIgnoringSystemApps() {
        let usage: [String: [String: [Int: Double]]] = [
            key(0): [
                "com.apple.Safari": [9: 1800, 14: 1200],
                "com.microsoft.VSCode": [10: 3000, 14: 600],
                "com.apple.dock": [10: 900],          // ignored
                "com.tiny.app": [11: 10],             // under 30 s: not listed
            ],
        ]
        let s = ScreenTimeStats.make(usage, now: now, calendar: cal)
        #expect(s.today == 1800 + 1200 + 3000 + 600 + 10)
        #expect(s.hourly[14] == 1800)
        #expect(s.hourly[10] == 3000)
        #expect(s.apps.map(\.id) == ["com.microsoft.VSCode", "com.apple.Safari"])
        #expect(s.apps[1].peakHour == 9)
        #expect(s.peakHour == 10)
        #expect(s.usualByNow == nil)
        #expect(s.week.count == 7)
        #expect(s.week.last?.seconds == s.today)
    }

    @Test func usualCountsEarlierDaysOnlyUpToThisTimeOfDay() {
        let usage: [String: [String: [Int: Double]]] = [
            key(0): ["a": [9: 600]],
            key(1): ["a": [9: 3600, 14: 3600, 20: 3600]],   // by 14:30: 3600 + half of 3600
            key(3): ["a": [8: 1800]],                       // by 14:30: 1800
            key(9): ["a": [9: 7200]],                       // older than a week: not "usual"
        ]
        let s = ScreenTimeStats.make(usage, now: now, calendar: cal)
        #expect(s.usualByNow == 3600.0)   // (5400 + 1800) / 2
        #expect(s.week.map(\.seconds) == [0, 0, 0, 1800, 0, 10800, 600])
        #expect(s.weekAverage == 4400.0)  // (1800 + 10800 + 600) / 3
        #expect(s.previousWeek == 7200)
        #expect(abs((s.weekChange ?? 0) - ((1800 + 10800 + 600) / 7200 - 1)) < 0.0001)
    }

    @Test func noHistoryMeansNothingToCompare() {
        let s = ScreenTimeStats.make([:], now: now, calendar: cal)
        #expect(s.today == 0 && s.apps.isEmpty && s.peakHour == nil)
        #expect(s.previousWeek == nil && s.weekChange == nil && s.weekAverage == nil)
    }

    @Test func wording() {
        #expect(ScreenTimeStats.words(30) == "under a minute")
        #expect(ScreenTimeStats.words(40 * 60) == "40 min")
        #expect(ScreenTimeStats.words(3600) == "1 h")
        #expect(ScreenTimeStats.words(85 * 60) == "1 h 25 min")
        #expect(ScreenTimeStats.short(85 * 60) == "1 h 25")
        #expect(ScreenTimeStats.hourName(0) == "12 AM")
        #expect(ScreenTimeStats.hourName(12) == "12 PM")
        #expect(ScreenTimeStats.hourName(15) == "3 PM")
    }

    @Test func aPageOfJustRingsBecomesTheScreenTimePage() {
        let alone = IslandCanvas(placements: [Placement(item: .tile(.rings), x: 0, y: 104)])
        let shared = IslandCanvas(placements: [Placement(item: .tile(.rings), x: -120, y: 104),
                                               Placement(item: .tile(.smartStack), x: 120, y: 104)])
        let resized = IslandCanvas(placements: [Placement(item: .tile(.rings), x: 0, y: 120, w: 300, h: 160)])
        let out = CanvasGeometry.screenTimePages([alone, shared, resized])
        #expect(out[0].placements[0].w == ScreenTimePage.size.width)
        #expect(out[0].placements[0].h == ScreenTimePage.size.height)
        #expect(out[0].placements[0].id == alone.placements[0].id)
        #expect(out[0].id == alone.id)
        // The page's top sits where every full page's does.
        let full = CanvasGeometry.fullPage(.agents).placements[0]
        #expect(out[0].placements[0].y - ScreenTimePage.size.height / 2 == full.y - (full.h ?? 0) / 2)
        #expect(out[1] == shared)
        #expect(out[2] == resized)
    }
}

// MARK: - App types (W-12)
extension ScreenTimeTests {
    private var tcal: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }
    private var tnow: Date { tcal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 14, minute: 30))! }
    private func tkey(_ back: Int) -> String {
        let c = tcal.dateComponents([.year, .month, .day], from: tcal.date(byAdding: .day, value: -back, to: tnow)!)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    private var typeMap: [String: AppType] { ["w1": .work, "w2": .work, "e1": .entertainment, "s1": .social, "brw": .other, "tiny": .social] }
    private func of(_ id: String) -> AppType { typeMap[id] ?? .other }

    // AC-1
    @Test func typesCoverEveryAppButIgnoredOnes() {
        let usage: [String: [String: [Int: Double]]] = [tkey(0): [
            "w1": [9: 1800], "w2": [10: 600], "e1": [11: 900], "s1": [12: 300], "brw": [13: 120],
            "com.apple.dock": [9: 900], "tiny": [14: 20],
        ]]
        let s = ScreenTimeStats.make(usage, now: tnow, calendar: tcal, typeOf: of)
        #expect(s.apps.count == 5)
        #expect(!s.apps.contains { $0.id == "tiny" })
        #expect(s.apps.first { $0.id == "w1" }?.type == .work)
        #expect(s.todayTypes.first { $0.type == .social }?.seconds == 320)   // includes the 20 s app
        #expect(s.todayTypes.reduce(0) { $0 + $1.seconds } == s.today)
        #expect(s.today == 1800 + 600 + 900 + 300 + 120 + 20)
    }

    // AC-3
    @Test func choiceAppliesToEveryDay() {
        var usage: [String: [String: [Int: Double]]] = [:]
        for b in 0..<7 { usage[tkey(b)] = ["x.app": [9: 600]] }
        let before = ScreenTimeStats.make(usage, now: tnow, calendar: tcal, typeOf: { _ in .work })
        #expect(before.weekTypes == [.init(type: .work, seconds: 4200)])
        let after = ScreenTimeStats.make(usage, now: tnow, calendar: tcal, typeOf: { _ in .entertainment })
        #expect(after.weekTypes == [.init(type: .entertainment, seconds: 4200)])
        #expect(after.todayTypes == [.init(type: .entertainment, seconds: 600)])
    }

    // AC-5
    @Test func browserCountsOnce() {
        let usage: [String: [String: [Int: Double]]] = [tkey(0): ["com.apple.Safari": [10: 3600]]]
        let s = ScreenTimeStats.make(usage, now: tnow, calendar: tcal,
                                     typeOf: { AppTypes.automatic($0, category: "public.app-category.productivity").type })
        #expect(s.todayTypes == [.init(type: .other, seconds: 3600)])
        #expect(s.apps.count == 1)
    }

    // AC-7
    @Test func typesAddUpToTotal() {
        var usage: [String: [String: [Int: Double]]] = [tkey(0): [
            "w1": [9: 3000, 10: 900], "e1": [9: 1500, 10: 300], "s1": [9: 25], "com.apple.dock": [9: 100],
        ]]
        usage[tkey(1)] = ["w1": [9: 1000], "e1": [9: 2000], "tiny": [9: 10]]
        usage[tkey(3)] = ["s1": [9: 500], "com.apple.dock": [9: 500]]
        let s = ScreenTimeStats.make(usage, now: tnow, calendar: tcal, typeOf: of)
        // Hour 9 has 4525 s raw: capped to 3600, shared out in proportion.
        #expect(s.hourly[9] == 3600)
        #expect(abs(s.todayTypes.reduce(0) { $0 + $1.seconds } - s.today) < 0.001)
        #expect(abs(s.weekTypes.reduce(0) { $0 + $1.seconds } - s.weekTotal) < 0.001)
        #expect(s.todayTypes.map(\.seconds) == s.todayTypes.map(\.seconds).sorted(by: >))
        #expect(s.weekTypes.map(\.seconds) == s.weekTypes.map(\.seconds).sorted(by: >))
    }

    @Test func typeTiesKeepFixedOrder() {
        let usage: [String: [String: [Int: Double]]] = [tkey(0): ["s1": [9: 600], "w1": [9: 600], "e1": [9: 600]]]
        let s = ScreenTimeStats.make(usage, now: tnow, calendar: tcal, typeOf: of)
        #expect(s.todayTypes.map(\.type) == [.work, .entertainment, .social])
    }

    // AC-7
    @Test func splitAddsUp() {
        for (parts, whole) in [([1.0, 1, 1], 100), ([5400.0, 1800, 25], 123), ([3.0, 3, 3, 1], 10), ([0.4, 0.4, 0.2], 1)] as [([Double], Int)] {
            let r = ScreenTimeStats.split(parts, into: whole)
            #expect(r.reduce(0, +) == whole, "\(parts)")
            #expect(r.count == parts.count)
        }
        #expect(ScreenTimeStats.split([1, 1, 1], into: 100) == [34, 33, 33])
        #expect(ScreenTimeStats.split([0, 0], into: 100) == [0, 0])
    }
}
