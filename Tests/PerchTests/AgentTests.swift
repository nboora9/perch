import Testing
import Foundation
@testable import Perch

@Suite("AI Agents · hook events")
struct AgentHookParserTests {
    @Test func claudeCodeStopIsDoneWithItsLastWords() {
        let e = AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "Stop", "session_id": "s1", "cwd": "/Users/x/perch",
                                                         "last_assistant_message": "Fixed the cover.\nMore detail"])
        #expect(e?.kind == .finished("Fixed the cover.\nMore detail"))
        #expect(e?.key == "claude:s1")
        #expect(AgentHookParser.project(e?.cwd) == "perch")
    }

    @Test func aSubagentStoppingIsNotTheTurnEnding() {
        #expect(AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "Stop", "session_id": "s", "agent_id": "a1"]) == nil)
        #expect(AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "SubagentStop", "session_id": "s"]) == nil)
    }

    @Test func permissionRequestShowsTheExactCommand() {
        let e = AgentHookParser.parse(tool: .codex, ["hook_event_name": "PermissionRequest", "session_id": "t",
                                                    "tool_name": "Bash", "tool_input": ["command": "swift test  --filter\nX"]])
        #expect(e?.kind == .needsApproval(action: "Bash", detail: "swift test --filter X"))
    }

    @Test func onlyWaitsFromNotificationsCount() {
        let ask = AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "Notification", "session_id": "s",
                                                           "notification_type": "elicitation_dialog", "message": "Pick one"])
        #expect(ask?.kind == .waits(AgentWait(kind: .input, text: "Pick one")))
        // Sign-ins and the like aren't about the work.
        for type in ["auth_success", "agent_completed", "quota"] {
            #expect(AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "Notification", "session_id": "s", "notification_type": type]) == nil)
        }
    }

    @Test func notifyFromAScript() {
        let done = AgentHookParser.parse(tool: .script, AgentHookClient.notifyPayload(["Build", "finished"])!)
        // W-13: a script's finished is a result notice now.
        #expect(done?.kind == .notice(AgentNotice(kind: .success, title: nil, text: "Build finished", pending: false)))
        let failed = AgentHookParser.parse(tool: .script, AgentHookClient.notifyPayload(["--failed", "--title", "Deploy", "It broke"])!)
        #expect(failed?.kind == .notice(AgentNotice(kind: .failed, title: "Deploy", text: "It broke", pending: false)) && failed?.session == "Deploy")
        #expect(AgentHookParser.parse(tool: .script, AgentHookClient.notifyPayload([])!) == nil)
    }

    @Test func aSummaryIsTheFirstRealLineWithoutMarkdown() {
        #expect(AgentHookParser.summary("## **Done**\nrest") == "Done")
        #expect(AgentHookParser.summary("```swift\ncode\n```\nIt works now.") == "It works now.")
        #expect(AgentHookParser.summary("```swift\ncode\n```") == "code")
        #expect(AgentHookParser.summary(String(repeating: "a", count: 300))!.count == 140)
        #expect(AgentHookParser.summary("  \n ") == nil)
    }

    @Test func durationsReadNaturally() {
        #expect(agentDuration(40) == "40 s")
        #expect(agentDuration(660) == "11 min")
        #expect(agentDuration(3900) == "1 h 5 min")
        #expect(agentDuration(7200) == "2 h")
    }

    @Test func chatAppStopButtons() {
        #expect(ChatAppWatch.isStopLabel("Stop response"))
        #expect(ChatAppWatch.isStopLabel("Stop generating"))
        #expect(ChatAppWatch.isStopLabel("Stop"))
        #expect(!ChatAppWatch.isStopLabel("Stop sharing"))
        #expect(!ChatAppWatch.isStopLabel("Stopwatch"))
    }
}

@Suite("AI Agents · sessions")
struct AgentLedgerTests {
    private func e(_ kind: AgentEvent.Kind, _ session: String = "s") -> AgentEvent {
        AgentEvent(tool: .claudeCode, session: session, cwd: "/p/perch", kind: kind)
    }

    @Test func aTurnGoesWorkingWaitingWorkingDone() {
        var l = AgentLedger()
        let t0 = Date()
        l.apply(e(.started), at: t0)
        #expect(l.working == 1)
        l.apply(e(.needsApproval(action: "Bash", detail: "ls")), at: t0.addingTimeInterval(5))
        #expect(l.waiting == 1 && l.working == 0)
        l.resume("claude:s")
        #expect(l.working == 1)
        let done = l.apply(e(.finished("All good")), at: t0.addingTimeInterval(660))
        #expect(done?.state == .done && done?.line == "All good")
        #expect(done?.turnStarted == t0)
        #expect(l.unseenDone == 1)
        l.markSeen()
        #expect(l.unseenDone == 0)
    }

    @Test func aLateToolEventNeverReopensAFinishedTurn() {
        var l = AgentLedger()
        l.apply(e(.started))
        l.apply(e(.finished(nil)))
        l.apply(e(.resumed))
        #expect(l.sessions.first?.state == .done)
    }

    @Test func endingKeepsResultsButDropsUnfinishedWork() {
        var l = AgentLedger()
        l.apply(e(.started, "a"))
        l.apply(e(.started, "b")); l.apply(e(.finished("x"), "b"))
        l.apply(e(.ended, "a")); l.apply(e(.ended, "b"))
        #expect(l.sessions.map(\.id) == ["claude:b"])
    }

    @Test func oldResultsDropOffWorkStays() {
        var l = AgentLedger()
        let t0 = Date()
        l.apply(e(.started, "w"), at: t0)
        l.apply(e(.finished(nil), "d"), at: t0)
        l.prune(t0.addingTimeInterval(AgentLedger.keepFinished + 1))
        #expect(l.sessions.map(\.id) == ["claude:w"])
    }

    @Test func waitingComesFirst() {
        var l = AgentLedger()
        l.apply(e(.finished(nil), "d"))
        l.apply(e(.started, "w"))
        l.apply(e(.needsInput("?"), "q"))
        #expect(l.ordered.map(\.id) == ["claude:q", "claude:w", "claude:d"])
    }
}

@Suite("AI Agents · connecting tools")
struct AgentHookConfigTests {
    /// Shaped like a real settings.json with someone's own hook in it.
    private let mine: [String: Any] = [
        "model": "opus",
        "hooks": ["SessionStart": [["hooks": [["type": "command", "command": "bash ~/.claude/hooks/session-context.sh", "timeout": 5]]]],
                  "Stop": [["hooks": [["type": "command", "command": "say done"]]]]],
    ]

    @Test func connectAddsPerchAndKeepsEverythingElse() {
        let on = AgentHookConfig.install(into: mine, tool: .claudeCode, command: "'/x/perch-hook' claude")
        #expect(AgentHookConfig.isInstalled(on, tool: .claudeCode))
        #expect(on["model"] as? String == "opus")
        let hooks = on["hooks"] as! [String: Any]
        #expect((hooks["SessionStart"] as! [Any]).count == 1)
        #expect((hooks["Stop"] as! [Any]).count == 2)   // yours, then Perch's
        let off = AgentHookConfig.remove(from: on)
        #expect(NSDictionary(dictionary: off).isEqual(to: mine))
    }

    @Test func connectingTwiceAddsOnce() {
        let once = AgentHookConfig.install(into: [:], tool: .codex, command: "perch-hook codex")
        let twice = AgentHookConfig.install(into: once, tool: .codex, command: "perch-hook codex")
        #expect(NSDictionary(dictionary: once).isEqual(to: twice))
        #expect(AgentHookConfig.remove(from: twice).isEmpty)
    }

    @Test func approvalWaitsLongerThanOtherEvents() {
        let on = AgentHookConfig.install(into: [:], tool: .claudeCode, command: "perch-hook claude")
        let hooks = on["hooks"] as! [String: Any]
        func handler(_ event: String) -> [String: Any] {
            (((hooks[event] as! [Any])[0] as! [String: Any])["hooks"] as! [Any])[0] as! [String: Any]
        }
        #expect(handler("PermissionRequest")["timeout"] as? Int == 600)
        #expect(handler("Stop")["timeout"] as? Int == 5)
        #expect(handler("PostToolUse")["async"] as? Bool == true)
    }

    @Test func answersAreWhatTheToolsExpect() throws {
        let allow = try #require(AgentHookConfig.decision(allow: true, tool: .claudeCode))
        let json = try JSONSerialization.jsonObject(with: Data(allow.utf8)) as! [String: Any]
        let out = json["hookSpecificOutput"] as! [String: Any]
        #expect(out["hookEventName"] as? String == "PermissionRequest")
        #expect((out["decision"] as! [String: Any])["behavior"] as? String == "allow")
        let deny = try #require(AgentHookConfig.decision(allow: false, tool: .codex))
        #expect(deny.contains("\"deny\"") && deny.contains("message"))
        // No answer: the tool's own prompt asks.
        #expect(AgentHookConfig.decision(allow: nil, tool: .codex) == nil)
    }

    @Test func connectingAFileKeepsACopyAndLeavesBadJSONAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-agents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json")
        let original = try JSONSerialization.data(withJSONObject: mine)
        try original.write(to: file)

        #expect(AgentIntegrations.status(.claudeCode, file: file) == .off)
        #expect((try? AgentIntegrations.connect(.claudeCode, file: file, command: "perch-hook claude").get()) != nil)
        #expect(AgentIntegrations.status(.claudeCode, file: file) == .on)
        #expect(try Data(contentsOf: file.appendingPathExtension("before-perch")) == original)
        AgentIntegrations.disconnect(.claudeCode, file: file)
        let back = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        #expect(NSDictionary(dictionary: back).isEqual(to: mine))

        try Data("{ not json".utf8).write(to: file)
        #expect(AgentIntegrations.status(.claudeCode, file: file) == .unreadable)
        if case .failure(let f) = AgentIntegrations.connect(.claudeCode, file: file, command: "x") { #expect(f == .unreadable) }
        else { Issue.record("wrote over a file it couldn't read") }
        #expect(String(data: try Data(contentsOf: file), encoding: .utf8) == "{ not json")
    }
}

@Suite("AI Agents · sharing the island")
struct AgentIslandTests {
    private let music = CanvasGeometry.defaultResting()   // artwork | play/pause

    @Test func agentsJoinMusicInsteadOfReplacingIt() {
        let prefs = Preferences.shared, state = IslandState()
        state.hasPhysicalNotch = true
        let live = LiveContext(showMusic: true, hasAgents: true)
        let shown = state.restingShown(prefs: prefs, live: live, resting: music)
        #expect(!state.agentsTakeOver(prefs: prefs, live: live, resting: music))
        // The ring beside the album art; the room on the other side gets previous · play · next.
        func x(_ p: Part) -> CGFloat? { shown.first { $0.item == .part(p) }?.x }
        let art = x(.artwork)!, ring = x(.agents)!, prev = x(.previous)!, play = x(.playPause)!, next = x(.next)!
        #expect(shown.count == 5)
        #expect(art < 0 && ring < art)                 // left wing: ring outermost, then the art
        #expect(0 < prev && prev < play && play < next) // right wing, left to right
        // Nothing overlaps, and the two wings end level with each other.
        let frames = shown.map { $0.frame(customs: []) }
        for i in frames.indices { for j in frames.indices where i < j { #expect(!frames[i].intersects(frames[j])) } }
        let left = frames.map { -$0.minX }.max()!, right = frames.map { $0.maxX }.max()!
        #expect(abs(left - right) < 1)
        // The art sits midway between the camera and the ring.
        let notch = state.notchSize, artF = shown.first { $0.item == .part(.artwork) }!.frame(customs: [])
        let ringF = shown.first { $0.item == .part(.agents) }!.frame(customs: [])
        let towardCamera = -notch.width / 2 - CanvasGeometry.cameraClearance - artF.maxX
        let towardRing = artF.minX - ringF.maxX
        #expect(abs(towardCamera - towardRing) < 1.5)
        // The art and play button keep who they are, so they don't re-animate.
        #expect(shown.first { $0.item == .part(.artwork) }?.id == music.placements.first { $0.item == .part(.artwork) }?.id)
    }

    @Test func agentsAloneTakeTheWholeIsland() {
        let prefs = Preferences.shared, state = IslandState()
        let live = LiveContext(showMusic: false, hasAgents: true)
        #expect(state.restingShown(prefs: prefs, live: live, resting: music).isEmpty)
        if ActivityCenter.shared.top == nil { #expect(state.agentsTakeOver(prefs: prefs, live: live, resting: music)) }
        // Nothing going on: nothing extra.
        #expect(state.restingShown(prefs: prefs, live: LiveContext(showMusic: true, hasAgents: false), resting: music).count == 2)
    }

    @Test func aBadgeYouPlacedYourselfIsntDoubled() {
        var mine = music
        mine.placements += CanvasGeometry.balanced(left: [], right: [.part(.agents)])
        let state = IslandState()
        let shown = state.restingShown(prefs: .shared, live: LiveContext(showMusic: true, hasAgents: true), resting: mine)
        #expect(shown.filter { $0.item == .part(.agents) }.count == 1)
        #expect(!shown.contains { $0.item == .part(.next) })   // your own arrangement is left alone
    }

    @Test func theAgentsPageAndPartAreInTheEditor() {
        #expect(Tile.builtIns.contains(.agents))
        #expect(Tile(token: "agents") == .agents)
        #expect(Feature.agents.pageTile == .agents)
        #expect(Feature.owning(.part(.agents)) == .agents)
        #expect(Part(token: "part:agents") == .agents)
    }
}

@Suite("Agent steps on the island")
struct AgentStepTests {
    private func ev(_ kind: AgentEvent.Kind, step: String? = nil) -> AgentEvent {
        var e = AgentEvent(tool: .claudeCode, session: "s", cwd: "/tmp/proj", kind: kind)
        e.step = step
        return e
    }

    @Test func stepsAreCountedAndTheLastOneKept() {
        var l = AgentLedger()
        l.apply(ev(.started))
        l.apply(ev(.resumed, step: "Read"))
        l.apply(ev(.resumed, step: "Edit"))
        #expect(l.sessions.first?.step == "Edit")
        #expect(l.sessions.first?.steps == 2)
        #expect(l.sessions.first?.state == .working)
        l.apply(ev(.started))
        #expect(l.sessions.first?.steps == 0 && l.sessions.first?.step == nil)
    }

    @Test func aStepNeverBringsBackAGoneSession() {
        var l = AgentLedger()
        l.apply(ev(.resumed, step: "Bash"))
        #expect(l.sessions.isEmpty)
    }

    @Test func theParserKeepsTheToolName() {
        let e = AgentHookParser.parse(tool: .claudeCode, ["hook_event_name": "PostToolUse", "session_id": "x", "tool_name": "Grep"])
        #expect(e?.step == "Grep")
        #expect(AgentStep.describe("Grep").symbol == "magnifyingglass")
        #expect(AgentStep.describe("mcp__github__search").word == "Using a connector")
        #expect(AgentCompactView.clock(252) == "4:12")
        #expect(AgentCompactView.clock(3753) == "1:02:33")
    }
}

@Suite("Agent right wing")
struct AgentWingTests {
    @Test func stepsLeaveATrailAndABrief() {
        var l = AgentLedger()
        func ev(_ k: AgentEvent.Kind, _ step: String? = nil, _ detail: String? = nil) -> AgentEvent {
            var e = AgentEvent(tool: .claudeCode, session: "s", cwd: nil, kind: k); e.step = step; e.stepDetail = detail; return e
        }
        l.apply(ev(.started))
        for t in ["Read", "Grep", "Edit", "Edit", "Bash", "Read", "Edit"] { l.apply(ev(.resumed, t, "x")) }
        #expect(l.sessions[0].trail == ["Grep", "Edit", "Edit", "Bash", "Read", "Edit"])
        #expect(l.sessions[0].stepDetail == "x")
    }

    @Test func briefSaysWhatAStepWorkedOn() {
        #expect(AgentStep.brief(["file_path": "/Users/me/Perch/Sources/Layout.swift"]) == "Layout.swift")
        #expect(AgentStep.brief(["command": "swift   test --filter Agent"]) == "swift test --filter")
        #expect(AgentStep.brief(["pattern": "agentsBadge"]) == "\u{201C}agentsBadge\u{201D}")
        #expect(AgentStep.brief(["url": "https://www.example.com/a"]) == "example.com")
        #expect(AgentStep.brief(nil) == nil)
    }

    @Test func everyStyleHasAWing() {
        for s in AgentWingStyle.allCases { #expect(AgentStyle.takeoverWing(s) >= 40) }
    }
}
