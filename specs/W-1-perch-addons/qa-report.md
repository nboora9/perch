# QA round: T-119, cut and paste removal and Finder move tip (spec rev 8)

Date 2026-12-25. Tested: work copy scratchpad/w1/T-118 (main b3a464f plus T-118; diff against main covers 11 Sources files, 6 Tests files, CHANGELOG). Main repo not edited. Legend: PASS, FAIL, NOT RUN.

| AC | REQs | Result | Evidence |
|---|---|---|---|
| 42 | 44 | PASS (live: Accessibility granted, some on); other states unit/read-only | Live debug copy: screenshot of Settings > Add-ons shows the line "In Finder, copy a file, then press ⌥⌘V to move it." once, below the cards, plain text, no switch. Live search "move file" lists Add-ons > "Move files in Finder". Unit AC42_tipLineIsExactAndSearchable, AC42_tipIsPlainTextShownOnce pass; source read: Text(Self.moveTip) sits in its own Section with no condition on trust or on any add-on. NOT RUN live: Accessibility not granted, all off. VoiceOver NOT RUN (plain Text, so it reads as is, by code reading only) |
| 43 | 45,6,10 | PASS (live partial) | Grep of Sources, Tests, scripts, README, CHANGELOG: no finderCut/FinderCut/cut-and-paste in Sources or scripts; test channel has no command or state for it; AC43_* unit tests pass; settings-index.py run twice: SettingsIndex.swift byte-identical. MediaKeyTap.swift (Services/MediaKeyTap.swift, 109 lines) read in full: only NX_SYSDEFINED media keys (sound, brightness, mute, play, next, previous), nothing for ⌘X/⌘V. The other two key taps (IslandKeys: bare arrows, space, esc only, and EventTaps for scroll wheel) and all hot keys (⌃⌥ arrows/N, ⌥Tab, ⌥Esc) read: no X or V key code. Live, Finder front, all debug add-ons: `sample` of the debug app for 3 s shows 0 event-tap frames and no cut symbols; state file shows front com.apple.finder, running [snapWindows] only. Five cards live. NOT RUN: pressing ⌘X/⌘V in Finder (nothing was pressed; no tap exists in the sample). Tour's Add-ons step not driven (unit welcomeTourOffersAddOnsLast passes) |
| 44 | 46 | PASS | Live: saved addonsOn [finderCut, snapWindows], debug copy launched with Accessibility on: no crash (no new crash report), five cards, snap switch on, state `on` shows both saved ids, `running` [snapWindows], saved list unchanged afterwards. Unit AC44_* (4 tests) pass. Weak spot: the malformed-value test re-uses Preferences' read expression on a fresh domain instead of reading through Preferences itself. NOT RUN live: without Accessibility; with each of the other add-ons |
| 45 | 47 | PASS | CHANGELOG.md Unreleased has "Settings › Add-ons shows a tip for moving files in Finder: copy a file, then press ⌥⌘V."; case-insensitive grep for "cut and paste" in Unreleased: no matches |
| 1-4, 6 (regression, five add-ons) | 1-6,9 | PASS (unit), live partial | 474 tests pass x3. Live: five cards, switch reflects saved on state, only snapWindows running with snapKeys 5 and trusted true |
| 10-14, 20, 21, 23, 24 (other add-ons) | 12-16,23,24,26,27 | PASS (unit and build only) | Covered by the green suite and the release build (assertions in AddOnTests, FinderNewFileTests, WindowSwitcher tests, AccessibilityTimeoutTests). Not re-run live this round: scroll, newfile, switcher, OCR (last live run is the 2026-12-24 report below) |
| 5, 22 | 7,8,25 | NOT RUN | Accessibility revoke and energy check not repeated |

## Failures
None for AC-42 to AC-45.

## Findings, not failures
1. Spec conflict: AC-43 says no "test use" of finderCut remains, but AC-44 requires tests that save the old id. The tests do use the string "finderCut" (AddOnTests.swift, in the AC-44 tests and the AC-43 source-scan test as a needle). Sources are clean. The reviewer should decide that this is intended.
2. FinderNewFileTests.returnPostedWhenFinderStillFront flakes on plain main (b3a464f, built from `git archive` in scratchpad/qa119-main): 6 serial runs of the full suite and 6 of the filtered suite passed; under load (14 busy loops) 1 of 10 full runs failed at FinderNewFileTests.swift:97 `posted == 1` (a fixed 0.3 s sleep after a 0.05 s delay). Reported, not fixed; the W-8 trial fix (poll up to 5 s) is the right shape. It did not fail in the 3 unloaded T-118 runs.
3. `.serialized` on the "Add-ons" suite (only change to the suite line): reasonable. Its tests write `Preferences.shared.addonsOn`; a grep of Tests shows no other suite reads or writes `addonsOn`, so serialising only this suite is enough and costs nothing (suite runs in well under a second). Does not hide the flake above (different suite). Note the AC42_tipIsPlainTextShownOnce test matches an exact comment string in the source, which breaks on any wording edit to that comment.
4. Cosmetic: AddOn.swift has a mis-indented `case .mouseScroll:` line after the edit.
5. The debug copy's Settings search showed an old "Perch quit unexpectedly" banner; it is from the existing 2026-12-24 09:39 crash report, no new report was written.

## Test run summary
- `swift test` in T-118, 3 runs: each "Test run with 474 tests in 69 suites passed" (and 25 XCTests, 0 failures), exit 0.
- `swift build -c release`: Build complete (incremental, 1.4 s).
- scripts/check-ax-timeouts.sh: ok, all Accessibility calls go through AXHelpers.swift.
- scripts/settings-index.py: 212 entries, output identical to the committed SettingsIndex.swift.
- Live: DEBUG build of T-118 at scratchpad/handson/app/Perch.app. Prefs backed up to scratchpad/handson/prefs-backup15.plist before; debug copy quit, backup imported (addonsOn is [snapWindows] again), /Applications/Perch.app reopened. No media touched, no key pressed.
- No tests added: every AC has a test already.

Verdict: AC-42 to AC-45 pass; task goes to review.

---

# QA report, W-1 Perch add-ons (T-19 live checks, T-42 energy speed-ups)

Date 2026-12-24, spec revision 4. Live checks ran in the idle window the user gave (HIDIdleTime 70 to 185 s before each live part, no "Playing audio" assertion). Debug build ran from the repo folder only (./Perch.app, now deleted); /Applications/Perch.app was never replaced. Prefs backed up first and restored: `defaults export` before and after are identical. Test-channel pokes can reset idle for a moment (the script itself and short blips at about 01:48 and 01:51 are the only times idle dropped under 8 s; one blip was flagged "Mac in use" by the energy script).

Legend: PASS, FAIL, NOT RUN (reason), WITHDRAWN. "(unit)" = unit/script half passes.

## Table

| AC | REQs | Result | Evidence |
|---|---|---|---|
| 1 | 1,2,3 | PASS | Live screenshot of Settings > Add-ons (scratchpad qa19b/ac1-addons.png): six cards, all switches off; unit everyAddOnExplainsItself, settingsHasAnAddOnsPane, freshInstallHasAddOnsOff |
| 2 | 3,5 | PASS | Live `addon:<id>:on/off` for all six: each appears in `running` on and leaves on off, no other add-on changes; finderCut+newFile on, Perch relaunched, `on` and `running` identical after relaunch |
| 3 | 4 | PASS (unit); switch sync NOT RUN | welcomeTourOffersAddOnsLast; tour not driven live |
| 4 | 6 | PASS | All off: running [], snapKeys 0, quitWatched 0, switcherShowing false; same after each on/off cycle; `sample` of test build: 0 hits for "Perch add-on tap" |
| 5 | 7,8 | NOT RUN | needs Accessibility revoked/granted (a system setting, not changed). Footnote text seen in the screenshot (REQ-8 present) |
| 6 | 9 | PASS | Earlier run: settings-index.py output identical to SettingsIndex.swift; tests pass; live search "volume for each app" shows "No settings match" |
| 7 | 10,11 | PASS (unit); live NOT RUN | renamingKeepsTextCutAndPaste, otherShortcutsPassThrough |
| 8 | 11 | PASS (unit); live NOT RUN | Finder was not driven (would type into the user's Finder) |
| 9 | 11,6 | NOT RUN | live `front` state with Finder |
| 10 | 12 | PASS | Live `scroll:3` with add-on on: scrollFlipped 1, lastScroll [-3, 0] (reversed, notched); unit smoothScrollingIsLeftAlone |
| 11 | 13 | PASS (unit); live NOT RUN | no stand-in app harness outside energy script; real apps not touched |
| 12 | 14 | PASS (unit); live NOT RUN | snapKeys 5 on and 0 off seen live; frames need a stand-in window |
| 13 | 15 | PASS | Live `newfile:` in a throwaway folder holding untitled.txt and "Untitled 2.txt": made "untitled 3.txt" empty, existing files unchanged. Finder-front ⌃⌥N NOT RUN |
| 14 | 16 | PASS (unit); live partial | Live `switcher:show` lists 4 windows front-first with (min) flags; the ⌥ hold/release keys NOT RUN |
| 15-19 | 17-22 | WITHDRAWN | volume for each app |
| 20 | 23 | PASS (unit, source-level) | offeredForPicturesOnly, copyTextOnlyForASingleSelectedPicture |
| 21 | 24 | PASS | Live `ocr:` on a generated PNG: "HELLO PERCH\nSecond Line"; blank/unreadable gives "<none>" |
| 22 | 25 | PASS (this state only) | energy-check: "Every add-on on, resting" 0.45%, not marked Mac in use or media playing; no volume state |
| 23 | 26 | PASS | `swift test`: 244 tests in 48 suites, 0 failures (252 earlier, fewer now volume tests are gone) |
| 24 | 27 | PASS | Earlier release build check (0 AddOnDiagnostics symbols); debug build answers commands, as expected |
| 25 | 28 | PASS | unit tests; live newfile case above |
| 26 | 29 | PASS | accessibilityErrorMeansDontQuit, accessibilityTimeoutMeansDontQuit |
| 27 | 30 | PASS (script+unit); live hung-app NOT RUN | check-ax-timeouts.sh exit 0; childElementCallsTimeOut |
| 28 | 31 | WITHDRAWN | |
| 29 | 32 | PASS | Live ocr of a text file named .png: ocrMessage "No text found", clipboard untouched (private test pasteboard) ; unit tests |
| 30 | 33 | PASS (unit); live conflict NOT RUN | shortcutConflicts [] in every live state |
| 31 | 34 | WITHDRAWN (REQ-34 still PASS) | plist strings: capture text mentions visualizer only; Apple Events mentions Finder |
| 32 | 35 | PASS (unit + code); live ps count NOT RUN | systemListMaxAge 14, `detailed` guard at VitalsMonitor.swift:149; test_AC35_systemListReusedUnder14sRereadAfter passes; Vitals page energy 0.90% |
| 33 | 36 | PASS (unit + code) | test_AC36_pathReReadWhenStartTimeChanges, test_AC36_endedProcessesDropped |
| 34 | 37 | PASS | oneReadingServesForAMinute passes |
| 35 | 38 | PASS (code + energy) | TodayPage has no SystemMonitor attach/detach; timeline `.everyMinute`; Today page 0.50%. Hover help not seen live |
| 36 | 39 | PASS (code) + energy 0.65% (media page) | icons cache in ExpandedView.swift; visual check NOT RUN |
| 37 | 40 | PASS (partial) | Script printed per-state table, "Mac in use" note on one row, FAIL line and exit non-zero when over limit; NOT MEASURED/INCOMPLETE path not exercised |
| 38 | 41 | NOT RUN for Ctrl-C; normal exit PASS | After a normal finish: prefs identical, probe gone, user's Perch reopened ("Settings restored", "Your Perch is running again"). Ctrl-C mid-state not tried |
| 39 | 2,9,23 | PASS | freshInstallHasAddOnsOff, copyTextOnlyForASingleSelectedPicture pass |
| 40 | 42 | PASS | Saved appVolumes=true plus a levels dict, relaunched, ran 70 s: `sample` 5 s shows main thread idle in the event loop, 0 hits for Core Audio listener/ProcessTap/AudioHardware; Settings search finds nothing; Controls render shows brightness, device picker and Sound slider with no per-app button. Source grep: only AudioSpectrum (the visualizer) creates a tap |

## Energy table (probe build, 20 s per state, limit 1.0%)

| State | % | Verdict |
|---|---|---|
| Resting, nothing happening | 0.20 | ok |
| Every add-on on, resting | 0.45 | ok |
| Agent working, wing: bird | 0.60 | ok |
| Agent working, wing: words | 1.10 | OVER |
| Agent working, wing: trail | 0.85 | ok |
| Agent working, wing: timer | 1.70 | OVER, Mac in use (does not count) |
| Agent working, wing: nothing | 0.90 | ok |
| Agent waiting for you | 1.30 | OVER |
| Agent finished, not yet seen | 0.90 | ok |
| Page 1 media | 0.65 | ok |
| Page 2 shelf | 0.35 | ok |
| Page 3 today | 0.50 | ok |
| Page 4 rings | 0.25 | ok |
| Page 5 mac | 0.95 | ok |
| Page 6 vitals | 0.90 | ok |
| Page 7 agents | 0.60 | ok |
| Resting again | 0.15 | ok |

Script ended "FAIL: 3 state(s) over 1.0%" (exit 1). Two over-limit rows count: "wing: words" 1.10% and "Agent waiting for you" 1.30% (neither is marked Mac in use). These are agent-animation states, not add-on or Vitals-speed-up states, and I did not rerun them. Pages 5 and 6 (0.95, 0.90) are close to the limit.

## Failures
1. Energy check overall FAIL (REQ-25 says existing states stay at or under the limit). Reproduce: quit nothing, step away, `./scripts/energy-check.sh` from the repo; rows "Agent working, wing: words" and "Agent waiting for you" print OVER. Needs a rerun with a fully idle Mac to rule out noise (the Mac showed two short non-idle blips during the run).

## Observations (not failures)
- Preferences.swift:286 has an orphaned doc comment "The Sound slider in Controls offers a volume for each app." with no property under it (leftover from the deletion).
- `autoAppVolume` ("Do it for me" from Insights, UsageStore.applyAppVolume) is an older, separate feature that sets the system volume; it uses no Core Audio listener or tap.
- User prefs already contained appVolumes=0 and appVolumeLevels; harmless, left as found.

## Test run summary
swift build OK. swift test: 244 tests, 48 suites, 0 failures. Energy: see table. Debug build and Perch-Energy.app deleted; /Applications/Perch.app running (pid from reopen, 0.2% CPU).

---

# Re-run 2026-12-24 (afternoon), spec rev 7, T-106 (also covers blocked T-19 and T-42)

Scope: working tree with Add-ons merged, uncommitted. No git, no Perch launch, no energy-check.sh, no defaults on com.nishant.perch, nothing touched on the user's clipboard, media or apps. Everything below is unit tests, script checks, source reading, or live evidence recorded on the board and in the earlier section above. Legend: pass, not verified, deferred, withdrawn.

## Run summary
- `swift build`: Build complete.
- `swift test`: Swift Testing 317 tests in 54 suites passed (313 before my 4 new AC-41 tests), plus 3 XCTests, 0 failures.
- `swift build -c release`: Build complete; release binary has 0 strings matching AddOnDiagnostics or "addon:".
- `scripts/check-ax-timeouts.sh`: exit 0, "all Accessibility calls go through AXHelpers.swift".
- `scripts/settings-index.py` re-run: SettingsIndex.swift unchanged (no diff).
- Info.plist: audio capture string mentions only the visualizer; Apple Events string mentions Finder and New text file.
- New tests (QA, Tests/PerchTests/CutAndPasteHiddenTests.swift): AC41_noSearchPhraseFindsIt (search "cut and paste", "cut files", "command x", "⌘X", "cut", "scissors", "move item here" finds no Add-ons hit and no index label), AC41_fiveCardsNoneIsCutAndPaste, AC41_savedOnWaitsForNothing (saved on, Accessibility missing then granted: no 5 s timer, no trust observer, nothing running, pref unchanged), AC41_withAllOthersOnlyFiveAreDriven.

## AC-41 (REQ-43), checked piece by piece
| Part | Result | Evidence |
|---|---|---|
| Settings list shows five, not Cut and paste | pass (code + unit) | AddOnsSettings.swift:34 `ForEach(AddOn.offered)`; AddOnTests everyAddOnExplainsItself (6 cases, 5 offered), AC41_fiveCardsNoneIsCutAndPaste. Not seen in a live screenshot this round. |
| Accessibility warning ignores it | pass (code) | AddOnsSettings.swift:21 counts only `isOffered` add-ons; saved-on-only no longer raises the warning |
| Welcome tour shows five | pass (code) | Onboarding.swift:407 `ForEach(AddOn.offered)`; tour not driven live |
| Settings search, help | pass (unit + source) | AC41_cutAndPasteIsNotListedTouredOrSearchable, AC41_noSearchPhraseFindsIt; grep of SettingsIndex, SettingsKeywords, SettingsHelp, Onboarding finds no cut/paste text; settings-index.py output unchanged |
| Saved on never starts: no tap, no Finder read, no clipboard write, no ⌘V rewrite | pass (unit + code) | AddOn.swift:134 `saved.filter(\.isOffered)` and loop over `AddOn.offered` only, so FinderCut.start() is never called (no other caller in Sources; grep). AC41_savedOnCutAndPasteCreatesNoTap (isOn false, tapWanted false, running empty, no watcher), AC41_savedOnWaitsForNothing. Not observed with a real sample or thread list on a launched app (not launching Perch). |
| Pref unchanged after launch | pass (unit) | AC41_savedValueKeptAndOthersStillStart, AC41_savedOnWaitsForNothing (`addonsOn` unchanged); no code path rewrites it. A real quit-and-reread was not done. |
| Other add-ons start as before | pass (unit) | AC41_savedValueKeptAndOthersStillStart (finderCut + snapWindows: only snapWindows driven), AC41_withAllOthersOnlyFiveAreDriven |
| Test channel `addon:all`/`addon:<id>` respects it | pass (code) | NotchController.swift:2362 uses `AddOn.offered` / `.filter(\.isOffered)`. Note: AddOnDiagnostics still reports finderCut debug fields (finderCutPending etc.), harmless, DEBUG only. |
Overall AC-41: pass on unit, script and code evidence; live (launched app, sample, screenshot) not verified.

## Per-AC result
| AC | REQs | Result | Evidence |
|---|---|---|---|
| 1 | 1,2,3 | pass (read with five add-ons) | Live screenshot earlier today with six cards (now five by code); unit everyAddOnExplainsItself, settingsHasAnAddOnsPane, freshInstallHasAddOnsOff pass. A screenshot of the five-card pane not retaken. |
| 2 | 3,5 | pass (earlier live, four of five unchanged code paths) | Earlier live on/off for all six; this round unit AC41_* and AddOnCenter driver tests. Not re-run live. |
| 3 | 4 | pass (unit + code); switch sync not verified live | welcomeTourOffersAddOnsLast; Onboarding.swift:407 |
| 4 | 6 | pass | Earlier live (running empty, snapKeys 0, no add-on tap in sample); this round AC41 tests show no timer or observer for a saved-on withheld add-on |
| 5 | 7,8 | not verified | needs Accessibility revoked then granted (system setting); AC-41 unit shows no warning from the withheld add-on only |
| 6 | 9 | pass | settings-index.py rerun: no diff; searches in unit tests |
| 7 | 10,11 | deferred with AC-8 (REQ-11 text editing guard kept in code; unit renamingKeepsTextCutAndPaste passes) | |
| 8 | 11 | deferred | |
| 9 | 11,6 | deferred (read with five add-ons; nothing to check for Cut and paste, see AC-41) | |
| 10 | 12 | pass | Earlier live scrollFlipped; unit aWheelNotchIsTurnedRound, smoothScrollingIsLeftAlone |
| 11 | 13 | pass | Live pass recorded on the board 2026-12-24: TextEdit two docs, close one stays, close last quits (quitCount 1, limited by testonly); the user said "okay on the quit on last window". Unit tests pass. Not live: other-Space windows (board note: not tracked), Finder/Music/Perch never quit (unit only). |
| 12 | 14 | pass (unit); live frames not verified | snapKeys 5 on / 0 off seen live earlier; snapsFillHalvesWithoutGaps, snapsWorkOnASecondScreen |
| 13 | 15 | pass | Earlier live `newfile:` test; the user reports New text file works. Unit newFilesNeverOverwrite etc. Finder-front ⌃⌥N relies on the user's report, not my own run. |
| 14 | 16 | not verified live (unit pass) | Window switcher awaits the user's hand retest (⌥Tab hold, release, ⌥Esc). Board: LIVE list showed one row each, no duplicates; unit switcher tests and WindowSwitcherMergeTests pass. Not marked passed. |
| 15-19, 28 | | withdrawn | |
| 20 | 23 | pass | offeredForPicturesOnly, copyTextOnlyForASingleSelectedPicture |
| 21 | 24 | pass | earlier live ocr; readsTextOnThisMac, aBlankPictureHasNoText |
| 22 | 25 | not verified (outstanding) | energy-check.sh not run (Mac not idle/silent). Earlier 0.45% for "Every add-on on, resting" was measured with six on. |
| 23 | 26 | pass | swift test: 317 + 3 XCTests, 0 failures |
| 24 | 27 | pass | release build: 0 AddOnDiagnostics / "addon:" strings |
| 25 | 28 | pass | FinderNewFileTests (3) pass |
| 26 | 29 | pass | accessibilityErrorMeansDontQuit, accessibilityTimeoutMeansDontQuit |
| 27 | 30 | pass (script + unit); live hung-app not verified | check-ax-timeouts.sh exit 0; childElementCallsTimeOut |
| 29 | 32 | pass | TextGrabFeedbackTests; earlier live ocr |
| 30 | 33 | pass (unit); live conflict not verified | ShortcutConflictTests pass (finderCut excluded from conflicts) |
| 31 | 34 | pass | plutil strings read above |
| 32 | 35 | pass (code + unit); live ps count not verified | VitalsCacheTests, systemListMaxAge 14 |
| 33 | 36 | pass (unit + code) | VitalsCacheTests |
| 34 | 37 | pass | oneReadingServesForAMinute |
| 35 | 38 | pass (code); hover help not seen | |
| 36 | 39 | pass (code); visual not checked | |
| 37 | 40 | pass (partial) | NOT MEASURED/INCOMPLETE path not exercised |
| 38 | 41 | not verified | Ctrl-C mid-state never run |
| 39 | 2,9,23 | pass | tests pass |
| 40 | 42 | pass | earlier live sample; source grep this round: no AppVolume use outside the older autoAppVolume feature |
| 41 | 43,6 | pass (unit/script/code); live not verified | table above |

## Outstanding (nothing here failed this round)
Live, needs the user or a quiet launched build: window switcher by hand (AC-14); AC-5 Accessibility revoke and grant; five-card Settings pane and tour screenshots and tour switch sync (AC-3); snap on a real window; Finder-front ⌃⌥N by my own run; a real sample showing no Cut and paste tap with it saved on (AC-41); quit-on-last-window on another Space.
Energy (idle, silent Mac; energy-check.sh not run today): AC-22 with five add-ons; the two agent-animation states over 1.0% earlier ("wing: words" 1.10, "Agent waiting for you" 1.30) need a clean rerun (REQ-25 says existing states stay at or under the limit); AC-38 Ctrl-C cleanup.

## Verdict
No failing AC. T-106 is not moved to done: AC-14, AC-5, AC-22 and AC-38 are not verified, and the energy rerun is outstanding. T-19 and T-42 stay blocked for the same reasons.
