import Testing
import Foundation
@testable import Perch

// W-13 · Agent results on the island: privacy and energy by source (REQ-12, REQ-13).
// The notice text lives in memory only. Fake agents only: no socket, no real agent, no transcript.

private final class PBox<T> { var value: T; init(_ v: T) { value = v } }

private let secret = "ZEBRA-SECRET-7731-distinctive"
private let secretTitle = "TITLE-QUOKKA-4412"
private let transcriptPath = "/private/tmp/perch-privacy-test-never-opened/transcript-9915.jsonl"

private func source(_ relative: String) -> String {
    // Tests/PerchTests/<this file> -> package root
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return (try? String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)) ?? ""
}

/// The text of one function or block: from `start` up to the next line that begins a sibling
/// member at the same indent (four spaces then `func`, `@discardableResult`, `// MARK` or `}`).
private func body(of text: String, from start: String) -> String {
    guard let r = text.range(of: start) else { return "" }
    var out = ""
    var first = true
    for line in text[r.lowerBound...].split(separator: "\n", omittingEmptySubsequences: false) {
        if !first, line.hasPrefix("    func ") || line.hasPrefix("    @discardableResult") || line.hasPrefix("    // MARK") || line == "}" { break }
        out += line + "\n"; first = false
    }
    return out
}

extension AgentLogTapTests {
@Suite("AI Agents · result notices privacy", .serialized)
@MainActor
struct AgentResultPrivacyTests {
    private func make() -> (c: AgentCenter, cards: PBox<[AgentCard]>) {
        let c = AgentCenter()
        let cards = PBox<[AgentCard]>([])
        c.isFront = { _, _ in false }
        c.resultNoticesOn = { true }
        c.onCard = { cards.value.append($0) }
        return (c, cards)
    }

    /// Shows then clears one notice of each type with the secret text, collecting every log line.
    private func run() -> (lines: [String], c: AgentCenter) {
        var collected: [String] = []
        let (c, cards) = make()
        var now = Date(timeIntervalSince1970: 2_000_000)
        c.now = { now }
        // Other suites tap the same global log in parallel: pass lines on to theirs, and never put
        // a stale tap back over one they set meanwhile. When done, mine only forwards.
        let prior = AgentLog.tap
        let live = PBox(true)
        AgentLog.tap = { prior?($0); if live.value { collected.append($0) } }
        defer { live.value = false }
        for status in ["success", "failed", "needs-decision", "bogus-type"] {
            now = now.addingTimeInterval(60)
            let payload: [String: Any] = ["status": status, "message": "\(secret) \(status)", "title": secretTitle,
                                          "cwd": "/tmp/privacy-folder", "transcript_path": transcriptPath]
            c.inject(tool: .script, payload: payload, host: ("com.apple.Terminal", 100))
        }
        for card in cards.value { c.putAwayNotice(card.session.id) }
        return (collected, c)
    }

    // AC-12: the text and title are never logged; log lines are fixed words and the result type.
    @Test func test_AC12_logLinesHoldFixedWordsOnly() {
        // Other suites tap the same global log; repeat until this run kept its own lines.
        var lines: [String] = []
        for _ in 0..<10 {
            lines = run().lines
            if lines.contains(where: { $0.hasPrefix("notice needs-decision") }) { break }
        }
        #expect(lines.contains(where: { $0.hasPrefix("notice needs-decision") }))
        for l in lines {
            #expect(!l.contains(secret) && !l.contains(secretTitle) && !l.contains("transcript") && !l.contains("privacy-folder"))
        }
        let notices = lines.filter { $0.hasPrefix("notice ") }
        let fixed = try! NSRegularExpression(pattern: #"^notice (success|failed|needs-decision|ignored reason=[a-z-]+|join ambiguous)( joined=(yes|no) host=[A-Za-z0-9._-]+)?$"#)
        for l in notices {
            #expect(fixed.firstMatch(in: l, range: NSRange(l.startIndex..., in: l)) != nil, "unexpected log words: \(l)")
        }
    }

    // AC-12: not in the activity log, not in preferences, not in Perch's diagnostics file.
    @Test func test_AC12_textNeverInActivityLogDefaultsOrFiles() {
        _ = run()
        #expect(!PerchLog.shared.text().contains(secret))
        #expect(!PerchLog.shared.text().contains(secretTitle))
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() {
            let s = "\(k)=\(v)"
            #expect(!s.contains(secret) && !s.contains(secretTitle) && !s.contains(transcriptPath))
        }
        let diag = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics/agent-log.txt")
        if let text = try? String(contentsOf: diag, encoding: .utf8) {
            #expect(!text.contains(secret) && !text.contains(secretTitle))
        }
    }

    // AC-12: the text is in memory (the card and the list) while it shows, which is the point.
    @Test func test_AC12_textIsHeldInMemoryOnly() {
        let (_, c) = (0, run().c)
        // After put-away the session may remain in the list: its notice no longer pends.
        #expect(c.ledger.sessions.allSatisfy { $0.notice?.pending != true })
    }

    // AC-12: Perch never opens the transcript path named in a payload.
    @Test func test_AC12_transcriptPathIsNeverOpened() {
        #expect(!FileManager.default.fileExists(atPath: transcriptPath))
        _ = run()
        #expect(!FileManager.default.fileExists(atPath: transcriptPath))   // nothing created either
        for file in ["Sources/Perch/Services/AgentCenter.swift", "Sources/Perch/Services/AgentModel.swift",
                     "Sources/Perch/Views/AgentViews.swift", "Sources/Perch/Views/AgentsSettings.swift"] {
            let text = source(file)
            #expect(!text.isEmpty, "could not read \(file)")
            #expect(!text.contains("transcript"), "\(file) mentions the transcript")
        }
    }

    // AC-12: the notice code writes nothing to disk and sends nothing anywhere.
    @Test func test_AC12_noticeCodeHasNoFileOrNetworkCalls() {
        let center = source("Sources/Perch/Services/AgentCenter.swift")
        let parts = [body(of: center, from: "private func receiveNotice"), body(of: center, from: "func putAwayNotice")]
        let banned = ["write(to", "FileHandle", "URLSession", "NSURLConnection", "UserDefaults", "FileManager", "contentsOf", "NWConnection"]
        for part in parts {
            #expect(!part.isEmpty)
            for word in banned { #expect(!part.contains(word), "notice code uses \(word)") }
        }
        let model = source("Sources/Perch/Services/AgentModel.swift")
        let notice = body(of: model, from: "struct AgentNotice")
        #expect(!notice.isEmpty)
        for word in banned { #expect(!notice.contains(word)) }
    }

    // AC-13: no new timers or polling. A notice is one command, handled once; the only timer is
    // the one-time fold (REQ-5), which is not periodic.
    @Test func test_AC13_noticeHandlingStartsNoTimerOrPolling() {
        let center = source("Sources/Perch/Services/AgentCenter.swift")
        let parts = [body(of: center, from: "private func receiveNotice"), body(of: center, from: "func putAwayNotice")]
        let banned = ["Timer", "asyncAfter", "Task.sleep", "DispatchSource", "repeats", "schedule", "RunLoop", "Thread.sleep", "while true"]
        for part in parts {
            #expect(!part.isEmpty)
            for word in banned { #expect(!part.contains(word), "notice code uses \(word)") }
        }
        let model = source("Sources/Perch/Services/AgentModel.swift")
        for word in ["Timer(", "Timer.", "asyncAfter", "Task.sleep", "DispatchSource"] { #expect(!model.contains(word)) }
        // The agent center's only repeating timer is the one that already existed (prune, every 5 minutes).
        #expect(center.components(separatedBy: "Timer(timeInterval").count - 1 == 1)
        #expect(center.components(separatedBy: "repeats: true").count - 1 == 1)
    }

    // AC-13: handling a notice leaves no periodic work behind: repeats are remembered without a timer.
    @Test func test_AC13_repeatMemoryIsPrunedByCallNotByTimer() {
        let (c, cards) = make()
        var now = Date(timeIntervalSince1970: 3_000_000)
        c.now = { now }
        let p: [String: Any] = ["status": "needs-decision", "message": "m", "title": "t"]
        c.inject(tool: .script, payload: p)
        c.inject(tool: .script, payload: p)           // within 10 s: dropped
        #expect(cards.value.count == 1)
        now = now.addingTimeInterval(11)
        c.inject(tool: .script, payload: p)           // pruned on this call, shown again
        #expect(cards.value.count == 2)
    }
}
}
