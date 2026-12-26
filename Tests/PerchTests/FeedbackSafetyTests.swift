import Testing
import AppKit
@testable import Perch

/// W-8 QA (T-90): guards for privacy (REQ-6, 15) and test hygiene (REQ-8, testability).
@Suite("Feedback sender safety", .scratch)
struct FeedbackSafetyTests {
    static func source(_ rel: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }

    // AC-6: the code that builds the report, picture and log never reads the clipboard or other windows.
    @Test func AC6_reportCodeNeverReadsClipboardOrWindows() throws {
        for f in ["FeedbackBundle", "SendFeedbackModel", "PerchLog", "IslandPicture"] {
            let src = try Self.source("Sources/Perch/Services/\(f).swift")
            for w in ["NSPasteboard", "ClipboardStore", "kCGWindowName", "CGWindowList", "NSWorkspace", "AXUIElement", "EventKit", "MediaRemote"] {
                #expect(!src.contains(w), "\(f) mentions \(w)")
            }
        }
    }

    // AC-6/AC-14: the log can only take literal words (compile-time) and numbers.
    @Test func AC14_logApiTakesOnlyStaticStrings() throws {
        let src = try Self.source("Sources/Perch/Services/PerchLog.swift")
        for sig in ["func note(_ words: StaticString)", "func note(_ words: StaticString, _ number: Int)", "func error(_ words: StaticString)"] {
            #expect(src.contains(sig), "\(sig)")
        }
    }

    // AC-6: a crash-file name that is not Perch's own (marker name) is never offered or listed.
    @Test func AC6_nonPerchFileNamesNeverOffered() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-qa-reports-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: dir.appendingPathComponent("SecretProject-MARKER-FILE.ips"))
        try Data("x".utf8).write(to: dir.appendingPathComponent("Perch-2026-12-24-101503.ips"))
        let s = ReportService(folder: dir, defaults: Scratch.defaults("perch-qa-\(UUID().uuidString)"), now: Date.init, executable: "Perch")
        let names = s.recentCrashFiles(days: 7).map(\.lastPathComponent)
        #expect(names == ["Perch-2026-12-24-101503.ips"])
    }

    // AC-5/AC-12: the preview text itself names what was left out.
    @Test func AC12_readableTextNamesLeftOut() throws {
        let sys = SystemInfo(perch: "9.9 (build 99)", macOS: "26.0.0", mac: "Mac99,1")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-qa-big-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let big = dir.appendingPathComponent("Perch-2026-12-24-101503.ips")
        try Data((0..<(12 * 1024 * 1024)).map { _ in UInt8.random(in: 0...255) }).write(to: big)
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "keep this text", system: sys, crashFiles: [big]))
        #expect(plan.readableText.contains("keep this text"))
        #expect(!(plan.leftOut.isEmpty))
        #expect(plan.readableText.contains(plan.leftOut[0]) || plan.readableText.lowercased().contains("left out"))
    }

    // Hygiene: no feedback test touches the real clipboard, real Mail, or the real Downloads folder.
    @Test func hygiene_feedbackTestsStayOffRealSystem() throws {
        let files = ["SendFeedbackTests", "FeedbackBundleTests", "FeedbackDeliveryTests", "IslandPictureTests", "PerchLogTests", "FeedbackSafetyTests"]
        for f in files where f != "FeedbackSafetyTests" {
            let src = try Self.source("Tests/PerchTests/\(f).swift")
            #expect(!src.contains("NSPasteboard.general"), "\(f)")
            #expect(!src.contains("NSSharingService(named"), "\(f)")
            #expect(!src.contains("activateFileViewerSelecting"), "\(f)")
            #expect(!src.contains(".downloadsDirectory"), "\(f)")
        }
    }
}
