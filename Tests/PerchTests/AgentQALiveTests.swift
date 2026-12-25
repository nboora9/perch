import Testing
import Foundation
import AppKit
@testable import Perch

// W-9 QA: live check of AC-3 with the real activation (no stub). Runs only when QA_LIVE=1,
// because it brings Terminal to the front of whatever the person is doing.
@Suite("W-9 QA live", .serialized)
@MainActor
struct AgentQALiveTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QA_LIVE"] == "1"))
    func AC3_openReallyBringsTerminalToTheFront() async throws {
        let c = AgentCenter()
        c.approveFromNotch = { true }
        var cards: [AgentCard] = []
        c.onCard = { cards.append($0) }
        c.isFront = { _, _ in false }
        let payload: [String: Any] = ["hook_event_name": "PreToolUse", "session_id": "qa-live", "cwd": "/tmp/x", "tool_name": "AskUserQuestion",
            "tool_input": ["questions": [["header": "Color", "question": "Red or blue?", "options": [], "multiSelect": false]]]]
        c.inject(tool: .claudeCode, payload: payload, host: ("com.apple.Terminal", nil))
        let card = try #require(cards.first)
        #expect(NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.Terminal")
        c.goThere(card.session)
        var front = ""
        for _ in 0..<40 {
            try await Task.sleep(nanoseconds: 100_000_000)
            front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
            if front == "com.apple.Terminal" { break }
        }
        #expect(front == "com.apple.Terminal")
    }
}
