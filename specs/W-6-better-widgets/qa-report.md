# QA report: W-6 Better widgets

## T-78: Clipboard tile older-copies buttons (REQ-20, AC-15)

Tested copy: `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-78/` (Debug). Perch was NOT launched.

### AC-15 table

| Point | REQs | Result | Evidence |
|---|---|---|---|
| Page size small 2 / medium 4 / large 8 | REQ-20 | pass | `AC15_pageSizePerTileSize` |
| Buttons page through all 12 items, each shown once, at all three sizes | REQ-20 | pass | new `AC15_walkingAllPagesShowsAllTwelveOnceEachSize` (walks forward then back) |
| Medium opens on 1-4, label "1 - 4 of 12", left off, right on | REQ-20 | pass | `AC15_mediumOpensOnFirstPage` |
| Two right clicks: 9-12, "9 - 12 of 12", right off, no wrap either way | REQ-20 | pass | `AC15_rightTwiceReachesLastPageAndDoesNotWrap`, `AC15_middlePageAndPartialLastPage` |
| Ends disabled (first/last), middle both on | REQ-20 | pass (logic) | the `.disabled(!canGo...)` calls are in the view; the enabled maths is unit-tested. Rendered greyed state not seen. |
| 4 or fewer items: row hidden | REQ-20 | pass | `AC15_oneOrFewerPagesHidesRow` |
| Small: one dot per page, current marked | REQ-20 | pass (logic) / not verified (look) | `AC15_smallDotsOnePerPage` checks counts and index; dot drawing not seen |
| Large: pins on every page, paging over unpinned; small/medium pins first | REQ-20 | pass | `AC15_largePinsOnEveryPage...`, `AC15_pinsAreFirstItemsOnSmallAndMedium` |
| Search / type filter first, label counts matches (7) | REQ-20 | pass | `AC15_searchAndFilterFirstLabelCountsMatches` |
| New copy on page 3 keeps page, count rises | REQ-20 | pass (maths) | `AC15_newCopyKeepsPageAndUpdatesCount`. View uses `onChange(of: total)` -> `clampToExisting`; real arrival not exercised |
| Reopen tab returns to page 1 | REQ-20 | pass (maths) / not verified (view) | `AC15_reopenResetsToPageOne`. The view resets in `.onAppear`; whether `.onAppear` fires on every reopen of the tile (vs tile staying alive in the island) needs a live check |
| Delete / narrower search clamps to last existing page | REQ-20 | pass | `AC15_clampAfterDeleteOrNarrowerSearch` |
| Paging never triggers the island swipe | REQ-20 | pass (static) / not verified (real) | new `AC15_noSwipeGestureInTile`: tile and pager source contain no DragGesture, ScrollView, scrollWheel, magnify, `.gesture(`, simultaneous or high-priority gesture. Buttons are plain `Button`s. A real trackpad check in the island was not done |
| No timer, no polling | REQ-20 | pass | `AC15_pagingHoldsNoTimer` (struct holds one Int), new `AC15_noTimerInPagingOrPager` |
| Arrow keys step page | REQ-20 | pass (logic) / not verified (real keys) | `AC15_arrowKeysStepLikeButtons`; new `AC15_keyboardAndVoiceOverWiring` checks `.onKeyPress(.leftArrow/.rightArrow)` and `.focusable()` exist. Whether the tile actually gets focus inside the island panel is unproven |
| VoiceOver: row reads "Older copies, page 2 of 3"; buttons labelled | REQ-20 | pass (text) / not verified (VoiceOver) | `AC15_voiceOverLabel`, wiring test. Button labels are "Newer copies" (left) and "Older copies" (right). Note the right button's label equals the row's prefix, which may read oddly; check with VoiceOver |
| Privacy hiding still applies | REQ-20 | pass | new `AC15_privateCopiesNeverReachPages`: concealed, transient, password-app and excluded-app copies never enter history, so never on any page or in the count |
| Manual check at small/medium/large with energy check unchanged | REQ-20 | not verified | needs the live check below |

### Failures
None found in logic or tests. No product code was changed.

### Test run (in the T-78 copy)
- `swift build`: Build complete.
- Full `swift test` (before my new file): 338 tests in 57 suites passed.
- After adding `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-78/Tests/PerchTests/ClipboardPagingQATests.swift` (4 tests): `--filter ClipboardPaging` ran 20 tests in 2 suites, all passed. The full suite was not re-run after the added file (it only reads source files and a private pasteboard).

### Applies to main? (main not modified; scratch build in `/private/tmp/claude-501/s/694256421171/scratchpad/qa78-onmain/`)
- `ClipboardTile.swift`, `ClipboardPaging.swift` and the T-78 tests are NEW files: main has no `Sources/Perch/Widgets/` and neither file exists in main or in the copy's bases (`w6/base`, `w6/base5`). So there are no text conflicts, and there is no base version to three-way diff.
- They do NOT compile on main alone. On main the first errors are: `ClipFilter` not found (ClipboardTile.swift lines 15, 24, 43). Beyond that, the tile needs `store.recents/pinned/isWatching`, `ClipboardStore.filtered`, `ClipboardExclusions`, `WidgetOptions`, `personal()` (WidgetSupport) and `TileFit`/`tileSize` wiring. Adding the copy's `Widgets/*` plus `ClipboardStore.swift` onto main then fails on `Feature.focus`, `Feature.meetingMode`, `FocusService.current/isReadable`, `LiveAction`, `PomodoroEvent`, i.e. it needs the whole W-6 plumbing (Features.swift, ActivityCenter, FocusService etc.) first.
- Merge order: land the W-6 plumbing and T-64 (clipboard store with pins, `ClipFilter`, exclusions, `WidgetOptions`) first; T-78's two files and its test files then drop in. `ClipboardTile.swift` also contains T-64 work (search, pin, forget, filter, exclusions menu), not only paging, so it must be merged as one file after T-64.
- Main differs from the copy in files these depend on: `Services/ClipboardStore.swift` (main still has the old single `clips` list, no pins/sourceApp/filter), `Views/TileViews.swift` (copy adds `.focus/.meeting/.clipboard` cases; main has `TileFit` and `tileSize`, unchanged otherwise), `Layout.swift`, `Features.swift`. Main's uncommitted edits (NotchController, Preferences, ExpandedView, etc.) do not touch the T-78 files.
- Unrelated changes in T-78 files: none. Per-app volume code (`Services/AppVolumes.swift`, `Views/AppVolumeMenu.swift`, `Tests/PerchTests/AppVolumeToggleTests.swift`, and edits in AudioDevices/ControlsPanel etc.) exists in the copy but not in main. It is not inside any T-78 file and must not be merged; merge file-by-file, never copy the tree.
- Extra test files in the copy tied to other tasks (not T-78): ClipboardFilterTests, ClipboardTileTests (T-64), DayTimeline/Focus/MeetingMode/WidgetPlumbing/WidgetTestHooks tests.

### Still needs a live check (needs a real run of Perch; not done here)
1. Medium tile with 12 copies (set "Last N copies" to 12): click right twice, confirm 9-12, right button greyed, left on page 1 greyed.
2. Small (dots) and large (pins stay on top) rendering and button hit sizes (22x20 pt).
3. Trackpad swipe over the tile and over the buttons: island page swipe behaves as before; buttons never cause a page swipe.
4. Arrow keys: tile actually receives focus in the island panel (`.focusable()` + `.onKeyPress`); no clash with other key handling.
5. VoiceOver reads "Older copies, page 2 of 3"; check the right button label "Older copies" is not confusing.
6. New copy while on page 3 (page stays); close and reopen the Clipboard tile (back to page 1; confirms `.onAppear` fires).
7. Energy check unchanged with the pager visible.

Board: AC-15 unit-level proof is complete; manual check outstanding, so T-78 is moved to blocked on the live check only.

---

## 2026-12-24: Full W-6 verification, AC-1 to AC-16 (tasks T-49, T-65, T-104)

Tested copy: `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-103/` (all of Better widgets). Perch was NOT launched; no energy check, no `defaults`, no git. Evidence is unit tests I ran plus code read. "Pass (automated)" means logic and wiring only, never a real look or a real run.

### Test run
- `swift build`: Build complete.
- Full `swift test` before my additions: Swift Testing 344 tests in 58 suites passed; XCTest (DayTimeline, ShelfPaging and others) 21 tests, 0 failures.
- After adding `Tests/PerchTests/ShelfAndBrandQATests.swift` (3 tests, in the copy only): 347 tests in 59 suites passed; XCTest 21, 0 failures. Total 368, all green.

### Per AC

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 off = no work; picker, cost line | 1, 2 | pass (automated) / energy "off" state not verified | WidgetPlumbingTests `AC1_*` (feature owns tile, off makes tile unavailable, publisher follows switch); `AC2_featureOffMeansNoListening` (Focus), `AC1_meetingModeOffMeansNotRunning`, `serviceIsRunningOnlyWhileWatching` (Clipboard). Energy state "New widgets off" needs a real run. |
| AC-2 small/medium/large, light/dark, VoiceOver, Reduce Motion | 3, 15 | NOT VERIFIED | No snapshot or VoiceOver run was possible. Only logic: `AC8_tileLayoutBySize`, `AC9_*` window tests, accessibility labels read in code. |
| AC-3 energy at or below 1.0% | 4, 16 | NOT VERIFIED | `energy-check.sh` forbidden here; needs an idle, silent Mac. |
| AC-4 no launch prompt; explain first; deny keeps working | 5 | pass (automated) | `AC4_creatingTheGateNeverAsksTheSystem`, `AC4_explainsBeforeAnySystemRequest`, `AC4_continueDoesNothingWithoutTheExplanation`, `AC4_deniedStaysDeniedAndNeverAsksAgain`, `AC4_alreadyGrantedSkipsTheExplanation`, `AC7_noPermissionAskedUnlessUserContinues`. Talking-while-muted was dropped (no `TalkingWhileMuted` file), so the design's mic-gate manual check does not apply. Fresh-bundle launch check not done. |
| AC-5 hidden while sharing | 6 | pass (automated) / live not verified | `AC5_shieldHidesOnlyWhileSharing`. Code: `.personal()` on ClipboardTile, MeetingTile, TodayPage; call activity uses `PersonalShield.hides` (ActivityViews). No `quiet:sharing` snapshot or QuickTime recording check. |
| AC-6 Focus block, DND, count, midnight | 7, 8 | pass (automated) / live not verified | FocusTests: `AC6_completionCountsAndTurnsDNDOffWhenPerchTurnedItOn`, `AC6_existingFocusIsLeftAlone`, `AC6_stoppedBlockIsNotCountedButDNDGoesOff`, `AC6_countResetsAtMidnight`, `AC6_unreadableFocusOffersPillInsteadOfAutoOff`, `AC6_missingShortcutLeavesNote`, `AC6_cleanUpTurnsOffOnlyOwnDND`, `AC6_logPersists`, plus plumbing `pomodoroEventsFollowStartSkipAndStop`/`...CompletionIsSent...`. Real countdown on the closed island, real notice and a real Shortcut not seen. |
| AC-7 Meeting mode, "Go to call", no mic | 9, 10 | pass (automated) / live not verified | MeetingModeTests: `AC7_knownAppUsingMicIsACall`, `AC7_ownAndUnknownAppsNeverCount`, `AC7_browserNeedsAMeeting`, `AC7_controlsDefaultToGoToCall`, `AC7_callActivityAppearsAndLeaves`, `AC7_elapsedTimeFormat`, `AC7_meetingModeSourceHasNoMicrophoneAccess`; my new `AC7_widgetsNeverTouchMicrophone` (six W-6 widget files contain no AVCaptureDevice, AVAudioEngine, requestAccess(.audio), AVAudioRecorder). `call:fake:on/off` and a real FaceTime call not run. No app is verified for "Leave call", so "Go to call" everywhere is correct per spec. |
| AC-8 clipboard privacy, pins, click-to-copy | 11, 12 | pass (automated) / live not verified | ClipboardTileTests: `AC8_concealedAndPasswordAppCopiesAreNeverRecorded`, `AC8_pinsSurviveRestartButRecentsDoNot`, `AC8_pinFilesAreOwnerOnly...`, `AC8_copyPutsItBackOnThePasteboardAndOnlyThere`, `AC8_copyNeverPastes`, `AC8_searchIgnoresCaseAndAccents`. Test pasteboards only; the user's clipboard was not touched. No real Passwords-app copy. |
| AC-9 day timeline | 13 | pass (automated) / live not verified | DayTimelineTests: `AC9_threeEventsGapsAndNow`, `AC9_meetingsOffMeansNoJoin`, `AC9_allDayExcludedAndEmpty`, `AC9_overlapUsesTwoLanes`, `AC9_noAccessState`, window and small-gap cases. Rendered strip, Join tap and real calendar not seen. |
| AC-10 no widget outside REQ-7..13 | 14 | pass (code read) | Widgets present: Focus, Meeting, Clipboard, Day timeline only. The T-63 board note ("REQ-14 unused") could not be checked: `team show T-63` errors (no such task on the board). The reviewer confirms. |
| AC-11 no rival comparison wording | 17 | pass for the app / one item for the reviewer | `grep -rniE` over `Sources` and `Resources`: no hits; new test `AC11_noRivalNamesInSourcesOrResources` enforces this. `docs/` has hits (rival names in `docs/PRD.md`, `docs/product/Perch Next Bets.html`, `Perch Capability Map.html`, `.build_release_report.js`). These files are tracked in git already, are internal planning docs, and are not changed by W-6. The AC greps `docs`, so the reviewer must decide whether internal docs count; none is app or store text. |
| AC-12 `swift test` green with logic tests per widget | 1-6, 16 | pass | Counts above. Tests exist for plumbing, Focus, Meeting, Clipboard (+filter, +paging), timeline and Shelf paging. |
| AC-13 clipboard exclusions | 18 | pass (automated) / live not verified | ClipboardFilterTests: `AC13_excludedAppIsNotRecordedOthersAre`, `AC13_removingFromListOnlyAffectsLaterCopies`, `AC13_emptyListExcludesNothing_concealedStillBlocked`, `AC13_removeClipsFromAppKeepsPinsAndOtherApps`, `AC13_exclusionListAddRemove`. TextEdit live check not done. |
| AC-14 type filter | 19 | pass (automated) / look not verified | `AC14_typeFilters`, `AC14_searchAndFilterTogether_emptyState`, `AC14_tileLayoutAppliesFilter`. |
| AC-15 Clipboard tile paging | 20 | pass (automated); live items below | Unchanged from the T-78 section above: ClipboardPagingTests (20 tests) plus ClipboardPagingQATests; all green in this copy. |
| AC-16 Shelf paging (both tabs) | 21 | pass (automated); user said the buttons work | ShelfPagingTests (14, XCTest): page size 3 clips / 4 files at 380, resized width and floor of 1, 7 clips `1-3` then `7`, 7 files `1-4` then `5-7`, middle page, row hidden when all fit, VoiceOver labels, per-tab page, new item keeps page, tab switch/reopen resets, clamp after remove/clear/resize, selection survives page change, no timer. View code read in `ExpandedView.swift` `ShelfWidget` (line 585 on): pager is in the top row (called before the items), buttons are plain Buttons with the four VoiceOver labels, `.onKeyPress` left/right, `.onAppear`/tab change reset, `.onChange` clamps. No ScrollView in the Shelf; my new `AC16_shelfHasNoScrollOrGestureAndNoTimer` asserts no ScrollView, DragGesture, Timer, onReceive or asyncAfter in the widget and the pager precedes the items. |

### Failures
None found. No product code was changed. Two points to note:
1. T-78 note (AC-15) that the right button's label is the same as the row prefix ("Older copies") is unchanged; Shelf uses "Later files, page 2 of 3" and "Older copies, page 2 of 3", which is as the spec asks.
2. AC-11 grep over `docs/` is not clean (internal docs, see table).

### Manual, live or energy checks still outstanding (nothing here is marked passed)
Done live: 2026-12-24 the user said "the buttons work" for the Shelf Clipboard and Files page buttons in a Debug copy. Not separately confirmed: trackpad swipe moves the island over the Shelf with no horizontal scroll, drag a file out, selection across pages, arrow keys with focus, VoiceOver, energy.
1. AC-3 / REQ-4 / REQ-16: `scripts/energy-check.sh` on an idle, silent Mac: new states 1-8, "Every new widget on", "New widgets off", all at or under 1.0%, exit 0, nothing NOT MEASURED; then `--packs` after the timeline.
2. AC-2: snapshots at small, medium, large in light and dark for Focus, Meeting, Clipboard and Today (0, 3, 8 events); VoiceOver walk; Reduce Motion and Reduce Transparency.
3. AC-4: fresh Debug bundle launches with no prompt (no `tccutil` on the user's real bundle).
4. AC-5: `quiet:sharing` snapshot on Clipboard, Meeting and Today; a QuickTime screen recording.
5. AC-6: 1-minute Focus block: countdown on the closed island, end notice, Do Not Disturb on and off through the user's Shortcut.
6. AC-7: `call:fake:on/off`, and a real FaceTime call to self; confirm "Go to call" brings the window forward.
7. AC-8 / AC-13: copy from the Passwords app (absent); pin, quit and relaunch; add TextEdit to the exclusion list and copy there.
8. AC-9: timeline with three events in a test calendar; Join on a linked event; calendar access denied line.
9. AC-14: snapshot of each filter.
10. AC-15: the seven items listed in the T-78 section.
11. AC-16 beyond the user's confirmation: two-finger swipe over the Shelf moves the island and nothing scrolls; drag a file off; select files across pages; arrow keys; VoiceOver; energy unchanged.

### Must not merge (not part of W-6)
Per-app volume (AppVolumes) code is present in this copy and is not in main: new files `Sources/Perch/Services/AppVolumes.swift`, `Sources/Perch/Views/AppVolumeMenu.swift`, `Tests/PerchTests/AppVolumeToggleTests.swift`; AppVolumes references in `NotchController.swift`, `Preferences.swift` (autoAppVolume), `AddOns/AddOnDiagnostics.swift`, `Views/SettingsView.swift`, `Views/ControlsPanel.swift`, `Tests/PerchTests/AddOnTests.swift`. Merge W-6 file by file; never copy the tree. The copy also carries other non-W-6 work (the add-ons and their tests), same rule.

Board: all three tasks stay in doing. The automated evidence passes, but AC-2 and AC-3 are not verified and many live checks are outstanding.

## 2026-12-24 (re-verify after fixes T-107 and T-108; spec re-approved 813614afbd47f4ee)

Copy under test: `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-103`. Perch was not run; no energy-check, no defaults, no git.

Run: `swift build` complete. `swift test`: 362 Swift Testing tests in 62 suites passed, XCTest 22 passed, 0 failures. QA added `Tests/PerchTests/ClipboardMenuAndWordingQATests.swift` (2 tests, copy only); with it: 364 Swift Testing tests in 63 suites passed, XCTest 22 passed, 0 failures.

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1, 2 | pass (automated) | WidgetPlumbingTests AC1_*; FocusTests AC2_featureOffMeansNoListening; MeetingModeTests AC1_meetingModeOffMeansNotRunning, AC1_oldMicrophoneListenersAreReallyRemoved; ClipboardTileTests serviceIsRunningOnlyWhileWatching. Energy state "off" not run. |
| AC-2 | 3, 15 | not verified | Layout maths pass (ClipboardFitTests AC2_tileFitsAtSmallMediumLarge, AC2_emptyTileFits; DayTimelineTests AC2_trackAndGapAdaptToAppearance). No snapshots at small/medium/large in light and dark, no VoiceOver walk, no Reduce Motion/Transparency (needs the app; barred). |
| AC-3 | 4, 16 | not verified | energy-check.sh now has the eight W-6 states (lines 221-280) but was not run (barred; needs an idle Mac). |
| AC-4 | 5 | pass (automated); fresh-bundle launch not checked | WidgetPlumbingTests AC4_*; MeetingModeTests AC7_noPermissionAskedUnlessUserContinues. No new permission code in W-6. |
| AC-5 | 6 | pass in logic only | WidgetPlumbingTests AC5_shieldHidesOnlyWhileSharing. Live screen-share/recording check outstanding. |
| AC-6 | 7, 8 | pass (automated) | FocusTests AC6_* (midnight reset, completion, DND only if Perch turned it on, 14-day prune) and AC8_quitRunsOffShortcutSynchronously, AC8_stopBeforeOnFinishedTurnsOffAfterwards. Real 1-minute block with the user's Shortcut not run. |
| AC-7 | 9, 10 | pass (automated) | MeetingModeTests AC7_* (controls default to "Go to call", activity appears and leaves, no microphone access in source), ShelfAndBrandQATests AC7_widgetsNeverTouchMicrophone. Real call (FaceTime) not run. |
| AC-8 | 11, 12 | pass (automated) | ClipboardTileTests AC8_* (concealed and password-app never recorded, pins survive restart, copy never pastes), ClipboardFitTests AC8_pinSaveIsAtomic, decision8_privacyWordingAndClearPins (history off keeps pins). Clear Pins cancel path and the real Passwords app: by hand. |
| AC-9 | 13 | pass (automated) | DayTimelineTests test_AC9_* (3 events, gaps, now, Join, no-access line). Real calendar not run. |
| AC-10 | 14 | pass | No widget outside the slice; REQ-14 unused (reviewer confirmed). |
| AC-11 | 17 | pass | ShelfAndBrandQATests AC11_noRivalNamesInSourcesOrResources; decision recorded in review.md. |
| AC-12 | 1-6, 16 | pass | Full suite green (above). |
| AC-13 | 18 | pass (automated) | ClipboardFilterTests AC13_* (5 tests). Real TextEdit exclusion by hand. |
| AC-14 | 19 | pass (automated) | ClipboardFilterTests AC14_*; new QA test AC14_typeFilterIsOneCompactMenuNotASegmentedControl (Menu at every size, no segmented control). |
| AC-15 | 20 | pass (automated) | ClipboardPagingTests AC15_* (16), ClipboardPagingQATests AC15_* (5: all 12 once each at every size, no swipe, no timer, keys, private copies), ClipboardFitTests AC15_pageSizeIsWhatFits and AC15_voiceOverRowAndButtons ("Older copies, page N of M", "Newer copies"/"Older copies"). Buttons by hand on a real tile outstanding. |
| AC-16 | 21 | pass (automated) | ShelfPagingTests test_AC16_* (14) and ShelfAndBrandQATests AC16_shelfHasNoScrollOrGestureAndNoTimer. The user confirmed the buttons work (2026-12-24). Swipe-moves-island, drag out, arrow keys, VoiceOver, energy: by hand. |

### Review findings: status
- B1 energy states: fixed in the script (states present, hooks use a temporary pins folder). Not run.
- B2 privacy wording, Clear Pins, help/keywords/index: fixed (SettingsView 1503-1553, help, index; test decision8_privacyWordingAndClearPins).
- B3 Clipboard tile clipping: fixed by test (ClipboardFitTests: small, medium, large and empty fit). Real snapshot outstanding.
- B4 merge rule: not a code change; the lead must follow the review's merge list. Note the new W-6 hunks in SettingsView/Help/Keywords/Index and energy-check.sh need the same hunks-only merge (AppVolumes hunks excluded).
- S1 listener leak: fixed (`removeListeners(on:)`, `guard isRunning`; test AC1_oldMicrophoneListenersAreReallyRemoved).
- S2 DND on quit: fixed (synchronous cleanUp; test AC8_quitRunsOffShortcutSynchronously).
- S3 quick stop: fixed (`turningOn`, `offWhenOnDone`; test AC8_stopBeforeOnFinishedTurnsOffAfterwards).
- S4 atomic pin save: fixed (temp file, 0600, replaceItemAt; test AC8_pinSaveIsAtomic).
- S5 summary: fixed ("Mute or go to your call from the island"; test AC1_summaryDoesNotPromiseLeave).
- S6 light-mode timeline: fixed (Color.primary; test AC2_trackAndGapAdaptToAppearance). Not seen in a real light snapshot.
- S7 VoiceOver row text: fixed to the spec text.
- S8 fresh install: changed to keys written only after the first launch (hasLaunchedBefore, onboardingDone, ...); tests present. See risk below.
- S9 hook pins: fixed (sandbox store in a temporary folder; test AC2_pinHookUsesATemporaryFolder).
- S10 listener scope: fixed (call apps and browsers only; only changed listeners touched). Energy cost unmeasured.

### Wording check: Features.swift line 51
Meeting mode cost line: "Listens for the microphone being used · no polling, no audio is heard". Judged against REQ-10 and REQ-1/REQ-17: it is true (the code reads Core Audio "is running" flags only, no capture, no permission) and makes no rival claim. It is acceptable. One suggestion, not a failure: "Listens for" next to "microphone" can read as hearing audio, even with "no audio is heard" after it. Plainer: "Notices when an app starts using the microphone · no polling, never hears audio". Needs the lead's choice; the test I added pins "no audio is heard" and would need the same edit.

### Risk to note
S8: `hasLaunchedBefore` is written by `Sources/Perch/main.swift` line 38 after the first launch finished (confirmed by grep). A real first-launch-then-upgrade run was not done.

### Outstanding by hand or energy (not done, not passed)
1. Energy: `scripts/energy-check.sh` on an idle Mac: eight W-6 states, then `--packs` (AC-3, REQ-4/16).
2. AC-2: snapshots small/medium/large, light and dark, for Focus, Meeting, Clipboard, Today (0, 3, 8 events); VoiceOver; Reduce Motion/Transparency.
3. AC-4: fresh Debug bundle launches with no prompt.
4. AC-5: screen share/recording hides Clipboard, Meeting, Today.
5. AC-6: real 1-minute block with Do Not Disturb Shortcut on and off.
6. AC-7: real call app (FaceTime): "Go to call" brings the window forward.
7. AC-8/13: Passwords app copy, quit and relaunch pins, TextEdit exclusion, Clear Pins cancel.
8. AC-9: three real events, Join, calendar-denied line.
9. AC-15: Clipboard tile buttons by hand at each size.
10. AC-16: swipe over Shelf moves the island; drag out; selection across pages; arrow keys; VoiceOver.

Board: T-65 and T-104 moved to done (their ACs pass on automated evidence; their live items are listed above). T-49 stays in doing (AC-2 and AC-3 not verified).
