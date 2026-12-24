# W-8 Feedback sender: QA report, round 3 (T-115, trial tree on main b3a464f)

Tested: /private/tmp/claude-501/s/694256421171/scratchpad/w8/merge (W-8 carried onto main b3a464f), spec d6020e03830431e6 (AC-1..AC-24). Main repo not edited. No email sent; Mail never opened. Earlier rounds are kept below unchanged.

## Verdict
All of AC-18..AC-24 pass at test level; AC-1..AC-17 regress clean. One finding to fix before this ships as accurate: the Mac model table (MacNames) lacks every M5/M6-generation code Apple now lists (see MacNames below). Pre-M5 entries are all correct. Several things need a hand check because I cannot see the screen from here (see NOT RUN).

## Results (AC-18..AC-24, new in this spec version)

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-18 | 19, 24 | pass | test_AC18_summaryFirstInOrder (ReportTextTests): title, "Sent" line, What you said, What Perch noticed, This Mac, then timeline/crash after; report.json same type/text/versions; Idea and Glitch titles. |
| AC-19 | 20 | pass | test_AC19_textIsExactlyAsTyped; code check: ReportText.build inserts text as is; the only trim is in canSend (enablement), not in the report. |
| AC-20 | 21 | pass | test_AC20_localClockInTwoZones (Europe/London BST and a second zone); no Z, no ms. |
| AC-21 | 22, 15 | pass | test_AC21_timelineLinesAreFixedSentences, test_AC21_closedTable, test_AC21_watchLogsFeatureKeyNotNumber. Pages by name, settings by name without value, crash line "Perch quit unexpectedly (crash-1.ips)". |
| AC-22 | 23, 5, 15 | pass | test_AC22_noticedSection (three sentences; log unticked still lists errors, no activity.log; "Nothing unusual"). |
| AC-23 | 24 | pass | test_AC23_thisMacLine (Mac16,12 gives MacBook Air; Mac99,9 gives plain fallback; no code). Table accuracy: see MacNames. |
| AC-24 | 25 | pass (fakes); real Mail hand-off NOT RUN | test_AC24_zipKeptUntilQuit, _sweepKeepsAnHourOldRemovesTwoDays, _failedHandOffLeavesZipInDownloadsOnly, _workFolderIsOwnerOnly. |

## Regression AC-1..AC-17

All still pass in the full suite (3 runs, below), including AC5_previewMatchesWhatIsSent, AC6_*, AC8, AC10, AC11 (feedback fakes), AC12, AC13, AC14 logApiTakesOnlyStaticStrings, AC15, AC16_batchedWrites and AC16_sourceHasNoTimers, AC17 tests and the rendered-window test QA_AC6b. Not re-proven live (no screen access): AC-16 energy-check.sh part (not run: needs Perch-Energy), AC-17 Tab order / Space / Escape / VoiceOver (code read only), real Mail compose, real Downloads and Finder reveal, crash-prompt click, picture accuracy.

## Extra checks

### Test runs
- swift test x3 on the merged tree: 562 tests in 80 suites passed each time (9.6 s, 9.6 s, 9.9 s), exit 0, no failures. A fourth run after adding my QA file: 566 tests in 81 suites passed, 18 known issues (my deliberate known-issue block).
- scripts/check-ax-timeouts.sh: ok, exit 0.
- Release build (./build.sh): built and signed. strings on the release binary: no "app.perch.diagnostics", "perch-diagnostics", "handleDiagnostics", "edit:hovermusic", "ENERGY_PROBE", "energy probe event" or "Logs-probe". The test channel is DEBUG-only (the one remaining "diagnostics" strings are the Settings help text and keyword index).
- FinderNewFileTests change: diff against main is 3 lines in Tests/PerchTests/FinderNewFileTests.swift only (poll up to 5 s for the 0.05 s timer, then a 0.1 s wait to confirm it is posted once). All Finder-related files in Sources are byte-identical to main. Test-only; stable in 4 of 4 full runs here. It still asserts posted == 1, so it is not weakened beyond the wait.

### MacNames, checked against Apple's own "Identify your ... model" pages (read today)
Sources: support.apple.com/en-us/102869 (MacBook Air), 108052 (MacBook Pro), 108054 (iMac), 102852 (Mac mini), 102231 (Mac Studio), HT202888 (Mac Pro).
- Every one of the 50 entries in the table is correct as to family. Mac16,12 is the 13-inch MacBook Air M4 (2025): correct. Mac16,13 is the 15-inch: correct. MacBookPro18,1 to 18,4 (2021 14/16-inch) confirmed on Apple's MacBook Pro page. Mac14,8 (Mac Pro 2023) correct; MacPro7,1 (Intel) falls back through the prefix rule to "Mac Pro"; Intel iMac, Mac mini, MacBook Air/Pro codes also resolve through the prefix rule.
- MISSING (Apple lists them; MacNames returns nil, so the report says plain "Mac" for these): MacBook Air Mac17,3 and Mac17,4 (M5, 2026); MacBook Pro Mac17,2, 17,6, 17,7, 17,8, 17,9, 17,10, 17,11, 17,12, 17,13 and Mac18,1; iMac Mac18,3 and Mac18,4; Mac mini Mac17,16 and Mac18,5; Mac Studio Mac17,14 and Mac17,15. Not a spec failure (REQ-24 requires the fallback, and it works), but a tester on any of these will see a bare "Mac". Suggested fix: add these 18 lines. My test QA_macNamesCoverM5AndM6Models lists them inside withKnownIssue; remove the wrapper when the table is updated.
- Other gaps, minor: no entry needed for Intel (prefix rule). The 12-inch MacBook (MacBook10,1 etc.) falls back to "Mac".
- Apple's pages are the only source used; I did not check the machine-readable names.

### Privacy
- Structural: PerchLog.note/error take StaticString (compile-time literals); every call site is a literal; the only dynamic text is a setting key name from a closed list. ReportText.sentence maps words to fixed sentences and falls back to a generic sentence for anything unknown; setting names and page names come from closed tables (settingNames, Feature titles). The attached activity.log is the rendered timeline (fixed sentences), not the raw log file.
- Test: new QA_zipFilesCarryNoOutsideTextAndReportTxtEqualsPreview builds a real zip with hostile log entries (URL, window title, file path and a setting value inside the log words, a crash file named with a computer name). Zip holds exactly report.txt, report.json, island.png, activity.log, crash-1.ips; none of the markers appears in any name or in report.txt, report.json, activity.log; the raw model code appears only in report.json; report.txt in the zip equals plan.readableText (the preview and email body string). Passes.
- Observation, not a failure: report.json always also carries timeZone (e.g. "Europe/London"), chip, memoryGB and macName beyond the five fields named in REQ-6; these match what report.txt already shows by REQ-19/24, so I treat them as in spec. The crash file itself (when ticked) contains the user folder path; the window says so.
- Live: the DEBUG copy's real activity.log was 0600 in a 0700 folder and held only fixed lines ("started version 0.9.0 build 3", "feedback window opened", "error: update check failed", "settings opened").

### Live check (DEBUG copy at /private/tmp/claude-501/s/694256421171/scratchpad/handson/app, from the merged tree)
- Prefs backed up to /private/tmp/claude-501/s/694256421171/scratchpad/handson/prefs-backup14.plist before; installed Perch quit; debug copy launched; diagnostics channel opened the Send feedback window (a 480 x 449 normal-level window appeared on screen, seen through the window list) and the crash variant; the on-disk log was checked. Afterwards the debug copy was quit, prefs restored with defaults import, /Applications/Perch.app reopened (running). The only difference between the backup and the restored prefs is the byte order inside the shelfItems value as the running app re-saves it. The test left no files in Application Support (Logs folder removed). Media playback was not touched. No send was triggered.
- NOT RUN: seeing the window (no screen-recording permission here; screencapture fails), clicking Send/Preview, Tab/Space/Escape, real Mail or Downloads fallback, VoiceOver, energy-check.sh. The AX dump from the diagnostics channel gives only an empty group for the window (SwiftUI builds the tree lazily), same as round 2.

## Failures
None against spec AC-1..AC-24. Follow-up (not blocking by spec): update MacNames with the 18 M5/M6 codes above.

## Files added by QA (tests only)
Tests/PerchTests/FeedbackQAPrivacyTests.swift (copy: /private/tmp/claude-501/s/694256421171/scratchpad/w8/qa3/FeedbackQAPrivacyTests.swift), in the trial tree only; carry it to main with the rest.
Run logs: /private/tmp/claude-501/s/694256421171/scratchpad/w8/qa3/run1.txt, run2.txt, run3.txt, ax.txt, release.txt.

---

# Earlier rounds (kept)

# W-8 Feedback sender: QA report (re-run after review fixes, T-101)

Copy tested: /private/tmp/claude-501/s/694256421171/scratchpad/w8/T-101 (not main). Spec version 67dde66e75b2883b. Perch, Mail and Finder were not launched; no email sent; energy-check.sh not run.
The previous report is saved at /private/tmp/claude-501/s/694256421171/scratchpad/w8/qa2/qa-report-previous.md.

## Results

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1 | pass (unit); live click NOT RUN | AC1_menuHasOneSendFeedbackAndNoCrashItem, AC1_settingsIndexHasSendFeedback |
| AC-2 | 2 | pass | AC2_typesAndSendEnabling, AC2_crashTickedEnablesSend |
| AC-3 | 3 | pass | AC3_extrasDefaults |
| AC-4 | 4 | pass | AC4_collectedLine; the line is also seen in the rendered window (OCR): "...Nothing is sent until you press Send." |
| AC-5 | 5 | pass (model/plan level); live preview sheet NOT RUN | AC5_previewMatchesWhatIsSent, AC12_readableTextNamesLeftOut |
| AC-6 | 6, 15 | pass | AC6_offHasOnlyFiveFields, AC6_markersNeverAppear, AC6_clipboardMarkerNeverInReport, AC6_reportCodeNeverReadsClipboardOrWindows, AC6_nonPerchFileNamesNeverOffered. B1 fix verified (below). The marker tests are partly structural because the code has no path for outside text. |
| AC-6b | 6 | pass | New QA_AC6b_renderedWindowShowsPictureLineAndPictureOff: renders the real SendFeedbackView in a window, reads the pixels back with Vision text recognition, and finds "A picture of the island" and "The picture may show what the island shows at that moment, such as the current song or a meeting." (output: qa2/ocr.txt). Picture off by default: model.includePicture == false (AC6b_pictureOffAndLinePresent). The developer's own test is weaker (accepts source text containing "SendFeedbackModel.pictureNote"); the QA test does not depend on it. Not seen: the checkbox pixel state (the rendered PNG came out blank, the OCR works from the bitmap). Off is asserted on the model the toggle is bound to. |
| AC-7 | 7 | pass (size, no permission API); picture accuracy NOT RUN | AC7_sizeMatchesIslandNotScreen, AC7_sourceDoesNotCaptureScreen, IslandPictureTests |
| AC-8 | 8 | pass | AC8_cancelDoesNothingSendCallsOnce, AC8_noSendMeansNothingHappens, AC8_sendIgnoredWhenDisabled, S5_doubleSendIsIgnored |
| AC-9 | 9 | pass | AC9_zipHoldsReportsAndOnlyTickedFiles |
| AC-10 | 10 | pass (fake service); real Mail NOT RUN | AC10_composeOpenedOnceWithRecipientSubjectBodyAndZip |
| AC-11 | 11 | pass (fakes); real Downloads/Finder NOT RUN | AC11_* tests. S4 (late failure after the window has closed) is only partly covered, see below. |
| AC-12 | 12 | pass | AC12_overTenMegabytesIsTrimmed, AC12_logLosesOldestLines, AC12_underLimitCrashFileKept, AC12_readableTextNamesLeftOut |
| AC-13 | 13 | pass (service + model); real prompt click NOT RUN | AC13_crashOfferedOnce, S7_crashPromptReusesOpenWindow |
| AC-14 | 14, 15 | pass | AC14 tests in PerchLogTests, AC14_logApiTakesOnlyStaticStrings |
| AC-15 | 16 | pass | AC15 tests in PerchLogTests |
| AC-16 | 17 | partial: test part pass, energy part NOT RUN | AC16_batchedWrites, AC16_sourceHasNoTimers. energy-check.sh was not run (it would launch Perch-Energy). |
| AC-17 | 18 | partial: Command-Return, Return, Tab-in-text-box pass; Tab order, Space, Escape, VoiceOver NOT RUN live | See below. |

## Focus points

- B1 pass: ReportService.isAttachable accepts only .ips and .crash; .hang/.spin/.diag are rejected. B1_neutralCrashNamesAndNoHangFiles builds a bundle from "Perch_2026-12-24-101503_Nishants-MacBook-Pro.ips" and checks that report.txt, report.json and the unzipped folder hold only "crash-1.ips", and that "Nishants" appears nowhere. The crash toggle shows a note that the file contains the user folder path.
- S1 pass: the real log activity.log was modified 2026-12-24 08:43:14 before the first swift test run and is still 08:43:14 after four full runs (one before and three after adding my test) and my filtered runs. S1_realActivityLogUntouched checks it inside the suite; the model now takes an injected PerchLog and the test writes to a temp Logs folder.
- S2 pass by reading: PerchLog.defaultFolder uses "Perch/Logs-probe" under -D ENERGY_PROBE (build.sh adds that flag for the energy build) and energy-check.sh removes that folder. Not run, so not proven live. The unit tests do not compile ENERGY_PROBE.
- AC-17:
  - Command-Return: new QA_AC17_commandReturnSendsReturnDoesNot orders a real window with the real view to the front, sends Return and Command-Return key events through window.performKeyEquivalent. Plain Return: 0 sends; Command-Return: handled and exactly 1 send on the fake mail service. Pass.
  - Return in the text box: AC17_tabLeavesTheTextBoxAndTypesNoTab (developer's) shows insertNewline adds "\n" and does not send. Pass.
  - Tab: same test: in the real TabLeavingTextView, insertTab and insertBacktab call selectNextKeyView / selectPreviousKeyView and type no tab character. Pass (S6 fixed). Whether Tab then visits each toggle and button in turn with macOS keyboard navigation on was NOT checked; it needs a live window.
  - Space on toggles / type picker, and Escape: standard SwiftUI Toggle, Picker and .keyboardShortcut(.cancelAction); read in code only, not exercised.
  - Labels: every control has .accessibilityLabel in the source. AC17_everyControlHasALabel is still a constant list (weak). My attempt to read labels from the rendered window's accessibility tree gave only an empty group (SwiftUI builds it lazily when no assistive client is attached), so label presence is code read, VoiceOver NOT RUN.

## Failures

None found.

## Not checked live

Window look and the checkbox pixel state, real Mail compose with the attachment and temp-zip cleanup (S3), real Downloads fallback and Finder reveal, the late compose failure path (S4: the controller-level note when the window is already closed), clicking the real crash prompt, menu and Settings entries opening the window, picture accuracy, Tab order across all controls, Space and Escape, VoiceOver, and energy-check.sh (AC-16 energy part, S2 live).

## Test run summary

- swift build: Build complete.
- Full swift test before my additions: 333 tests in 57 suites passed, exit 0 (qa2/run1.txt).
- Added Tests/PerchTests/FeedbackQAViewTests.swift (2 tests, tests only, in the T-101 copy only; must be carried to main). Full swift test x2 after: each 335 tests in 58 suites passed, exit 0 (qa2/run2.txt, run3.txt).
- The new test writes ocr.txt and window.png into qa2 (scratchpad), and orders one test window to the front briefly inside the test process.
- Real activity.log mtime unchanged across all runs.
