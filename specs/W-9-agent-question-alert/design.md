# W-9 Agent question alert: design

Spec: `spec.md` (approved 60dddc92e04b3afe), `decisions.md`. Base: main at b3a464f.
Points marked **[LIVE-n]** depend on the live event table T-123 is writing (`live-check.md`); they are designed from the Claude Code hook docs and listed at the end for the lead to confirm.

## Approach

One new idea: a **wait** is a typed thing on a session (`AgentWait`: question, plan, input, permission, idle), not just a line of text. Every event that means "halted until you act" becomes `AgentEvent.Kind.waits(AgentWait)`; the ledger keeps at most one wait per session, merges repeats into it, and clears it on the session's own resume / prompt / stop / end events. The center shows one card when a wait appears (or is replaced by a more specific one) and takes the card down when it clears. Cards for waits always say where to answer and offer Open; Allow/Deny stay only on real permission requests Perch can answer, exactly as today.

Hook side: one new Claude Code entry, `PreToolUse` with matcher `AskUserQuestion|ExitPlanMode`, async, timeout 5 s. The existing `Notification` entry starts acting on `permission_prompt`, `idle_prompt` and `elicitation_url_dialog` too. A `PermissionRequest` naming AskUserQuestion or ExitPlanMode is turned into a question/plan wait and answered with nothing, both in Perch and, as a second guard, in the hook client itself (it does not even wait for a reply). Codex hook list is unchanged.

Existing users: the hook table changes, so `installState` reports `.stale`, Settings and the Agents tile already show "Needs reinstall" with a Reinstall button; Reinstall runs the existing idempotent install (remove all Perch entries, add the current set). Nothing is written to anyone's settings without that click.

No timers, no polling for detection. The existing card auto-dismiss timers are not used for wait cards (they stay until the wait clears), and the waiting clock on the card is slowed to once a minute after the first minute (AC-11).

## Files to change

| File | What | REQ |
|---|---|---|
| `Sources/Perch/Services/AgentModel.swift` | `AgentWait` type; `AgentEvent.Kind.waits(AgentWait)`; `AgentEvent.toolUseID`, `.subagent`; parser mapping (table below); `AgentSession.wait`; ledger wait merge/clear + `WaitChange` result + answered-id guard; `AgentHookConfig.events` gains `matcher`, PreToolUse entry; `install` writes matcher; `installState` compares matcher; `AgentHookConfig.isQuestionTool(_:)` | 1, 2, 4, 6, 7, 8, 9, 10, 12, 13, 15 |
| `Sources/Perch/Services/AgentLink.swift` | `AgentHookClient.shouldWait(_ payload:) -> Bool` (pure, tested): true only for PermissionRequest whose tool is not AskUserQuestion/ExitPlanMode; `run` uses it | 12, 15 |
| `Sources/Perch/Services/AgentCenter.swift` | `handle`: `.waits` replies `nil` at once and goes through `apply`; `apply` announces a `.question` card on `WaitChange.shown`, calls new `onWaitCleared(sessionKey)` on `.cleared`; `name(kind)` gets `waits.<kind>`; log lines carry fixed words only (event, wait kind, source, host) | 1, 4, 5, 6, 7, 8, 9, 10, 15 |
| `Sources/Perch/IslandState.swift` | `showAgentCard`: a `.question` card whose session has a wait stays (no auto-dismiss, like `.approval`); new `dismissAgentCard(session:)` that closes a `.question` card for that session | 8, 10, 11 |
| `Sources/Perch/NotchController.swift` | wire `center.onWaitCleared` to `dismissAgentCard(session:)` on every island; `showAgentCard` logs why a card was not shown (`card suppressed reason=watched/focus/call/notImportant/editing`), fixed words only | 8, 14 |
| `Sources/Perch/Views/AgentViews.swift` | `AgentCardView`: wording per wait kind from the live session only (no fallback to the card's snapshot text), header chip + question text + "Answer in <app>" + "+N more", Open only; VoiceOver label; `AgentStyle.cardSize` taller for `.question`; elapsed clock via `AgentElapsedSchedule` (1 s for the first minute, then 60 s) in card and row; `AgentRow.rowLine` uses the wait wording | 2, 3, 4, 6, 7, 10, 11 |
| `Sources/Perch/Views/AgentsSettings.swift` | `.needsReinstall` status line reworded to not mention Allow only: "Needs reinstall · some alerts won't show until it's reinstalled" | 13 |
| `Sources/Perch/Services/AgentIntegrations.swift` | no change (connect/disconnect already generic) | 13 |
| `Sources/Perch/Services/AgentLog.swift` | no change (already fixed-words, debug only) | 10 |
| `Tests/PerchTests/AgentTests.swift` | update `onlyQuestionsFromNotificationsCount` (permission_prompt and idle_prompt now produce waits; elicitation_dialog gives `.waits(.input)`), `waitingComesFirst` if `needsInput` changes | 6, 7 |
| `Tests/PerchTests/AgentQuestionModelTests.swift` (new) | parser, ledger, hook config, client `shouldWait` | see test plan |
| `Tests/PerchTests/AgentQuestionCenterTests.swift` (new) | center + cards with `StubChannel`, log tap | see test plan |
| `Tests/PerchTests/AgentQuestionViewTests.swift` (new) | static wording functions, card size, schedule | see test plan |

## Interfaces / types / data flow

### Types (AgentModel.swift)

```swift
struct AgentWait: Equatable {
    enum Kind: Equatable { case question, plan, input, permission, idle }
    var kind: Kind
    var header: String? = nil     // question header, clean()ed, max 40 chars
    var text: String? = nil       // question text or Claude's message, clean()ed, max 200 chars
    var more: Int = 0             // questions after the first
    var toolUseID: String? = nil
    /// Specificity, for merging: question/plan 3, input 2, permission 1, idle 0.
    var rank: Int
}
// AgentEvent.Kind gains:   case waits(AgentWait)
// AgentEvent gains:        var toolUseID: String? = nil;  var subagent = false   // agent_id present
// AgentSession gains:      var wait: AgentWait?   // non-nil only while state == .waiting
// AgentLedger gains:
enum WaitChange: Equatable { case none, shown, cleared }
mutating func applyReporting(_ e: AgentEvent, at: Date, host:, holdWaiting:) -> (session: AgentSession?, change: WaitChange)
// existing apply(...) stays as a wrapper returning .session, so current tests keep compiling.
private var answered: [String: [String]]   // session key -> last 8 cleared tool_use_ids (ids only, no text)
// AgentHookConfig:
static func events(for:) -> [(name: String, timeout: Int?, async: Bool, matcher: String?)]
static let questionTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
```

`.needsInput(String)` stays for `perch notify --needs` and the chat apps; the ledger treats it as `.waits(AgentWait(kind: .input, text:))`. Claude Code notifications produce `.waits` directly.

The plan text (`ExitPlanMode.tool_input.plan`) and the question options are never read into Perch's model. Only header, first question text and the count.

### Hook table (Claude Code)

| Event | timeout | async | matcher | Change |
|---|---|---|---|---|
| UserPromptSubmit | 5 | no | - | same |
| PermissionRequest | 600 | no | - | same entry; client no longer waits when tool is AskUserQuestion/ExitPlanMode |
| **PreToolUse** | **5** | **yes** | **`AskUserQuestion\|ExitPlanMode`** | new [LIVE-1, LIVE-11] |
| PostToolUse | 5 | yes | - | same |
| Notification | 5 | no | - | same entry; more types acted on |
| Stop, StopFailure | 5 | no | - | same |
| SessionEnd | 2 | no | - | same |

Codex: unchanged (`UserPromptSubmit, PermissionRequest, Stop, SessionEnd`).

`install` writes `{"matcher": m, "hooks": [handler]}` when `matcher != nil`. `installState` treats a Perch handler as current only if timeout, async and its group's matcher all match; a missing PreToolUse entry or one without the matcher gives `.stale`. `remove` is unchanged: it drops every handler whose command contains `perch-hook`, drops groups left empty (with their matcher), never touches other handlers.

### Parser mapping (`AgentHookParser.parse`, tool `.claudeCode`; Codex only ever sends the events it has)

| Incoming | Result |
|---|---|
| PreToolUse, tool_name AskUserQuestion | `.waits(.question)`: header/text from `tool_input.questions[0].header/.question`, `more = questions.count - 1`, `toolUseID = tool_use_id` [LIVE-2, LIVE-3] |
| PreToolUse, tool_name ExitPlanMode | `.waits(.plan)`, toolUseID |
| PreToolUse, any other tool | nil (matcher should prevent it; ignored defensively) |
| PermissionRequest, tool_name in questionTools | `.waits(.question / .plan)` as above (REQ-15) [LIVE-4] |
| PermissionRequest, other tool | `.needsApproval` (unchanged) |
| Notification permission_prompt | `.waits(.permission, text: message)` [LIVE-5] |
| Notification idle_prompt | `.waits(.idle)` (message not kept) [LIVE-6] |
| Notification elicitation_dialog, elicitation_url_dialog, agent_needs_input | `.waits(.input, text: message ?? "<tool> has a question")` [LIVE-6] |
| Notification elicitation_complete, elicitation_response | `.resumed` with no step (clears an input wait) [LIVE-9] |
| Notification any other type (auth, quota, agent_completed, plugin notices) | nil |
| PostToolUse | `.resumed` + step as today, plus `toolUseID`, `subagent = agent_id != nil` [LIVE-8] |
| UserPromptSubmit, Stop, StopFailure, SessionEnd | unchanged |

Unknown fields are ignored; every string from the payload goes through `clean()` and is cut to its limit.

### Flow

hook process -> `AgentHookClient.run`: connect; if it fails, exit 0 at once with no output. Write one line. `shouldWait(payload)` false -> close, exit 0, print nothing. True (real permission request) -> existing wait for Allow/Deny.

Perch `AgentCenter.handle`:
1. parse; nil -> `reply(nil)`.
2. `.waits` -> `reply(nil)` first (so a PermissionRequest for a question gets no decision, and the app's own dialog keeps the choice), log `event claude waits.question src=PreToolUse host=...`, then `apply`.
3. `.needsApproval` -> unchanged path. The ledger also records `wait = AgentWait(kind: .permission)` (no text) for it, so a later `permission_prompt` merges instead of making a second card.
4. other kinds -> unchanged.

`apply` calls `ledger.applyReporting`. `.shown` -> `announce(AgentCard(kind: .question, session:))`. `.cleared` -> `onWaitCleared(event.key)`. Existing approval release/pendingStop logic is unchanged.

`NotchController.showAgentCard` keeps today's rules (Important, Focus, call, watched host, editing). Suppressions are logged with fixed words so the live check can tell "no event" from "event but card suppressed" [LIVE-10]. The resting island count still shows the session as waiting when the card is suppressed.

### Ledger rules for waits (per session key; one session never touches another)

Arriving wait `n` on session `s`:
- `n.toolUseID` is in `answered[s]` (its PostToolUse already came): ignore, `.none`. Covers a late async PreToolUse or a repeated PermissionRequest.
- `s` has no wait: state `.waiting`, `wait = n`, `seen = false`, `line = nil`, `.shown`.
- `s` has wait `w`:
  - same toolUseID (both set), or `n.rank <= w.rank` and at least one toolUseID is nil: **merge**. Fill `w`'s nil header/text/more from `n`, `.none`. This covers question then PermissionRequest(AskUserQuestion), question then permission_prompt, a live approval then permission_prompt, retries, and idle_prompt while something else waits.
  - both toolUseIDs set and different: a new question; replace, `.shown` (the card is replaced, still one card).
  - `n.rank > w.rank`: replace with the more specific wait, `.shown` (for example permission_prompt first, then the question details).

Clears (`wait = nil`, state as today, `.cleared` if there was a wait):
- **UserPromptSubmit**: always (also releases approvals, as today).
- **PostToolUse**: if a live approval holds the session, no change (today's `holdWaiting`). If `wait.toolUseID` is set and the event is from a subagent with a different `tool_use_id`, no clear (a helper working in parallel does not answer the question). Otherwise clear, and add the event's `tool_use_id` to `answered[s]`. A main-agent tool running means the main agent is no longer halted, which also covers a rejected plan with no PostToolUse for ExitPlanMode. [LIVE-7, LIVE-8]
- **Stop / StopFailure**: clear, unless a live approval holds it (then today's pendingStop replay).
- **SessionEnd**: the session is removed (as today); `.cleared`.
- **elicitation_complete / elicitation_response**: as `.resumed`.
- Answer from the notch / approval withdrawn: `ledger.resume` also sets `wait = nil`.

`idle_prompt` arrives after Stop, on a `.done` session: it becomes `.waiting` with `wait.kind == .idle` and clears on the next UserPromptSubmit or SessionEnd (REQ-7).

### Island wording (static, testable: `AgentCardView.waitWords(_ wait: AgentWait?, tool: String, app: String) -> (title: String, header: String?, place: String?)`)

| Kind | Title (bold, up to 2 lines) | Header chip | Place line |
|---|---|---|---|
| question | question text, else "<tool> has a question" | header | "Answer in <app>" + " · +N more" when `more > 0` |
| plan | "A plan is waiting for your OK" | - | "Answer in <app>" |
| input | Claude's message, else "<tool> needs your input" | - | "Answer in <app>" |
| idle | "Waiting for your next instruction" | - | "Answer in <app>" |
| permission / nil | existing "Waiting for your OK in <app>" | - | - |

Buttons: Open only (`goThere`), labelled "Open <app>" for VoiceOver. `cardForm` returns `.answer` only for `.approval` cards with a live request, which `.waits` never create, so Allow/Deny cannot appear for questions or plans (REQ-15).
Accessibility label: "<tool> asks: <header>. <text>. Answer in <app>. <N> more questions." Meaning is carried by the hand symbol and words, not colour. Transitions are the existing `.islandMorph` (Reduce Motion handled where it is today).
The card reads the wait only from `agents.ledger` (the live session). When the wait clears the card is dismissed by `onWaitCleared`; if a frame renders in between, it shows no question text.

When the island panel is open, the existing transient line is used; it says "<tool> needs you" and the project only, never question text.

## Edge cases and risks

1. **Event ordering of async hooks.** PreToolUse (async) could arrive after the PostToolUse for a very fast answer: handled by `answered[s]`. A PostToolUse for another tool in the same batch could arrive after the question's PreToolUse and clear it early. This is a real gap if Claude Code allows AskUserQuestion in parallel with other tools [LIVE-1, LIVE-7]. Fallback if seen: make PreToolUse non-async (timeout 5; the hook returns in milliseconds anyway).
2. **No PostToolUse after Esc / rejection.** The alert then stays until the next main-agent tool, Stop, prompt or session end. If the live check shows a `PostToolUseFailure` event (not in the docs Perch uses today), adding it as a clear is a one-line follow-up [LIVE-7].
3. **permission_prompt before PermissionRequest** (unexpected order): rank rule shows the generic wait first, then the approval card replaces it (still one card). Allow/Deny unchanged [LIVE-5].
4. **Card suppression looks like "not shown".** Today a question card is skipped when the agent's app is in front, in Focus, in a call, or when Agents is not Important. That may explain one of the user's two observations. The design keeps those rules, logs them, and the live table should record them [LIVE-10]. Changing them needs a spec change through the pm.
5. **Wait cards now stay until cleared** (today a question card leaves after 14 s). That is what REQ-8 asks for. An idle alert can sit for a long time; a click on the card dismisses it (existing behaviour), and the count stays.
6. **Wakeups (AC-11).** The card and row clocks tick every second today. A persistent card would wake Perch at 1 Hz. `AgentElapsedSchedule` slows that to once a minute after the first minute. The existing 300 s prune timer is not wait detection.
7. **Privacy.** Question text lives only in `AgentSession.wait` and the card's live read. It is set to nil on clear; the ledger is not persisted; `AgentLog` lines carry fixed words only. `answered` keeps tool_use_ids only. The `AgentCard.session` snapshot copies `wait`, but the card is dismissed on clear, and the view must not fall back to `card.session.wait`.
8. **Existing users** see "Needs reinstall" until they click Reinstall. Until then PreToolUse questions will not alert, but notifications (idle, permission_prompt, forms) work at once because the Notification entry is already installed. **Lead to confirm** that a click is acceptable (it is the existing pattern; auto-rewriting settings at launch would edit the user's settings without an action and is not proposed).
9. **Old Perch build with new hooks**, or a hung Perch: the client exits as soon as it has written for every event except a real PermissionRequest (unchanged, 585 s cap). PermissionRequest for a question never waits, because the client checks the tool name itself.
10. **Untrusted input**: all strings are `clean()`ed and cut; a missing or odd `questions` array gives the "<tool> has a question" wording; huge payloads are already capped at 4 MB by the socket reader.
11. **Codex**: no PreToolUse or Notification entries are added; nothing new can error. Its permission alert path is untouched.
12. **Test HOME**: `AgentIntegrations.home` uses `homeDirectoryForCurrentUser`, which does not follow `$HOME`. For the live check, point Claude Code at a test copy with `CLAUDE_CONFIG_DIR`, or use the `file:` parameter in tests. Never touch the real `~/.claude/settings.json`.

## Test plan

All unit and integration tests use `AgentCenter()` with seams, `StubChannel`, the `AgentLog.tap` sink and temp folders, as in `AgentAllowTests`. No socket, no real agent, no real settings.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: inject PreToolUse AskUserQuestion -> one `.question` card announced, session `.waiting`, `wait.kind == .question`, before any PostToolUse. The 2 s budget is covered by the path being synchronous on main after the socket read; manual timing in the live check. | CenterTests; manual in T-123 |
| AC-2 | Unit: parser takes header "Database" / "Which one?"; `waitWords` gives title "Which one?", header "Database", place "Answer in Terminal"; two questions give "+1 more". Truncation to 40/200 tested. Visual: screenshot of the card at standard and largest text size. | ModelTests, ViewTests; manual visual |
| AC-3 | Unit: `goThere(session)` calls the `activateHost` seam with the session's bundle/pid. Manual: Open brings Terminal / VS Code forward. | CenterTests; manual |
| AC-4 | Unit: PreToolUse ExitPlanMode -> `.waits(.plan)`; `waitWords` title "A plan is waiting for your OK" with app; card has Open and no Allow/Deny (`cardForm != .answer`). | ModelTests, ViewTests, CenterTests |
| AC-5 | Unit: existing `AgentAllowTests` stay green unchanged; new: PermissionRequest(Bash) answerable, then Notification permission_prompt -> no second card, approval still answerable; unanswerable host then permission_prompt -> one card. | CenterTests + existing AgentAllowTests |
| AC-6 | Unit: elicitation_dialog, elicitation_url_dialog, agent_needs_input each give a card with the message; auth_success, quota-type, agent_completed, elicitation_complete give no card. | ModelTests, CenterTests |
| AC-7 | Unit: Stop then idle_prompt -> card "Waiting for your next instruction" with app; UserPromptSubmit clears (`onWaitCleared` fired, state working); SessionEnd clears. | CenterTests, ViewTests |
| AC-8 | Unit, table-driven: for each of PostToolUse (same id), UserPromptSubmit, Stop, StopFailure, SessionEnd, elicitation_complete -> `.cleared` and `onWaitCleared(key)`. Two sessions with waits: clearing s1 leaves s2 waiting with its wait. Subagent PostToolUse with another id does not clear. | ModelTests (ledger), CenterTests |
| AC-9 | Unit: PreToolUse then PermissionRequest(AskUserQuestion) then permission_prompt -> exactly one card; same PreToolUse twice -> one card; late PreToolUse after its PostToolUse -> no card. Codex: install has no PreToolUse/Notification; a Codex PermissionRequest still gives Allow/Deny; no log line contains "error". | ModelTests, CenterTests |
| AC-10 | Unit: question text "ZQX-SECRET-417" -> after show and clear: absent from every `AgentLog` line, from `String(describing: center.ledger)`, `onWaitCleared` fired for the card. Integration (scripted, debug build with `inject`): after the same run, grep `$TMPDIR/perch-diagnostics`, `~/Library/Application Support/Perch` and Perch's preferences plist for the string -> no match. Network: the agent path has no network calls (code review); manual `nettop` during the run shows none. | CenterTests; scripted manual |
| AC-11 | Manual/measured: ENERGY_PROBE or debug build, inject a question, leave the card up 10 min, measure with `top -stats pid,idlew` / `powermetrics --samplers tasks`; expect no 1 Hz wakeups after the first minute. Unit: `AgentElapsedSchedule` entries are 1 s apart for the first 60 s, then 60 s. | ViewTests; manual measurement |
| AC-12 | Unit: every Claude Code entry other than PermissionRequest has timeout <= 5; PreToolUse is async with the matcher; `shouldWait` false for PreToolUse, Notification, PermissionRequest(AskUserQuestion), PermissionRequest(ExitPlanMode), true for PermissionRequest(Bash). Integration (shell): with Perch not running, `echo '<PreToolUse json>' \| perch-hook claude` exits 0, prints nothing, in under 100 ms. | ModelTests; scripted manual |
| AC-13 | Unit with temp file: settings with Perch's old hook set (no PreToolUse) plus user hooks, including a user PreToolUse group with its own matcher -> status `.needsReinstall`; connect -> PreToolUse added with matcher, user groups byte-for-byte equal, status `.on`; connect again -> one Perch handler per event; disconnect -> no `perch-hook` anywhere, user hooks unchanged. | ModelTests (AgentIntegrations with `file:`) |
| AC-14 | Delivered by T-123 (`live-check.md`): logging test hook in a test HOME / `CLAUDE_CONFIG_DIR` copy; default, auto and plan mode; terminal and VS Code; question, plan, permission prompt, idle. Plus a re-run with the built feature, recording Perch's suppression log lines. | T-123, manual |
| AC-15 | Unit: PermissionRequest tool_name AskUserQuestion (and ExitPlanMode) on a `StubChannel` with answering on and host Terminal -> `replies == [nil]` immediately, no Approval created, card `.question`, `cardForm` is `.goThere`; same names via PreToolUse/Notification as well -> one card. `shouldWait` false for both. | CenterTests, ModelTests |

## Parallel slices (disjoint files)

The interfaces above are the contract, so all three can start together; B and C compile once A's types land (A should merge first).

- **Slice A: model, hooks, client** -> `Sources/Perch/Services/AgentModel.swift`, `Sources/Perch/Services/AgentLink.swift`, `Tests/PerchTests/AgentQuestionModelTests.swift`, `Tests/PerchTests/AgentTests.swift`. Covers parser table, ledger rules, hook table and installer, `shouldWait`. Tests for AC-2 (parse), 4, 6, 8 (ledger), 9, 12, 13, 15 (parser + client).
- **Slice B: center and island lifecycle** -> `Sources/Perch/Services/AgentCenter.swift`, `Sources/Perch/IslandState.swift`, `Sources/Perch/NotchController.swift`, `Tests/PerchTests/AgentQuestionCenterTests.swift`. Covers immediate nil reply, announce/clear, `onWaitCleared`, stay-until-cleared, suppression logging. Tests for AC-1, 3, 5, 6, 7, 8, 9, 10, 15.
- **Slice C: island wording and settings text** -> `Sources/Perch/Views/AgentViews.swift`, `Sources/Perch/Views/AgentsSettings.swift`, `Tests/PerchTests/AgentQuestionViewTests.swift`. Covers `waitWords`, card layout/size, VoiceOver, `AgentElapsedSchedule`, row line, reinstall wording. Tests for AC-2, 4, 7, 11 (schedule), plus visual checks.

Manual and measured checks (AC-3, AC-10 scripted, AC-11, AC-12 shell, AC-14) are done by QA after merge, on a test HOME / test settings copy only.

## Points that depend on the live check (lead to confirm when `live-check.md` lands)

- **LIVE-1** PreToolUse with matcher `AskUserQuestion|ExitPlanMode` fires before the question/plan UI appears in default, auto and plan mode, in the terminal and in VS Code. Whether AskUserQuestion can run in the same batch as other tools.
- **LIVE-2** `tool_input` shape: `questions[].header`, `questions[].question` for AskUserQuestion; ExitPlanMode input fields (Perch reads none of them).
- **LIVE-3** `tool_use_id` is present on PreToolUse, PostToolUse and PermissionRequest, and is the same value for one call. If it is missing on PermissionRequest, the rank-merge rule still de-duplicates.
- **LIVE-4** Which modes and places send PermissionRequest for AskUserQuestion / ExitPlanMode (the VS Code auto-mode case the user saw), and that a no-output reply leaves the app's own dialog in charge.
- **LIVE-5** Whether `permission_prompt` fires after a PermissionRequest that got no decision, its order relative to it, and its `message` text. Whether it fires for AskUserQuestion.
- **LIVE-6** `idle_prompt` delay and `message`; whether it fires in VS Code. Field names for elicitation_dialog / elicitation_url_dialog / agent_needs_input.
- **LIVE-7** What fires after answering a question, approving a plan, rejecting a plan, and pressing Esc on a question (PostToolUse? Stop? a PostToolUseFailure event?).
- **LIVE-8** PostToolUse from a subagent carries `agent_id`.
- **LIVE-9** `elicitation_complete` / `elicitation_response` arrive as Notification types when a form is answered.
- **LIVE-10** In the case where a question was not shown, whether no event arrived or the card was suppressed (watched app, Focus, call, not Important). Needs Perch's suppression log lines.
- **LIVE-11** `async: true` on PreToolUse is honoured in the CLI and in the VS Code extension, and delivery is prompt (under 2 s).

Also for the lead (not live-check): risk 8, existing users update by clicking Reinstall, which is the existing pattern; no automatic rewrite of the user's settings.
