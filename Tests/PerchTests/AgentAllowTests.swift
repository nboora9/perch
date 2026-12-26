import Testing
import Foundation
@testable import Perch

// W-7 · Allow. Fake agents and stub connections only: no socket, no real agent, no VS Code,
// and settings are read and written in a temp folder, never the real ~/.claude.

/// A hook connection that never touches a socket.
final class StubChannel: AgentReplyChannel {
    var isOpen = true
    var onClose: () -> Void = {}
    private(set) var replies: [String?] = []
    func reply(_ text: String?) { replies.append(text) }
}

private final class LogSink {
    var lines: [String] = []
    init() { AgentLog.tap = { [unowned self] in self.lines.append($0) } }
    deinit { AgentLog.tap = nil }   // never leave a tap behind for another suite
}

extension AgentLogTapTests {
@Suite("AI Agents · Allow", .serialized)
@MainActor
struct AgentAllowTests {
    private let sink = LogSink()


    private func center(front: Bool = false, approve: Bool = true) -> (AgentCenter, activated: Box<[String?]>, cards: Box<[AgentCard]>, gone: Box<[UUID]>) {
        let c = AgentCenter()
        let activated = Box<[String?]>([]), cards = Box<[AgentCard]>([]), gone = Box<[UUID]>([])
        c.approveFromNotch = { approve }
        c.isFront = { _, _ in front }
        c.activateHost = { bundle, _ in activated.value.append(bundle) }
        c.onCard = { cards.value.append($0) }
        c.onApprovalGone = { gone.value.append($0) }
        return (c, activated, cards, gone)
    }

    final class Box<T> { var value: T; init(_ v: T) { value = v } }

    private func request(_ session: String = "s1", tool: String = "Bash", command: String = "rm -rf /secret-command") -> [String: Any] {
        ["hook_event_name": "PermissionRequest", "session_id": session, "cwd": "/Users/x/proj", "tool_name": tool, "tool_input": ["command": command]]
    }
    private func event(_ name: String, _ session: String = "s1", extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = ["hook_event_name": name, "session_id": session, "cwd": "/Users/x/proj"]
        for (k, v) in extra { p[k] = v }
        return p
    }

    // AC-7 (REQ-7)
    @Test(arguments: [AgentTool.claudeCode, .codex], [true, false])
    func AC7_allowAndDenySendTheReplyAndCloseTheCard(tool: AgentTool, allow: Bool) {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        c.injectRequest(tool: tool, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let card = try! #require(cards.value.last)
        #expect(card.kind == .approval)
        #expect(c.cardForm(card) == .answer)
        #expect(c.answer(card.approvalID!, allow: allow) == .sent)
        #expect(ch.replies == [AgentHookConfig.decision(allow: allow, tool: tool)])
        #expect(c.approvals.isEmpty)
        #expect(gone.value == [card.approvalID!])
        #expect(c.ledger.sessions.first?.state == .working)
    }

    // AC-8 (REQ-8)
    @Test func AC8_otherActivityDoesNotCancelAWaitingRequest() {
        let (c, _, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let id = cards.value.last!.approvalID!
        c.inject(tool: .claudeCode, payload: event("PostToolUse", extra: ["tool_name": "Read", "tool_input": ["file_path": "/x/a.swift"]]))
        c.inject(tool: .claudeCode, payload: event("Stop"))
        c.inject(tool: .claudeCode, payload: event("PostToolUse", extra: ["tool_name": "Grep", "tool_input": ["pattern": "x"]]))
        #expect(c.approvals.map(\.id) == [id])
        #expect(c.ledger.sessions.first?.state == .waiting)
        #expect(ch.replies.isEmpty)
        #expect(c.answer(id, allow: true) == .sent)
        #expect(ch.replies.count == 1)
    }

    // AC-8 (REQ-8): a Stop that came while the request was open shows when the request goes away (review F-1)
    @Test func AC8_stopDuringARequestShowsWhenTheConnectionCloses() {
        let (c, _, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        c.inject(tool: .claudeCode, payload: event("Stop", extra: ["last_assistant_message": "All done"]))
        #expect(c.ledger.sessions.first?.state == .waiting)
        ch.isOpen = false
        ch.onClose()
        #expect(c.approvals.isEmpty)
        #expect(c.ledger.sessions.first?.state == .done)
        #expect(cards.value.last?.kind == .done)
    }

    // AC-9 (REQ-9): an expired request leaves the card on the "Waiting for your OK" form (review F-2)
    @Test func AC9_expiredRequestKeepsTheCardAndTheSessionWaiting() {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        var clock = Date()
        c.now = { clock }
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let card = try! #require(cards.value.last)
        clock = clock.addingTimeInterval(AgentCenter.hookTimeout)
        ch.isOpen = false
        ch.onClose()
        #expect(c.approvals.isEmpty)
        #expect(gone.value.isEmpty)   // the card is not closed
        #expect(c.ledger.sessions.first?.state == .waiting)
        if case .goThere = c.cardForm(card) {} else { Issue.record("expected the go-there form") }
    }

    // AC-8 (REQ-8), second half
    @Test func AC8_sessionEndReleasesUnansweredAndTheCardSaysWhereToGo() {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let card = cards.value.last!
        c.inject(tool: .claudeCode, payload: event("SessionEnd"))
        #expect(ch.replies.count == 1 && ch.replies[0] == nil)
        #expect(c.approvals.isEmpty)
        #expect(gone.value.isEmpty)   // the card stays
        #expect(c.cardForm(card) == .goThere(app: "Terminal", canOpen: true))
    }

    @Test func AC8_aNewPromptReleasesAndClosesTheCard() {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let id = cards.value.last!.approvalID!
        c.inject(tool: .claudeCode, payload: event("UserPromptSubmit"))
        #expect(ch.replies.count == 1 && ch.replies[0] == nil)
        #expect(gone.value == [id])
    }

    // AC-9 (REQ-9)
    @Test func AC9_claudeCodeInVSCodeIsNeverAnswerableAndSaysWhereToGo() {
        let (c, activated, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.microsoft.VSCode", nil), channel: ch)
        #expect(ch.replies.count == 1 && ch.replies[0] == nil)   // its own prompt shows at once
        let card = try! #require(cards.value.last)
        #expect(card.kind == .question)
        #expect(c.approvals.isEmpty)
        #expect(c.cardForm(card) == .goThere(app: "Visual Studio Code", canOpen: true))
        #expect(AgentCardView.waitingText("Visual Studio Code") == "Waiting for your OK in Visual Studio Code")
        c.goThere(card.session)
        #expect(activated.value == ["com.microsoft.VSCode"])
    }

    @Test func AC9_aChatAppAndAScriptSayWhereToGo() {
        let (c, activated, cards, _) = center()
        let chat = AgentEvent(tool: .claudeApp, session: "w", cwd: nil, kind: .needsInput("Pick one"))
        let host = (bundle: Optional("com.anthropic.claudefordesktop"), pid: Optional<Int32>.none)
        let session = AgentSession(id: chat.key, tool: .claudeApp, project: "", state: .waiting, since: Date(), hostBundle: host.bundle)
        let chatCard = AgentCard(kind: .question, session: session)
        #expect(c.cardForm(chatCard) == .goThere(app: "Claude", canOpen: true))
        c.goThere(session)
        #expect(activated.value == ["com.anthropic.claudefordesktop"])

        // A script asking for you, run from Terminal.
        c.inject(tool: .script, payload: ["status": "needs", "title": "deploy", "message": "Approve?"], host: ("com.apple.Terminal", nil))
        let s = c.ledger.sessions.first { $0.tool == .script }!
        #expect(c.cardForm(AgentCard(kind: .question, session: s)) == .goThere(app: "Terminal", canOpen: true))
        _ = cards
    }

    @Test func AC9_noAllowWhenFromTheNotchIsOffOrTheHostIsInFront() {
        for (front, approve) in [(true, true), (false, false)] {
            let (c, _, cards, _) = center(front: front, approve: approve)
            let ch = StubChannel()
            c.injectRequest(tool: .codex, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
            #expect(ch.replies.count == 1 && ch.replies[0] == nil)
            #expect(cards.value.last?.kind == .question)
            #expect(!c.canAnswer(approvalID: cards.value.last?.approvalID))
        }
    }

    @Test func AC9_policyReasons() {
        func r(_ t: AgentTool = .claudeCode, host: String? = "com.apple.Terminal", open: Bool = true, approve: Bool = true, front: Bool = false) -> AgentAnswerPolicy.Reason {
            AgentAnswerPolicy.check(tool: t, hostBundle: host, channelOpen: open, approveFromNotch: approve, hostInFront: front)
        }
        #expect(r() == .ok)
        #expect(r(.claudeApp) == .notHooked)
        #expect(r(open: false) == .connectionClosed)
        #expect(r(approve: false) == .approveOff)
        #expect(r(front: true) == .hostInFront)
        #expect(r(host: "com.microsoft.VSCode") == .hostCannotAnswer)
        #expect(r(.codex, host: "com.microsoft.VSCode") == .ok)
    }

    // AC-10 (REQ-10)
    @Test func AC10_allowOnAClosedConnectionSendsNothingAndSwitchesTheCard() {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let card = cards.value.last!
        #expect(c.cardForm(card) == .answer)
        ch.isOpen = false
        #expect(c.answer(card.approvalID!, allow: true) == .couldNotAnswer)
        #expect(ch.replies.isEmpty)
        #expect(c.approvals.isEmpty)
        #expect(gone.value.isEmpty)
        #expect(c.cardForm(card) == .goThere(app: "Terminal", canOpen: true))
        #expect(c.answer(card.approvalID!, allow: true) == .gone)
    }

    // The connection closing on its own withdraws the request and closes the card.
    @Test func AC8_theConnectionClosingWithdrawsTheRequest() {
        let (c, _, cards, gone) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let id = cards.value.last!.approvalID!
        ch.onClose()
        #expect(c.approvals.isEmpty)
        #expect(gone.value == [id])
        #expect(c.ledger.sessions.first?.state == .working)
    }

    // The log never carries the command text.
    @Test func debugLogNeverHoldsTheCommand() {
        let (c, _, _, _) = center()
        c.injectRequest(tool: .claudeCode, payload: request(command: "curl https://example.invalid/TOPSECRET"), host: ("com.microsoft.VSCode", nil), channel: StubChannel())
        #expect(!sink.lines.isEmpty)
        #expect(!sink.lines.joined().contains("TOPSECRET"))
        #expect(sink.lines.joined().contains("hostCannotAnswer"))
    }

    // AC-11 (REQ-11)
    @Test func AC11_aStaleHookFileSaysNeedsReinstallAndReinstallFixesIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-w7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json")
        var root = AgentHookConfig.install(into: [:], tool: .claudeCode, command: "'/x/perch-hook' claude")
        var hooks = root["hooks"] as! [String: Any]
        hooks.removeValue(forKey: "PermissionRequest")
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root).write(to: file)

        let stale = AgentIntegrations.status(.claudeCode, file: file)
        #expect(stale == .needsReinstall)
        #expect(AgentsSettingsPane.statusLine(stale, heard: nil).lowercased().contains("update needed"))
        #expect(AgentsSettingsPane.buttonTitle(stale) == "Reinstall")

        if case .failure = AgentIntegrations.connect(.claudeCode, file: file, command: "'/x/perch-hook' claude") { Issue.record("reinstall failed") }
        let fixed = AgentIntegrations.status(.claudeCode, file: file)
        #expect(fixed == .on)
        #expect(AgentsSettingsPane.statusLine(fixed, heard: nil).hasPrefix("Working"))
    }

    @Test func AC11_noHooksIsOffAndAnOldTimeoutIsStale() throws {
        #expect(AgentHookConfig.installState([:], tool: .claudeCode) == .none)
        var root = AgentHookConfig.install(into: [:], tool: .codex, command: "perch-hook codex")
        #expect(AgentHookConfig.installState(root, tool: .codex) == .current)
        var hooks = root["hooks"] as! [String: Any]
        hooks["PermissionRequest"] = [["hooks": [["type": "command", "command": "perch-hook codex", "timeout": 30]]]]
        root["hooks"] = hooks
        #expect(AgentHookConfig.installState(root, tool: .codex) == .stale)
    }
}
}

// W-9 · log checks that need the shared log tap, so they live in the serialized suite above.
extension AgentLogTapTests.AgentAllowTests {
    private func qEvent(_ name: String, _ extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = ["hook_event_name": name, "session_id": "q1", "cwd": "/Users/x/proj"]
        for (k, v) in extra { p[k] = v }
        return p
    }

    // AC-10 (REQ-10) of W-9
    @Test func W9_AC10_questionTextIsNotLoggedOrKeptAfterItClears() {
        let (c, _, _, _) = center()
        let secret = "ZQX-SECRET-417"
        let input: [String: Any] = ["questions": [["question": secret, "header": "H", "options": [["label": "A"]], "multiSelect": false] as [String: Any]]]
        c.inject(tool: .claudeCode, payload: qEvent("PreToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "t1", "tool_input": input]))
        c.injectRequest(tool: .claudeCode, payload: qEvent("PermissionRequest", ["tool_name": "AskUserQuestion", "tool_input": input]), host: (nil, nil), channel: StubChannel())
        #expect(String(describing: c.ledger).contains(secret))   // while it waits
        c.inject(tool: .claudeCode, payload: qEvent("PostToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "t1", "tool_input": [:] as [String: Any]]))
        #expect(!String(describing: c.ledger).contains(secret))
        #expect(!sink.lines.joined().contains(secret))
        #expect(sink.lines.joined().contains("waits.question"))
    }

    // AC-9 (REQ-9) of W-9: a Codex permission still works and logs no error.
    @Test func W9_AC9_codexPermissionStillAsksWithoutErrors() {
        let (c, _, cards, _) = center()
        c.injectRequest(tool: .codex, payload: request(), host: ("com.apple.Terminal", nil), channel: StubChannel())
        #expect(cards.value.last?.kind == .approval)
        #expect(!sink.lines.joined().lowercased().contains("error"))
    }
}
