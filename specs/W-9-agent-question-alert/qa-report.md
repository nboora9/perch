# W-9 QA report (T-125)

Build under test: work copy `/private/tmp/claude-501/s/694256421171/scratchpad/w9/build` (Debug), real Claude Code CLI 2.1.348 (haiku, test config dir only), debug Perch run with `CLAUDE_CONFIG_DIR` = the test dir. Evidence (frames, monitor logs, TUI captures) is in `/private/tmp/claude-501/s/694256421171/scratchpad/w9/qa/`.

## Results

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1 | pass | Live: PreToolUse AskUserQuestion at log t=338.3 s; the island state showed `card=question waiting=1` at the first poll (about 1.5 s poll step) and the frame shows the card. Hook to card is within the 2 s limit. Unit test AC1 passes. |
| AC-2 | 2 | pass | Live frame `qa/q2-085655.png`: chip "Color", text "Which color for ZEBRA-SECRET-7731, red or blue?", "Answer in Terminal". "+1 more" (two questions) only by unit test AC2 (not live). |
| AC-3 | 3 | pass (partly by test) | Card shows Open with host known (`qa/q2-085655.png`). A real click could not be sent (no permission to post mouse events or use accessibility), so I added an opt-in live test `AC3_openReallyBringsTerminalToTheFront` (QA_LIVE=1) that calls the real `goThere` with the real activator: Terminal came to the front over Safari in 0.11 s. Button wiring (`Open` calls `goThere`) read in code only. |
| AC-4 | 4 | pass | Live plan mode (`--permission-mode plan`): "A plan is waiting for your OK" + "Answer in Claude Code" (`qa/p1-085231.png`), card kind=question, no Allow/Deny. Open is absent in that run because the session had no GUI app above it (see Finding 1). Unit test AC4 covers Open. |
| AC-5 | 5 | pass | Live Bash permission (default mode): card with Allow, Deny, Open and the exact command (`qa/b1-085406.png`). The ~6 s `permission_prompt` Notification (log: "waits.permission") added no second card; card stayed `approval`. Deny sent from the island (test channel `agentanswer:deny`): log "answer claude deny sent", Claude did not run the command (no `qa-out.txt` created). Allow path by unit tests only. |
| AC-6 | 6 | pass (by test + one live inject) | Live: injected `agent_needs_input` notification showed an alert with the message (`card=question`), also on the old-hooks config (AC-13 check). Elicitation types and the non-wait notices (sign-in, quota) only by unit tests AC6; Claude could not be made to emit them. |
| AC-7 | 7 | pass | Live: Stop at t=61.7, `idle_prompt` at 121.7 (60 s later) -> card "Waiting for your next instruction" + "Answer in Claude Code" (`qa/b1-085523.png`), kind=question. Cleared at SessionEnd (live). Clear on new prompt: unit test AC7. |
| AC-8 | 8 | pass | Live: PostToolUse after answering clears the question card (it becomes the done card at Stop); plan card after Esc stays (no event, as T-123 found) and clears at the next UserPromptSubmit (`p1-mon.txt`: 08:52:31 card, 08:53:15 cleared); idle card cleared at SessionEnd. Two-session isolation by unit tests. |
| AC-9 | 9 | pass | Live: PreToolUse, PermissionRequest and the late Notification for one question/plan gave exactly one card (log: waits.question, waits.question, waits.permission; card stayed `question`). Codex without the hook: unit test W9_AC9 (not live; no Codex run). |
| AC-10 | 10 | pass (disk and network); memory after clear by test only | Question text contained `ZEBRA-SECRET-7731`, shown and cleared in 4 live runs. grep of `$TMPDIR/perch-diagnostics` (incl. agent-log.txt), `~/Library/Application Support/Perch`, `~/Library/Caches/*perch*`, the prefs export and `$TMPDIR`: 0 hits (my own raw hook log excluded). The debug Perch had no TCP/UDP sockets open (lsof). Not checked: heap after clear (unit test W9_AC10 only). |
| AC-11 | 11 | pass for what could be measured (40 s, not 10 min) | `top` on the debug Perch, idle wakeups 0 both with no card and with an alert showing; CPU 0.0-0.4% vs 0.0-0.5%. No wait-detection timer found in code (only the existing 300 s ledger prune and the card's own 1 s elapsed clock, which slows to 1/min after a minute; test AC11). The 10 minute run was not done. |
| AC-12 | 12 | pass | Installed entries (test config): PreToolUse timeout 5, async true, matcher `AskUserQuestion\|ExitPlanMode`; PostToolUse 5 async; Notification/Stop/StopFailure/UserPromptSubmit 5; SessionEnd 2; PermissionRequest 600 is the existing Allow/Deny entry (not new). With Perch not running the launcher returned in 0.01 s (15 runs: PreToolUse, PermissionRequest, Notification) with no output; Claude carried on unaffected through every live run. |
| AC-13 | 13 | pass for the pane and file; the Reinstall click only by test | Debug Perch pointed at a temp config with old hooks plus the user's own PreToolUse and Stop hooks: Settings > AI Agents shows "Claude Code, Update needed . some alerts won't show until you reinstall" with a Reinstall button (`qa/settings-jump-old.png`); sha1 of the file identical before and after opening (9306c9b6...). Notification alert still showed with the old hooks. Clicking Reinstall / Disconnect could not be done live (no click permission); covered by unit tests AC13 and AgentAllow AC11 (adds one entry, keeps user hooks, second run leaves one, remove leaves none). |
| AC-14 | 14 | pass | Live table below (CLI in a terminal: default and plan mode; with the built feature running). Not covered: auto mode and Claude Code in VS Code (not runnable from here); recorded as known gaps. |
| AC-15 | 15 | pass | Live: a real AskUserQuestion fired PreToolUse and PermissionRequest (tool AskUserQuestion); card had no Allow/Deny and `approvals=0`; the hook printed nothing and Claude's own dialog took the answer (PostToolUse AskUserQuestion followed). Same for ExitPlanMode in plan mode. One alert for Pre + PermissionRequest + Notification (AC-9). |
| AC-16 | 16 | pass for app-in-front; Focus and call by code only | Live: Terminal brought to front before the question: no card, log line `card hidden reason=app-in-front kind=question` (once, no text). Safari to front 20 s later: card showed (`card=question`) within the next poll (~3 s). Focus and call reasons exist in the code (`hidden("focus")`, `hidden("call")`) but could not be triggered here. With the "Important" preference unchanged (not toggled live). |

NFR checks: VoiceOver (accessibilityLabel exists for waits; not run with VoiceOver), Reduce Motion, and the large-text look were not run.

## AC-14 live table (CLI 2.1.348 in a terminal, test config dir)

| Case | Mode | Events in order (relative) | Island |
|---|---|---|---|
| Question | default | PreToolUse AskUserQuestion (0) , PermissionRequest AskUserQuestion (+0.04), Notification permission_prompt (+6 s), on answer PostToolUse AskUserQuestion, Stop, SubagentStop | question card at once, one card, cleared on PostToolUse |
| Plan | plan | PreToolUse ExitPlanMode (0), PermissionRequest ExitPlanMode, Notification permission_prompt "needs your approval for the plan" (+6 s); Esc gives no event | plan card, one card, cleared by the next UserPromptSubmit |
| Permission | default | PreToolUse Bash, PermissionRequest Bash, Notification permission_prompt (+6 s) | approval card with Allow/Deny/Open, Deny worked, no 2nd card |
| Idle | default | Stop, then Notification idle_prompt exactly 60 s later | idle card until the next prompt or SessionEnd |

Why the VS Code auto-mode question showed earlier and another did not: not reproduced here (no VS Code/auto mode run). The CLI shows PreToolUse always fires for these two tools, so with the new async PreToolUse hook installed no mode that fires it should be missed; this is unverified for VS Code and auto mode and stays a known gap.

## Findings

1. No Open button when the app is unknown (expected by design, noted as a visible effect). When Claude runs under a process tree with no GUI app (my expect runs from a shell script) the card says "Answer in Claude Code" with no button at all. Repro: run `expect` in the background, trigger a question: card shows without Open (`qa/q1-085046.png`). In a real Terminal window the same question shows "Answer in Terminal" + Open (`qa/q2-085655.png`). Spec text (REQ-3) says every alert has Open; real sessions from Terminal, VS Code and the Claude app resolve a host, so low severity. Decide whether a card with no button is acceptable.
2. Cancelled question or plan (Esc) stays on the island until the next step (next prompt, any later event or SessionEnd). Known and accepted in the design (no event exists); confirmed live. A user who cancels sees a stale card.
3. My live runs routed the user's real VS Code Claude events (host VSCode) into the debug Perch while it ran; installed Perch was quit about 25 minutes and reopened (launcher rewritten back to /Applications/Perch.app, prefs identical to the backup).

No product code was changed. Tests added: `/private/tmp/claude-501/s/694256421171/scratchpad/w9/build/Tests/PerchTests/AgentQALiveTests.swift` (opt-in live AC-3 activation; the build's own tests did not cover the real activator). Copy it into the repo with the feature if wanted.

## Not run

Auto mode and VS Code (AC-14), Codex live, elicitation/URL form events from a real MCP server, Focus and call suppression, clicking Open / Reinstall / Disconnect / Allow on the island (no permission to send clicks; behaviour covered by unit tests and the one real-activation test), 10 minute idle measurement, large-text and VoiceOver/Reduce Motion checks, heap check after clear. Four Terminal windows I opened (ids 19223, 19225, 19227, 19228) are still open with finished shells: closing them was refused by the permission system, so please close them by hand.

## Test run summary

`swift build` (debug) ok. `swift test`: 572 tests in 80 suites passed (571 from T-124 plus the opt-in QA_LIVE test, which is skipped unless QA_LIVE=1; it passed when run with QA_LIVE=1). No release build was made.

---

# Re-check after T-144 / T-145 (T-146)

Spec re-approved (REQ-3/AC-3 amended, REQ-17/AC-17 new, REQ-11/AC-11 clarified). Same method: debug copy from the work copy, real CLI 2.1.348 (haiku) in the test config dir only. Frames and logs in `/private/tmp/claude-501/s/694256421171/scratchpad/w9/qa/`. Note: the debug build reads its prefs from the domain `Perch`, not `com.nishant.perch`; I changed one key there for the B-1 permission case and deleted it afterwards.

| Check | Result | Evidence |
|---|---|---|
| B-1 script card (`perch-hook notify --needs`) | pass | Card at 11:36:28, gone by 11:36:43 (about 14 s). Caveat: while the pointer rests on the island the card waits ("not while you're reading it"); my first attempt had the pointer there and the card stayed until I moved it away. |
| B-1 permission "Waiting for your OK" card | pass | With "Allow and Deny from the notch" off (log `request ... reason=approveOff`) the card showed 11:38:46 and was gone 11:39:01 (about 14 s) although the wait stayed counted. |
| B-1 question, plan, idle stay | pass | Question and plan cards stayed until cleared or folded; idle card stayed until SessionEnd (earlier run, unchanged behaviour; the question card only left by folding after about 60 s). |
| AC-17 fold after about 1 minute | pass | Question card full size at +50 s (hit region 528x120), folded by +75 s into the small "hand 1" indicator (`qa/fold-t75.png`), hit region back to the notch size (349x40), wait still counted (`waiting=1`). An injected input wait folded the same way. |
| AC-17 click-through after fold | pass | `clickprobe` while folded: all six collapsed points (menu-left-1/2, menu-right-1/2, traffic-lights, notch) pass. |
| AC-17 hover or click brings the card back | not verified | `hovertest` did not unfold; it also does not open an idle island here, so this environment does not deliver the hover. Real clicks cannot be sent. Covered by unit tests only. |
| AC-17 answering clears it | pass | In the fold run the answer in Claude gave PostToolUse and the folded wait cleared (card=none, waiting=0 at the end). |
| AC-17 host app quit | pass | Used a separate host app I built and launched myself (`QAHost.app`, bundle id com.qa.w9host, removed afterwards), not Terminal. The log showed `host=com.qa.w9host` for its session; I added a second session without a host; killing QAHost gave the log line `wait cleared host quit`, the card went and `waiting` went from 2 to 1 (the other session kept its wait). Its leftover expect/claude processes were killed by me. |
| AC-3 unknown host | pass for the display; close click not verified | With no host app the card reads "Answer in your terminal" with a close (X) button and no Open (`qa/fold-t05.png`). Clicking the X could not be done (no click permission); unit tests only. Known host still shows Open (earlier run). |
| AC-1 | pass | Question card up within the first poll after PreToolUse (log 1.3 s after prompt submit). |
| AC-4 | pass | Plan mode: plan card appeared (11:48:30), cleared at session end after Esc. |
| AC-5 | pass | Bash permission: card with Allow/Deny/Open (reason=ok); Deny sent (`answer claude deny sent`), no file created, Claude stopped; no second card from the late notification. |
| AC-15 | pass | Question and plan show no Allow/Deny (`approvals=0`), hook prints nothing. |
| AC-11 across the fold | pass | `top` every 10 s for 100 s with a wait alert crossing the fold at 60 s: idle wakeups 0 throughout; CPU 0.5% before, one 2.1% sample at the fold, 0.3% after. |
| `swift test` | pass | 583 tests in 80 suites passed (includes the opt-in QA_LIVE test, skipped unless QA_LIVE=1; it passed when run with QA_LIVE=1). |

New observation: the pointer-rest rule means a user whose mouse sits on the island keeps any 14 s card (script or permission) on screen. Existing behaviour, not a failure.

Not run in this pass: real clicks on close/Open/Reinstall, hover or click unfold, Focus and call suppression, auto mode, VS Code, 10 minute idle.

Cleanup: prefs restored from `handson/prefs-backup27.plist` (and the debug `Perch` domain key removed), installed Perch reopened (launcher points to /Applications/Perch.app), test config settings restored, no claude, expect or debug processes left. Terminal windows 19223, 19225, 19227, 19228 and 19236 (opened by my runs; closing was refused earlier) are still open: please close them by hand. I did not touch any other Terminal window.
