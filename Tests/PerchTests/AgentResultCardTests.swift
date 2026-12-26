import Testing
import Foundation
@testable import Perch

// W-13 · Agent results on the island: the card, the island and the show rules
// (REQ-3, 4, 5, 9, 17). Fake agents only: no socket, no real agent.

private final class CBox<T> { var value: T; init(_ v: T) { value = v } }

@Suite("AI Agents · result card", .serialized)
@MainActor
struct AgentResultCardTests {
    private func make() -> (c: AgentCenter, cards: CBox<[AgentCard]>, cleared: CBox<[String]>, opened: CBox<[String?]>) {
        let c = AgentCenter()
        let cards = CBox<[AgentCard]>([]), cleared = CBox<[String]>([]), opened = CBox<[String?]>([])
        c.isFront = { _, _ in false }
        c.activateHost = { b, _ in opened.value.append(b) }
        c.onCard = { cards.value.append($0) }
        c.onDecisionCleared = { cleared.value.append($0) }
        return (c, cards, cleared, opened)
    }
    private func ctx(_ edit: (inout AgentCardGate.Context) -> Void = { _ in }) -> AgentCardGate.Context {
        var c = AgentCardGate.Context(agentsOn: true, showDone: true, resultsOn: true, important: true, watched: false,
                                      editing: false, focus: false, call: false, quiet: false, panelOpen: false)
        edit(&c)
        return c
    }
    private func card(_ k: AgentNotice.Kind, pending: Bool = false) -> AgentCard {
        let s = AgentSession(id: "script:t", tool: .script, project: "", state: .done, since: Date())
        var s2 = s
        s2.notice = AgentNotice(kind: k, title: nil, text: nil, pending: pending)
        return AgentCard(kind: .result(k), session: s2)
    }

    // AC-3: type, symbol, colour and headline per type; one line.
    @Test func test_AC3_wordsPerType() {
        let n = { (k: AgentNotice.Kind, t: String?, x: String?) in AgentNotice(kind: k, title: t, text: x, pending: false) }
        let a = AgentCardView.resultWords(n(.success, "Perch team", "Ready"), project: "P", tool: "Script", app: "Terminal", canOpen: true)
        #expect(a.headline == "Done · Perch team" && a.line == "Ready" && a.place == nil)
        let b = AgentCardView.resultWords(n(.failed, nil, "Tests failed"), project: "P", tool: "Script", app: "Terminal", canOpen: true)
        #expect(b.headline == "Failed · P")
        let c = AgentCardView.resultWords(n(.needsDecision, nil, nil), project: "", tool: "Script", app: "Terminal", canOpen: true)
        #expect(c.headline == "Needs your decision · Script" && c.line == "A decision is needed")
        #expect(AgentCardView.resultSymbol(.success) == "checkmark.circle.fill")
        #expect(AgentCardView.resultSymbol(.failed) == "xmark.octagon.fill")
        #expect(AgentCardView.resultSymbol(.needsDecision) == "arrow.triangle.branch")
        #expect(AgentCardView.resultTint(.success) == AgentStyle.done)
        #expect(AgentCardView.resultTint(.failed) == AgentStyle.failed)
        #expect(AgentCardView.resultTint(.needsDecision) == AgentStyle.waiting)
        // The cleaned text is already one line of at most 140.
        let long = String(repeating: "a", count: 300)
        #expect(AgentNotice.textLimit == 140 && long.count > AgentNotice.textLimit)
    }

    // AC-4: Open when the app is known; "Check your terminal" when not; never Allow/Deny.
    @Test func test_AC4_openOrCheckYourTerminal() {
        let (c, cards, _, opened) = make()
        c.inject(tool: .script, payload: ["status": "success", "message": "ok"], host: ("com.apple.Terminal", 5))
        let known = cards.value[0]
        #expect(c.cardForm(known) == .goThere(app: "Terminal", canOpen: true))
        c.goThere(known.session)
        #expect(opened.value.count == 1)
        let (c2, cards2, _, _) = make()
        c2.inject(tool: .script, payload: ["status": "failed", "message": "bad"], host: (nil, nil))
        if case .goThere(_, let canOpen) = c2.cardForm(cards2.value[0]) { #expect(!canOpen) } else { Issue.record("answer form") }
        let words = AgentCardView.resultWords(AgentNotice(kind: .failed, title: nil, text: "bad", pending: false),
                                              project: "", tool: "Script", app: "", canOpen: false)
        #expect(words.place == "Check your terminal" && words.spoken.hasSuffix("Check your terminal."))
        for k in [AgentNotice.Kind.success, .failed, .needsDecision] {
            #expect(c.cardForm(card(k, pending: true)) != .answer)
        }
    }

    // AC-5: a needs-decision card folds, comes back, and is put away by Open or close only.
    @Test func test_AC5_decisionFoldsAndUnfolds() async throws {
        IslandState.foldDelay = 0.15
        defer { IslandState.foldDelay = 60 }
        let (c, cards, cleared, _) = make()
        c.inject(tool: .script, payload: ["status": "needs-decision", "message": "pick"], host: ("com.apple.Terminal", 5))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.agentCard == nil && state.foldedWait != nil)
        #expect(c.waiting == 1)
        #expect(state.unfoldWait(stillWaiting: { id in c.ledger.sessions.contains { $0.id == id && $0.isHalted } }))
        #expect(state.agentCard != nil)
        // Put away: the island drops it, the center reports it once.
        c.putAwayNotice(cards.value[0].session.id)
        #expect(cleared.value == [cards.value[0].session.id])
        state.dismissDecisionCard(session: cards.value[0].session.id)
        #expect(state.agentCard == nil && state.foldedWait == nil)
        #expect(c.waiting == 0)
    }

    @Test func test_AC5_dismissDecisionLeavesOtherCardsAndSessions() {
        let (c, cards, _, _) = make()
        c.inject(tool: .script, payload: ["status": "needs-decision", "title": "A", "message": "x"], host: ("com.apple.Terminal", 5))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        state.dismissDecisionCard(session: "script:other")
        #expect(state.agentCard != nil)
        state.dismissAgentCard(session: cards.value[0].session.id)   // a wait clearing never takes it
        #expect(state.agentCard != nil)
        state.dismissDecisionCard(session: cards.value[0].session.id)
        #expect(state.agentCard == nil)
    }

    // AC-9 / AC-17: the show rules.
    @Test func test_AC9_hidingReasonsForEveryType() {
        for k in [AgentNotice.Kind.success, .failed, .needsDecision] {
            let cd = card(k, pending: k == .needsDecision)
            #expect(AgentCardGate.decide(cd, ctx { $0.watched = true }) == .hide("app-in-front"))
            #expect(AgentCardGate.decide(cd, ctx { $0.focus = true }) == .hide("focus"))
            #expect(AgentCardGate.decide(cd, ctx { $0.call = true }) == .hide("call"))
            #expect(AgentCardGate.decide(cd, ctx { $0.panelOpen = true }) == .line)
        }
    }

    @Test func test_AC17_importantBypassOnlyForFailedAndDecision() {
        let off = ctx { $0.important = false }
        #expect(AgentCardGate.decide(card(.success), off) == .hide("not-important"))
        #expect(AgentCardGate.decide(card(.failed), off) == .show)
        #expect(AgentCardGate.decide(card(.needsDecision, pending: true), off) == .show)
        #expect(AgentCardGate.decide(card(.success), ctx()) == .show)
        // Focus still wins over the bypass.
        #expect(AgentCardGate.decide(card(.failed), ctx { $0.important = false; $0.focus = true }) == .hide("focus"))
    }

    // AC-9: the log word is fixed, never text.
    @Test func test_AC9_logWordIsFixed() {
        #expect(AgentCardGate.word(.result(.needsDecision)) == "result.needs-decision")
        #expect(AgentCardGate.word(.result(.failed)) == "result.failed")
    }

    // AC-3: the card has room for headline, line and place.
    @Test func test_AC3_resultCardsSizeLikeAQuestion() {
        let notch = CGSize(width: 200, height: 32)
        #expect(AgentStyle.cardSize(.result(.success), notch: notch) == AgentStyle.cardSize(.question, notch: notch))
    }

    // AC-5: clearing a question wait never drops a folded needs-decision card of the same session.
    @Test func test_AC5_questionClearKeepsFoldedDecision() async throws {
        IslandState.foldDelay = 0.15
        defer { IslandState.foldDelay = 60 }
        let (c, cards, _, _) = make()
        c.inject(tool: .script, payload: ["status": "needs-decision", "message": "pick"], host: ("com.apple.Terminal", 5))
        let state = IslandState()
        state.showAgentCard(cards.value[0])
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(state.foldedWait?.kind == .result(.needsDecision))
        state.dismissAgentCard(session: cards.value[0].session.id)
        #expect(state.foldedWait?.kind == .result(.needsDecision))
    }

    // AC-5: clearing a question doesn't wipe the "closed" mark of a closed decision of the same session (N-5).
    @Test func test_AC5_closedMarkIsPerKind() {
        let (c, cards, _, _) = make()
        c.inject(tool: .script, payload: ["status": "needs-decision", "message": "pick"], host: ("com.apple.Terminal", 5))
        let state = IslandState()
        let card = cards.value[0]
        state.showAgentCard(card)
        state.dismissAgentCard(card.id)                       // the user closes the decision
        #expect(state.closedWaitSessions == [card.session.id])
        state.dismissAgentCard(session: card.session.id)      // the same session's question clears
        #expect(state.closedWaitSessions == [card.session.id])
        state.dismissDecisionCard(session: card.session.id)   // the decision itself ends
        #expect(state.closedWaitSessions.isEmpty)
    }
}
