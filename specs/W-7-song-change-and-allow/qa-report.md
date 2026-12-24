# W-7 QA report (T-82)

Code under test: /private/tmp/claude-501/s/694256421171/scratchpad/w7/combined (T-80 + T-81 merged). Nothing launched; no real media, agents, VS Code or ~/.claude touched.

## Results
Pass here means the AC-named automated test passes against fakes. Where only code was read, it says so.

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1, 5 | pass (model level) | SongChangeTests AC1_oneChangeLikeAMusicApp and AC1_aBrowserChangeToBStaysOneCover, run for Brave, Chrome, Safari and Brave/Chrome web apps: one artworkKey change, same kind as Music, one cover after settling. The actual views (compact, expanded) are not rendered by any test, so "one cover on screen" is checked in the model only. Manual M-2 not run. |
| AC-2 | 2 | pass | AC2_aStepByStepChangeIsOneChange (title, +0.3 s artist/album, +0.8 s cover): one key change, one KEY log line via MediaLog.tap. |
| AC-3 | 3 | pass | AC3_aLateCoverIsShownWithoutASecondChange (+2 s), AC3_aMissingCoverShowsThePlaceholderOnce (no further change for 10 s), AC3_aCoverAfterThePlaceholderDoesNotAnimateAgain. |
| AC-4 | 4 | pass | AC4_theOldCoverIsNeverAnimatedBackIn, AC4_anOldCoverResentAfterTheChangeIsIgnored. |
| AC-5 | 5 | pass (model level) | AC5_everyViewSeesOneChangeWithTheSameKey: two independent subscribers each see one change with the same key. Real TrackArtwork instances not rendered. M-1 not run. |
| AC-6 | 6 | pass, with a caveat | AC6_musicAndSpotifyAreUnchanged compares against a stored literal. I could not verify that the literal was recorded before the isWebPlayer change; the T-80 commit order cannot be checked here because the copy has no git history. |
| AC-7 | 7 | pass | AC7_allowAndDenySendTheReplyAndCloseTheCard (Claude Code and Codex, allow and deny): stub gets the tool's decision, approvals empty, onApprovalGone fired. |
| AC-8 | 8 | pass | AC8_otherActivityDoesNotCancelAWaitingRequest, AC8_sessionEndReleasesUnansweredAndTheCardSaysWhereToGo; also AC8_aNewPromptReleasesAndClosesTheCard and AC8_theConnectionClosingWithdrawsTheRequest. |
| AC-9 | 9 | pass; "closes the card" by code read only | AC9_claudeCodeInVSCodeIsNeverAnswerableAndSaysWhereToGo (no Allow/Deny, "Waiting for your OK in Visual Studio Code", activateHost stub gets com.microsoft.VSCode), AC9_aChatAppAndAScriptSayWhereToGo, AC9_noAllowWhenFromTheNotchIsOffOrTheHostIsInFront, AC9_policyReasons. The card closing on Open is the view's `onClose()` (AgentViews.swift:305-307); read, not run (no SwiftUI view test). |
| AC-10 | 10 | pass | AC10_allowOnAClosedConnectionSendsNothingAndSwitchesTheCard: .couldNotAnswer, no reply, form becomes goThere. The view only closes on .sent (AgentViews.swift:302), so the card stays and switches. Code read for the view side. |
| AC-11 | 11 | pass | AC11_aStaleHookFileSaysNeedsReinstallAndReinstallFixesIt, AC11_noHooksIsOffAndAnOldTimeoutIsStale: temp file only, needs reinstall then working. Settings page not rendered; M-5 not run. |

## Design risks
- Risk 2 (tests never control real media or browsers): pass. In MediaController.swift, `live` guards play, resumeLast, openLastApp, refreshAsync/refresh, playPause, command, seek, openPlayer, the UserDefaults writes and AudioLevels (lines 285-662). BrowserTabTitles is called only when `live` (line 517) and isFullScreen only when `live` (line 529). `aTestControllerDoesNotControlMedia` calls playPause/next/seek/openPlayer/resumeLast on a non-live controller. Residual: `appName` calls NSWorkspace.urlForApplication (a read-only lookup, no control). One thing I did not check: `next()`/`previous()` reach the guarded `command`, as design says.
- Risk 3 (no $TMPDIR/perch-diagnostics logs written by tests): pass. MediaLog.tap and AgentLog.tap divert lines. I ran the whole suite and media-log.txt kept the same mtime and size (1798081501, 189173 bytes); agent-log.txt does not exist. Note: the existing add-on diagnostics test does write addons.json there; it belongs to other work and is not part of W-7. The AgentLog tap is set per AgentAllowTests instance and never cleared, so another test that builds an AgentCenter later would still divert; harmless.

## Failures
None of the ACs failed. One thing to know: the very first `swift test` run of the session ended "311 tests in 53 suites failed with 1 issue". I did not capture which test. Seven reruns all passed (311/311), so there is an intermittent failure somewhere in the suite I could not reproduce or attribute to W-7. It may be a timing test.

## Tests added
None. Every AC has a test; the remaining gaps (real views, card close) are SwiftUI behaviour that the current test setup cannot render.

## Test run
- swift build: Build complete.
- swift test: 311 tests in 53 suites passed (7 runs: 1 with 1 unattributed issue, 6 clean). SongChangeTests plus AgentAllowTests alone: 25 tests passed.
- Not run: scripts/energy-check.sh (the Mac is in use), any app launch.

## Manual checks, NOT RUN (for the user)
- M-1: DEBUG replays `media:replay` and `media:replay:music`; one KEY and one ANIM per cover size per change; one cover after settling.
- M-2: Brave + YouTube Music (web app and tab): Next then Previous give one animation each; Music and Spotify look as before.
- M-3: Claude Code in VS Code asks for permission: card reads "Waiting for your OK in Visual Studio Code"; Open brings VS Code forward. Also try with the VS Code entry removed to decide whether the unanswerable-host rule can be dropped.
- M-4: VoiceOver reads the waiting text and "Open Visual Studio Code"; Return still allows on an answerable card.
- M-5: DEBUG build with CLAUDE_CONFIG_DIR pointing at a temp folder with a stale file: Settings, AI Agents shows "Needs reinstall"; Reinstall gives "Working".
- Energy check: scripts/energy-check.sh before and after (idle, agent states, song change).

---

## Re-test after T-98 (2026-12-24, T-98)

Code under test: `/private/tmp/claude-501/s/694256421171/scratchpad/w7/merge` (current main + W-7 final code). All 11 W-7 files are byte-identical to `w7/combined` (`cmp`). Nothing launched; no real media, browsers, agents, VS Code, defaults or git.

### Test run
- swift build: Build complete, exit 0 (incremental; the earlier release trial did the fresh build, 5 warnings outside W-7).
- Full swift test, 3 runs, each exit 0: **468 tests in 70 suites passed** (run 1, 2, 3; 3.5 s each). No "recorded an issue" in any log. Logs: `w7/qa-test-1.log`, `-2.log`, `-3.log`. The earlier intermittent "1 issue" did not reappear in 3 runs; it is still unattributed.
- 462 (release trial) + 6 new QA tests = 468.

### Review findings
| Finding | Result | Evidence |
|---|---|---|
| F-1 Stop swallowed during a live request | fixed | AgentCenter `pendingStop` + `replayStop` on withdraw/release. Test AC8_stopDuringARequestShowsWhenTheConnectionCloses (dev) plus my F1_stopFailureDuringARequestIsReplayed (failed card shown), F1_answeringDropsTheStaleStop (no stale done card after Allow), F1_aNewPromptDiscardsTheSwallowedStop. |
| F-2 expired request shows Waiting form | fixed | withdraw: age >= 570 s keeps the card and leaves the session waiting. Dev test AC9_expiredRequestKeepsTheCardAndTheSessionWaiting; my F2_earlyWithdrawClosesTheCardAndResumes (boundary: 525 s still closes), F2_expiredCardOpenGoesToTheApp. Caveat: expiry is inferred from age, so a user answering in the agent after more than 570 s also shows the Waiting form (stays until Open or session event). |
| F-3 test controller ignores Preferences | fixed (code read, MediaController.swift:525 `if !live {}` branch first) | Not tested by changing Preferences (that would write defaults). |
| F-4 shared taps, off-main suite | fixed | Taps lock-protected; SongChangeTests and SongRig `@MainActor`; AgentAllowTests clears `AgentLog.tap` in deinit. My F4_tapsAreNotLeftBehind. No data race observed in 3 runs (not proof). |
| F-5 name lookup per redraw | fixed (code read) | hostName checks `AgentHost.isKnown` first, caches unknown bundles. `displayName` is a static NSWorkspace call so call count is not testable without a seam. |
| F-6 "Connected" vs "Working" | fixed | grep: AgentViews.swift:582 and AgentsSettings.swift both "Working". |
| F-7 canAnswer comment | not changed (nit) | |

### AC table (re-verified on the merge tree, all via the full suite above)
| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1, 5 | pass (model level) | SongChangeTests AC1_*; views not rendered; M-2 not run |
| AC-2 | 2 | pass | AC2_aStepByStepChangeIsOneChange |
| AC-3 | 3 | pass | AC3_* (3 tests) |
| AC-4 | 4 | pass | AC4_* (2 tests) |
| AC-5 | 5 | pass (model level) | AC5_everyViewSeesOneChangeWithTheSameKey; real TrackArtwork not rendered; M-1 not run |
| AC-6 | 6 | pass, caveat | golden literal; pre-change recording still unverifiable (no history) |
| AC-7 | 7 | pass | AC7_* (Claude Code and Codex, allow and deny) |
| AC-8 | 8 | pass | AC8_* incl. stop replay; plus F1 tests |
| AC-9 | 9 | pass; card closing on Open by code read only | AC9_*; view `onClose` not run |
| AC-10 | 10 | pass; view side by code read | AC10_* |
| AC-11 | 11 | pass | AC11_* (temp files); Settings page not rendered |

### Tests added (merge tree only; lead to copy)
`/private/tmp/claude-501/s/694256421171/scratchpad/w7/merge/Tests/PerchTests/W7QARecheckTests.swift` (new, 6 tests): F1_stopFailureDuringARequestIsReplayed, F1_answeringDropsTheStaleStop, F1_aNewPromptDiscardsTheSwallowedStop, F2_earlyWithdrawClosesTheCardAndResumes, F2_expiredCardOpenGoesToTheApp, F4_tapsAreNotLeftBehind. Add to the commit file list.

### NOT VERIFIED
- M-1 (DEBUG replay), M-2 (Brave + YouTube Music, Music/Spotify look), M-3 (Claude Code in VS Code card and Open), M-4 (VoiceOver, Return key), M-5 (stale hook file in Settings): not run.
- scripts/energy-check.sh: not run. Whether the redraw/energy requirement holds is unmeasured.
- Rendered views (TrackArtwork instances, card buttons, Settings page): no SwiftUI view tests exist.
