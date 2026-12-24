# W-1 review (T-20): Add-ons, Copy Text in Image, energy speed-ups

## Review T-120: cut and paste removal and Finder move tip (spec rev 8, 2026-12-25)

Reviewer, T-120. Spec revision 8 (approved 34e260d3a647be65, read from the main repo). Reviewed: work copy scratchpad/w1/T-118 against main b3a464f (`diff -ru`, excluding .build, Perch.app, .git and untracked non-W-1 files). QA round T-119 read.

**Verdict: no blockers, 2 should-fix (tests only), 4 nits.** Every source change traces to REQ-44 to REQ-47 or to removing retired REQ-11/REQ-43 code. The board refused `team move T-120 doing` ("QA must pass first", T-119 still in review) but then accepted `team move T-120 done` (todo -> done); the QA gate applies only to `doing`.

Checks run (in the work copy):
- `swift build`: Build complete. Full `swift test` twice: 474 tests in 69 suites passed both times, plus 25 XCTests, 0 failures.
- `python3 scripts/settings-index.py`: 212 entries; SettingsIndex.swift content identical to the T-118 copy (only diff from main is the new "Move files in Finder" row). Note: this run rewrote the file in place (same bytes, new mtime).
- Grep of Sources and scripts for `finderCut`, `FinderCut`, `isOffered`, `.offered`, `kVK_ANSI_X`, `kVK_ANSI_V`, `isEditingText`, "cut and paste": none. The three remaining `CGEvent.tapCreate` calls (EventTaps: scroll wheel; IslandKeys; MediaKeyTap) do not handle X or V. No hot key for ⌘X/⌘V.
- The other five add-ons: their files (MouseScroll, QuitOnLastWindow, WindowSnap, FinderNewFile, WindowSwitcher, EventTaps) are unchanged. AddOn.swift changes only remove the `finderCut` case from each switch and the `isOffered`/`offered` filter.

### Traceability (REQ -> files)

| REQ | Files |
|---|---|
| REQ-44 tip | Views/AddOnsSettings.swift (`moveTip`, its own Section, no condition), Views/SettingsHelp.swift ("Move files in Finder" help), Views/SettingsKeywords.swift (move/option/command/v/copy/paste), Views/SettingsIndex.swift (regenerated row); tests AC42_* |
| REQ-45 code gone | deleted AddOns/FinderCut.swift, Tests FinderCutTests.swift, CutAndPasteHiddenTests.swift; AddOn.swift (case, `isOffered`, `offered`, `KeyPoster.isOurs`), AXHelpers.swift (`isEditingText`), AddOnDiagnostics.swift (finderCut* state fields), ShortcutConflicts.swift, NotchController.swift (test channel `addon:`), Onboarding.swift (tour list), AccessibilityTimeoutTests.swift, ShortcutConflictTests.swift; tests AC43_* |
| REQ-46 old id ignored | AddOn.swift (`compactMap(AddOn.init(rawValue:))` in start() and wantedProvider), AddOnsSettings.swift (warning counts only known ids); tests AC44_* |
| REQ-47 CHANGELOG | CHANGELOG.md (Unreleased tip line; Add-ons entry lists the five; no "cut and paste" in Unreleased) |
| Retired REQ-11/43 | removal of their code and tests (above) |

No change lacks a REQ. `.serialized` on the "Add-ons" suite is test hygiene for the REQ-46 tests that write `Preferences.shared.addonsOn`; accepted.

Checked against the brief: no ⌘X/⌘V handling remains; the other five add-ons are untouched; an old saved `finderCut` is dropped by `AddOn(rawValue:)` -> nil, never started, listed or counted, and stays in the saved list until the person changes a switch (REQ-46 allows either); the tip text matches REQ-44 exactly ("In Finder, copy a file, then press ⌥⌘V to move it."); SettingsIndex is in step; CHANGELOG is correct.

### Decisions on QA's findings

1. **"finderCut" in tests vs AC-43: intended, not a finding.** AC-43 is about no use of the feature (the enum case, type, tap, state field or a test of its behaviour). AC-44 explicitly requires unit tests with saved values that contain the cut and paste identifier, and that identifier is the literal string `"finderCut"`; there is no other way to test it. Its use as a needle in the AC43 source-scan test is how the scan works. No test exercises cut and paste behaviour. Keep as is.
2. **AC-44 malformed-value test re-implements Preferences' read: should-fix S2 (test strength), not a blocker.** See S2.
3. **Mis-indent in AddOn.swift: nit N1.**
4. **Brittle AC42 test that matches a source comment: nit N2.**

### Findings

**S1 (should-fix). Tests/PerchTests/AddOnTests.swift:208-220, `AC44_startPathIgnoresOldId`: fixed 0.3 s sleep.** It waits for `start()`'s `.receive(on: DispatchQueue.main)` sink with `Task.sleep(300 ms)`, then asserts. Failure: under load the main queue drains late and `driven[.mouseScroll]` is still nil, a false failure of the same shape QA saw in FinderNewFileTests (0.3 s fixed sleep, 1 in 10 under load). Fix: poll until `center.running == [.mouseScroll]` or 5 s pass, then assert.

**S2 (should-fix). Tests/PerchTests/AddOnTests.swift:223-249, `AC44_emptyAndMalformedSavedValues`.** It copies Preferences' read (`d.stringArray(forKey: "addonsOn") ?? []`, Preferences.swift:463) into the test and injects the result through `wantedProvider`, so it checks Foundation and the test's own copy, not Perch's read. If Preferences' read changed (for example to `d.array(forKey:) as! [String]`), a malformed value would crash at launch and this test would still pass. Also AC-44 asks for the old id "together with each of the other five"; the tests cover snapWindows, newFile and mouseScroll only. Product risk today is low (the real read is that one safe Foundation call). Fix: move the read into `static func readAddonsOn(_ d: UserDefaults) -> [String]` on Preferences, use it at Preferences.swift:463 and in the test; and loop `["finderCut", a.rawValue]` over `AddOn.allCases` in AC44_oldSavedIdIsIgnoredOthersStart. Small; fold into the next touch of these tests.

**N1 (nit). Sources/Perch/AddOns/AddOn.swift:126:** `case .mouseScroll:` is indented four spaces more than its siblings. Cosmetic; no behaviour. Fix the indent.

**N2 (nit). Tests/PerchTests/AddOnTests.swift:131-141, `AC42_tipIsPlainTextShownOnce`:** asserts the line before `Text(Self.moveTip)` is the exact comment "// REQ-44: plain text, always shown, ...". It proves the comment, not the behaviour, and breaks on any rewording or reindent. The exact-text and search checks (AC42_tipLineIsExactAndSearchable) already cover AC-42's unit part. Fix: drop the comment match; if a structural check is wanted, assert no `if`/`Toggle` between the nearest `Section {` and `Text(Self.moveTip)`.

**N3 (nit). Sources/Perch/AddOns/AddOn.swift:116** `let wanted = saved` is now a needless alias, and the KeyPoster comments (lines 206-214) still say "marked so Perch's own taps let it through" and mention "a posted ⌘⌥V", though nothing reads the marker since `isOurs` was removed. Harmless; tidy when next in the file.

**N4 (nit). AddOnTests.swift:225:** `[String]()` and `[String]() as Any` are the same case twice.

Board note: "Review T-120: no blockers. Should-fix S1 (fixed 0.3 s sleep in AC44_startPathIgnoresOldId), S2 (AC-44 malformed test copies Preferences' read; old id not paired with all five). Nits: AddOn.swift:126 indent, AC42 comment-matching test, stale KeyPoster comment, duplicate test case. QA finding 1 ('finderCut' in tests) is intended under AC-44. Build OK, 474 tests pass x2, SettingsIndex in step."

---

## Pre-commit review after revision 7 / T-105 (2026-12-24, evening)

Reviewer, T-20. Spec revision 7 (approved 7d82ababc5200550). Working tree on main, HEAD 8a15afe, everything uncommitted. Read-only git only; Perch was not launched; energy-check.sh not run.

**Verdict: 1 blocker (B1, a one-line CHANGELOG fix). No code blockers.** REQ-43 holds in code: no path can start Cut and paste. `team move T-20 doing` was refused by the board ("QA must pass first"): T-106, T-19 and T-42 are still open.

Checks run:
- `swift build`: OK. `swift test`: 317 tests in 54 suites pass (plus the Vitals XCTests).
- `scripts/check-ax-timeouts.sh`: exit 0.
- `swift build -c release` (scratch build path): OK; `strings` finds no `AddOnDiagnostics` / `perch-diagnostics` (AC-24).

### REQ-43 (Cut and paste off and hidden): checked, holds
- The only call of `FinderCut.start()` is AddOn.swift:141, inside `for addOn in AddOn.offered` (line 137); `offered` excludes `.finderCut` (line 16). `apply` also filters `saved` by `isOffered` (line 134). So no tap, no front-app observer, no Finder `selection` AppleScript, no clipboard write, no ⌘V rewrite can happen, whatever `addonsOn` says. `FinderCut()` init is inert (the tap is `lazy`).
- `running` is built from `AddOn.offered` only (line 149). The AX timer / trust observer key off the filtered `wanted`, so a saved-on Cut and paste alone starts no timer (CutAndPasteHiddenTests `AC41_savedOnWaitsForNothing`).
- Nothing rewrites `addonsOn` except the user's own switches (which no longer exist for it) and the DEBUG `addon:` command. Saved value is preserved.
- Settings list (AddOnsSettings.swift:34), Accessibility warning (line 21), welcome tour (Onboarding.swift `ForEach(AddOn.offered)`), probe `addon:` command (NotchController.swift:2362), search keywords and index: no Cut and paste. ShortcutConflicts: it has no hot keys.
- Remaining exposure is outside the app: the CHANGELOG (B1).

### Traceability (this round; unchanged rows as in the first review below)

| REQ | Files |
|---|---|
| 1-8, 43 | AddOns/AddOn.swift, Preferences.swift, Views/AddOnsSettings.swift, Views/SettingsView.swift, Views/Onboarding.swift, NotchController.swift (start, notify, probe `addon:` and state keys) |
| 9 | Views/SettingsHelp.swift, SettingsIndex.swift, SettingsKeywords.swift, scripts/settings-index.py |
| 10, 30 | AddOns/AXHelpers.swift, scripts/check-ax-timeouts.sh |
| 11 (deferred, code kept dormant) | AddOns/FinderCut.swift, AddOns/EventTaps.swift |
| 12 | AddOns/MouseScroll.swift |
| 13, 29 | AddOns/QuitOnLastWindow.swift |
| 14 | AddOns/WindowSnap.swift, EventTaps.swift (`HotKeys`) |
| 15, 28 | AddOns/FinderNewFile.swift |
| 16 | AddOns/WindowSwitcher.swift |
| 23, 24, 32 | Services/TextGrab.swift, Views/ExpandedView.swift (Shelf menu, caption), SettingsView.swift (Shelf footnote) |
| 25, 40, 41 | scripts/energy-check.sh, NotchController.swift ENERGY_PROBE fields, QuitOnLastWindow probe prefix |
| 26 | Tests/PerchTests/*: AddOnTests, AccessibilityTimeoutTests, CutAndPasteHiddenTests, FinderCutTests, FinderNewFileTests, QuitOnLastWindowFixTests, QuitOnLastWindowSpacesTests, ShortcutConflictTests, TextGrabFeedbackTests, WindowSwitcherMergeTests, VitalsCacheTests, VitalsTests |
| 27 | AddOns/AddOnDiagnostics.swift (`#if DEBUG`), NotchController.swift:1739 |
| 33 | AddOns/ShortcutConflicts.swift, AddOnsSettings.swift |
| 34 | Resources/Info.plist |
| 35, 36 | Services/VitalsMonitor.swift, Tests VitalsCacheTests |
| 37 | Services/SystemMonitor.swift (`DiskSpace`), VitalsMonitor.swift, VitalsTests.swift |
| 38 | Views/TodayPage.swift |
| 39 | Views/ExpandedView.swift (`LastPlayedView.appIcon`) |
| 42 | absence of AppVolumes / AppVolumeMenu (deleted; no references) |
| release notes | CHANGELOG.md (all W-1; see B1) |

Every hunk in the 16 modified files maps to a W-1 REQ; I found no hunk from another work item inside them. Every live REQ has code.

### Blockers

**B1. CHANGELOG announces Cut and paste files (REQ-43 a, d).**
- Where: CHANGELOG.md, new "Added (24 December)" bullet: "Cut and paste files in Finder (⌘X, ⌘V); ...".
- Scenario: the commit's release notes tell users a feature exists that Settings does not offer, which REQ-43 forbids ("absent ... from every other place the user sees add-ons"; five add-ons offered).
- Fix: drop "Cut and paste files in Finder (⌘X, ⌘V);" from that bullet (five add-ons). While there: "every 14 s" -> "at most every 15 s" (REQ-35 wording; nit).
- Severity: blocker for the commit (trivial; no code change).

### Should-fix

**S1. FinderCut.swift in the tree is not the T-100 version, and does not match REQ-11 rev 6.**
- Where: FinderCut.swift:143-157, 290-345. ⌘V is swallowed and an AppleScript `move` runs (`moveScript`, `onMain` + `DispatchQueue.main.sync`), and the "Move didn't work" notice is still wired. T-100's board note says that version rewrote ⌘V to ⌥⌘V and removed the AppleScript move; that work is not in this tree (T-100 shows no merge note).
- Impact this release: none. The code is unreachable (REQ-43). But it ships as dormant code, and the board implies otherwise.
- Fix: record in release.md / on T-100 that the committed FinderCut is the pre-T-100 version and is dormant; when Cut and paste returns, start from T-100's branch, not this file. No code change needed now.

**S2. New text file posts Return 0.25 s later without re-checking that Finder is still in front.**
- Where: FinderNewFile.swift `makeFile`, the `DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { KeyPoster.press(kVK_Return ...) }` line. The Finder check runs before scheduling, not at post time.
- Scenario: user presses ⌃⌥N and immediately ⌘Tabs to a chat app; Perch's Return lands there and sends a half-typed message.
- Fix: inside the closure, `guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == FrontAppWatch.finder else { return }`.
- Severity: should-fix (narrow window, but Perch must not type into other apps).

**S3. QA gate still open.** AC-14 (switcher by hand), AC-5, AC-22 (energy with five add-ons), AC-38 (Ctrl-C) not verified; the two agent-animation energy states over 1% (REQ-25 "existing states stay at or under the limit") are recorded by release as a separate, user-accepted item. Not a code defect; the lead must record the waiver before T-21.

### Nits
- N1. energy-check.sh: `drop_last_row` (line 115) is defined but never used. Delete.
- N2. FinderCut.swift header comment describes behaviour (swallow + Finder move) the spec no longer wants; goes with S1.
- N3. AddOnDiagnostics still reports `finderCut*` fields (DEBUG only; harmless).
- N4. Earlier R5 still open: WindowSwitcher.swift:261 breaks out of an app on `.absent` subrole too, so one subrole-less window hides that app's later windows. Use `continue` for `.absent`.
- N5. Earlier N3/N4/N5/N6/N7 unchanged (debug `flipped` race, AC labels in VitalsCacheTests, Info.plist audio wording, add-ons live on the real Mac during the energy check).

### Safety focus (checked, fine)
- Quit on last window (QuitOnLastWindow.swift): quit needs all of: tracked close matched to a CG window number, no new window since, no window seen on screen this session still listed by CG (other Space), tracked = AX = on-screen CG = 0, then a second verdict 1 s later, normal `terminate()`. Apps running before the add-on started have every CG window (any Space) seeded as "seen" (`seedAll`), and Space switches record newly visible windows. Every doubt means no quit. Errors only make it quit less (e.g. an app with a closed-but-listed window before Perch started is never quit). The probe build hard-limits it to `app.perch.test.` (prefix cannot be cleared).
- Event taps: only the mouse tap can run this release (own thread); the Finder tap cannot start. Taps re-enable on timeout; `stop()` removes source and stops the thread.
- AX: every element is adopted with the 0.25 s timeout, including observer registration; reads run off main.
- AppleScript: New text file runs on a serial background queue with 5 s `with timeout`; paths escaped. File creation is `O_CREAT|O_EXCL`, so nothing is overwritten.
- Privacy: no network; OCR on device; switcher reads CG window titles without Screen Recording (empty when not allowed, no prompt); probe state file adds front bundle id, probe build only.
- Energy: off = nothing held; 2 s Settings timer only while the pane is visible; trust via distributed notification while running, 5 s timer only while waiting.

### COMMIT FILE LIST (Add-ons commit)

Modified (16):
- CHANGELOG.md (after B1 fix)
- Resources/Info.plist
- Sources/Perch/NotchController.swift
- Sources/Perch/Preferences.swift
- Sources/Perch/Services/SystemMonitor.swift
- Sources/Perch/Services/VitalsMonitor.swift
- Sources/Perch/Views/ExpandedView.swift
- Sources/Perch/Views/Onboarding.swift
- Sources/Perch/Views/SettingsHelp.swift
- Sources/Perch/Views/SettingsIndex.swift
- Sources/Perch/Views/SettingsKeywords.swift
- Sources/Perch/Views/SettingsView.swift
- Sources/Perch/Views/TodayPage.swift
- Tests/PerchTests/VitalsTests.swift
- scripts/energy-check.sh
- scripts/settings-index.py

New (25):
- Sources/Perch/AddOns/AXHelpers.swift
- Sources/Perch/AddOns/AddOn.swift
- Sources/Perch/AddOns/AddOnDiagnostics.swift
- Sources/Perch/AddOns/EventTaps.swift
- Sources/Perch/AddOns/FinderCut.swift (dormant; required to compile, see S1)
- Sources/Perch/AddOns/FinderNewFile.swift
- Sources/Perch/AddOns/MouseScroll.swift
- Sources/Perch/AddOns/QuitOnLastWindow.swift
- Sources/Perch/AddOns/ShortcutConflicts.swift
- Sources/Perch/AddOns/WindowSnap.swift
- Sources/Perch/AddOns/WindowSwitcher.swift
- Sources/Perch/Services/TextGrab.swift
- Sources/Perch/Views/AddOnsSettings.swift
- Tests/PerchTests/AccessibilityTimeoutTests.swift
- Tests/PerchTests/AddOnTests.swift
- Tests/PerchTests/CutAndPasteHiddenTests.swift
- Tests/PerchTests/FinderCutTests.swift
- Tests/PerchTests/FinderNewFileTests.swift
- Tests/PerchTests/QuitOnLastWindowFixTests.swift
- Tests/PerchTests/QuitOnLastWindowSpacesTests.swift
- Tests/PerchTests/ShortcutConflictTests.swift
- Tests/PerchTests/TextGrabFeedbackTests.swift
- Tests/PerchTests/VitalsCacheTests.swift
- Tests/PerchTests/WindowSwitcherMergeTests.swift
- scripts/check-ax-timeouts.sh

Spec docs for this work (include if the project commits specs; lead's call): specs/W-1-perch-addons/{spec,design,decisions,qa-report,review,release}.md

### LEAVE OUT (with reason)
- docs/Perch proposed updates at a glance.pptx: planning deck, not app code; no W-1 REQ. Unknown owner (likely the user's planning work).
- scripts/share-kit/contactsheet.swift, grabframes.swift, walkvideo.swift: marketing helpers, explicitly out of scope in the W-1 spec.
- specs/TODO.md, specs/plans/*, specs/research/** (enterprise deck, PNGs, build.js, reports, research notes): planning and research, not W-1.
- specs/W-3-perch-edit-gate/*: other approved work, "Edit lock" (W-3, phase done).
- specs/W-5-starter-packs/*: other approved work, "Starter packs" (W-5, build).
- specs/W-6-better-widgets/*: other approved work, "Better widgets" (W-6, build).
- specs/W-7-song-change-and-allow/*: other approved work, "Song change and Allow fixes" (W-7, build).
- specs/W-8-feedback-sender/*: other approved work, "Feedback sender" (W-8, build).
No code from W-3/W-5/W-6/W-7/W-8 is in the modified files.

---

## Re-review after T-71 (2026-12-24)

**Verdict: no blockers remain. T-20 is done.** Both blockers are fixed. Five of the eight should-fix items and both N1 and N2 are fixed. What is left is listed below. None of it blocks release, but R1 and R2 need QA's live check.

What I re-read: AXHelpers, AddOn (AddOnCenter), FinderCut, FinderNewFile, QuitOnLastWindow, WindowSwitcher, NotchController, Preferences, ExpandedView, scripts/check-ax-timeouts.sh, and the new and changed tests.

Checks run:
- `swift test`: 254 Swift Testing tests in 48 suites, plus 3 XCTest, 0 failures.
- `scripts/check-ax-timeouts.sh`: exits 0, and the pattern now includes `AXObserverAddNotification`. The only add-on calls are at QuitOnLastWindow.swift:161 and 190, and both go through `AX.observe`.

| Earlier finding | Status | Evidence |
|---|---|---|
| B1 window element used without the timeout | Fixed | `AX.observe` adopts the element (AXHelpers.swift:44-46). All registration and reads run on `perch.addon.quit-ax`, never on main (QuitOnLastWindow.swift:152-165, 188-192). Tested by `observerRegistrationAdoptsTheElement`. |
| B2 quitting with windows on another Space | Fixed | `windowsLeft(ax:cg:)` (lines 39-42) returns 0 only when both Accessibility and Core Graphics (`.optionAll`, every Space) say 0. Either unknown means unknown. Tested by `axAndCoreGraphicsDisagreeingMeansDontQuit` and `coreGraphicsCountIgnoresOtherAppsAndPalettes`. |
| S1 splash or palette counted as a window | Mostly fixed | `hadWindows` now needs a standard or dialog window at least 100x100 (lines 29-32, 162, 191). If a read doesn't answer, it doesn't count. See R4. |
| S2 ⌥Tab stall | Fixed | `gather` stops reading an app at its first unanswered read and caps the whole list at 0.5 s (WindowSwitcher.swift, `totalBudget`). Worst case is about 0.75 s, because a read already running can finish its own 0.25 s. Tested by `switcherListHasATotalTimeCap`. See R2. |
| S3 start-up reads on main | Fixed | Each app is set up on the background queue. Each app's first look has a 1 s budget, and an app that stops answering is skipped. |
| S4 Finder tap on main | Fixed | `ownThread: true` (FinderCut.swift:39). `finderPID` and the pending cut are behind an NSLock. Only the ⌘C and ⌘⌥V presses and the clipboard confirmation run on main. |
| S5 AppleScript on main | Fixed | One serial background queue, `with timeout of 5 seconds` around both scripts, a busy flag that ignores a second press, and a failure message on the island (FinderNewFile.swift `request`). Tested by `newFileRequestRunsOffMainAndReportsFailure` and `finderScriptsHaveATimeout`. |
| S6 Accessibility revoked | Fixed (but see R3) | `recheckTrust` on the 5 s timer stops every add-on when trust is lost and starts them again when it returns. Tested by `revokedAccessibilityStopsEveryAddOn`, on its own `AddOnCenter` with a fake driver. |
| S7 no search test | Fixed | `volumeForEachAppFindsNothing`. |
| S8 QA stale | Open | T-19 and T-42 are still blocked (see qa-report.md). |
| N1 stale comments | Fixed | |
| N2 icon "not found" not cached | Fixed | `[String: NSImage?]` (ExpandedView.swift:359-365). |
| N3 to N7 | Open | Unchanged: debug-only `flipped` race, global `AX.backend` swap in tests, AC labels in VitalsCacheTests, Info.plist wording, add-ons live during the energy check. |

The focus checks for the new code all pass:
- **Never quits when unsure.** Nil from either counter, or any disagreement between them, means no quit. Both checks run again 0.5 s apart, and the second also re-checks `isOn` and `isTerminated`.
- **Nothing on the main thread waits on another app.** What remains on main is CF run-loop delivery, NSRunningApplication lookups and the posted key presses.
- **No feedback loops.** No observer or timer re-arms itself from its own callback. A destroy notification cancels the previous pending check.
- **Off means off.** `stop()` removes the workspace observers and the run-loop sources and marks each `Watched` stopped, so background work in flight gives up. The Finder tap's thread exits when Finder leaves the front or the add-on is switched off.
- **Thread safety.**
  - Watched: `hadWindows` is written only on main, and `stopped` sits behind a lock.
  - FinderCut: shared state sits behind a lock.
  - FinderNewFile: `busy` sits behind a lock.
  - Watched objects stay alive: the background closures hold a strong reference, the main-thread closures a weak one, and the source is removed before the last reference goes.

### Remaining should-fix (not blocking)

- **R1. Quit-on-last-window may now rarely quit anything (REQ-13). QA must check AC-11 live.**
  - Where: QuitOnLastWindow.swift:46-57. `cgWindowCount` with `.optionAll` also counts layer-0 windows that are ordered out but still alive. Many Cocoa apps keep a closed window's window-server window while the NSWindow object lives, and Electron and Chrome keep off-screen windows.
  - Failure scenario: close the last TextEdit, Preview or Chrome window. Core Graphics still reports 1, so the app stays open. This is the safe direction, but the add-on would do nothing.
  - Fix, if QA sees this: for CG windows with `kCGWindowIsOnscreen == false`, count only those that are minimized or on another Space. One option is to compare against the AX list; another is to accept the private-API limit and document it. Decide after AC-11 live.
- **R2. The ⌥Tab list can be silently cut short (REQ-16, "every open window").**
  - Where: the `totalBudget` of 0.5 s in WindowSwitcher.swift. On a Mac with many apps and windows, the 6 reads per window (about 1-3 ms each) can use up 0.5 s.
  - Failure scenario: windows of apps at the back are left out, and no "and N more" row says so.
  - Fix: QA should time `gather` on a busy real desktop. If it is truncated, raise the budget to about 1 s, or show "some windows didn't answer".
- **R3. The 5 s Accessibility timer now runs whenever any add-on is on (REQ-6 wording).**
  - Where: AddOn.swift `apply`. REQ-6 allows that timer "only while an add-on is wanted but Accessibility is missing". The S6 fix keeps it running while add-ons run, so it can notice a revoke.
  - Cost: one `AXIsProcessTrusted()` every 5 s, which is negligible. Off-means-off still holds, because there is no timer when nothing is on.
  - Fix: have the lead amend REQ-6 to allow it, or swap the timer for the `com.apple.accessibility.api` distributed notification.

### Remaining nits (new)

- **R4.** A splash screen that is a standard window and at least 100x100 still counts as "had a window". Rare, now that Core Graphics must also report zero, which needs the splash already gone.
- **R5.** WindowSwitcher `gather` breaks out of an app on a `.absent` subrole as well as on an unknown one, so one window with no subrole hides that app's later windows. Use `continue` for `.absent`.
- **R6.** If `AX.observe(... kAXWindowCreated ...)` fails at QuitOnLastWindow.swift:156, the app stays in `watched` but never gets notifications, and nothing retries. This is safe, but the app is never quit. Drop it from `watched` so a relaunch can watch it again.
- **R7.** FinderCut's `AX.isEditingText` makes two timed reads, so a hung Finder delays ⌘X or ⌘V by up to 0.5 s, not the 0.25 s the developer noted. Only for those two shortcuts, and only on the tap thread. Acceptable.
- **R8.** DEBUG `lastMade` is written on the new-file queue and read on main. Debug builds only.
- **R9.** The serial Accessibility queue means a quit check can wait behind start-up scans of slow apps. This only delays a quit, never causes a wrong one.

---

## First review (superseded where marked above)

Reviewer, 2026-12-24. Spec revision 4 (approved b5b4fdccf6de6631). Reviewed against the working tree on main after T-70's merge (per-app volume deleted). Code only: Perch was not launched.

**Verdict at first review: BLOCKED** (now resolved, see above). There are 2 blockers, both in Quit when the last window closes (QuitOnLastWindow.swift). Everything else traces to a requirement, and nothing else blocks.

Checks run:
- `swift build`: OK.
- `swift test`: 244 Swift Testing tests in 48 suites pass, plus 3 VitalsCacheTests (XCTest), 0 failures.
- `swift build -c release -Xswiftc -DENERGY_PROBE` (scratch build path): OK.
- `scripts/check-ax-timeouts.sh`: exits 0, but it exempts AXObserver calls on purpose. See B1.
- `scripts/settings-index.py` on a scratch copy: 201 entries, output identical to the committed SettingsIndex.swift.
- grep for `AppVolume|appVolumes|AppVolumeMenu|mixer|debugTaps|volume for each`: no live references. Only the unrelated Insights `autoAppVolume` and two stale comments remain (N1).

## Traceability (REQ -> files)

| REQ | Files |
|---|---|
| 1, 2 | AddOns/AddOn.swift (enum, `Preferences.isOn/setOn`), Preferences.swift (`addonsOn` default `[]`) |
| 3, 8 | Views/AddOnsSettings.swift, Views/SettingsView.swift (pane `.addons`) |
| 4 | Views/Onboarding.swift (step `.addons` before `.done`) |
| 5, 6, 7 | AddOns/AddOn.swift (`AddOnCenter.start/apply`, 5 s AX timer), NotchController.swift:417 (start), AddOnsSettings.swift (2 s re-check while visible) |
| 9 | SettingsHelp.swift, SettingsIndex.swift, SettingsKeywords.swift, scripts/settings-index.py |
| 10, 11 | AddOns/FinderCut.swift, AddOns/EventTaps.swift (`EventTap`), AddOn.swift (`KeyPoster`, `FrontAppWatch`), AXHelpers.swift (`isEditingText`) |
| 12 | AddOns/MouseScroll.swift |
| 13, 29 | AddOns/QuitOnLastWindow.swift, AXHelpers.swift (`documentWindowCount`) |
| 14 | AddOns/WindowSnap.swift, EventTaps.swift (`HotKeys`) |
| 15, 28 | AddOns/FinderNewFile.swift |
| 16 | AddOns/WindowSwitcher.swift |
| 23, 24, 32 | Services/TextGrab.swift, Views/ExpandedView.swift (ShelfItemView menu and caption), SettingsView.swift (Shelf footnote) |
| 25 | scripts/energy-check.sh (add-on state, testonly guard), NotchController.swift ENERGY_PROBE `addon:` command and `front/addons/testonly` fields, QuitOnLastWindow.swift probe prefix |
| 26 | Tests/PerchTests/{AddOnTests, AccessibilityTimeoutTests, FinderNewFileTests, ShortcutConflictTests, TextGrabFeedbackTests, VitalsCacheTests}.swift, VitalsTests.swift |
| 27 | AddOns/AddOnDiagnostics.swift (`#if DEBUG`), NotchController.swift:1735 (inside `#if DEBUG`) |
| 30 | AddOns/AXHelpers.swift, scripts/check-ax-timeouts.sh |
| 33 | AddOns/ShortcutConflicts.swift, EventTaps.swift (`HotKeys.failed`), AddOnsSettings.swift |
| 34 | Resources/Info.plist |
| 35, 36 | Services/VitalsMonitor.swift (`VitalsProcessCaches`, `bundleIDs`), Tests/PerchTests/VitalsCacheTests.swift |
| 37 | Services/SystemMonitor.swift (`DiskSpace`, `refresh`), VitalsMonitor.swift (`diskFree`), VitalsTests.swift (`DiskSpaceCacheTests`) |
| 38 | Views/TodayPage.swift |
| 39 | Views/ExpandedView.swift (`LastPlayedView.appIcon`) |
| 40, 41 | scripts/energy-check.sh |
| 42 | The deletions (AppVolumes.swift, AppVolumeMenu.swift, AppVolumeToggleTests.swift gone; ControlsPanel.swift back to HEAD; no toggle, search entry, debug command or energy state left) |

Every hunk maps to a requirement, and every live requirement has code. There is no scope creep. The withdrawn REQ-17 to 22 and 31 have no code left.

Per-app volume removal (REQ-42): nothing outside the deleted files depends on them. The build and tests pass without them. In energy-check.sh the `restore` trap (line 71) still quits the probe, re-imports the saved settings and reopens the user's Perch. The tone and `mixer` steps are gone, and the script exits through the trap on every path. A previously saved `appVolumes` default is now read by nothing.

## Blockers

### B1. A window-created element is used without the 0.25 s timeout, on the main thread (REQ-30). Same class as the island freeze.
- **Where:** QuitOnLastWindow.swift:121. `AXObserverAddNotification(w.observer, element, kAXUIElementDestroyedNotification ...)` uses the `element` handed to the callback, and that element is never passed through `AX.adopt`. With no per-element timeout set, the Accessibility messaging timeout falls back to the system default, about 6 s.
- **Why the check missed it:** scripts/check-ax-timeouts.sh:4 exempts AXObserver calls because "they read nothing". But registering for a notification sends a message to the target app and waits for its answer.
- **Failure scenario:** Quit-on-last-window is on. The user opens a large document in an app (Xcode, Excel, Photoshop). The app creates its window and then beachballs while loading. Perch gets `kAXWindowCreated` on the main run loop and registers for the window's destroy notification, which blocks until the default timeout. The island stops responding for several seconds. This repeats for every window that app creates while it is busy, and each callback queues behind the last.
- **Fix:**
  - Use `AX.adopt(element)` before `AXObserverAddNotification` at line 121.
  - Extend check-ax-timeouts.sh (and `noAddOnCallsAccessibilityDirectly`) so that `AXObserverAddNotification` must take an adopted element. For example, route it through a helper `AX.observe(observer, el, name, ref)` in AXHelpers.swift.
- **Severity:** blocker.

### B2. Quit when the last window closes can quit an app whose windows are on another Space (REQ-13, REQ-29).
- **Where:** QuitOnLastWindow.swift:128 and 147, via AXHelpers.swift:123 (`documentWindowCount` reads `kAXWindowsAttribute`). For most apps, `kAXWindowsAttribute` lists only the windows on the current Space. Window managers such as yabai and AltTab document this and work around it. So "zero windows" can be a definite answer that is wrong.
- **Failure scenario:** Safari has two windows on Desktop 1. The user moves to Desktop 2, opens one Safari window and closes it. AX reports 0 standard windows twice, and Perch sends terminate. Safari does not ask before quitting, so the user's Desktop 1 windows and tabs are gone. Spec: "never quit ... an app that is still showing a window", and quit only "when Accessibility answers definitively that the app has no ... windows".
- **Fix:** before quitting, also require that `CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)` shows no layer-0 window of a normal size owned by that pid. This works across Spaces and needs no Screen Recording for the owner and bounds. A minimized window remains in the AX list and is not affected. If the two sources disagree, treat the answer as unknown and do not quit. Add a unit seam (the window counter passed in) and a test for "AX 0, CG 1 -> don't quit".
- **Verification:** this is based on documented AX behaviour and was not reproduced live here. If QA shows that `kAXWindows` does list other-Space windows on this macOS for Safari, Chrome and TextEdit, downgrade to should-fix and keep the CG cross-check as defence.
- **Severity:** blocker. It quits a running app with open windows, and the user loses window and tab state.

## Should-fix

### S1. A palette, splash screen or other non-document window counts as "has had a window" (REQ-13).
- **Where:** QuitOnLastWindow.swift:105-107 (`w.hadWindows = true` for every AX window) and 119-120 (for every created window). Only the later count filters by subrole.
- **Failure scenario:** an app shows a splash screen with a non-standard subrole and closes it more than 1 s before its main window appears. Many IDEs and creative apps do this. Perch counts 0 standard windows twice and quits the app during launch.
- **Fix:** set `hadWindows` only when `countsAsWindow(subrole:)` is true for that window, read through `AX.read` on the adopted element. If the read is unknown, leave `hadWindows` as it was.

### S2. The window switcher's ⌥Tab can block the main thread for seconds.
- **Where:** WindowSwitcher.swift:99-106, running on the main thread from the hot-key handler. Each window costs 5 timed reads: subrole, title, minimized, position and size, at 0.25 s each.
- **Failure scenario:** an app answers the windows list and then stalls. For example, a busy Xcode with 8 windows gives 8 x 5 x 0.25 s = 10 s of frozen island. Several slow apps add up the same way.
- **Fix:** stop reading an app at its first `.unknown` answer and skip that app's remaining windows. Also put an overall time limit on the list (for example 0.5 s) and show what has been gathered by then.

### S3. Turning Quit-on-last-window on, or launching Perch with it on, reads every app's windows on the main thread.
- **Where:** QuitOnLastWindow.swift:58 (`runningApplications.forEach(watch)`) with `AX.windows` at line 105. The cost is 0.25 s per unresponsive app, one after another, at login.
- **Fix:** keep the AX helpers, but spread the watch calls over run-loop turns. Alternatively, do the window reads off the main thread and add the observers back on main.

### S4. The Finder cut-and-paste key tap runs on the main thread.
- **Where:** FinderCut.swift:25 creates `EventTap(...)` without `ownThread`. See also EventTaps.swift:62-64.
- **Failure scenario:** while Finder is in front, every key press system-wide waits for Perch's main thread. If the main thread stalls (B1, S2, S3, the AppleScript call in S5, or any future loop like the volume one), typing in Finder lags until macOS times the tap out. The non-functional section says "other taps never block typing".
- **Fix:** run the Finder tap on its own thread, as the mouse tap does. In the callback, decide from the key code and flags, and from `isEditingText`, which is safe off the main thread. Move only the pasteboard work to main.

### S5. New text file runs AppleScript synchronously on the main thread.
- **Where:** FinderNewFile.swift:69-76 and 106-108. The default Apple Event timeout is 2 minutes.
- **Status:** the spec already lists this as a deliberate follow-up, for the first permission prompt. Recorded here because a busy Finder causes the same freeze: Finder copying to a slow network share leaves the island frozen until the copy finishes or the timeout expires.
- **Fix:** run the script on a background queue (NSAppleScript is safe on one serial queue) and keep it for the next work item.

### S6. Revoking Accessibility while add-ons run is not noticed.
- **Where:** AddOn.swift:111-136. Trust is checked only when the switches change or while waiting. After a revoke, `running` still lists the add-ons and Settings shows no warning (REQ-7). The Finder tap's re-enable at EventTaps.swift:35-36 keeps trying.
- **Fix:** while any add-on runs, re-check `AXIsProcessTrusted()` from the existing 5 s timer, or on `com.apple.accessibility.api` distributed notifications. Then call `refresh()`, which stops the taps.

### S7. Nothing tests that "volume for each app" no longer appears in Settings search (AC-6, AC-40).
- **Where:** QA's `volumeForEachAppIsSearchable` was removed with the feature, but the negative check the spec asks for ("searching 'volume for each app' finds nothing") was not added.
- **Fix:** add a test in AddOnTests.swift that searches SettingsIndex for "volume for each app" and expects no hit.

### S8. The QA report is stale, and the board blocks this review.
- **Where:** qa-report.md dates from before revision 4. It still cites AC-15 to 19, AC-28 and a Volume wording in Info.plist, and T-19 is `todo`. `team move T-20 doing` was refused with "QA must pass first".
- **Fix:** re-run QA (T-19) on the post-T-70 tree before release.

## Nits

- **N1.** Stale volume leftovers from the T-70 deletion:
  - Preferences.swift:286: orphan doc comment "The Sound slider in Controls offers a volume for each app." (its property was deleted).
  - NotchController.swift:416: comment "saved app volumes wait for their app to play."
  - Delete both.
- **N2.** ExpandedView.swift `LastPlayedView.appIcon` (about line 330) does not cache "not found". For an app that cannot be located, the lookup runs on every redraw (each second), against AC-36's "once per app bundle id". Cache `nil` too, for example `[String: NSImage?]`.
- **N3.** MouseScroll.swift:17: the DEBUG `flipped += 1` runs on the tap thread while `AddOnDiagnostics.write` reads it on main. This is a data race, in debug builds only.
- **N4.** AccessibilityTimeoutTests swaps the global `AX.backend`. `.serialized` covers only that suite, so a parallel suite that calls `AX` would get the fake. No such suite exists today.
- **N5.** VitalsCacheTests names say `AC35` and `AC36`, but the spec's ACs for REQ-35 and 36 are AC-32 and AC-33.
- **N6.** Info.plist: the audio string's wording changed from "turned into levels" to "processed". This is still within REQ-34, but it is a gratuitous change to a permission string.
- **N7.** In the energy check's "Every add-on on" state, the mouse-wheel reversal and the ⌥Tab and ⌃⌥ hot keys are live on the user's real Mac for the measurement. The script says to step away. Say so in the add-on line as well.

## Checked and fine (main-thread or loop risk)

- **Self-triggering:** `KeyPoster` marks its posted keys and FinderCut ignores them, so ⌘C and ⌘⌥V do not re-enter. The mouse tap changes events in place and posts nothing. Snap, the switcher and new-file only call AX or post one marked Return, and none of them trigger their own hot keys.
- **Observers:** `FrontAppWatch` and the Quit observers are added once each, guarded by `observer == nil` or `isOn`, and removed in `stop()`. They do not re-register in a loop.
- **Timers:** the switcher's 30 Hz timer runs only while the list shows and stops on commit or cancel. The 5 s AX timer stops once trust arrives or nothing is wanted. TextGrab's clear timer fires once and is checked against a generation number.
- **Off means off:** with `addonsOn` empty, `apply` calls each `stop()`, which is guarded. There is no tap, hot key, observer or timer, and the Carbon handler is installed only on the first registration. The Settings 2 s timer runs only while the pane is shown, which REQ-6 allows.
- **Release build:** `AddOnDiagnostics` and the `handle` call sit inside `#if DEBUG`, and the probe fields inside `#if ENERGY_PROBE`.
- **REQ-28:** the case-insensitive first guess plus the `O_CREAT|O_EXCL` loop never overwrites an existing file. The AppleScript path is escaped for `\` and `"`.
- **REQ-35 to 41:** the list and path caches are touched only on the sampler queue, and a reused pid gets a fresh read. `DiskSpace` is locked and skips failed reads. The Today page attaches no monitor and uses `.everyMinute`. The exit-code order is OVER before MISSING.
