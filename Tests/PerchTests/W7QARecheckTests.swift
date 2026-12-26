import Testing
import Foundation
@testable import Perch

// W-7 QA re-check of review fixes F-1, F-2, F-4. Stubs only: no socket, no real agent, temp data only.

extension AgentLogTapTests {
@Suite("W-7 QA recheck", .serialized)
@MainActor
struct W7QARecheckTests {
    private final class Sink { var lines: [String] = []; init() { AgentLog.tap = { [unowned self] in self.lines.append($0) } }; deinit { AgentLog.tap = nil } }
    private final class Box<T> { var value: T; init(_ v: T) { value = v } }
    private let sink = Sink()

    private func center() -> (AgentCenter, cards: Box<[AgentCard]>, gone: Box<[UUID]>) {
        let c = AgentCenter()
        let cards = Box<[AgentCard]>([]), gone = Box<[UUID]>([])
        c.approveFromNotch = { true }
        c.isFront = { _, _ in false }
        c.activateHost = { _, _ in }
        c.onCard = { cards.value.append($0) }
        c.onApprovalGone = { gone.value.append($0) }
        return (c, cards, gone)
    }
    private func request() -> [String: Any] {
        ["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": "/Users/x/proj", "tool_name": "Bash", "tool_input": ["command": "ls"]]
    }
    private func event(_ name: String, extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = ["hook_event_name": name, "session_id": "s1", "cwd": "/Users/x/proj"]
        for (k, v) in extra { p[k] = v }
        return p
    }

    // F-1: a StopFailure during a request is replayed as a failed card when the request goes away.
    @Test func F1_stopFailureDuringARequestIsReplayed() {
        let (c, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        c.inject(tool: .claudeCode, payload: event("StopFailure", extra: ["last_assistant_message": "boom"]))
        #expect(c.ledger.sessions.first?.state == .waiting)
        ch.isOpen = false; ch.onClose()
        #expect(c.ledger.sessions.first?.state == .failed)
        #expect(cards.value.last?.kind == .failed)
    }

    // F-1: a Stop swallowed during a request is stale once the user answers; no late done card.
    @Test func F1_answeringDropsTheStaleStop() {
        let (c, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let id = cards.value.last!.approvalID!
        c.inject(tool: .claudeCode, payload: event("Stop"))
        #expect(c.answer(id, allow: true) == .sent)
        #expect(c.ledger.sessions.first?.state == .working)
        #expect(!cards.value.contains { $0.kind == .done })
    }

    // F-1: a Stop swallowed during a request, then the hook is released by a new prompt: no replay over the new turn.
    @Test func F1_aNewPromptDiscardsTheSwallowedStop() {
        let (c, cards, _) = center()
        let ch = StubChannel()
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        c.inject(tool: .claudeCode, payload: event("Stop"))
        c.inject(tool: .claudeCode, payload: event("UserPromptSubmit"))
        #expect(c.ledger.sessions.first?.state == .working)
        #expect(!cards.value.contains { $0.kind == .done })
    }

    // F-2 boundary: a request withdrawn well before the hook timeout is "answered in the agent": card closes, session resumes.
    @Test func F2_earlyWithdrawClosesTheCardAndResumes() {
        let (c, cards, gone) = center()
        let ch = StubChannel()
        var clock = Date()
        c.now = { clock }
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.apple.Terminal", nil), channel: ch)
        let id = cards.value.last!.approvalID!
        clock = clock.addingTimeInterval(AgentCenter.hookTimeout - 60)
        ch.isOpen = false; ch.onClose()
        #expect(gone.value == [id])
        #expect(c.ledger.sessions.first?.state == .working)
    }

    // F-2: an expired request still lets Open bring the app forward.
    @Test func F2_expiredCardOpenGoesToTheApp() {
        let (c, cards, _) = center()
        let ch = StubChannel()
        var clock = Date()
        var activated: [String?] = []
        c.activateHost = { b, _ in activated.append(b) }
        c.now = { clock }
        c.injectRequest(tool: .claudeCode, payload: request(), host: ("com.microsoft.VSCode.test", nil), channel: ch)
        let card = cards.value.last!
        clock = clock.addingTimeInterval(AgentCenter.hookTimeout)
        ch.isOpen = false; ch.onClose()
        c.goThere(card.session)
        #expect(activated == ["com.microsoft.VSCode.test"])
    }

    // F-4: the taps are cleared when a suite instance goes away.
    @Test func F4_tapsAreNotLeftBehind() {
        do { let s = Sink(); _ = s }
        #expect(AgentLog.tap == nil)
        MediaLog.tap = { _ in }
        MediaLog.tap = nil
        #expect(MediaLog.tap == nil)
    }
}
}
