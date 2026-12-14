import Testing
import CoreGraphics
import AppKit
@testable import Perch

@Suite("Live Activities")
struct ActivityTests {
    @Test(arguments: ["film.mov.download", "setup.dmg.crdownload", "a.zip.part", "x.partial", "y.opdownload", "Z.PART"])
    func partialDownloadsAreRecognised(_ name: String) {
        #expect(ActivityCenter.isPartial(name))
    }

    @Test(arguments: ["film.mov", "notes.download.txt", "partial.pdf"])
    func finishedFilesAreNot(_ name: String) {
        #expect(!ActivityCenter.isPartial(name))
    }

    @Test func finalNameDropsTheDownloadExtension() {
        #expect(ActivityCenter.finalName("film.mov.download") == "film.mov")
        #expect(ActivityCenter.finalName("setup.dmg.crdownload") == "setup.dmg")
        #expect(ActivityCenter.finalName("plain.txt") == "plain.txt")
    }

    @Test(arguments: [(0.0, "0:00"), (59.2, "1:00"), (75, "1:15"), (3600, "1:00:00"), (3725, "1:02:05"), (-5, "0:00")])
    func clockFormatsRemainingTime(_ seconds: Double, _ text: String) {
        #expect(ActivityCenter.clock(seconds) == text)
    }

    @Test func recordingOutranksEverythingElse() {
        let top = LiveActivity.Kind.allCases.max { $0.priority < $1.priority }
        #expect(top == .recording)
        #expect(Set(LiveActivity.Kind.allCases.map(\.priority)).count == LiveActivity.Kind.allCases.count)
    }
}

@Suite("Crash report detection")
struct ReportTests {
    @Test(arguments: ["Perch-2026-10-02-113741.ips", "Perch_2026-10-02-113741_Mac.hang", "Perch-2026-10-02.crash"])
    func perchReportsAreFound(_ name: String) {
        #expect(ReportService.isReport(name, executable: "Perch"))
    }

    @Test(arguments: ["Safari-2026-10-02.ips", "PerchHelper-2026.ips", "Perch-notes.txt", "perch-2026.ips"])
    func othersAreIgnored(_ name: String) {
        #expect(!ReportService.isReport(name, executable: "Perch"))
    }
}

@Suite("Quiet summary")
struct QuietSummaryTests {
    func alert(_ t: String) -> Transient { Transient(kind: .alert(symbol: "x", title: t, detail: nil, tint: .neutral)) }

    @Test func severalAlertsAreCounted() throws {
        let s = try #require(QuietWatch.summary(of: [alert("Charging"), alert("Do Not Disturb"), alert("AirPods")], reason: .sharing))
        guard case .alert(_, let title, let detail, _) = s.kind else { Issue.record("not an alert"); return }
        #expect(title == "3 alerts while you were sharing")
        #expect(detail == "AirPods")
    }

    @Test func oneAlertIsNamed() throws {
        let s = try #require(QuietWatch.summary(of: [alert("Do Not Disturb")], reason: .fullScreen))
        guard case .alert(_, let title, let detail, _) = s.kind else { Issue.record("not an alert"); return }
        #expect(title == "Do Not Disturb")
        #expect(detail == "while in full screen")
    }

    @Test func levelsAloneMakeNoSummary() {
        #expect(QuietWatch.summary(of: [Transient(kind: .volume(0.4, muted: false))], reason: .sharing) == nil)
    }
}

/// A stepped-aside island comes back when you reach for it, as the full-screen menu bar does.
@Suite("Quiet: reach to call back")
struct QuietReachTests {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    @Test func topEdgeAboveTheIslandCallsItBack() {
        #expect(QuietWatch.reaches(CGPoint(x: 960, y: 1079), screen: screen, islandMidX: 960, halfWidth: 95))
        #expect(QuietWatch.reaches(CGPoint(x: 960 + 150, y: 1080), screen: screen, islandMidX: 960, halfWidth: 95))
    }

    @Test func elsewhereLeavesItQuiet() {
        // Below the edge (using the full-screen app) or far along it (reaching for a menu).
        #expect(!QuietWatch.reaches(CGPoint(x: 960, y: 1060), screen: screen, islandMidX: 960, halfWidth: 95))
        #expect(!QuietWatch.reaches(CGPoint(x: 200, y: 1079), screen: screen, islandMidX: 960, halfWidth: 95))
    }

    @Test func worksOnASecondDisplay() {
        let external = CGRect(x: 1920, y: 0, width: 2560, height: 1440)
        #expect(QuietWatch.reaches(CGPoint(x: 3200, y: 1439), screen: external, islandMidX: 3200, halfWidth: 95))
        #expect(!QuietWatch.reaches(CGPoint(x: 960, y: 1079), screen: external, islandMidX: 3200, halfWidth: 95))
    }
}

/// The Shelf's clipboard never keeps a password.
@Suite("Clipboard: never passwords")
struct ClipboardPrivacyTests {
    @Test(arguments: ["Tr0ub4dor&3x!", "hunter2!Hunter2", "sk_live_51HxAbCdEfGhIjKlMnOpQrStUv", "Pa$$w0rd123"])
    func passwordShapedTextIsLeftOut(_ s: String) {
        #expect(ClipboardStore.looksLikePassword(s))
    }

    @Test(arguments: ["hello world", "https://github.com/nboora9/perch", "nboora9@gmail.com", "/Users/me/Desktop/Report.pdf",
                      "Meeting at 3", "rehja-re", "iPhone15", "Perch"])
    func ordinaryTextIsKept(_ s: String) {
        #expect(!ClipboardStore.looksLikePassword(s))
    }

    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "com.agilebits.onepassword"])
    func markedPrivateIsLeftOut(_ marker: String) {
        let pb = NSPasteboard(name: .init("perch-test-\(UUID().uuidString)"))
        pb.clearContents()
        pb.declareTypes([.string, .init(marker)], owner: nil)
        pb.setString("an ordinary sentence", forType: .string)
        pb.setString("", forType: .init(marker))
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.TextEdit") == nil)
        pb.releaseGlobally()
    }

    @Test func copiesFromPasswordAppsAreLeftOut() {
        let pb = NSPasteboard(name: .init("perch-test-\(UUID().uuidString)"))
        pb.clearContents()
        pb.setString("an ordinary sentence", forType: .string)
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.Passwords") == nil)
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.TextEdit") == .text("an ordinary sentence"))
        pb.releaseGlobally()
    }
}

/// Shelf selection: click, ⌘-click, ⇧-click, and what a drag carries.
@Suite("Shelf selection")
struct ShelfSelectionTests {
    @Test func clickCommandShiftAndDrag() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-shelf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let urls = try (0..<5).map { i -> URL in
            let u = dir.appendingPathComponent("f\(i).txt"); try "x".write(to: u, atomically: true, encoding: .utf8); return u
        }
        // Never sweep: that would clear the real Shelf folder of files this test doesn't know.
        let shelf = ShelfStore(sweeping: false)
        shelf.clear()
        shelf.add(urls)
        let items = shelf.items
        shelf.click(items[1], modifiers: [])
        #expect(shelf.selection == [items[1].id])
        shelf.click(items[3], modifiers: .command)
        #expect(shelf.selection == [items[1].id, items[3].id])
        // Dragging a selected item takes the whole selection, in Shelf order.
        #expect(shelf.dragItems(from: items[3]).map(\.id) == [items[1].id, items[3].id])
        // ⇧-click selects the range from the last click.
        shelf.click(items[0], modifiers: .shift)
        #expect(shelf.selection == Set(items[0...3].map(\.id)))
        // Dragging an unselected item takes just it.
        #expect(shelf.dragItems(from: items[4]).map(\.id) == [items[4].id])
        // Removing several at once.
        shelf.selectAll()
        shelf.remove(Array(items[0...2]))
        #expect(shelf.items.map(\.id) == [items[3].id, items[4].id])
        #expect(shelf.selection == [items[3].id, items[4].id])
        shelf.clear()
    }
}

/// Insights keeps and learns from recent days, compared as "yyyy-MM-dd" text (no parsing).
@Suite("Insights: recent days")
struct RecentDayTests {
    @Test func recentMeansAfterTheCutOff() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)   // a fixed day
        let day = { (d: Int) in UsageStore.dayKey(now.addingTimeInterval(Double(-d) * 86_400)) }
        #expect(UsageStore.isRecent(day(0), days: 14, now: now))
        #expect(UsageStore.isRecent(day(13), days: 14, now: now))
        #expect(!UsageStore.isRecent(day(15), days: 14, now: now))
        #expect(!UsageStore.isRecent(day(61), days: 60, now: now))
        #expect(!UsageStore.isRecent("garbage", days: 14, now: now))
    }
}
