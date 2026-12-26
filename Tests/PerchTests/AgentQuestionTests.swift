import Testing
import Foundation
@testable import Perch

// W-9 · Agent question alert. Fake agents, stub connections and temp settings files only:
// no socket, no real agent, never the real ~/.claude.

private final class QBox<T> { var value: T; init(_ v: T) { value = v } }

@Suite("AI Agents · question alerts", .serialized)
@MainActor
struct AgentQuestionTests {
    private func make(front: Bool = false) -> (c: AgentCenter, cards: QBox<[AgentCard]>, cleared: QBox<[String]>, opened: QBox<[String?]>, front: QBox<Bool>) {
        let c = AgentCenter()
        let cards = QBox<[AgentCard]>([]), cleared = QBox<[String]>([]), opened = QBox<[String?]>([]), fr = QBox(front)
        c.approveFromNotch = { true }
        c.isFront = { _, _ in fr.value }
        c.activateHost = { b, _ in opened.value.append(b) }
        c.onCard = { cards.value.append($0) }
        c.onWaitCleared = { cleared.value.append($0) }
        return (c, cards, cleared, opened, fr)
    }

    private func ev(_ name: String, _ session: String = "s1", _ extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = ["hook_event_name": name, "session_id": session, "cwd": "/Users/x/proj", "prompt_id": "p1"]
        for (k, v) in extra { p[k] = v }
        return p
    }
    private func qInput(_ n: Int = 1, header: String = "Database", text: String = "Which one?") -> [String: Any] {
        var qs: [[String: Any]] = []
        for i in 0..<n {
            var q: [String: Any] = [:]
            q["question"] = i == 0 ? text : "Q\(i)"
            q["header"] = header
            q["options"] = [["label": "A"], ["label": "B"]]
            q["multiSelect"] = false
            qs.append(q)
        }
        return ["questions": qs]
    }
    private func pre(_ tool: String = "AskUserQuestion", _ session: String = "s1", id: String = "toolu_1", input: [String: Any]? = nil) -> [String: Any] {
        let plan: [String: Any] = ["plan": "SECRETPLANBODY", "planFilePath": "/x.md"]
        let given: [String: Any] = input ?? (tool == "AskUserQuestion" ? qInput() : plan)
        return ev("PreToolUse", session, ["tool_name": tool, "tool_use_id": id, "tool_input": given])
    }
    private func perm(_ tool: String, _ session: String = "s1") -> [String: Any] {
        let input: [String: Any] = tool == "AskUserQuestion" ? qInput() : ["command": "ls"]
        return ev("PermissionRequest", session, ["tool_name": tool, "tool_input": input])
    }
    private func notif(_ type: String, _ session: String = "s1", message: String? = nil) -> [String: Any] {
        var p = ev("Notification", session, ["notification_type": type]); p.removeValue(forKey: "prompt_id")
        if let message { p["message"] = message }
        return p
    }
    private func post(_ tool: String = "AskUserQuestion", _ session: String = "s1", id: String? = "toolu_1", agent: String? = nil) -> [String: Any] {
        var p = ev("PostToolUse", session, ["tool_name": tool, "tool_input": [:] as [String: Any]])
        if let id { p["tool_use_id"] = id }
        if let agent { p["agent_id"] = agent }
        return p
    }
    private func waitKind(_ c: AgentCenter, _ s: String = "claude:s1") -> AgentWait.Kind? { c.ledger.sessions.first { $0.id == s }?.wait?.kind }

    // AC-1 (REQ-1)
    @Test func AC1_aQuestionEventShowsOneAlertBeforeAnyAnswer() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        #expect(cards.value.count == 1)
        #expect(cards.value.first?.kind == .question)
        #expect(c.ledger.sessions.first?.state == .waiting)
        #expect(waitKind(c) == .question)
    }

    // AC-2 (REQ-2)
    @Test func AC2_headerTextAppAndMoreAreShown() {
        let e = AgentHookParser.parse(tool: .claudeCode, pre(input: qInput(2)))
        guard case .waits(let w)? = e?.kind else { Issue.record("not a wait"); return }
        #expect(w.header == "Database" && w.text == "Which one?" && w.more == 1)
        let words = AgentCardView.waitWords(w, tool: "Claude Code", app: "Terminal")
        #expect(words.title == "Which one?" && words.header == "Database")
        #expect(words.place == "Answer in Terminal · +1 more")
        let one = AgentCardView.waitWords(AgentWait(kind: .question, header: "H", text: "T"), tool: "Claude Code", app: "Terminal")
        #expect(one.place == "Answer in Terminal")
    }

    @Test func AC2_longTextIsCutAndOddInputIsSafe() {
        let long = String(repeating: "x", count: 500)
        let e = AgentHookParser.parse(tool: .claudeCode, pre(input: qInput(1, header: long, text: long)))
        guard case .waits(let w)? = e?.kind else { Issue.record("not a wait"); return }
        #expect(w.header?.count == 40 && w.text?.count == 200)
        let odd = AgentHookParser.parse(tool: .claudeCode, pre(input: ["questions": "nope"]))
        guard case .waits(let o)? = odd?.kind else { Issue.record("not a wait"); return }
        #expect(AgentCardView.waitWords(o, tool: "Claude Code", app: "Terminal").title == "Claude Code has a question")
    }

    // AC-3 (REQ-3)
    @Test func AC3_openBringsTheAppForward() {
        let (c, cards, _, opened, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        let card = cards.value[0]
        #expect(c.cardForm(card) == .goThere(app: "Terminal", canOpen: true))
        c.goThere(card.session)
        #expect(opened.value == ["com.apple.Terminal"])
    }

    // AC-4 (REQ-4)
    @Test func AC4_aPlanSaysSoWithOpenOnly() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre("ExitPlanMode"), host: ("com.apple.Terminal", nil))
        #expect(waitKind(c) == .plan)
        let w = AgentCardView.waitWords(c.ledger.sessions[0].wait, tool: "Claude Code", app: "Terminal")
        #expect(w.title == "A plan is waiting for your OK" && w.place == "Answer in Terminal")
        #expect(c.cardForm(cards.value[0]) != .answer)
        // The plan's body is never read.
        #expect(!String(describing: c.ledger).contains("SECRETPLANBODY"))
    }

    // AC-5 (REQ-5)
    @Test func AC5_permissionKeepsAllowAndTheLateNoticeAddsNoCard() {
        let (c, cards, _, _, _) = make()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: perm("Bash"), host: ("com.apple.Terminal", nil), channel: ch)
        #expect(cards.value.count == 1 && cards.value[0].kind == .approval)
        #expect(c.cardForm(cards.value[0]) == .answer)
        c.inject(tool: .claudeCode, payload: notif("permission_prompt", message: "Claude needs your permission"))
        #expect(cards.value.count == 1)
        #expect(c.approvals.count == 1 && ch.replies.isEmpty)
    }

    @Test func AC5_aPermissionNoticeAloneNeverMakesACard() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: notif("permission_prompt"))
        #expect(cards.value.isEmpty && c.ledger.sessions.isEmpty)
    }

    // AC-6 (REQ-6)
    @Test(arguments: ["elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"])
    func AC6_formsAndInputAlertWithTheMessage(type: String) {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: notif(type, message: "Pick a thing"))
        #expect(cards.value.count == 1)
        #expect(c.ledger.sessions[0].wait?.text == "Pick a thing" && waitKind(c) == .input)
    }

    @Test(arguments: ["auth_success", "agent_completed", "elicitation_complete", "usage_limit"])
    func AC6_noticesThatAreNotWaitsShowNothing(type: String) {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: notif(type, message: "hi"))
        #expect(cards.value.isEmpty)
    }

    // AC-7 (REQ-7)
    @Test func AC7_idleAlertsFullyAndClearsOnPromptOrEnd() {
        let (c, cards, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: ev("UserPromptSubmit"))
        c.inject(tool: .claudeCode, payload: ev("Stop"))
        cards.value = []
        c.inject(tool: .claudeCode, payload: notif("idle_prompt", message: "Claude is waiting for your input"))
        #expect(cards.value.count == 1 && waitKind(c) == .idle)
        #expect(AgentCardView.waitWords(.init(kind: .idle), tool: "Claude Code", app: "Terminal").title == "Waiting for your next instruction")
        c.inject(tool: .claudeCode, payload: ev("UserPromptSubmit"))
        #expect(cleared.value == ["claude:s1"] && waitKind(c) == nil)
        c.inject(tool: .claudeCode, payload: ev("Stop"))
        c.inject(tool: .claudeCode, payload: notif("idle_prompt"))
        c.inject(tool: .claudeCode, payload: ev("SessionEnd"))
        #expect(cleared.value.count == 2 && c.ledger.sessions.isEmpty)
    }

    // AC-8 (REQ-8)
    @Test(arguments: ["PostToolUse", "UserPromptSubmit", "Stop", "StopFailure", "SessionEnd"])
    func AC8_resumeAnswerFinishFailEndAllClear(name: String) {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        c.inject(tool: .claudeCode, payload: name == "PostToolUse" ? post() : ev(name))
        #expect(cleared.value == ["claude:s1"])
        #expect(waitKind(c) == nil)
    }

    @Test func AC8_clearingOneSessionLeavesTheOther() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "a", id: "t1"))
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "b", id: "t2"))
        c.inject(tool: .claudeCode, payload: post("AskUserQuestion", "a", id: "t1"))
        #expect(cleared.value == ["claude:a"])
        #expect(waitKind(c, "claude:b") == .question && waitKind(c, "claude:a") == nil)
    }

    @Test func AC8_aHelperAgentsToolDoesNotAnswerTheQuestion() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        c.inject(tool: .claudeCode, payload: post("Read", id: "toolu_other", agent: "sub1"))
        #expect(cleared.value.isEmpty && waitKind(c) == .question)
    }

    // A cancelled (Esc) question fires nothing; the next main-agent step clears it.
    @Test func AC8_aCancelledQuestionClearsOnTheNextStep() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        c.inject(tool: .claudeCode, payload: post("Bash", id: "toolu_next"))
        #expect(cleared.value == ["claude:s1"])
    }

    // AC-9 (REQ-9)
    @Test func AC9_questionPermissionRequestAndNoticeAreOneCard() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        c.injectRequest(tool: .claudeCode, payload: perm("AskUserQuestion"), host: ("com.apple.Terminal", nil), channel: StubChannel())
        c.inject(tool: .claudeCode, payload: notif("permission_prompt", message: "Claude needs your permission"))
        c.inject(tool: .claudeCode, payload: pre())
        #expect(cards.value.count == 1)
        #expect(c.ledger.sessions[0].wait?.text == "Which one?")
    }

    @Test func AC9_aLatePreAfterItsAnswerIsIgnored() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: ev("UserPromptSubmit"))
        c.inject(tool: .claudeCode, payload: post())
        c.inject(tool: .claudeCode, payload: pre())
        #expect(cards.value.isEmpty && waitKind(c) == nil)
    }

    @Test func AC9_codexHasNoQuestionHooksAndStillAsks() {
        let on = AgentHookConfig.install(into: [:], tool: .codex, command: "perch-hook codex")
        let hooks = on["hooks"] as! [String: Any]
        #expect(hooks["PreToolUse"] == nil && hooks["Notification"] == nil)
        let (c, cards, _, _, _) = make()
        c.injectRequest(tool: .codex, payload: perm("Bash"), host: ("com.apple.Terminal", nil), channel: StubChannel())
        #expect(cards.value.last?.kind == .approval)
    }

    // AC-11 (REQ-11)
    @Test func AC11_theWaitingClockSlowsAfterAMinute() {
        #expect(AgentElapsedSchedule.gap(elapsed: 5) == 1)
        #expect(AgentElapsedSchedule.gap(elapsed: 59) == 1)
        #expect(AgentElapsedSchedule.gap(elapsed: 61) == 60)
        let since = Date(timeIntervalSince1970: 0)
        let dates = Array(AgentElapsedSchedule(since: since).entries(from: since, mode: .normal).prefix(63))
        #expect(dates[1].timeIntervalSince(dates[0]) == 1)
        #expect(dates[62].timeIntervalSince(dates[61]) == 60)
    }

    // AC-12 (REQ-12)
    @Test func AC12_newEntriesAreShortAndAsyncAndTheClientDoesNotWaitForQuestions() {
        for e in AgentHookConfig.events(for: .claudeCode) where e.name != "PermissionRequest" {
            #expect((e.timeout ?? 99) <= 5, "\(e.name)")
        }
        let p = AgentHookConfig.events(for: .claudeCode).first { $0.name == "PreToolUse" }
        #expect(p?.async == true && p?.matcher == "AskUserQuestion|ExitPlanMode" && p?.timeout == 5)
        #expect(AgentHookClient.shouldWait(["hook_event_name": "PermissionRequest", "tool_name": "Bash"]))
        #expect(!AgentHookClient.shouldWait(["hook_event_name": "PermissionRequest", "tool_name": "AskUserQuestion"]))
        #expect(!AgentHookClient.shouldWait(["hook_event_name": "PermissionRequest", "tool_name": "ExitPlanMode"]))
        #expect(!AgentHookClient.shouldWait(["hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion"]))
        #expect(!AgentHookClient.shouldWait(["hook_event_name": "Notification"]))
    }

    // AC-13 (REQ-13), in a temp settings file only.
    @Test func AC13_oldInstallNeedsUpdateAndReinstallAddsOneEntryKeepingYours() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-w9-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json")
        let mineGroup: [String: Any] = ["matcher": "Bash", "hooks": [["type": "command", "command": "echo mine"]]]
        var root = AgentHookConfig.install(into: ["model": "opus", "hooks": ["PreToolUse": [mineGroup]]], tool: .claudeCode, command: "'/x/perch-hook' claude")
        var hooks = root["hooks"] as! [String: Any]
        hooks["PreToolUse"] = [mineGroup]   // the old install: no Perch PreToolUse
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]).write(to: file)
        let before = try Data(contentsOf: file)

        #expect(AgentIntegrations.status(.claudeCode, file: file) == .needsReinstall)
        #expect(AgentsSettingsPane.statusLine(.needsReinstall, heard: nil).hasPrefix("Update needed"))
        #expect(AgentsSettingsPane.buttonTitle(.needsReinstall) == "Reinstall")
        #expect(try Data(contentsOf: file) == before)   // opening Settings changed nothing

        for _ in 0..<2 { _ = AgentIntegrations.connect(.claudeCode, file: file, command: "'/x/perch-hook' claude") }
        #expect(AgentIntegrations.status(.claudeCode, file: file) == .on)
        let after = AgentIntegrations.read(file)!["hooks"] as! [String: Any]
        let groups = after["PreToolUse"] as! [[String: Any]]
        #expect(groups.count == 2 && NSDictionary(dictionary: groups[0]).isEqual(to: mineGroup))
        #expect(groups[1]["matcher"] as? String == "AskUserQuestion|ExitPlanMode")
        let ours = groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.filter { ($0["command"] as? String)?.contains("perch-hook") == true }
        #expect(ours.count == 1)

        _ = AgentIntegrations.disconnect(.claudeCode, file: file)
        let gone = AgentIntegrations.read(file)!
        #expect(!String(describing: gone).contains("perch-hook"))
        let left = (gone["hooks"] as! [String: Any])["PreToolUse"] as! [[String: Any]]
        #expect(left.count == 1 && NSDictionary(dictionary: left[0]).isEqual(to: mineGroup))
    }

    // AC-15 (REQ-15)
    @Test(arguments: ["AskUserQuestion", "ExitPlanMode"])
    func AC15_aPermissionRequestForAQuestionNeverGetsAllowOrDeny(tool: String) {
        let (c, cards, _, _, _) = make()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: perm(tool), host: ("com.apple.Terminal", nil), channel: ch)
        #expect(ch.replies == [nil])
        #expect(c.approvals.isEmpty)
        #expect(cards.value.count == 1 && cards.value[0].kind == .question)
        #expect(c.cardForm(cards.value[0]) == .goThere(app: "Terminal", canOpen: true))
        // The same wait arriving by PreToolUse is the same card.
        c.inject(tool: .claudeCode, payload: pre(tool))
        #expect(cards.value.count == 1)
    }

    // AC-16 (REQ-16): the card held back for a watched app comes back when you leave.
    @Test func AC16_aWaitHeldBackWhileWatchedIsShownWhenYouLeave() {
        let (c, cards, _, _, front) = make(front: true)
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        c.holdWhileWatched("claude:s1")   // what the island does when it hides the card
        cards.value = []
        c.reshowHiddenWaits()
        #expect(cards.value.isEmpty)       // still in front
        front.value = false
        c.reshowHiddenWaits()
        #expect(cards.value.count == 1)
        c.reshowHiddenWaits()
        #expect(cards.value.count == 1)    // once
    }

    @Test func AC16_aClearedWaitIsNotReshown() {
        let (c, cards, _, _, front) = make(front: true)
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        c.holdWhileWatched("claude:s1")
        c.inject(tool: .claudeCode, payload: post())
        cards.value = []; front.value = false
        c.reshowHiddenWaits()
        #expect(cards.value.isEmpty)
    }

    // T-144 B-1: only the new halts stay up until cleared.
    @Test func T144_onlyQuestionPlanInputAndIdleCardsStay() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre())
        #expect(cards.value.last?.halts == true)
        // A permission card Perch can't answer ("Waiting for your OK") leaves after 14 s as before.
        c.approveFromNotch = { false }
        c.injectRequest(tool: .claudeCode, payload: perm("Bash", "s2"), host: ("com.apple.Terminal", nil), channel: StubChannel())
        #expect(cards.value.last?.kind == .question && cards.value.last?.halts == false)
        // perch notify --needs is a needs-decision result now (W-13: legacy flags are aliases).
        c.inject(tool: .script, payload: ["message": "Look", "title": "Job", "status": "needs"])
        #expect(cards.value.last?.kind == .result(.needsDecision) && cards.value.last?.halts == true)
    }

    // T-144 S-2: a helper's tool never clears a question or plan, even without an id.
    @Test(arguments: ["AskUserQuestion", "ExitPlanMode"])
    func T144_helperToolDoesNotClearAWaitWithNoId(tool: String) {
        let (c, _, cleared, _, _) = make()
        c.injectRequest(tool: .claudeCode, payload: perm(tool), host: (nil, nil), channel: StubChannel())
        #expect(c.ledger.sessions[0].wait?.toolUseID == nil)
        c.inject(tool: .claudeCode, payload: post("Read", id: "toolu_x", agent: "sub1"))
        c.inject(tool: .claudeCode, payload: post("Read", id: nil, agent: "sub1"))
        #expect(cleared.value.isEmpty && waitKind(c) != nil)
        c.inject(tool: .claudeCode, payload: post("Bash", id: "toolu_main"))
        #expect(cleared.value == ["claude:s1"])
    }

    // T-144 N-1
    @Test func T144_anEmptyOrStarMatcherIsNotStale() {
        var root = AgentHookConfig.install(into: [:], tool: .claudeCode, command: "'/x/perch-hook' claude")
        #expect(AgentHookConfig.installState(root, tool: .claudeCode) == .current)
        var hooks = root["hooks"] as! [String: Any]
        var groups = hooks["Stop"] as! [[String: Any]]
        for m in ["", "*"] {
            groups[0]["matcher"] = m
            hooks["Stop"] = groups; root["hooks"] = hooks
            #expect(AgentHookConfig.installState(root, tool: .claudeCode) == .current)
        }
        groups[0]["matcher"] = "Bash"
        hooks["Stop"] = groups; root["hooks"] = hooks
        #expect(AgentHookConfig.installState(root, tool: .claudeCode) == .stale)
    }

    // T-144 N-3
    @Test func T144_logSourceIsAKnownWordOrDash() {
        #expect(AgentCenter.knownSource("PreToolUse") == "PreToolUse")
        #expect(AgentCenter.knownSource("evil\nline") == "-")
        #expect(AgentCenter.knownSource(nil) == "-")
    }

    // T-144 N-6
    @Test func T144_controlAndBidiCharactersAreStripped() {
        let dirty = "Which\u{202E} one\u{0007}?\u{2066}"
        let e = AgentHookParser.parse(tool: .claudeCode, pre(input: qInput(1, header: "He\u{202E}ad", text: dirty)))
        guard case .waits(let w)? = e?.kind else { Issue.record("not a wait"); return }
        #expect(w.text == "Which one?" && w.header == "Head")
    }

    // AC-3 (REQ-3): an unknown app says "Answer in your terminal" and offers a close, not Open.
    @Test func AC3_unknownHostSaysYourTerminalAndHasNoOpen() {
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: (nil, nil))
        let form = c.cardForm(cards.value[0])
        guard case .goThere(let app, let canOpen) = form else { Issue.record("wrong form"); return }
        #expect(!canOpen)
        let w = AgentCardView.waitWords(c.ledger.sessions[0].wait, tool: "Claude Code", app: app, canOpen: canOpen)
        #expect(w.place == "Answer in your terminal")
        // A known app still says its name and can be opened.
        let (c2, cards2, _, _, _) = make()
        c2.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        #expect(c2.cardForm(cards2.value[0]) == .goThere(app: "Terminal", canOpen: true))
    }

    // AC-17 (REQ-17): fold after the delay, unfold on hover or click, once.
    @Test func AC17_aWaitCardFoldsThenComesBackForAnotherFullDelay() async throws {
        IslandState.foldDelay = 0.15
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        #expect(state.agentCard != nil)
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard == nil && state.foldedWait != nil)        // folded: island collapsed
        #expect(c.ledger.sessions[0].wait?.kind == .question)             // the wait is still counted
        #expect(c.waiting == 1)
        #expect(state.unfoldWait(stillWaiting: { _ in true }))             // hover or click
        #expect(state.agentCard != nil && state.foldedWait == nil)
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard == nil && state.foldedWait != nil)        // another full delay, then folds again
    }

    @Test func AC17_aClearCancelsTheFoldAndForgetsTheFoldedCard() async throws {
        IslandState.foldDelay = 0.15
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        state.dismissAgentCard(session: "claude:s1")
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard == nil && state.foldedWait == nil)
        // Folded, then cleared: nothing comes back.
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.foldedWait != nil)
        #expect(!state.unfoldWait(stillWaiting: { _ in false }))
        #expect(state.foldedWait == nil)
    }

    @Test func AC17_onlyHaltCardsFoldOthersKeepTheirOwnTimes() async throws {
        IslandState.foldDelay = 0.15
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _, _) = make()
        c.approveFromNotch = { false }
        c.injectRequest(tool: .claudeCode, payload: perm("Bash"), host: ("com.apple.Terminal", nil), channel: StubChannel())
        let state = IslandState()
        state.showAgentCard(cards.value.last!)
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard != nil && state.foldedWait == nil)   // permission card: its own 14 s
    }

    @Test func AC17_aHostQuitClearsOnlyThatHostsWaits() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "a", id: "t1"), host: ("com.apple.Terminal", 100))
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "b", id: "t2"), host: ("com.microsoft.VSCode", 200))
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "u", id: "t3"), host: (nil, nil))
        c.hostQuit(pid: 100, bundle: "com.apple.Terminal")
        #expect(cleared.value == ["claude:a"])
        #expect(c.ledger.sessions.map(\.id).sorted() == ["claude:b", "claude:u"])
        // An unknown host: no quit clears it.
        c.hostQuit(pid: 999, bundle: nil)
        c.hostQuit(pid: 5, bundle: "com.apple.Terminal")
        #expect(waitKind(c, "claude:u") == .question && waitKind(c, "claude:b") == .question)
    }

    // AC-11 (REQ-11): the fold is a single one-shot, not a repeating timer; nothing else changes after it.
    @Test func AC11_afterTheFoldNothingRunsAgain() async throws {
        IslandState.foldDelay = 0.1
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 300_000_000)
        let folded = state.foldedWait
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard == nil && state.foldedWait?.id == folded?.id)
    }

    // T-148 R-S1: another card doesn't lose the folded wait; hover still brings it back.
    @Test func T148_aDoneCardForAnotherSessionDoesNotLoseTheFoldedWait() async throws {
        IslandState.foldDelay = 0.1
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "a", id: "t1"), host: ("com.apple.Terminal", nil))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(state.foldedWait != nil)
        c.inject(tool: .claudeCode, payload: ev("UserPromptSubmit", "b"))
        c.inject(tool: .claudeCode, payload: ev("Stop", "b", ["last_assistant_message": "done"]))
        let done = try #require(cards.value.last)
        #expect(done.kind == .done)
        state.showAgentCard(done)
        state.dismissAgentCard(done.id)
        #expect(state.foldedWait?.session.id == "claude:a")
        #expect(state.unfoldWait(stillWaiting: { _ in true }))
        #expect(state.agentCard?.session.id == "claude:a")
    }

    @Test func T148_theFallbackFindsTheOldestStillWaitingSessionButNotOneYouClosed() {
        let (c, _, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "a", id: "t1"), host: ("com.apple.Terminal", nil))
        c.inject(tool: .claudeCode, payload: pre("AskUserQuestion", "b", id: "t2"), host: ("com.apple.Terminal", nil))
        #expect(c.oldestWaitingCard(excluding: [])?.session.id == "claude:a")
        #expect(c.oldestWaitingCard(excluding: ["claude:a"])?.session.id == "claude:b")
        #expect(c.oldestWaitingCard(excluding: ["claude:a", "claude:b"]) == nil)
        let state = IslandState()
        #expect(state.unfoldWait(stillWaiting: { _ in true }, fallback: { c.oldestWaitingCard(excluding: $0) }))
        #expect(state.agentCard?.session.id == "claude:a")
        // Closing it yourself means a hover doesn't bring it back.
        state.dismissAgentCard()
        #expect(state.unfoldWait(stillWaiting: { _ in true }, fallback: { c.oldestWaitingCard(excluding: $0) }))
        #expect(state.agentCard?.session.id == "claude:b")
    }

    // T-148 R-N2: a hover brings the card back only briefly; a click, a full delay.
    @Test func T148_aHoverUnfoldRefoldsSoonAndAClickKeepsItForTheFullDelay() async throws {
        IslandState.foldDelay = 5
        IslandState.hoverRefold = 0.1
        defer { IslandState.foldDelay = 60; IslandState.hoverRefold = 2 }
        let (c, cards, _, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", nil))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        // Fold it by hand through a short delay.
        IslandState.foldDelay = 0.05
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(state.foldedWait != nil)
        IslandState.foldDelay = 5
        #expect(state.unfoldWait(byHover: true, stillWaiting: { _ in true }))
        #expect(state.agentCard != nil)
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(state.agentCard == nil && state.foldedWait != nil)   // folded soon after the hover
        #expect(state.unfoldWait(byHover: false, stillWaiting: { _ in true }))
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(state.agentCard != nil)                               // a click keeps it for the full delay
    }

    // T-148 R-N3: only halts cards get the close button.
    @Test func T148_onlyHaltsCardsAreTheOnesWithTheCloseButton() {
        let (c, cards, _, _, _) = make()
        c.approveFromNotch = { false }
        c.inject(tool: .claudeCode, payload: pre(), host: (nil, nil))
        #expect(cards.value.last?.halts == true)
        c.injectRequest(tool: .claudeCode, payload: perm("Bash", "p"), host: (nil, nil), channel: StubChannel())
        #expect(cards.value.last?.halts == false)
    }

    // T-148 R-N4: the host-quit log line only when something was cleared.
    @Test func T148_noSessionClearedMeansNothingHappens() {
        let (c, _, cleared, _, _) = make()
        c.inject(tool: .claudeCode, payload: pre(), host: ("com.apple.Terminal", 100))
        c.hostQuit(pid: 7, bundle: "x")
        #expect(cleared.value.isEmpty)
    }

    // T-148 R-N6: joiners stay, bidi controls go.
    @Test func T148_aFamilyEmojiAndJoinersSurviveButBidiControlsDoNot() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        let e = AgentHookParser.parse(tool: .claudeCode, pre(input: qInput(1, header: "A\u{200C}B", text: family + "\u{202E}\u{200F}\u{061C}\u{2069}x")))
        guard case .waits(let w)? = e?.kind else { Issue.record("not a wait"); return }
        #expect(w.text == family + "x")
        #expect(w.header == "A\u{200C}B")
    }
}
