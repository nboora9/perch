import Testing
import Foundation
@testable import Perch

// W-13 · Agent results on the island: model, join, center and gate (REQ-6, 7, 8, 9, 17).
// Fake agents and stub channels only: no socket, no real agent.

private final class RBox<T> { var value: T; init(_ v: T) { value = v } }
private final class RLog {
    var lines: [String] = []
    init() { AgentLog.tap = { [unowned self] in self.lines.append($0) } }
    deinit { AgentLog.tap = nil }
}

/// Runs `body` with the log tapped and returns the lines. The suite is nested in AgentLogTapTests, so no other
/// log-tapping test runs at the same time.
@MainActor
private func logged(_ body: () -> Void) -> [String] {
    let log = RLog()
    body()
    return log.lines
}

extension AgentLogTapTests {
@Suite("AI Agents · result notices", .serialized)
@MainActor
struct AgentResultTests {
    let term: (bundle: String?, pid: Int32?) = ("com.apple.Terminal", 100)

    private func make(front: Bool = false, on: Bool = true) -> (c: AgentCenter, cards: RBox<[AgentCard]>, cleared: RBox<[String]>, front: RBox<Bool>, now: RBox<Date>) {
        let c = AgentCenter()
        let cards = RBox<[AgentCard]>([]), cleared = RBox<[String]>([]), fr = RBox(front), now = RBox(Date(timeIntervalSince1970: 1_000_000))
        c.isFront = { _, _ in fr.value }
        c.now = { now.value }
        c.resultNoticesOn = { on }
        c.onCard = { cards.value.append($0) }
        c.onDecisionCleared = { cleared.value.append($0) }
        return (c, cards, cleared, fr, now)
    }

    private func hook(_ name: String, _ session: String = "s1", cwd: String = "/p", extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = ["hook_event_name": name, "session_id": session, "cwd": cwd]
        for (k, v) in extra { p[k] = v }
        return p
    }
    private func notice(_ status: String, _ msg: String = "msg", title: String? = nil, cwd: String? = "/p") -> [String: Any] {
        var p: [String: Any] = ["status": status, "message": msg]
        if let title { p["title"] = title }
        if let cwd { p["cwd"] = cwd }
        return p
    }
    private func kinds(_ cards: RBox<[AgentCard]>) -> [AgentCard.Kind] { cards.value.map(\.kind) }

    // AC-1 (center): each type gives one card of its kind; legacy words are aliases.
    @Test func test_AC1_eachTypeGivesOneCard() {
        let (c, cards, _, _, now) = make()
        let cases: [(String, AgentNotice.Kind)] = [("success", .success), ("failed", .failed), ("needs-decision", .needsDecision),
                                                   ("error", .failed), ("needs", .needsDecision), ("done", .success)]
        for (i, (status, kind)) in cases.enumerated() {
            now.value = now.value.addingTimeInterval(60)
            c.inject(tool: .script, payload: notice(status, "m\(i)", title: "T\(i)", cwd: nil))
            #expect(cards.value.last?.kind == .result(kind))
        }
        #expect(cards.value.count == 6)
    }

    @Test func test_AC1_startedGivesNoCardAndAWorkingSession() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .script, payload: notice("started", "go", title: "Job", cwd: nil))
        #expect(cards.value.isEmpty)
        #expect(c.ledger.sessions.first?.state == .working)
    }

    // AC-2: an unknown type is logged once, with no text, and shows nothing.
    @Test func test_AC2_unknownTypeIsIgnoredAndLoggedWithoutText() {
        let lines = logged {
            let (c, cards, _, _, _) = make()
            let ch = StubChannel()
            c.handle(tool: .script, payload: ["status": "unknown"], host: term, channel: ch)
            c.handle(tool: .script, payload: ["status": "banana", "message": "ZQX-TEXT"], host: term, channel: ch)
            #expect(cards.value.isEmpty && c.ledger.sessions.isEmpty)
            #expect(ch.replies.count == 2 && ch.replies.allSatisfy { $0 == nil })
        }
        #expect(lines.filter { $0 == "notice ignored reason=unknown-type" }.count == 2)
        #expect(lines.allSatisfy { !$0.contains("ZQX") })
    }

    // AC-3: one line, cleaned and cut.
    @Test func test_AC3_oneLineIsCleanedAndCut() {
        let long = String(repeating: "word\n\u{07}", count: 100)
        let t = AgentHookParser.oneLine(long, limit: 140)!
        #expect(t.count <= 140 && t.hasSuffix("…") && !t.contains("\n") && !t.contains("\u{07}"))
        #expect(AgentHookParser.oneLine(String(repeating: "a", count: 60), limit: 40)!.count == 40)
        #expect(AgentHookParser.oneLine("  \n ", limit: 40) == nil)
        #expect(AgentHookParser.oneLine("short", limit: 40) == "short")
    }

    // AC-4: a notice never gets a decision.
    @Test func test_AC4_noticeGetsNoReply() {
        let (c, _, _, _, _) = make()
        let ch = StubChannel()
        c.handle(tool: .script, payload: notice("needs-decision"), host: term, channel: ch)
        #expect(ch.replies.count == 1 && ch.replies[0] == nil)
        #expect(c.cardForm(AgentCard(kind: .result(.needsDecision), session: c.ledger.sessions[0])) != .answer)
    }

    // AC-5: a pending decision halts, counts, and clears on the right events only.
    @Test func test_AC5_decisionHaltsCountsAndClears() {
        let (c, cards, cleared, _, _) = make()
        c.inject(tool: .script, payload: notice("needs-decision", "Pick", title: "DB", cwd: nil))
        #expect(cards.value.last?.halts == true)
        #expect(c.waiting == 1)
        let key = c.ledger.sessions[0].id
        c.putAwayNotice(key)
        #expect(cleared.value == [key])
        #expect(c.waiting == 0 && c.ledger.sessions[0].state == .done)
    }

    @Test func test_AC5_joinedDecisionSurvivesToolAndStopAndClearsOnPromptEndAndHostQuit() {
        for how in ["prompt", "end", "quit", "putaway"] {
            let (c, cards, cleared, _, _) = make()
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
            c.inject(tool: .script, payload: notice("needs-decision", "Pick"), host: term)
            let key = c.ledger.sessions[0].id
            #expect(cards.value.last?.halts == true)
            c.inject(tool: .claudeCode, payload: hook("PostToolUse", extra: ["tool_name": "Read"]), host: term)
            c.inject(tool: .claudeCode, payload: hook("Stop", extra: ["last_assistant_message": "ok."]), host: term)
            #expect(cleared.value.isEmpty)
            #expect(c.waiting == 1)
            switch how {
            case "prompt": c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
            case "end": c.inject(tool: .claudeCode, payload: hook("SessionEnd"), host: term)
            case "quit": c.hostQuit(pid: 100, bundle: nil)
            default: c.putAwayNotice(key)
            }
            #expect(cleared.value == [key], "\(how)")
            #expect(c.waiting == 0)
        }
    }

    @Test func test_AC5_anotherSessionsDecisionIsUntouched() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .script, payload: notice("needs-decision", "A", title: "A", cwd: nil))
        c.inject(tool: .script, payload: notice("needs-decision", "B", title: "B", cwd: nil))
        c.putAwayNotice("notify:A")
        #expect(cleared.value == ["notify:A"])
        #expect(c.ledger.sessions.first { $0.id == "notify:B" }?.notice?.pending == true)
    }

    // AC-6: joined notice replaces the finished card.
    @Test func test_AC6_joinedSuccessSkipsTheFinishedCard() {
        let lines = logged {
            let (c, cards, _, _, _) = make()
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit", cwd: "/tmp/x"), host: term)
            c.inject(tool: .script, payload: notice("success", "Ready", cwd: "/private/tmp/x"), host: term)
            #expect(kinds(cards) == [.result(.success)])
            c.inject(tool: .claudeCode, payload: hook("Stop", cwd: "/tmp/x", extra: ["last_assistant_message": "All done."]), host: term)
            #expect(kinds(cards) == [.result(.success)])
            #expect(c.ledger.sessions.count == 1 && c.ledger.sessions[0].line == "Ready")
        }
        #expect(lines.contains("card skipped reason=notice-this-turn"))
    }

    @Test func test_AC6_stopFailureRules() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
        c.inject(tool: .script, payload: notice("success", "ok"), host: term)
        c.inject(tool: .claudeCode, payload: hook("StopFailure"), host: term)
        #expect(kinds(cards) == [.result(.success), .failed])   // success then failure: red still shows

        let (d, dc, _, _, _) = make()
        d.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
        d.inject(tool: .script, payload: notice("failed", "tests"), host: term)
        d.inject(tool: .claudeCode, payload: hook("StopFailure"), host: term)
        #expect(kinds(dc) == [.result(.failed)])
    }

    // AC-7: no match -> own card; repeats suppressed.
    @Test func test_AC7_noJoinGivesItsOwnCard() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit", cwd: "/p"), host: term)
        c.inject(tool: .script, payload: notice("success", "other folder", cwd: "/q"), host: term)
        c.inject(tool: .script, payload: notice("success", "other host", cwd: "/p"), host: ("com.googlecode.iterm2", 200))
        c.inject(tool: .script, payload: notice("success", "unknown host", cwd: "/p"), host: (nil, nil))
        #expect(cards.value.count == 3)
        #expect(cards.value.allSatisfy { $0.session.tool == .script })
        c.inject(tool: .claudeCode, payload: hook("Stop", extra: ["last_assistant_message": "fine."]), host: term)
        #expect(cards.value.last?.kind == .done)
    }

    @Test func test_AC7_twoOpenCandidatesDoNotJoin() {
        let lines = logged {
            let (c, cards, _, _, _) = make()
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit", "a"), host: term)
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit", "b"), host: term)
            c.inject(tool: .script, payload: notice("success", "x"), host: term)
            #expect(cards.value.last?.session.tool == .script)
        }
        #expect(lines.contains("notice join ambiguous"))
    }

    @Test func test_AC7_repeatWithinTenSeconds() {
        let lines = logged {
            let (c, cards, _, _, now) = make()
            c.inject(tool: .script, payload: notice("success", "same", cwd: nil))
            now.value = now.value.addingTimeInterval(5)
            c.inject(tool: .script, payload: notice("success", "same", cwd: nil))
            #expect(cards.value.count == 1)
            c.inject(tool: .script, payload: notice("failed", "same", cwd: nil))   // other type
            #expect(cards.value.count == 2)
            now.value = now.value.addingTimeInterval(30)
            c.inject(tool: .script, payload: notice("success", "same", cwd: nil))
            #expect(cards.value.count == 3)
        }
        #expect(lines.contains("notice ignored reason=repeat"))
    }

    // AC-8: a plain Stop is never read for a result.
    @Test func test_AC8_stopTextIsNeverAResult() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
        c.inject(tool: .claudeCode, payload: hook("Stop", extra: ["last_assistant_message": "Tests failed: 3 of 10. Fix next."]), host: term)
        #expect(kinds(cards) == [.done])
        #expect(c.ledger.sessions[0].line == "Tests failed: 3 of 10. Fix next.")
        #expect(c.ledger.sessions[0].notice == nil)
    }

    // AC-9: a decision held while watched comes back when you leave.
    @Test func test_AC9_decisionHeldWhileWatchedReshows() {
        let (c, cards, _, front, _) = make(front: true)
        c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
        c.inject(tool: .script, payload: notice("needs-decision", "Pick"), host: term)
        let card = cards.value.last!
        c.holdWhileWatched(card.session.id)        // what the controller does when it hides it
        c.reshowHiddenWaits()
        #expect(cards.value.count == 1)            // still in front
        front.value = false
        c.reshowHiddenWaits()
        #expect(cards.value.count == 2 && cards.value.last?.kind == .result(.needsDecision))
        c.putAwayNotice(card.session.id)
        c.holdWhileWatched(card.session.id)
        c.reshowHiddenWaits()
        #expect(cards.value.count == 2)
    }

    // AC-10: the switch.
    @Test func test_AC10_switchOffShowsNothingAndStopStillShowsDone() {
        let lines = logged {
            let (c, cards, _, _, _) = make(on: false)
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit"), host: term)
            for s in ["success", "failed", "needs-decision"] { c.inject(tool: .script, payload: notice(s, s), host: term) }
            #expect(cards.value.isEmpty)
            c.inject(tool: .claudeCode, payload: hook("Stop", extra: ["last_assistant_message": "Done."]), host: term)
            #expect(kinds(cards) == [.done])
        }
        #expect(lines.contains("notice ignored reason=switch-off"))
    }

    // AC-9 / AC-10 / AC-17: the gate.
    private func ctx(important: Bool = false, watched: Bool = false, focus: Bool = false, call: Bool = false,
                     showDone: Bool = true, resultsOn: Bool = true) -> AgentCardGate.Context {
        .init(agentsOn: true, showDone: showDone, resultsOn: resultsOn, important: important, watched: watched,
              editing: false, focus: focus, call: call, quiet: false, panelOpen: false)
    }
    private func resultCard(_ k: AgentNotice.Kind) -> AgentCard {
        let n = AgentNotice(kind: k, title: nil, text: "x", pending: k == .needsDecision)
        var s = AgentSession(id: "notify:t", tool: .script, project: "", state: .done, since: Date())
        s.notice = n
        return AgentCard(kind: .result(k), session: s)
    }

    @Test func test_AC17_typeByImportantByHidingTable() {
        for important in [false, true] {
            for k in [AgentNotice.Kind.success, .failed, .needsDecision] {
                let card = resultCard(k)
                let expected: AgentCardGate.Decision = (!important && k == .success) ? .hide("not-important") : .show
                #expect(AgentCardGate.decide(card, ctx(important: important)) == expected)
                #expect(AgentCardGate.decide(card, ctx(important: important, watched: true)) == .hide("app-in-front"))
                // Not Important hides a success first; otherwise Focus and a call hide every type.
                #expect(AgentCardGate.decide(card, ctx(important: important, focus: true)) == (expected == .show ? .hide("focus") : expected))
                #expect(AgentCardGate.decide(card, ctx(important: important, call: true)) == (expected == .show ? .hide("call") : expected))
            }
        }
    }

    @Test func test_AC10_gateDoneSwitchDoesNotHideSuccessResult() {
        let c = ctx(important: true, showDone: false)
        #expect(AgentCardGate.decide(resultCard(.success), c) == .show)
        let done = AgentCard(kind: .done, session: AgentSession(id: "claude:s", tool: .claudeCode, project: "p", state: .done, since: Date()))
        #expect(AgentCardGate.decide(done, c) == .hide("finish-off"))
        #expect(AgentCardGate.decide(resultCard(.success), ctx(important: true, resultsOn: false)) == .hide("results-off"))
        var open = ctx(important: true); open.panelOpen = true
        #expect(AgentCardGate.decide(resultCard(.failed), open) == .line)
    }

    // Join rule details.
    @Test func test_join_prefersTheOpenTurnElseNewestAndNeedsAKnownHost() {
        var l = AgentLedger()
        let t0 = Date(timeIntervalSince1970: 1000)
        l.apply(AgentEvent(tool: .claudeCode, session: "a", cwd: "/p", kind: .started), at: t0, host: term)
        l.apply(AgentEvent(tool: .claudeCode, session: "a", cwd: "/p", kind: .finished("x")), at: t0.addingTimeInterval(1), host: term)
        l.apply(AgentEvent(tool: .codex, session: "b", cwd: "/p", kind: .started), at: t0.addingTimeInterval(5), host: term)
        #expect(l.joinTarget(cwd: "/p", host: term) == "codex:b")                 // the open turn
        l.apply(AgentEvent(tool: .codex, session: "b", cwd: "/p", kind: .finished("x")), at: t0.addingTimeInterval(9), host: term)
        #expect(l.joinTarget(cwd: "/p", host: term) == "codex:b")                 // newest
        #expect(l.joinTarget(cwd: "/p", host: (nil, nil)) == nil)
        #expect(l.joinTarget(cwd: "/p/sub", host: term) == nil)
        #expect(l.joinTarget(cwd: nil, host: term) == nil)
        #expect(AgentLedger.normalizePath("/tmp/x") == AgentLedger.normalizePath("/private/tmp/x"))
    }

    // AC-12: no text in logs or the repeat table.
    @Test func test_AC12_noTextInLogs() {
        let lines = logged {
            let (c, _, _, _, _) = make()
            c.inject(tool: .claudeCode, payload: hook("UserPromptSubmit", cwd: "/ZQX-DIR"), host: term)
            c.inject(tool: .script, payload: notice("needs-decision", "ZQX-RESULT-913", title: "ZQX-TITLE-913", cwd: "/ZQX-DIR"), host: term)
            c.inject(tool: .script, payload: notice("needs-decision", "ZQX-RESULT-913", title: "ZQX-TITLE-913", cwd: "/ZQX-DIR"), host: term)
            c.putAwayNotice(c.ledger.sessions[0].id)
        }
        #expect(lines.contains("decision put away"))
        #expect(lines.allSatisfy { !$0.contains("ZQX") })
    }
}
}
