import Testing
import Foundation
@testable import Perch

// W-11 · Agent animation energy. Pure helpers and a source guard: nothing is drawn or measured here.

@Suite("AI Agents · animation energy")
struct AgentEnergyTests {
    private static var agentViewsSource: String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = (try? String(contentsOf: root.appendingPathComponent("Sources/Perch/Views/AgentViews.swift"), encoding: .utf8)) ?? ""
        // Comments don't count.
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }
    private func count(_ needle: String) -> Int { Self.agentViewsSource.components(separatedBy: needle).count - 1 }

    // AC-8 (REQ-6): no new timelines, repeating animations, timers or display links.
    @Test func AC8_noNewTimersOrRepeatingAnimations() {
        #expect(!Self.agentViewsSource.isEmpty)
        #expect(count("TimelineView(") <= 4)
        #expect(count("repeatCount") <= 1)
        for banned in ["Timer(", "Timer.publish", "DispatchSource.makeTimerSource", "CADisplayLink", "displayLink(", "repeatForever", "phaseAnimator"] {
            let n = Self.agentViewsSource.components(separatedBy: banned).count - 1
            // "AgentTurnTimer(" contains "Timer(" but is a view, not a timer.
            let own = Self.agentViewsSource.components(separatedBy: "AgentTurnTimer(").count - 1
            #expect(banned == "Timer(" ? n - own == 0 : n == 0, "\(banned) found")
        }
    }

    // AC-9 (REQ-7): the clock stays 1 s for the first minute, then 1 min.
    @Test func AC9_clockScheduleAndText() {
        let since = Date(timeIntervalSince1970: 0)
        let start = since.addingTimeInterval(30)
        let d = Array(AgentElapsedSchedule(since: since).entries(from: start, mode: .normal).prefix(40))
        for i in 1..<31 { #expect(d[i].timeIntervalSince(d[i - 1]) == 1) }
        #expect(d[31].timeIntervalSince(d[30]) == 60)
        #expect(AgentCardView.clockText(kind: .question, since: since, turnStarted: nil, now: since.addingTimeInterval(5)) == "waiting 5 s")
        #expect(AgentCardView.clockText(kind: .approval, since: since, turnStarted: nil, now: since.addingTimeInterval(120)) == "waiting 2 min")
        #expect(AgentCardView.clockText(kind: .done, since: since, turnStarted: since.addingTimeInterval(-120), now: since.addingTimeInterval(500)) == "took 2 min")
        #expect(AgentCardView.clockText(kind: .failed, since: since, turnStarted: nil, now: since) == "")
    }

    // AC-5/AC-6 (REQ-4): the bird notices "thinking" at exactly 12 s, with one redraw.
    @Test func AC5_birdThinkingAtTwelveSeconds() {
        let t = Date(timeIntervalSince1970: 1000)
        var s = AgentSession(id: "a", tool: .claudeApp, project: "", state: .working, since: t)
        #expect(AgentBird.thinkingAfter == 12)
        #expect(AgentBird.thinkingAt(s) == t.addingTimeInterval(12))
        s.stepAt = t.addingTimeInterval(5)
        #expect(AgentBird.thinkingAt(s) == t.addingTimeInterval(17))
        let at = t.addingTimeInterval(17)
        #expect(AgentBird.thinkingEntries(at: at, now: t) == [t, at])
        #expect(AgentBird.thinkingEntries(at: at, now: at.addingTimeInterval(1)) == [at])
        // S-2: judged on the entry's date: the `at` entry flips, the `now` entry does not.
        #expect(AgentBird.isThinking(at: at, date: at))
        #expect(!AgentBird.isThinking(at: at, date: t))
    }

    // AC-5 (REQ-4): the ring is capped at 30 frames a second.
    @Test func AC5_ringFrameRate() {
        #expect(SpinnerNSView.spinFrameRate == 30)
    }
}
