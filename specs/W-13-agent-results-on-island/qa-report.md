# W-13 QA report (T-175, offline pass; combined build re-checked 2026-12-26)

Build under test: /private/tmp/claude-501/s/694256421171/scratchpad/w13/build (T-169..T-173, T-179). The user's running Perch, /Applications, prefs and Claude settings were not touched. No live Claude session, no energy run (pending T-174 and the idle window).

Full suite: `swift test` -> "Test run with 637 tests in 86 suites passed" (log: /private/tmp/claude-501/s/694256421171/scratchpad/w13/qa/test-full.log). No crash seen. Plus 1 QA test added (W13QARenderTests, 48 renders), file: /private/tmp/claude-501/s/694256421171/scratchpad/w13/build/Tests/PerchTests/W13QARenderTests.swift (not yet in the repo tree).

## Results

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1 | pass (logic) / pending (live card) | AgentResultCommandTests.test_AC1_resultTypes, AgentResultTests.test_AC1_eachTypeGivesOneCard and _startedGivesNoCard; renders show green check, red octagon, orange branch per type. Real client run: all six forms and --started exit 0, no output. |
| AC-2 | 2 | pass | Client: `--result banana` and bare `--result` rc=0, empty output (sandboxed run). Tests: AgentResultTests.test_AC2_unknownTypeIsIgnoredAndLoggedWithoutText, AgentResultCommandTests.test_AC2_unknownTypeSendsOnlyUnknown. The log line itself is checked by unit test only, not on a live Perch. |
| AC-3 | 3 | pass | test_AC1/AC3_oneLineIsCleanedAndCut (140 incl. ellipsis, control chars, line break), test_AC3_wordsPerType; renders of 300+ char text show one truncated line, headline per type. |
| AC-4 | 4 | pass (stub) / pending (real Open) | test_AC4_openOrCheckYourTerminal, test_AC4_noticeGetsNoReply (no reply/decision). Renders: known host has Open + close; unknown host "Check your terminal" + close, no Open, no Allow/Deny. Real app activation not run (would move the user's windows); old W-9 live test needs QA_LIVE=1, skipped. |
| AC-5 | 5 | pass (unit, 0.15 s fold) / pending (real 1 min, menu bar free) | test_AC5_decisionFoldsAndUnfolds, _dismissDecisionLeavesOtherCards, test_AC5_decisionHaltsCountsAndClears, _joinedDecisionSurvives...; real minute and menu-bar clearance need the live check. |
| AC-6 | 6 | pass | AgentResultTests.test_AC6_joinedSuccessSkipsTheFinishedCard, test_AC6_stopFailureRules. |
| AC-7 | 7 | pass | test_AC7_noJoinGivesItsOwnCard, _twoOpenCandidatesDoNotJoin, _repeatWithinTenSeconds (10 s vs 30 s), test_join_prefers.... Seen again in my renders: a repeated notice inside 10 s showed no second card. |
| AC-8 | 8 | pass | test_AC8_stopTextIsNeverAResult; no code path reads last_assistant_message for a type (source grep). |
| AC-9 | 9 | pass | test_AC9_hidingReasonsForEveryType, _logWordIsFixed, test_AC9_decisionHeldWhileWatchedReshows. Real Focus/call not exercised. |
| AC-10 | 10 | pass | test_AC10_switchIsOnByDefault, _switchOffShowsNothingAndStopStillShowsDone, _gateDoneSwitchDoesNotHideSuccessResult. Switch off with the real command not run (needs a live Perch). |
| AC-11 | 11 | pass (text) / not verified (UI) | AgentResultSettingsTests (three-type command, one-sentence instruction). The Settings page was not rendered and the Copy buttons were not clicked. No code path writes instruction or Claude files (source grep: no file writes in the notice path). |
| AC-12 | 12 | pass | AgentResultPrivacyTests (log lines fixed words, text not in activity log/defaults/files, memory only, no transcript open, no file/network calls in notice code). My grep after the runs for a render string ("long module name") in ~/Library/Application Support/Perch, ~/Library/Logs, ~/Library/Preferences: no hits. Source grep of AgentCenter/AgentModel: no URLSession, NWConnection, contentsOfFile, transcript_path. Network traffic capture not run. |
| AC-13 | 13 | pass (static) / pending (10-minute measurement) | test_AC13_noticeHandlingStartsNoTimerOrPolling, _repeatMemoryIsPrunedByCallNotByTimer. The measured run is T-173 in the idle window. |
| AC-14 | 14 | pass (Perch absent) / pending (Perch running) | Real built client, socket blocked: rc=0, empty output, 22-25 ms wall (including sandbox-exec; an empty `/usr/bin/true` costs 18 ms). Running-Perch added time not measured. |
| AC-15 | 15 | pass | test_AC15_oldFlagsStillAccepted; client with --failed, --needs, --started, no flag, --title rc=0 empty. |
| AC-16 | 16 | pending | Live check (T-174) not run. |
| AC-17 | 17 | pass | test_AC17_importantBypassOnlyForFailedAndDecision, test_AC17_typeByImportantByHidingTable. |
| AC-18 | 18 | pass | Client: PERCH_NOTIFY=off rc=0 empty; OFF also rc=0 empty (cannot tell from outside it still sends, unit test does: test_AC18_perchNotifyOff checks off -> nil, OFF/on/0/empty/unset -> payload). |

Non-functional: accessibility partly checked (the card has a spoken label per type, symbols differ per type; VoiceOver itself and Reduce Motion not run). Performance (card within 2 s): pending live.

## How the client was run safely
Built binary: build/Perch.app/Contents/MacOS/Perch --agent-hook notify ..., under `sandbox-exec` with a profile that denies connecting to the user's real agents.sock (and all IP), and HOME pointed at an empty temp folder. I first proved the profile blocks the real socket (a connect attempt returned "Operation not permitted"). Files: /private/tmp/claude-501/s/694256421171/scratchpad/w13/qa/deny.sb, /private/tmp/claude-501/s/694256421171/scratchpad/w13/qa/run.sh. Nothing reached the running Perch. Accepted-by-Perch behaviour (a card appearing from the real command) therefore comes from unit tests only.

## Renders
48 PNGs plus OCR text in /private/tmp/claude-501/s/694256421171/scratchpad/w13/qa (ocr.txt): 3 types x known/unknown host x short/long text x light/dark x normal/largest text size. I looked at six of them (success dark, failed light, decision long dark with no app, decision long light, failed unknown light). Findings: headline names the type, symbol and colour differ per type, one line with trailing ellipsis for long text, Open + close for known host, "Check your terminal" + close (no Open) for unknown host, long title cut with ellipsis; readable in light and dark. The "largest text size" renders are identical to the normal ones because the card uses fixed point sizes (macOS has no Dynamic Type); this is not a failure, noted so nobody assumes it was tested.

## Failures
None found.

## Notes (not AC failures)
- The test suite leaves many `app.perch.test.opts.*.plist` files in ~/Library/Preferences (279 present now). Not W-13 specific, but it fills the user's Preferences folder.
- Running `--agent-hook claude` with no stdin waits for input (expected, it reads the hook payload); I hit it once by mistake.
- Not verified, pending the idle window: AC-16 live table, real fold at 1 minute, real Open/activation, real Settings page and Copy, switch-off with a live Perch, running-Perch command timing, 10-minute energy run, VoiceOver, Reduce Motion, network capture.

## Combined build re-check (W-13 + W-12 on main 6a37e1f), 2026-12-26

Build under test: /private/tmp/claude-501/s/694256421171/scratchpad/combo/build. Nothing in /Applications, the running Perch or com.nishant.perch was touched; Perch was not quit; the energy check was not run.

Test runs (all `swift test --no-parallel`, each log has the "Test run with N tests ... passed" line):
- Lead runs: np1.log, np2.log, np3.log: "Test run with 668 tests in 91 suites passed" (3 of 3); p1.log (parallel) 668 passed.
- My run: /private/tmp/claude-501/s/694256421171/scratchpad/combo/qa/full.log: "Test run with 672 tests in 92 suites passed after 61.798 seconds" (668 + the 4 W-12 QA frame tests, which needed a throwaway `qaSetUsage` seam in a scratch copy of UsageStore.swift; the seam was reverted, the original is byte-restored, and the W-12 QA test file is kept out of the tree at combo/qa/W12QAFramesTests.swift.keep).
- W-13 renders re-run (PERCH_QA_RENDER=1, 1 test passed): 48 PNGs in combo/qa/w13 are pixel-identical to the earlier w13/qa renders, and the OCR text is identical. Every W-13 AC row above therefore holds in the combined build, with the same live-only limits.

Release build string check: `swift build -c release` (log combo/qa/rel.log, "Build complete") then `strings` on combo/qa/rel/out/Products/Release/Perch: `app.perch.diagnostics` 0, `perch-diagnostics` 0, `handleDiagnostics` 0, `app.perch.test` 0, `notice:success` and `notice:clear` 0, `ENERGY_PROBE` 0. Positive control: the Debug test bundle contains `app.perch.diagnostics` once, so the check can detect it. The test channel is behind `#if DEBUG`, as spec non-functional requires.

W-12 Screen Time (still holds): the W-12 source files (UsageStore, Screen Time page and tiles, app types) are byte-identical in the combined copy to scratchpad/w12/build; only the agent files, Preferences, IslandState, NotchController, AgentsSettings, SettingsHelp and SettingsIndex differ (the W-13 side and the merge). All W-12 tests pass in the 672-test run. I re-rendered 108 Screen Time frames (Today and Week pages, rings/summary/detailed styles, tiles, Settings > Insights) to combo/qa/w12 and compared with w12/qa/after: page-index.txt and menu-items.txt are identical; 88 PNGs differ at pixel level, and I looked at four pairs (empty page, four-apps week, four-apps today, a tile, long-name summary). Every difference is a clock effect because the earlier frames were made in the evening and these just after midnight: the current-hour marker moved, the by-hour bars from the 6 AM sample data are hidden because those hours are still in the future, the "more than usual by now" figure changed, and the weekday labels shifted by one day. Totals, type breakdown, app rows, layout, tiles and settings are unchanged. Re-run after 6 AM for a byte-level match if wanted.

energy-check.sh merge: `bash -n` passes. The backup (`defaults export`, line 93) comes before both writes (`agentsResultNotices`, `featuresImportant` at lines 119-123 and `screenTimeStyle` at 129), and the trap restores with `defaults import`. FAIL, restore is not exact: I tested the same export / change / import sequence on a throwaway defaults domain, and `defaults import` merges. A key that did not exist at backup time and was written afterwards is left behind (`featuresImportant` stayed). An old snapshot of the user's prefs (scratchpad/qa-live-prefs-backup.plist, 2026-12-23) has no `agentsResultNotices` and no `featuresImportant`, so after a run those two keys would stay set and `screenTimeStyle` could stay at "detailed" instead of the user's own value or the default. The same gap already existed for `focusUsesDoNotDisturb` and `clipboardLimit` on main. Suggested fix for the developer (not applied by QA): after the import, for each key the script wrote, `defaults delete` it if the backup plist does not contain it (`plutil -extract <key> raw backup.plist` fails). Not run against the real domain.

## Verdict
All offline-checkable ACs pass, in the combined build too (see above). One script defect found: energy-check.sh does not restore keys that did not exist at backup (see "energy-check.sh merge"). Not moved to done: AC-5 (live part), AC-13, AC-14 (running), AC-16 and parts of AC-4/9/10/11 stay pending, so the task is left in doing.

## Known gaps
- An unrelated script that runs in the same folder and the same app as a Claude Code turn can join that turn and hide its plain "finished" card. Joining is by folder and app only; an exact session id would remove this. The spec allows it, so it is accepted for now.

## Live check (T-174, REQ-16)

Claude Code 2.1.348, terminal CLI (haiku), test config dir with the kit hooks merged in (backup restored afterwards). Log: /private/tmp/claude-501/s/694256421171/scratchpad/live174/log.jsonl. Installed Perch 4890084 was not touched.

| Item | Result | Evidence |
|---|---|---|
| Turn A (message) | pass | UserPromptSubmit then Stop; Stop had `last_assistant_message` len 30, not empty |
| Turn B (tools only, `ls`) | pass | PreToolUse, PostToolUse, Stop with `last_assistant_message` len 78 |
| Long answer | pass | Stop `last_assistant_message` len 4645 (about 700 words), not truncated at that size |
| Extra event seen | note | `SubagentStop` fires after each Stop in this CLI |
| env-probe.sh (no PERCH_LIVE_BIN) | pass, with caveat | pwd is the live dir; `CLAUDE_CODE_SESSION_ID` equals the hook session id; ancestors include `claude`. Caveat: the probe env also showed `CLAUDE_CODE_ENTRYPOINT=claude-vscode`, inherited from the harness that launched the CLI, so it does not show what a clean terminal sets. |
| AC-14 `perch-hook notify` timing | pass | needs-decision and failed both ran via the agent's Bash tool: real 0.014 s, exit 0 (expect-captured output; user 0.007 s, sys 0.004 s). Printed nothing beyond the timing wrapper. |
| Yellow/red cards on the island, joined to session (REQ-6) | not verified | `screencapture -R` returned "could not create image from rect" (no screen-recording permission for this shell), so the island could not be seen. The commands did run while the CLI was the foreground app. |
| Decision card folds after about 1 min | not verified | same reason |
| "Check your terminal" / Open label (REQ-4) | not verified | same reason |
| REQ-9 hold-back while terminal frontmost | not verified | same reason |
| Codex | gap | `codex` not installed |
| VS Code | gap | not launched, to avoid the user's open VS Code |

Needs a human: run the two notify commands from a terminal Claude session, with Perch visible, and look at the island.

### Live check: user hands-on (2026-12-26)
- A needs-decision notice sent from a Claude Code session Perch follows (the lead's VS Code session) showed a yellow card labelled Claude Code: joined to the session (REQ-6, AC-6). It was held back while VS Code was in front and appeared once the user switched away (REQ-9).
- An earlier card labelled "Script" came from a notice not sent inside a followed session. That is the expected fallback (REQ-7).
- Gap: Codex is not installed.
