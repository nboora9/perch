import Testing
import Foundation
@testable import Perch

// W-8 QA (T-115): end-to-end privacy scan of the real zip with hostile log entries, and the
// Mac model table checked against Apple's "Identify your ... model" support pages.
@Suite("Feedback QA privacy and Mac names")
struct FeedbackQAPrivacyTests {
    @Test func QA_zipFilesCarryNoOutsideTextAndReportTxtEqualsPreview() throws {
        let markers = ["MARKER-URL-9", "MARKER-TITLE-9", "MARKER-FILE-9", "MARKER-VALUE-9", "Bobs-MacBook"]
        let t = BundleInputs.fixedNow
        let hostile = [
            LogEntry(time: t.addingTimeInterval(-50), words: "setting changed: /Users/x/MARKER-FILE-9.txt=MARKER-VALUE-9"),
            LogEntry(time: t.addingTimeInterval(-45), words: "island opened page: https://MARKER-URL-9/a"),
            LogEntry(time: t.addingTimeInterval(-40), words: "error: MARKER-TITLE-9 - Safari"),
            LogEntry(time: t.addingTimeInterval(-35), words: "island page: MARKER-TITLE-9"),
            LogEntry(time: t.addingTimeInterval(-30), words: "MARKER-TITLE-9 free text"),
            LogEntry(time: t.addingTimeInterval(-25), words: "started version MARKER-URL-9"),
        ]
        let work = FeedbackBundleTests.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let crash = work.appendingPathComponent("Perch_2026-12-24-101503_Bobs-MacBook.ips")
        try Data("crashbody".utf8).write(to: crash)
        let sys = SystemInfo(perch: "1.0 (build 1)", macOS: "27.0.1", mac: "Mac16,12", chip: "Apple M4", memoryGB: 16)
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "plain words", system: sys, picture: Data([1, 2]),
                                                    entries: hostile, includeLog: true, sentAt: t,
                                                    timeZone: TimeZone(identifier: "Europe/London")!, crashFiles: [crash]))
        let zip = try FeedbackBundle.write(plan, in: work.appendingPathComponent("w"), at: t)
        let out = FeedbackBundleTests.temp(); defer { try? FileManager.default.removeItem(at: out) }
        let folder = try FeedbackBundleTests.unzip(zip, into: out)
        let names = FeedbackBundleTests.names(folder)
        #expect(names == ["report.txt", "report.json", "island.png", "activity.log", "crash-1.ips"])
        for n in names where n != "island.png" && n != "crash-1.ips" {
            let s = try String(contentsOf: folder.appendingPathComponent(n), encoding: .utf8)
            for m in markers { #expect(!s.contains(m), "\(m) in \(n)") }
            #expect(!s.contains("Mac16,12") || n == "report.json")   // the raw model code only in the machine copy
        }
        for n in names { for m in markers { #expect(!n.contains(m)) } }
        let txt = try String(contentsOf: folder.appendingPathComponent("report.txt"), encoding: .utf8)
        #expect(txt == plan.readableText)
        #expect(txt.contains("MacBook Air, Apple M4, 16 GB"))
    }

    // Apple support pages (read 2026-12-25): every identifier below is listed there under this family.
    static let apple: [String: String] = [
        "MacBookAir10,1": "MacBook Air", "Mac14,2": "MacBook Air", "Mac14,15": "MacBook Air", "Mac15,12": "MacBook Air",
        "Mac15,13": "MacBook Air", "Mac16,12": "MacBook Air", "Mac16,13": "MacBook Air",
        "MacBookPro17,1": "MacBook Pro", "Mac14,7": "MacBook Pro", "Mac14,5": "MacBook Pro", "Mac14,9": "MacBook Pro",
        "Mac14,6": "MacBook Pro", "Mac14,10": "MacBook Pro", "Mac15,3": "MacBook Pro", "Mac15,6": "MacBook Pro",
        "Mac15,7": "MacBook Pro", "Mac15,8": "MacBook Pro", "Mac15,9": "MacBook Pro", "Mac15,10": "MacBook Pro",
        "Mac15,11": "MacBook Pro", "Mac16,1": "MacBook Pro", "Mac16,5": "MacBook Pro", "Mac16,6": "MacBook Pro",
        "Mac16,7": "MacBook Pro", "Mac16,8": "MacBook Pro",
        "iMac21,1": "iMac", "iMac21,2": "iMac", "Mac15,4": "iMac", "Mac15,5": "iMac", "Mac16,2": "iMac", "Mac16,3": "iMac",
        "Macmini9,1": "Mac mini", "Mac14,3": "Mac mini", "Mac14,12": "Mac mini", "Mac16,10": "Mac mini", "Mac16,11": "Mac mini",
        "Mac13,1": "Mac Studio", "Mac13,2": "Mac Studio", "Mac14,13": "Mac Studio", "Mac14,14": "Mac Studio",
        "Mac15,14": "Mac Studio", "Mac16,9": "Mac Studio", "Mac14,8": "Mac Pro", "MacPro7,1": "Mac Pro",
    ]
    /// Listed by Apple (M5 / M6 generation) but absent from MacNames at the time of QA.
    static let appleNewer: [String: String] = [
        "Mac17,3": "MacBook Air", "Mac17,4": "MacBook Air",
        "Mac17,2": "MacBook Pro", "Mac17,6": "MacBook Pro", "Mac17,7": "MacBook Pro", "Mac17,8": "MacBook Pro",
        "Mac17,9": "MacBook Pro", "Mac17,10": "MacBook Pro", "Mac17,11": "MacBook Pro", "Mac17,12": "MacBook Pro",
        "Mac17,13": "MacBook Pro", "Mac18,1": "MacBook Pro",
        "Mac18,3": "iMac", "Mac18,4": "iMac", "Mac18,5": "Mac mini", "Mac17,16": "Mac mini",
        "Mac17,14": "Mac Studio", "Mac17,15": "Mac Studio",
    ]

    @Test func QA_macNamesMatchApplePagesForModelsUpToM4() {
        for (code, fam) in Self.apple { #expect(MacNames.name(for: code) == fam, "\(code)") }
    }

    @Test func QA_macNamesHaveNoEntryThatIsNotOnApplesPages() {
        // Entries in MacNames that Apple's pages (as fetched) do not list: MacBookPro18,x (2021 14/16-inch) are
        // real but the fetched summary dropped them; everything else must be in `apple`.
        let extra = MacNames.names.keys.filter { Self.apple[$0] == nil && Self.appleNewer[$0] == nil }.sorted()
        #expect(extra == ["MacBookPro18,1", "MacBookPro18,2", "MacBookPro18,3", "MacBookPro18,4"], "\(extra)")
    }

    @Test func QA_macNamesCoverM5AndM6Models() {
        for (code, fam) in Self.appleNewer { #expect(MacNames.name(for: code) == fam, "\(code)") }
    }
}
