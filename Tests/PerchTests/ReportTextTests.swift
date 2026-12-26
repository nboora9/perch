import Testing
import Foundation
@testable import Perch

/// A fixed clock and zone for building plans in tests (the code below the model never reads the real ones).
extension BundleInputs {
    /// 2026-07-01 07:43:14 UTC, which is 08:43:14 in London (BST).
    static let fixedNow = Date(timeIntervalSince1970: 1_782_891_794)
    static let fixedZone = TimeZone(identifier: "Europe/London")!

    init(kind: FeedbackKind, text: String, system: SystemInfo, picture: Data? = nil,
         entries: [LogEntry] = [], includeLog: Bool = false, crashFiles: [URL] = []) {
        self.init(kind: kind, text: text, system: system, picture: picture, entries: entries, includeLog: includeLog,
                  sentAt: Self.fixedNow, timeZone: Self.fixedZone, crashFiles: crashFiles)
    }
}

/// W-8 T-114: the readable report (REQ-19..24).
@Suite("Report text", .scratch)
struct ReportTextTests {
    static let sys = SystemInfo(perch: "0.9.0 (build 3)", macOS: "27.0.1", mac: "Mac16,12", chip: "Apple M4", memoryGB: 16)
    static let now = BundleInputs.fixedNow
    static let london = BundleInputs.fixedZone
    static func at(_ secondsAgo: Double) -> Date { now.addingTimeInterval(-secondsAgo) }

    static func temp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("reporttext-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func crashFile(in dir: URL, modified: Date) throws -> URL {
        let url = dir.appendingPathComponent("Perch-2026-07-01-084000-SECRET-Mac.ips")
        try Data("crash".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        return url
    }
    /// Zips the plan and returns (report.txt, report.json) from the unzipped folder.
    static func unzipped(_ plan: BundlePlan) throws -> (txt: String, json: [String: Any], names: Set<String>, folder: URL) {
        let work = temp(), out = temp()
        let zip = try FeedbackBundle.write(plan, in: work, at: now)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]; try p.run(); p.waitUntilExit()
        let folder = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)[0]
        let txt = try String(contentsOf: folder.appendingPathComponent("report.txt"), encoding: .utf8)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("report.json"))) as! [String: Any]
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        return (txt, json, names, folder)
    }
    static var entries: [LogEntry] {
        [LogEntry(time: at(300), words: "started version 0.9.0 build 3"),
         LogEntry(time: at(200), words: "error: update check failed"),
         LogEntry(time: at(100), words: "feedback sent")]
    }

    // AC-18 (REQ-19, REQ-24): the summary comes first, in order; the timeline and crash file follow.
    @Test func test_AC18_summaryFirstInOrder() throws {
        let dir = Self.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = try Self.crashFile(in: dir, modified: Self.at(60))
        for (kind, title) in [(FeedbackKind.bug, "Perch bug report"), (.idea, "Perch idea"), (.glitch, "Perch glitch")] {
            let plan = FeedbackBundle.plan(BundleInputs(kind: kind, text: "it flickers", system: Self.sys,
                                                        entries: Self.entries, includeLog: true, crashFiles: [crash]))
            let r = try Self.unzipped(plan)
            let lines = r.txt.components(separatedBy: "\n")
            #expect(lines[0] == title)
            #expect(lines[1].hasPrefix("Sent "))
            #expect(lines[3] == "What you said")
            let order = ["What you said", "What Perch noticed", "This Mac", "Timeline (last 10 minutes)", "Attached"]
            let idx = order.map { r.txt.range(of: "\n" + $0 + "\n")!.lowerBound }
            #expect(idx == idx.sorted())
            let afterMac = r.txt[r.txt.range(of: "This Mac")!.upperBound...]
            #expect(afterMac.contains("Timeline") && afterMac.contains("crash-1.ips"))
            #expect(r.txt == plan.readableText)
            #expect(r.json["text"] as? String == "it flickers")
            #expect(r.json["perch"] as? String == "0.9.0 (build 3)" && r.json["macOS"] as? String == "27.0.1")
            #expect(r.json["type"] as? String == kind.rawValue)
            #expect(r.json["noticed"] as? [String] == plan.report.noticed)
            #expect(r.json["mac"] as? String == "Mac16,12")   // the machine copy keeps the raw code
        }
    }

    // AC-19 (REQ-20): the words are kept byte for byte.
    @Test func test_AC19_textIsExactlyAsTyped() throws {
        let text = "  lead\n\n\ttab  \r\n✓ € «x»  \n"
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: text, system: Self.sys))
        let r = try Self.unzipped(plan)
        let prefix = "Perch bug report\n" + ReportText.sentLine(Self.now, Self.london) + "\n\nWhat you said\n" + text + "\n\nWhat Perch noticed"
        #expect(Data(r.txt.utf8).starts(with: Data(prefix.utf8)))
        #expect(r.json["text"] as? String == text)
    }

    // AC-20 (REQ-21): the Mac's clock to the second, once, in two zones.
    @Test func test_AC20_localClockInTwoZones() throws {
        #expect(ReportText.sentLine(Self.now, Self.london) == "Sent Wednesday 1 July 2026, 08:43:14 (British Summer Time, BST)")
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        for (tz, clock, abbr) in [(Self.london, "08:4", "BST"), (kolkata, "13:1", "IST")] {
            let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys, entries: Self.entries,
                                                        includeLog: true, sentAt: Self.now, timeZone: tz))
            let t = plan.readableText
            #expect(t.contains(clock) && t.contains(abbr))
            #expect(t.range(of: #"\d\dZ"#, options: .regularExpression) == nil)
            #expect(t.range(of: #"T\d\d:"#, options: .regularExpression) == nil)
            #expect(t.range(of: #"\.\d{3}"#, options: .regularExpression) == nil)
            #expect(t.components(separatedBy: "2026").count == 2)   // the date appears once
            #expect(plan.report.sent.range(of: #"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d\d:\d\d$"#, options: .regularExpression) != nil)
        }
        #expect(ReportText.sentLine(Self.now, kolkata).contains("13:13:14") && ReportText.sentLine(Self.now, kolkata).contains("IST"))
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys, entries: Self.entries, includeLog: true))
        #expect(plan.log?.hasPrefix("08:38:14 · Perch started") == true)
    }

    // AC-21 (REQ-22, REQ-15): plain fixed sentences; pages by name; no setting values; no markers.
    @Test func test_AC21_timelineLinesAreFixedSentences() throws {
        let suite = "reporttext-\(UUID().uuidString)"
        let defaults = Scratch.defaults(suite)
        defaults.set("MARKER-VALUE", forKey: "hapticFeedback")
        defer { defaults.removePersistentDomain(forName: Scratch.domain(suite)) }
        let dir = Self.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = try Self.crashFile(in: dir, modified: Self.at(30))
        let words = ["started version 0.9.0 build 3", "quit", "island opened page: today", "island opened page 3",
                     "setting changed: hapticFeedback", "error: update check failed",
                     "MARKER-title https://marker.example /Users/x/marker.txt",
                     "setting changed: MARKER-title", "island opened page: MARKER-file", "error: MARKER-title https://marker.example"]
        let entries = words.enumerated().map { LogEntry(time: Self.at(500 - Double($0.offset) * 10), words: $0.element) }
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys, entries: entries,
                                                    includeLog: true, crashFiles: [crash]))
        let lines = (plan.log ?? "").split(separator: "\n").map(String.init)
        #expect(lines.count == words.count + 1)
        for l in lines { #expect(l.range(of: #"^\d{2}:\d{2}:\d{2} · [^·]+$"#, options: .regularExpression) != nil, "\(l)") }
        let text = plan.readableText
        #expect(text.contains("Opened the island on the Today page"))
        #expect(!text.contains("page 3"))
        #expect(text.contains("Changed the Haptics setting"))
        #expect(text.contains("Perch quit unexpectedly (crash-1.ips)"))
        for m in ["MARKER", "marker", "SECRET", "Users"] { #expect(!text.contains(m), "\(m)") }
    }

    // AC-21 (REQ-22): every row of the table, and random text always lands on a table sentence.
    @Test func test_AC21_closedTable() {
        let rows: [(String, String)] = [
            ("started version 1 build 2", "Perch started"), ("quit", "Perch quit"), ("island closed", "Closed the island"),
            ("island opened page: vitals", "Opened the island on the Vitals page"),
            ("island opened", "Opened the island"), ("island opened page 2", "Opened the island"),
            ("island page: markets", "Moved to the Markets page"), ("island page changed", "Moved to another page"),
            ("island page 4", "Moved to another page"), ("controls opened", "Opened the controls"),
            ("activity opened", "Opened the activity view"), ("agents opened", "Opened the agents view"),
            ("settings opened", "Opened Settings"), ("feedback window opened", "Opened Send feedback"),
            ("feedback sent", "You sent feedback"), ("setting changed: showSeconds", "Changed the Show seconds setting"),
            ("setting changed: nope", "Changed a setting"), ("error: update check failed", "Checking for updates failed"),
            ("error: update install failed", "Installing an update failed"), ("error: other", "Something went wrong inside Perch"),
            ("energy probe event", "Perch noted something"), ("whatever", "Perch noted something"),
        ]
        for (w, s) in rows { #expect(ReportText.sentence(for: w) == s, "\(w)") }
        let allowed = Set(rows.map(\.1))
            .union(Feature.allCases.flatMap { ["Opened the island on the \($0.title) page", "Moved to the \($0.title) page"] })
            .union(ReportText.settingNames.values.map { "Changed the \($0) setting" })
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz :/.0123456789-MARKER")
        for _ in 0..<50 {
            let junk = String((0..<Int.random(in: 1...40)).map { _ in alphabet.randomElement()! })
            #expect(allowed.contains(ReportText.sentence(for: junk)), "\(junk)")
            #expect(allowed.contains(ReportText.sentence(for: "error: " + junk)))
            #expect(allowed.contains(ReportText.sentence(for: "setting changed: " + junk)))
            #expect(allowed.contains(ReportText.sentence(for: "island opened page: " + junk)))
        }
    }

    // AC-22 (REQ-23, REQ-5, REQ-15): "What Perch noticed".
    @Test func test_AC22_noticedSection() throws {
        let dir = Self.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = try Self.crashFile(in: dir, modified: Self.at(30))
        let errors = [LogEntry(time: Self.at(200), words: "error: update check failed"),
                      LogEntry(time: Self.at(100), words: "error: MARKER-title https://marker.example")]
        func noticed(_ t: String) -> [String] {
            let a = t.components(separatedBy: "What Perch noticed\n")[1].components(separatedBy: "\n\nThis Mac")[0]
            return a.components(separatedBy: "\n")
        }
        // (a) crash + two errors, log ticked: three sentences.
        let a = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys, entries: errors, includeLog: true, crashFiles: [crash]))
        #expect(noticed(a.readableText) == ["08:39:54 · Checking for updates failed", "08:41:34 · Something went wrong inside Perch",
                                            "Perch quit unexpectedly (crash-1.ips)"])
        // (b) log unticked, no crash: errors still listed, no activity.log, preview == report.txt.
        let b = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys, entries: errors, includeLog: false))
        #expect(noticed(b.readableText).count == 2)
        let r = try Self.unzipped(b)
        #expect(!r.names.contains("activity.log"))
        #expect(r.txt == b.readableText)
        #expect(!r.txt.contains("MARKER") && !r.txt.contains("marker"))
        // (d) nothing at all.
        let d = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys))
        #expect(noticed(d.readableText) == ["Nothing unusual"])
        #expect(d.report.noticed == ["Nothing unusual"])
    }

    // AC-23 (REQ-24): the Mac in words.
    @Test func test_AC23_thisMacLine() {
        #expect(MacNames.describe(code: "Mac16,12", chip: "Apple M4", memoryGB: 16, macOS: "27.0.1", perch: "0.9.0 (build 3)")
                == "MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)")
        let unknown = MacNames.describe(code: "Mac99,9", chip: "Apple M4", memoryGB: 16, macOS: "27.0.1", perch: "0.9.0 (build 3)")
        #expect(unknown == "Mac, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)")
        let bare = MacNames.describe(code: "Mac99,9", chip: "", memoryGB: 0, macOS: "27.0.1", perch: "0.9.0 (build 3)")
        #expect(bare == "Mac · macOS 27.0.1 · Perch 0.9.0 (build 3)")
        #expect(!bare.contains("Mac99") && !bare.contains(", ,") && !bare.contains(" ,"))
        #expect(MacNames.name(for: "MacBookPro16,1") == "MacBook Pro" && MacNames.name(for: "Macmini8,1") == "Mac mini")
        // The preview text carries the same line, and the JSON keeps the raw code.
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys))
        #expect(plan.readableText.contains("\nThis Mac\nMacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)"))
        #expect(!plan.readableText.contains("Mac16,12"))
        #expect(plan.report.mac == "Mac16,12" && plan.report.macName == "MacBook Air")
        // The real Mac produces a complete line too.
        let real = SystemInfo.current.described
        #expect(real.contains(" · macOS ") && !real.contains(", ,"))
    }
}
