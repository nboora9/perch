# W-9 Agent question alert: code review (T-126)

Reviewed: work copy `/private/tmp/claude-501/s/694256421171/scratchpad/w9/build` against main d01da25 (`diff -ruN Sources Tests`). Read with spec.md, decisions.md, design.md, live-check.md, qa-report.md.
`swift test` in the work copy: 572 tests in 80 suites passed (QA_LIVE test skipped).

Verdict: **blocked**, 1 blocker (one-line fix), 4 should-fix, 7 nits.

## Traceability

| REQ | Files (work copy) |
|---|---|
| REQ-1 | AgentModel.swift (PreToolUse parse, `questionWait`, `.waits`, ledger `.shown`), AgentCenter.swift (`apply` announce on `.shown`), AgentModel.swift `events(for:)` PreToolUse entry |
| REQ-2 | AgentModel.swift (header/text/more, 40/200 limits), AgentViews.swift (`waitWords`, chip/title/place, `cardSize` 80, row line) |
| REQ-3 | AgentViews.swift (Open via `goThere`, unchanged `canOpen`); AgentQALiveTests.swift |
| REQ-4 | AgentModel.swift (ExitPlanMode -> `.plan`), AgentViews.swift (`waitWords` plan) |
| REQ-5 | AgentModel.swift (permission_prompt never shows/merges; needsApproval sets `wait = .permission`), AgentCenter.swift (approval path unchanged) |
| REQ-6 | AgentModel.swift (elicitation_dialog, elicitation_url_dialog, agent_needs_input -> `.input`; elicitation_complete/response -> `.resumed`) |
| REQ-7 | AgentModel.swift (idle_prompt -> `.idle`), AgentViews.swift (idle wording) |
| REQ-8 | AgentModel.swift (clears in `.started/.resumed/.finished/.failed/.ended`, `resume` returns Bool, helper PostToolUse rule, `answered`), AgentCenter.swift (`clearedWait`, `onWaitCleared`), IslandState.swift (stay-until-cleared, `dismissAgentCard(session:)`), NotchController.swift (wiring) |
| REQ-9 | AgentModel.swift (merge rule, `answered` guard), AgentAllowTests W9_AC9 |
| REQ-10 | AgentCenter.swift (fixed-word log), AgentViews.swift (no `card.session.line` fallback), AgentModel.swift (wait cleared to nil) |
| REQ-11 | AgentViews.swift (`AgentElapsedSchedule`); no new timers |
| REQ-12 | AgentModel.swift (PreToolUse timeout 5 async), AgentLink.swift (`shouldWait`) |
| REQ-13 | AgentModel.swift (`install` matcher, `installState` matcher compare), AgentsSettings.swift + AgentViews.swift ("Update needed") |
| REQ-14 | live-check.md, qa-report.md (no code) |
| REQ-15 | AgentModel.swift (PermissionRequest for question tools -> `.waits`), AgentCenter.swift (`reply(nil)`), AgentLink.swift (`shouldWait` false) |
| REQ-16 | NotchController.swift (`halts` bypasses Important, `hidden(reason)` log lines), AgentCenter.swift (`holdWhileWatched`, `reshowHiddenWaits`, `cameToFront`) |

Every hunk maps to a REQ, and every REQ has code (REQ-14 is the live check). One hunk (IslandState stay rule) reaches further than its REQ: see B-1.

## Findings

### B-1 (blocker) Stay-until-cleared also catches the "Waiting for your OK" card and `perch notify --needs`
`Sources/Perch/IslandState.swift:469` `let waiting = card.kind == .question && card.session.wait != nil`. `.needsApproval` now always sets `wait = .permission` (AgentModel.swift ledger) and `.needsInput` sets `wait = .input`. So two existing cards lost their 14 s auto-dismiss:
- When Perch can't answer a permission request (answering off, host unknown, channel closed), the card it shows is a `.question` card. Scenario: answering from the notch is off, Claude asks to run `swift build`, the card shows, you Cmd-Tab to Terminal and press Yes. The card stays "Waiting for your OK in Terminal · waiting 4 min" for the whole build, because the only clear is the PostToolUse when the tool finishes. If you pick No or press Esc in the app, nothing fires (live-check case 5), so it stays until the next prompt. For Codex (no PostToolUse hook) it stays until Stop. This breaks REQ-5 ("keep working as today").
- `perch notify --needs "..."` (tool `.script`) has no later event, so its card stays until clicked. No REQ covers changing it (scope creep).
Fix: stay only for the W-9 halts, using the same test NotchController already applies: `card.kind == .question && AgentTool.hooked.contains(card.session.tool) && [.question, .plan, .input, .idle].contains(card.session.wait?.kind)`. Permission and script cards keep 14 s. Add a test for each.

### S-1 (should-fix) A sticky wait card covers the menu bar and swallows island gestures with no limit
IslandState.swift:469 together with NotchController.swift:1143. While `agentCard != nil`, every gesture except a click is dropped, and the card (notch + 330 pt wide) sits over the menu bar beside the notch. That is the area d01da25 just freed. Wait cards now have no end time. Scenario: you finish a turn in Terminal and switch to Safari. 60 s later idle_prompt arrives, the card was held for app-in-front, and `reshowHiddenWaits` shows it when you leave. This happens after every turn, and the card stays there overnight until you click it. Media gestures don't work and the menu items under it can't be reached. The same happens after an Esc-cancelled question (no event) or a killed terminal with no SessionEnd.
Fix (needs a lead/user decision because the spec asks for a full alert): after a short time, fold a wait card back into the resting "waiting" count, or let it shrink and stop taking gestures. Also clear waits whose `hostPID` ends (`NSWorkspace.didTerminateApplicationNotification`, event-driven, no timer).

### S-2 (should-fix) A helper agent's PostToolUse clears a question that has no tool_use_id
AgentModel.swift ledger `.resumed`: `helperOnly = e.subagent && s.wait?.toolUseID != nil && ...`. A wait that came only from PermissionRequest has no id. That is the case on every "Update needed" install (no PreToolUse hook), or when the async PreToolUse was lost. Then a background subagent's next tool clears the main agent's question card while it is still on screen. Fix: a subagent PostToolUse never clears a question or plan wait: `e.subagent && [.question, .plan].contains(s.wait?.kind) && e.toolUseID != s.wait?.toolUseID`. Add a test with no id.

### S-3 (should-fix) QA finding 1: no Open button when the host app is unknown (REQ-3)
AgentViews.swift `buttons`: `if canOpen { Open }`, otherwise there is no button at all. REQ-3 says the alert has an Open button. The gap is more common than QA's "low severity" suggests. Claude Code inside tmux or screen (the server is re-parented to launchd), over ssh, or started by a script has no GUI ancestor. Those cards also never auto-dismiss now (S-1), and they only go away with a click on the card. Fix, either:
(a) the pm changes REQ-3 to "when the app is known" and the card says "Answer in your terminal". Or
(b) fall back to the last host seen for that session, or to the default terminal app.
Not a blocker: no host means there is nothing to bring forward. But the spec and the code have to agree.

### S-4 (should-fix) A wait hidden by Focus or a call is lost
NotchController.swift: only app-in-front calls `holdWhileWatched`. A question that arrives during Focus or a call never comes back when it ends, and only the count shows it. AC-16 asks for this only after an app-in-front hide, so this is lower priority. Hold all three reasons and re-show on the Focus or call change.

### N-1 (nit) Matcher compare is too strict
AgentModel.swift `installState`: `h.matcher == e.matcher`. A Perch handler in a group with `"matcher": ""` or `"*"` reads as stale, so "Update needed" shows even though nothing is wrong. This can happen if Claude's /hooks UI rewrites the file. Treat nil, "" and "*" as the same when Perch writes no matcher.

### N-2 (nit) The card can still show question text from its snapshot
AgentViews.swift:216 `session` falls back to `card.session`, so `wordsForWait` reads `card.session.wait` once the ledger has dropped the session (SessionEnd). The design said "never fall back to `card.session.wait`". The card is dismissed in the same pass, so this is one frame at most. Read the wait from the ledger only.

### N-3 (nit) Log takes `hook_event_name` from the payload
AgentCenter.swift:124. For `.script` payloads that field isn't checked, so a local client can put any text, newlines included, into the debug log. Log a fixed word from a known-names list, otherwise "-".

### N-4 (nit) The minute clock can lag
AgentViews.swift `AgentElapsedSchedule`. After 60 s the ticks come every 60 s from wherever the last tick fell, not on minute marks, so "waiting 3 min" can be up to about 59 s late. Align to `since + 60k`.

### N-5 (nit) `answered` is only emptied at SessionEnd
AgentModel.swift `answered`. A session that never ends keeps up to 8 ids, ids only. Drop the entry in `prune`, or when the session is removed.

### N-6 (nit) Untrusted text is only whitespace-cleaned
AgentModel.swift `clean`. Bidi override and control characters in a question or header reach the card as they are. Strip `Cc`/`Cf` scalars for display.

### N-7 (nit) Small side effects
- `cardSize` is 80 for every `.question` card, including the one-line permission card (extra empty space).
- Removing `?? card.session.line` blanks a done card's text if a new prompt starts within its 9 s.

## Checked and fine
- REQ-15: PermissionRequest for AskUserQuestion or ExitPlanMode becomes `.waits`. `handle` replies nil before anything else, no Approval is created, and `cardForm` gives `.answer` only for `.approval` cards with a live approval. The client doesn't wait (`shouldWait` false) and prints nothing. PreToolUse is async, exits 0 and prints nothing.
- De-dup without an id on PermissionRequest: same kind and rank with one id missing merges, in either arrival order, and fills in the id. The permission_prompt Notification never makes or changes a card. A late PreToolUse after its PostToolUse is dropped through `answered`.
- Clears: prompt, PostToolUse (main agent), Stop, StopFailure, SessionEnd, elicitation_complete, and an answer or withdraw from the notch. The Esc fallback is the next main-agent tool or prompt, as live-check found. Two sessions are kept apart (key-scoped everywhere, `dismissAgentCard(session:)` checks the session id).
- Installer: nothing calls `connect` except the Settings button. `install` takes out Perch handlers only, keeps user groups and their matchers, and gives one entry per event when run twice. `remove` drops Perch's PreToolUse group.
- Privacy: log lines use fixed words; plan body and options are never read; `wait` is set to nil on every clear; the ledger isn't persisted.
- Energy: no new timers. Re-show is driven by app activation. The 1 s clock runs only while a card (or the open list) is drawn, and drops to once a minute after the first minute.
- Known gaps to report to the user (REQ-14): auto mode and VS Code weren't tested live. Parallel AskUserQuestion with other tools wasn't tested either (design risk 1).

---

# Re-review after T-144 / T-145 (T-147)

Spec re-approved as 7a3ebd114e44112d (REQ-3/AC-3 amended, REQ-17/AC-17 added, REQ-11/AC-11 clarified). Compared the work copy against main d01da25 again (Sources). `swift test`: 583 tests in 80 suites passed. Read qa-report.md T-146.

Verdict: **no blockers**. 1 should-fix, 6 nits.

## Earlier findings
- **B-1 resolved.** `AgentCard.halts` (AgentCenter.swift) is true only for a `.question` card from a hooked tool whose wait is question, plan, input or idle. `IslandState.showAgentCard` uses it, so permission and script cards are back to 14 s. NotchController uses the same property. Tested in `T144_onlyQuestionPlanInputAndIdleCardsStay`, and QA saw both cards leave after about 14 s live.
- **S-2 resolved.** `helperOnly = e.subagent && [.question, .plan].contains(wait.kind) && (wait.toolUseID == nil || e.toolUseID != wait.toolUseID)`, so a helper's tool never clears the main agent's question, with or without an id.
- **S-1** is handled by REQ-17 (fold plus host quit). **S-3** is handled by the REQ-3 amendment plus the close button.
- **N-1, N-2, N-3, N-6 resolved:**
  - N-1: `sameMatcher` treats nil, "" and "*" as the same.
  - N-2: `wordsForWait` reads the wait from the ledger only.
  - N-3: `knownSource` logs a known event name or "-".
  - N-6: `clean` strips Cc/Cf.
- S-4 (Focus/call re-show) and N-4, N-5, N-7 are still open and remain non-blocking.

## Traceability of the new changes
| Change | REQ |
|---|---|
| `AgentCard.halts`, IslandState stay rule | REQ-8, REQ-16, REQ-5 (B-1) |
| `foldDelay`, `scheduleFold`, `foldedWait`, `unfoldWait`, gesture hook in NotchController | REQ-17 |
| `didTerminateApplication` observer, `hostQuit`, `AgentLedger.endWaiting` | REQ-17 |
| `waitWords(canOpen:)` "Answer in your terminal", close pill | REQ-3 |
| `sameMatcher` | REQ-13 |
| `knownSource`, `clean` Cc/Cf stripping | REQ-10, NFR security |
| helper PostToolUse rule | REQ-8 |

Everything traces. The only stretch is R-N3 below.

## Fold: cancels, sticking, double-scheduling, click-through
- **Cancels are correct.** Every path that changes the card cancels the single `agentCardWork` first: `showAgentCard`, both `dismissAgentCard` variants, and the fold's own retry, which replaces the slot after the old item has run. The fold item also checks `agentCard.id == id`, so a stale item does nothing. A clear while folded empties `foldedWait` on every island (`dismissAgentCard(session:)`). `unfoldWait` checks `stillWaiting` against the ledger. Host quit and SessionEnd go through `clearedWait`.
- **No double-scheduling.** There is only one slot, and `showAgentCard` always cancels before it schedules. An unfold re-shows the same card id and schedules one new fold.
- **Nothing gets stuck on screen.** A full wait card now folds after 60 s, plus 2 s retries while the pointer is on it (the same pattern as the existing 14 s dismiss). The folded wait is only kept as a card value and the resting count, so it takes no space.
- **Click-through follows the fold.** The hit region comes from `agentCard != nil` (NotchRootView.swift:48), and folding sets `agentCard = nil`. QA's clickprobe after the fold passed at all six points.

### R-S1 (should-fix) Any other card wipes the folded wait, so hover/click can no longer bring it back
IslandState.swift `showAgentCard` starts with `foldedWait = nil`, and `dismissAgentCard(_:)` also sets it to nil.
Scenario: session A's question folds after a minute. Then session B finishes and its done card shows for 9 s. `foldedWait` is now nil. After the done card leaves, hovering or clicking the island does nothing for A, though A is still waiting (only the count shows it). The same happens when a script notice or a permission card shows. AC-17 says hover or click brings the card back while it is still waiting.
Fix: only clear `foldedWait` when the new card is itself a halts card or is for the same session. Or have `unfoldWait` fall back to the oldest session in the ledger that still has a question, plan, input or idle wait. Add a test: fold A, show and dismiss B's done card, then hover brings back A.

### R-N1 (nit) Unfold ignores the "AI agents off" switch
NotchController gesture hook: `unfoldWait` doesn't check `prefs.isOn(.agents)`. If you turn AI agents off while a card is folded, a hover brings the card back. Add `prefs.isOn(.agents)` to the condition.

### R-N2 (nit) A hover brings the card back for a full minute
`unfoldWait` -> `showAgentCard` -> a 60 s fold. A pointer that passes over the notch on its way to a menu item beside it brings the card back over that menu for at least a minute. Consider a short re-fold after a hover unfold, for example a few seconds once the pointer leaves.

## Host quit
`hostQuit` matches by `hostPID` when the session has one, and by bundle only when it has no pid. Sessions with no host are never matched. Quitting app X can't clear a session hosted in app Y: different pids, or different bundles for bundle-only sessions. The production host lookup (`host(among:)`) and the chat watch always record a pid, so the bundle fallback only covers the debug/test paths. The ledger is iterated over a copy, so `endWaiting` inside the loop is safe. If the session had a live approval, the hook's connection closes when the agent dies, and `withdraw` -> `onApprovalGone` closes that card. Tested in `AC17_aHostQuitClearsOnlyThatHostsWaits`, and QA checked it live with a two-session run.
- **R-N4 (nit):** the log line "wait cleared host quit" is written before `endWaiting` and even when it returns false. Write it only when a wait was cleared.
- Accepted, out of scope: pid reuse after a quit Perch didn't see, and sessions that were only working in the app that quit (they stay "working", as before W-9).

## Close button on any card that can't be opened
AgentViews.swift `buttons`: when the form is `.goThere` and `canOpen` is false, the close pill shows on every `.approval` or `.question` card. That includes the permission "Waiting for your OK" card, and an approval card whose hook has gone. Close calls `onClose` -> `dismissAgentCard(card.id)`. The card goes, and so does any folded wait for it. The session's wait and count are unchanged. Nothing is answered or allowed, so REQ-15 is unaffected.
- **R-N3 (nit, traceability):** REQ-3 is written for the question/plan alert. On a permission card the X slightly widens it. It is harmless, and better than a card with no button. Record it in the spec changelog or limit it to halts cards. I'm not counting it as scope creep.
- **R-N5 (nit):** "Answer in your terminal" also appears for permission rows in the agents list whose host is unknown (`rowLine` passes `canOpen`), but those rows use the permission wording, so there is no visible change. No action needed.

## Other nits
- **R-N6:** `clean` now drops every Cf scalar. That includes ZWJ U+200D, which breaks emoji sequences like the family or flag emoji into separate emoji, and ZWNJ U+200C, which Persian spelling needs. Drop only the bidi controls (U+202A-202E, U+2066-2069, U+200E/F) plus Cc.

## Not verified live (QA T-146)
Hover/click unfold and clicking the close button were checked by unit tests only. The code path for both is short, and I read it as correct apart from R-S1 and R-N1.

---

# Quick check after T-148 (T-149)

`swift test` in the work copy: 589 tests in 80 suites passed (includes the 6 `T148_*` tests).

Verdict: **no blockers**. All six items are resolved, and there are 2 small nits.

| Item | Result |
|---|---|
| R-S1: folded wait lost to another card | Resolved. `showAgentCard` clears `foldedWait` only for a stay-until-cleared card, or a card for the same session. `dismissAgentCard(_:)` clears it only for the same session. If the card was lost another way (for example a full card replaced before it folded), `oldestWaitingCard(excluding:)` brings back the oldest still-waiting session, skipping ones you closed. Test: `T148_aDoneCardForAnotherSessionDoesNotLoseTheFoldedWait`, `..._FallbackFinds...`. |
| R-N1: unfold with agents off | Resolved. The gesture hook checks `prefs.isOn(.agents)`. |
| R-N2: hover keeps the card for a minute | Resolved. A hover unfold re-folds after `hoverRefold` (2 s), retrying every 2 s while the pointer is on it. A click keeps the full 60 s. Test: `T148_aHoverUnfoldRefoldsSoon...`. |
| R-N3: close button on permission cards | Resolved. The close button needs `card.halts`, so the permission card with an unknown app goes back to no button and leaves after 14 s. |
| R-N4: log line when nothing cleared | Resolved. "wait cleared host quit" is written only when `endWaiting` returns true. |
| R-N6: Cf stripping too wide | Resolved. Only Cc and the bidi controls are dropped (U+202A-202E, U+2066-2069, U+200E/F, U+061C). ZWJ and ZWNJ stay. Test: `T148_aFamilyEmojiAndJoiners...`. |

## Fold/unfold regressions: none found
- **Single schedule.** `scheduleFold` now cancels `agentCardWork` itself. So a hover unfold, which calls `showAgentCard` (60 s fold) and then `scheduleFold(2 s)`, leaves exactly one pending item. The retry inside the item replaces the slot after the old one has run. `showAgentCard` cancels before either the dismiss or the fold path. Every item checks `agentCard.id`, so a stale one does nothing.
- **Nothing gets stuck.** Unfolding needs `agentCard == nil` and a closed panel. It first checks that the folded wait is still waiting (and drops it if not). The fallback only returns stay-until-cleared cards for sessions in `.waiting`. A clear on any island empties `foldedWait` and `closedWaits` for that session. `closedWaits` is emptied when that session shows a new wait or clears, so a wait you closed can't block the next one.
- **Click-through.** Unchanged: it follows `agentCard`, as T-147 found.

## Nits
- **T149-N1:** the hover fallback can show a wait that was hidden because you were in its app, if you hover the notch while still in that app. It is only shown for about 2 s, and you asked for it by hovering. The session also stays in `hiddenWhileWatched`, so it shows once more when you switch apps. Harmless. Optionally skip sessions whose app is in front, or drop the key from the held set when it is unfolded.
- **T149-N2:** while any question, plan, input or idle wait is open, a hover on the island now always shows that wait instead of the island's own hover view. An idle wait lasts until the next prompt. This is what REQ-17 asks for, but the user should know: hovering the island after a Claude turn ends shows the idle card, not the quick view, until they type again.
