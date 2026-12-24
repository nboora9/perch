import Testing
import Foundation
import AppKit
@testable import Perch

@Suite("Feedback bundle")
struct FeedbackBundleTests {
    static let sys = SystemInfo(perch: "9.9 (build 99)", macOS: "26.0.0", mac: "Mac99,1")

    static func temp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("perch-bundle-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Unzips with ditto (tests only) and returns the single top folder.
    static func unzip(_ zip: URL, into dest: URL) throws -> URL {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, dest.path]
        try p.run(); p.waitUntilExit()
        let items = try FileManager.default.contentsOfDirectory(at: dest, includingPropertiesForKeys: nil)
        return items.first { $0.lastPathComponent.hasPrefix("Perch-feedback") }!
    }

    static func names(_ dir: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
    }

    // AC-6 (REQ-6): everything off -> only the five fields.
    @Test func AC6_offHasOnlyFiveFields() throws {
        let plan = FeedbackBundle.plan(BundleInputs(kind: .glitch, text: "it flickers", system: Self.sys))
        let work = Self.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let zip = try FeedbackBundle.write(plan, in: work, at: Date())
        let out = Self.temp(); defer { try? FileManager.default.removeItem(at: out) }
        let folder = try Self.unzip(zip, into: out)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("report.json"))) as! [String: Any]
        #expect(Set(json.keys) == ["formatVersion", "type", "text", "perch", "macOS", "mac", "sent", "timeZone", "macName", "chip", "memoryGB", "noticed"])
        #expect(Self.names(folder) == ["report.txt", "report.json"])
    }

    // AC-6 (REQ-6): markers that are not in the inputs never appear anywhere, even with every tick on.
    @Test func AC6_markersNeverAppear() throws {
        let markers = ["MARKER-CLIP-7731", "MARKER-TITLE-7731", "MARKER-FILE-7731"]
        let pb = NSPasteboard(name: NSPasteboard.Name("perch-test-\(UUID().uuidString)"))
        pb.clearContents(); pb.setString(markers[0], forType: .string)
        let log = [LogEntry(time: BundleInputs.fixedNow.addingTimeInterval(-30), words: "island opened page: today"),
                   LogEntry(time: BundleInputs.fixedNow.addingTimeInterval(-25), words: "controls opened")]
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "plain note", system: Self.sys,
                                                    picture: Data([1, 2, 3]), entries: log, includeLog: true, crashFiles: []))
        let work = Self.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let zip = try FeedbackBundle.write(plan, in: work, at: Date())
        let out = Self.temp(); defer { try? FileManager.default.removeItem(at: out) }
        let folder = try Self.unzip(zip, into: out)
        var all = plan.readableText + (plan.log ?? "")
        for n in Self.names(folder) where n != "island.png" {
            all += (try? String(contentsOf: folder.appendingPathComponent(n), encoding: .utf8)) ?? ""
        }
        for m in markers { #expect(!all.contains(m)) }
    }

    // AC-9 (REQ-9): contents, version number and name.
    @Test func AC9_zipHoldsReportsAndOnlyTickedFiles() throws {
        let crash = Self.temp().appendingPathComponent("Perch-2026.ips")
        try FileManager.default.createDirectory(at: crash.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("crash".utf8).write(to: crash)
        let full = FeedbackBundle.plan(BundleInputs(kind: .idea, text: "hello", system: Self.sys,
                                                    picture: Data([9, 9]), entries: [LogEntry(time: BundleInputs.fixedNow, words: "settings opened")], includeLog: true, crashFiles: [crash]))
        let work = Self.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let zip = try FeedbackBundle.write(full, in: work, at: when)
        #expect(zip.lastPathComponent.range(of: #"^Perch-feedback-\d{4}-\d{2}-\d{2}-\d{6}\.zip$"#, options: .regularExpression) != nil)
        #expect(zip.lastPathComponent == FeedbackBundle.zipName(at: when))
        let out = Self.temp(); defer { try? FileManager.default.removeItem(at: out) }
        let folder = try Self.unzip(zip, into: out)
        #expect(Self.names(folder) == ["report.txt", "report.json", "island.png", "activity.log", "crash-1.ips"])
        let rep = try JSONDecoder().decode(FeedbackReport.self, from: Data(contentsOf: folder.appendingPathComponent("report.json")))
        #expect(rep.formatVersion == 2)
        #expect(rep == full.report)
        let txt = try String(contentsOf: folder.appendingPathComponent("report.txt"), encoding: .utf8)
        #expect(txt == full.readableText)   // AC-5 support: preview text equals report.txt

        // Only the picture ticked.
        let pic = FeedbackBundle.plan(BundleInputs(kind: .idea, text: "hello", system: Self.sys, picture: Data([9])))
        let zip2 = try FeedbackBundle.write(pic, in: work, at: when.addingTimeInterval(5))
        let out2 = Self.temp(); defer { try? FileManager.default.removeItem(at: out2) }
        #expect(Self.names(try Self.unzip(zip2, into: out2)) == ["report.txt", "report.json", "island.png"])
    }

    // AC-12 (REQ-12): over the cap, crash and log are trimmed, the text stays.
    @Test func AC12_overTenMegabytesIsTrimmed() throws {
        let dir = Self.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = dir.appendingPathComponent("Perch-big.ips")
        var bytes = [UInt8](repeating: 0, count: 8_000_000)
        for i in 0..<bytes.count { bytes[i] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: crash)
        let entries = (0..<60_000).map { LogEntry(time: BundleInputs.fixedNow.addingTimeInterval(Double($0 % 500) - 600), words: "island opened page: today") }
        let text = "The tester's words, kept intact."
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: text, system: Self.sys, entries: entries, includeLog: true, crashFiles: [crash]))
        #expect(!plan.leftOut.isEmpty)
        #expect(plan.report.text == text)
        #expect(plan.readableText.contains(text))
        #expect(plan.readableText.contains("crash-1.ips"))   // the preview names what was left out
        // REQ-23: a crash file left out for size still gets its "What Perch noticed" sentence.
        #expect(plan.report.noticed.contains("Perch quit unexpectedly (crash-1.ips, left out: too big)"))
        #expect(!plan.report.noticed.contains(ReportText.nothingUnusual))
        let work = Self.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let zip = try FeedbackBundle.write(plan, in: work, at: Date())
        let size = try zip.resourceValues(forKeys: [.fileSizeKey]).fileSize!
        #expect(size <= FeedbackBundle.limit)
    }

    // AC-12 (REQ-12): a log that alone is too big loses its oldest lines first.
    @Test func AC12_logLosesOldestLines() {
        // 1000 lines, one per second: the first is 08:00:00, the last 08:16:39 (UTC).
        let start = BundleInputs.fixedNow.addingTimeInterval(-1000)
        let entries = (0..<1000).map { LogEntry(time: start.addingTimeInterval(Double($0)), words: "island opened page: today") }
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "t", system: Self.sys, entries: entries, includeLog: true),
                                       limit: 64 * 1024 + 20_000)
        #expect(plan.leftOut.contains("older log lines"))
        let kept = plan.log?.split(separator: "\n") ?? []
        #expect(!kept.isEmpty && kept.count < 1000)
        #expect(kept.last?.hasPrefix(ReportText.clock(start.addingTimeInterval(999), BundleInputs.fixedZone)) == true)
        #expect(plan.log?.hasPrefix(ReportText.clock(start, BundleInputs.fixedZone)) == false)
    }

    // AC-12 (REQ-12): a crash file that fits is kept whole. (The write guard itself is not separately tested.)
    @Test func AC12_underLimitCrashFileKept() throws {
        let dir = Self.temp(); defer { try? FileManager.default.removeItem(at: dir) }
        let crash = dir.appendingPathComponent("Perch-x.ips")
        var bytes = [UInt8](repeating: 0, count: 200_000)
        for i in 0..<bytes.count { bytes[i] = UInt8.random(in: 0...255) }
        try Data(bytes).write(to: crash)
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "t", system: Self.sys, crashFiles: [crash]))
        #expect(plan.crashFiles.count == 1)
        let work = Self.temp(); defer { try? FileManager.default.removeItem(at: work) }
        let zip = try FeedbackBundle.write(plan, in: work, at: Date())
        #expect(try zip.resourceValues(forKeys: [.fileSizeKey]).fileSize! <= FeedbackBundle.limit)
    }
}
