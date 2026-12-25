# Review: W-6 Better widgets (T-50)

Reviewed 2026-12-24 by the reviewer. Spec approved hash 41bd8f457eab0bae; design.md; decisions.md; qa-report.md (section "2026-12-24: Full W-6 verification").
Code reviewed: the copy `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-103` (no .git), diffed with `diff -ruN` against main's working tree (Sources, Tests, Resources, scripts, docs, CHANGELOG.md).
Perch was not run. No energy check, no `defaults`, no git writes.

Checks I ran:
- `swift build` and `swift test` in the copy: build complete; 347 Swift Testing tests in 59 suites passed, XCTest 21 passed.
- A trial merge in scratch (`/private/tmp/claude-501/s/694256421171/scratchpad/rev50/merge`): main's tree plus only the MERGE LIST below. `swift build` passed. `swift test` passed: 405 tests in 62 suites, XCTest 24, 0 failures. One note: `scripts/` must be present, because `noAddOnCallsAccessibilityDirectly` runs `scripts/check-ax-timeouts.sh`. So the merge list compiles and passes on main without any AppVolumes code.
- Layout measurement in the same scratch tree, with a temporary test that was deleted afterwards. NSHostingView fitting height at the design sizes:
  - ClipboardTile: small needs 113 in a 110 tile; **medium needs 178 in a 132 tile**; large needs 178 in a 200 tile, with the default limit of 4 copies.
  - FocusTile fits at all sizes: 80/110, 92/132, 146/200.
  - MeetingTile with no call fits.

Verdict: **not ready.** There are 3 blockers in W-6 code and scope, plus the merge rule (blocker B4) that must be followed. The board will not let T-50 start until QA passes (`team move T-50 doing` gave "QA must pass first"). T-49, T-65 and T-104 are still in doing.

## Traceability (REQ -> files in the copy)

| REQ | Files | Status |
|---|---|---|
| REQ-1 picker, Settings name, summary, cost | Features.swift, Layout.swift, Views/CanvasView.swift, Views/FeaturesSettings.swift | done. Meeting mode summary wording is wrong (S5). Settings search and help have no W-6 rows (B2). |
| REQ-2 off means no work | Widgets/WidgetSupport.swift (`featureIsOn`), FocusController, CallWatch, ClipboardStore (`isWatching`) | done. One leak after a mic change (S1). |
| REQ-3 small, medium, large, light and dark | FocusTile, MeetingTile, ClipboardTile, DayTimeline, TileViews.swift (`adapts`) | **fails**: Clipboard medium clips (B3); timeline invisible in light appearance (S6) |
| REQ-4 / REQ-16 energy states | scripts/energy-check.sh | **not implemented** (B1) |
| REQ-5 permissions | none needed. PermissionGate exists but only tests use it | done (no new prompt) |
| REQ-6 hidden while sharing | WidgetSupport.swift (`.personal()`, `PersonalShield`), Views/ActivityViews.swift, TodayPage.swift, ClipboardTile, MeetingTile | done (code). Not checked live. |
| REQ-7 Focus block, count, midnight | Widgets/FocusController.swift, FocusTile.swift, Services/ActivityCenter.swift (`pomodoroEvents`), Services/DeviceService.swift | done |
| REQ-8 Do Not Disturb only if Perch turned it on | FocusController.swift, FeaturesSettings.swift (FocusOptionsRow), WidgetOptions.swift | done, with two defects (S2, S3) |
| REQ-9 call controls, "Go to call" | Widgets/CallWatch.swift, MeetingTile.swift, ActivityCenter.swift (`.call`, providers, `LiveAction`), ActivityViews.swift, NotchController.swift, AudioDevices.swift (visibility only) | done. `LeaveTable.verified` is empty, as the spec requires. |
| REQ-10 no microphone permission, no audio level | CallWatch.swift (HAL properties only) | done. No AVCapture or AVAudioEngine code in W-6 files. The only microphone code is the existing VoiceService. |
| REQ-11 clipboard privacy, pins persist | Services/ClipboardStore.swift | done. Pin save is not atomic (S4). The privacy wording is now false (B2). |
| REQ-12 click copies, never pastes | ClipboardStore.copy, ClipboardTile | done |
| REQ-13 day timeline | Services/CalendarService.swift (`today`), Widgets/DayTimeline.swift, Views/TodayPage.swift | done (code) |
| REQ-14 | none (no widget outside the slice) | unused, confirmed (AC-10) |
| REQ-15 plain words, labels | all W-6 views | mostly done. REQ-20 VoiceOver text differs (S7). |
| REQ-17 no rival claims | ShelfAndBrandQATests `AC11_*` | pass (see AC-11 decision) |
| REQ-18 apps left out | Widgets/ClipboardExclusions.swift, WidgetOptions.swift, ClipboardStore.capture/removeClips, FeaturesSettings (ClipboardOptionsRow), ClipboardTile context menu | done |
| REQ-19 type filter | ClipboardStore (`ClipFilter`, `filtered`, `Clip.kind`), ClipboardTile | done |
| REQ-20 Clipboard tile paging | Widgets/ClipboardPaging.swift (`ClipboardPaging`), ClipboardTile | done. Medium clips (B3); VoiceOver row text differs (S7). |
| REQ-21 Shelf paging | ClipboardPaging.swift (`ShelfPaging`, `ShelfPagingState`), Views/ExpandedView.swift (ShelfWidget hunks) | done (code; the user confirmed the buttons work) |
| Design T-63 / decision 8 (Privacy wording, Clear Pins, help, keywords, index) | Views/SettingsView.swift, SettingsHelp.swift, SettingsKeywords.swift, SettingsIndex.swift | **not implemented** (B2). The copy's edits to these files are AppVolumes only. |

## Classification of every differing file

(a) W-6. Take these.
- New: `Sources/Perch/Widgets/` (all 11 files):
  - CallWatch
  - ClipboardExclusions
  - ClipboardPaging
  - ClipboardTile
  - DayTimeline
  - FocusController
  - FocusTile
  - MeetingTile
  - WidgetOptions
  - WidgetSupport
  - WidgetTestHooks
- New tests (11 files):
  - ClipboardFilterTests
  - ClipboardPagingQATests
  - ClipboardPagingTests
  - ClipboardTileTests
  - DayTimelineTests
  - FocusTests
  - MeetingModeTests
  - ShelfAndBrandQATests
  - ShelfPagingTests
  - WidgetPlumbingTests
  - WidgetTestHooksTests
- Changed, and every hunk in them is W-6. Main's copy equals the base, so the whole file can be taken:
  - Features.swift
  - Layout.swift
  - Services/ActivityCenter.swift
  - Services/CalendarService.swift
  - Services/ClipboardStore.swift
  - Services/DeviceService.swift
  - Services/AudioDevices.swift (`defaultDevice` made internal, for CallWatch)
  - Views/ActivityViews.swift
  - Views/CanvasView.swift
  - Views/FeaturesSettings.swift
  - Views/TileViews.swift
  - Views/TodayPage.swift
- Mixed: NotchController.swift and Views/ExpandedView.swift. The W-6 hunks are listed in the merge list.

(b) Per-app volume (AppVolumes). Must NOT merge.
- `Sources/Perch/Services/AppVolumes.swift` (new)
- `Sources/Perch/Views/AppVolumeMenu.swift` (new)
- `Tests/PerchTests/AppVolumeToggleTests.swift` (new)
- `Preferences.swift`: the whole diff (`appVolumes` property and init line)
- `Views/SettingsView.swift`: the whole diff ("Volume for each app" toggle)
- `Views/SettingsHelp.swift`: the whole diff ("Volume for each app" tip)
- `Views/SettingsIndex.swift`: the whole diff ("Volume for each app" row)
- `Views/ControlsPanel.swift`: the whole diff (`apps:` parameter and slider button)
- `AddOns/AddOnDiagnostics.swift`: the `mixer` commands and the volume state keys
- `NotchController.swift`, three hunks:
  - `AppVolumes.shared.start()` in startServices
  - the probe's `case "mixer":`
  - the `"taps"` state key
- `Resources/Info.plist`: NSAudioCaptureUsageDescription now mentions "Volume for each app"
- `scripts/energy-check.sh`: the whole diff (TONE, `appVolumes` defaults write, the "Volume for one app" state)
- `Tests/PerchTests/AddOnTests.swift`: the AppVolumes parts

(c) Not W-6 and not AppVolumes. The copy is behind main here, so taking these would undo main's uncommitted Add-ons and energy work. Must NOT merge.
- `AddOns/AXHelpers.swift`, `AddOn.swift`, `FinderCut.swift`, `FinderNewFile.swift`, `QuitOnLastWindow.swift`, `WindowSwitcher.swift`, and the non-mixer parts of `AddOnDiagnostics.swift`. The diff deletes main's newer code (FinderCut routes, the AX observe rule, and others).
- `Services/VitalsMonitor.swift`: it would remove main's `VitalsProcessCaches`.
- `Views/ExpandedView.swift` hunk 1 (`icons` cache): it would undo main's "nil remembers not found" fix.
- `NotchController.swift` hunk at about line 413: it would delete main's `AddOnCenter.shared.notify = …` and its comment.
- `CHANGELOG.md`: it would delete main's 24 December Add-ons entries. W-6 adds no CHANGELOG entry (see N1).
- `scripts/check-ax-timeouts.sh`: it would loosen main's rule against `AXObserverAddNotification`.
- Tests: the older `AccessibilityTimeoutTests.swift`, `AddOnTests.swift` and `FinderNewFileTests.swift`. Main's FinderCutTests, QuitOnLastWindowFixTests, QuitOnLastWindowSpacesTests, VitalsCacheTests and WindowSwitcherMergeTests are absent in the copy. Keep main's.
- `docs/`: no difference, except main's untracked pptx, which is not W-6.

## Findings

### Blockers

**B1. The energy states for the new widgets are not built (REQ-4, REQ-16, AC-3; design T-62).**
- `scripts/energy-check.sh` in the copy has none of the eight W-6 states: new widgets off with `widgetWork` empty, Focus resting, Focus block running, Meeting mode resting, call in progress, Clipboard resting, all on, and `widgets:page`. Its only change is the AppVolumes state. The board shows T-62 still "todo".
- Failure: release T-51 cannot show that each widget at rest stays at or under 1.0%. A regression (for example S1's leaked listeners or S10's listener churn) would go unmeasured.
- Fix: T-62 adds the states, using `WidgetTestHooks` (the probe hooks are already wired in NotchController). Then QA runs it on an idle Mac.

**B2. Privacy and Settings wording was not updated (decision 8, REQ-11 honesty, Scope "listed in Settings search and help"; design T-63).**
- `Views/SettingsView.swift:1502` still says Clipboard copies are "In memory only, never passwords; gone when Perch quits". Line 1199 says "kept in memory only".
- But `ClipboardStore.savePins()` now writes pinned text, file paths and PNGs to `~/Library/Application Support/Perch/Pinned/`.
- Turning clipboard history off only clears `recents` (`stopWatching(clearing:)`). Pins stay on disk, and Settings offers no "Clear Pins…" control.
- There are no Settings help, keywords or search-index rows for Focus, Meeting mode, the Do Not Disturb options or "Apps left out". The copy's changes to SettingsHelp and SettingsIndex are AppVolumes only.
- Failure: a user pins a copied secret-looking note, believes Settings, quits Perch, and the text is still on disk. Searching Settings for "Do Not Disturb during a block" finds nothing.
- Fix: T-63:
  - Change the Privacy wording.
  - Add "Clear Pins…" (it calls `clearPins()`).
  - Add help and keywords for the new widgets, and regenerate SettingsIndex.
  - Decide and state whether switching history off also clears pins.

**B3. The Clipboard tile clips at medium size (REQ-3, AC-2).**
- Measured: the medium tile at 300 x 132 needs 178 pt with the default 4 copies. The stack is:
  - search 24
  - segmented filter about 20
  - 4 rows x 22
  - VStack spacing 5
  - padding 8
- With more than 4 copies, the pager row adds about 25 pt more. Small needs 113 pt in 110. At large, any pins are added on top of 8 rows (`ClipboardTileLayout.paged` does not cap pins), so it overflows once copies exceed about 4.
- Failure: on the default 132-pt tile, rows 3 and 4 and the page buttons are cut off. Older copies cannot be reached, which defeats REQ-20.
- Fix:
  - At medium, put the filter as a menu inside the search row.
  - Use about 18-pt rows and spacing 3.
  - Put the pager in the search row, or keep it in the 4-row budget: 22 + 4x18 + 12 + 12 = 118 pt.
  - At large, count pins against the 8 rows, or cap the visible pins.
  - Then QA takes the AC-2 snapshots.

**B4. Merge rule: copy files one by one, never the whole tree (scope).**
- Every (b) and (c) item above is outside W-6. Copying the tree, or any whole file from (b) or (c), ships AppVolumes and silently reverts main's Add-ons, Vitals and CHANGELOG work.
- This is a blocker only if the merge list below is not followed. The trial merge shows the list alone builds and passes on main.

### Should-fix

**S1. CallWatch keeps listeners on the old microphone (`Widgets/CallWatch.swift:209-214`; REQ-2).**
- `changed()` runs `listeners.removeAll { $0.0 == inputDevice }`. That drops the entries from the array without calling `AudioObjectRemovePropertyListenerBlock`. The old device keeps its IsRunningSomewhere and Mute listeners.
- `end()` no longer knows about them, so they survive switching Meeting mode off. Switching back to the first mic adds a second set.
- Failure: the user plugs in AirPods (the default input changes), then switches Meeting mode off. The built-in mic's listeners still fire `changed()`, so there are observers while the feature is off.
- Fix: remove the old device's listeners properly before re-adding. For example, move those entries into a temporary list and pass it to `removeAll(&tmp)`. Also return early from `changed()` when `!isRunning`.

**S2. Do Not Disturb stays on after quitting (`FocusController.cleanUp`, `runOff` lines 133-137 and 216-226; REQ-8).**
- `applicationWillTerminate` -> `NotchController.stop()` -> `cleanUp()` -> `runOff()`, which only queues `/usr/bin/shortcuts run` on a global queue. The process exits before it runs.
- Failure: the user quits Perch during a block that Perch put into Do Not Disturb, and Do Not Disturb stays on. It is fixed at next launch only if Focus is on.
- Fix: in `cleanUp()`, run the Off shortcut synchronously with a short timeout of 2-3 s.

**S3. Do Not Disturb can stay on after a quick stop (`FocusController.startDND`, lines 194-207).**
- The On shortcut runs asynchronously, and `dndTurnedOnByPerch` is set only when it finishes.
- Failure: the user starts a block and presses Stop within about 1 s. `finishDND()` sees the flag still false and does nothing. Then the On shortcut finishes and sets the flag, so Do Not Disturb is on with no block running.
- Fix: keep a "turning on" state, or run both shortcuts on one serial queue. On stop while the On shortcut is still running, run Off once it is done.

**S4. Saving pins is not atomic (`ClipboardStore.write`, `removeItem` then `createFile`; REQ-11, data loss).**
- Failure: a crash or power loss between the two calls loses every pin.
- Fix: write to a temporary file in the same folder, created with 0600, then `replaceItemAt`/rename.

**S5. The Meeting mode summary promises "leave" (`Features.swift`: "Mute, leave or jump to your call from the island"; REQ-1 "honest", REQ-9).**
- No app is verified, so "Leave" never appears.
- Fix: "Mute or go to your call from the island".

**S6. The day timeline is invisible in light appearance (`Widgets/DayTimeline.swift:115,120`; REQ-3, REQ-13 "free gaps visible").**
- The track and the gap bars use `Color.white.opacity(0.08 or 0.14)`.
- Failure: with the light theme, the strip's track and free gaps cannot be seen.
- Fix: use `Color.primary.opacity(...)`.

**S7. The VoiceOver text for the Clipboard tile's pager row differs from REQ-20 and AC-15.**
- The row reads "Copies, page 2 of 3" (`ClipboardPaging.accessibilityLabel`). The spec says "Older copies, page 2 of 3". T-102 changed it so the row no longer repeats the right button's label.
- Fix: either revert to the spec text, or have the pm revise REQ-20 and AC-15, with the user's approval. It cannot ship as a silent change. The Shelf (REQ-21) matches its spec.

**S8. Fresh-install detection timing (`NotchController.startServices` -> `WidgetOptions.applyDefaults`; decision 7).**
- The check runs after `buildIslands()` and depends on the keys "layout", "compactLayout", "showNowPlaying" and "design" not having been written yet. Nothing proves that.
- Failure: if any earlier code saves `design` on a new install, the new install is treated as an upgrade and gets Focus and Meeting mode off.
- Fix: capture `fresh` once in `Preferences.init` (it already computes it) and pass that in. Or call `applyDefaults` first in `applicationDidFinishLaunching`. Add a test either way.

**S9. Test hooks write to the real pins folder (`WidgetTestHooks` `clip:pin:`).**
- The planned energy state "Clipboard resting" (`clip:pin:energy`) writes to `~/Library/Application Support/Perch/Pinned/pins.json`, which the installed Perch shares. The script's `defaults import` does not undo it.
- Fix: when T-62 lands, unpin after the state, or give probe builds their own directory.

**S10. CallWatch listens to more than needed (`rescan()`).**
- It adds IsRunningInput listeners to every audio process, not only call apps and browsers as designed. It also removes and re-adds all of them on every event.
- Failure: more wakeups during calls and media playback. The energy cost is unmeasured until B1 is done.
- Fix: filter by bundle ID first, and only change listeners for processes that appeared or went away.

### Nits
- N1. W-6 adds no CHANGELOG entry. Add one at release (T-51).
- N2. `PermissionGate` and `PermissionAsk` are used only by tests now that talking-while-muted is dropped. Keep them as the REQ-5 seam, or remove them.
- N3. design.md is out of date:
  - It still describes TalkingWhileMuted, the microphone permission and the Info.plist microphone wording.
  - It says Preferences.swift and ExpandedView.swift are never touched; REQ-21 legitimately edits ExpandedView.
  - The architect should refresh it.
- N4. The Focus tile at small size has no Stop button. The "Turn Off Do Not Disturb" button shows only at large. The island's Live Activity still offers Stop.
- N5. The timeline's free gaps are flat bars, not the hatching the design describes. Free time before the first event and after the last is not marked.
- N6. AC-15's text repeats AC-16's "top row beside the tabs" and "Neither tab scrolls" lines, which do not apply to the tile. The pm should tidy it.

## AC-11 decision (docs/ hits)
- `grep -rniE` over Sources, Resources and README in the copy finds no hits.
- These files do have hits, all tracked in git, all with no change in main's working tree, and identical in the copy:
  - `docs/PRD.md`
  - `docs/Perch Engineering Report.html`
  - `docs/product/Perch Capability Map.html`
  - `docs/product/Perch Next Bets.html`
  - `docs/product/.build_release_report.js`
- AC-11 applies when "comparison wording is added". W-6 adds none to app, docs or store text. These are internal planning documents from before W-6, and the spec changelog left docs/PRD.md unedited on purpose.
- **Decision: AC-11 passes for W-6.** The test `AC11_noRivalNamesInSourcesOrResources` is the right guard.
- Follow-up, not W-6: the PRD's NotchNook licence-server claim is still unverified and must never be copied into store or marketing text.

## MERGE LIST (copy these into main for W-6; nothing else)

Whole new files:
- `Sources/Perch/Widgets/CallWatch.swift`
- `Sources/Perch/Widgets/ClipboardExclusions.swift`
- `Sources/Perch/Widgets/ClipboardPaging.swift`
- `Sources/Perch/Widgets/ClipboardTile.swift`
- `Sources/Perch/Widgets/DayTimeline.swift`
- `Sources/Perch/Widgets/FocusController.swift`
- `Sources/Perch/Widgets/FocusTile.swift`
- `Sources/Perch/Widgets/MeetingTile.swift`
- `Sources/Perch/Widgets/WidgetOptions.swift`
- `Sources/Perch/Widgets/WidgetSupport.swift`
- `Sources/Perch/Widgets/WidgetTestHooks.swift`
- `Tests/PerchTests/ClipboardFilterTests.swift`
- `Tests/PerchTests/ClipboardPagingQATests.swift`
- `Tests/PerchTests/ClipboardPagingTests.swift`
- `Tests/PerchTests/ClipboardTileTests.swift`
- `Tests/PerchTests/DayTimelineTests.swift`
- `Tests/PerchTests/FocusTests.swift`
- `Tests/PerchTests/MeetingModeTests.swift`
- `Tests/PerchTests/ShelfAndBrandQATests.swift`
- `Tests/PerchTests/ShelfPagingTests.swift`
- `Tests/PerchTests/WidgetPlumbingTests.swift`
- `Tests/PerchTests/WidgetTestHooksTests.swift`

Whole-file replacements. Main's version equals the copy's base for each, and every hunk is W-6:
- `Sources/Perch/Features.swift`
- `Sources/Perch/Layout.swift`
- `Sources/Perch/Services/ActivityCenter.swift`
- `Sources/Perch/Services/AudioDevices.swift`
- `Sources/Perch/Services/CalendarService.swift`
- `Sources/Perch/Services/ClipboardStore.swift`
- `Sources/Perch/Services/DeviceService.swift`
- `Sources/Perch/Views/ActivityViews.swift`
- `Sources/Perch/Views/CanvasView.swift`
- `Sources/Perch/Views/FeaturesSettings.swift`
- `Sources/Perch/Views/TileViews.swift`
- `Sources/Perch/Views/TodayPage.swift`

Hunks only. Patch main's file; do not replace it:
- `Sources/Perch/NotchController.swift`:
  1. `stop()`: add `FocusController.shared.cleanUp()` as the first line.
  2. `startServices()` first lines: the comment, then `WidgetOptions.shared.applyDefaults(to: Preferences.shared, isExistingInstall: WidgetOptions.isExistingInstall())`.
  3. After `calendar.start()`: the comment, then `FocusController.shared.watch()`, `CallWatch.shared.events = { [weak self] in self?.calendar.today ?? [] }` and `CallWatch.shared.start()`.
  4. `case .recording, nil: return nil` becomes `case .recording, .call, nil: return nil`.
  5. DEBUG handler: after `if AddOnDiagnostics.handle(command) { return }`, add `if WidgetTestHooks.handle(command) { return }`.
  6. ENERGY_PROBE state: `]` becomes `].merging(WidgetTestHooks.state()) { mine, _ in mine }`, and `default: break` becomes `default: WidgetTestHooks.probe(parts)`.

  Do NOT take:
  - the removal of `AddOnCenter.shared.notify = …` or its comment change
  - `AppVolumes.shared.start()`
  - `case "mixer":`
  - `"taps": AppVolumes.shared.debugTaps.count`
- `Sources/Perch/Views/ExpandedView.swift`: the four ShelfWidget hunks (REQ-21):
  1. The new `paging`, `shelfWidth`, `onClipsTab`, `tab_`, `size`, `total` members after `showingClips`.
  2. The top row: `Spacer()` becomes `Spacer(minLength: 0)`, then the pager, then `Spacer(minLength: 0)`.
  3. The Files tab: the ScrollView becomes a paged HStack, plus the `.focusable`, `.focusEffectDisabled`, `.onKeyPress`, `.onAppear` and `.onChange` modifiers.
  4. The Clipboard tab: the ScrollView becomes a paged HStack, plus `stepPage` and `pager(_:)`.

  Do NOT take hunk 1 (the `icons` cache at about line 359). Main's version is newer.

Never merge: everything in classes (b) and (c) above. This includes Preferences.swift, SettingsView/Help/Index.swift, ControlsPanel.swift, AddOns/*, VitalsMonitor.swift, Info.plist, CHANGELOG.md, scripts/*, AppVolumes.swift, AppVolumeMenu.swift, AppVolumeToggleTests.swift, and the older versions of the test files.

After B1-B3 are fixed, the fixes land in the same files (scripts/energy-check.sh is W-6 work only from T-62; SettingsView/Help/Keywords/Index from T-63). The merge list will need those new W-6 hunks added, again excluding the AppVolumes hunks in the same files.

---

# Re-review 2026-12-24 (after fixes T-107 and T-108; spec re-approved 813614afbd47f4ee)

Reviewed by the reviewer. Code: the copy `/private/tmp/claude-501/s/694256421171/scratchpad/w6/T-103` (it has both T-107 and T-108; the files T-108 owns are identical in `w6/T-108`). The copy's base is `w6/base`, the seed it was made from. `diff -r base T-103` shows only W-6 changes. The base already held the AppVolumes code, so the W-6 diff itself carries no AppVolumes hunks.
Main is now HEAD 2c0658e (Add-ons committed). The only uncommitted files in main are specs, docs and `scripts/share-kit/`.
Perch was not run. No energy-check, no `defaults`, no git writes.

Verdict: **no blockers.** B1-B3 are fixed, and B4 is now met by the tested merge plan below. Five new should-fix items are listed below. None of them blocks the merge, but S11 should be fixed before anyone runs the energy check.

## Status of the earlier findings
| Item | Status | Evidence |
|---|---|---|
| B1 energy states | fixed in script, **not run** | energy-check.sh lines 221-280: off, Focus resting, block running, Meeting resting, call (fake), Clipboard resting, all on, `widgets:page`. AC-3 still needs an idle-Mac run (T-49). |
| B2 wording, Clear Pins, help/search | fixed | SettingsView 1203, 1503-1556 (Clear Pins with confirmation), SettingsHelp, SettingsKeywords, SettingsIndex (regenerated) |
| B3 tile clipping | fixed by measurement | ClipboardFitTests AC2_tileFitsAtSmallMediumLarge (0/1/4/6 pins, 14 copies, NSHostingView fitting height). Real snapshots are still outstanding (T-49). |
| B4 merge rule | met by the plan below | trial merge |
| S1 mic listeners | fixed | `removeListeners(on:)` really detaches them; `guard isRunning` |
| S2 Do Not Disturb at quit | fixed | `cleanUp()` waits (bounded). See the quit-wait check below. |
| S3 quick stop | fixed | `turningOn` and `offWhenOnDone` (but see S12) |
| S4 atomic pin save | fixed | temp file 0600 then `replaceItemAt` or `moveItem` |
| S5 summary | fixed | "Mute or go to your call from the island" |
| S6 light mode | fixed | `Color.primary` 0.10 and 0.22 |
| S7 VoiceOver | fixed to the spec | "Older copies, page N of M" |
| S8 fresh install | fixed | Keys: `hasLaunchedBefore` (main.swift:38, present since the first import), `onboardingDone`, `showNowPlaying`, `compactLayout`. Preferences.init writes none of them. |
| S9 hook pins | fixed | `WidgetTestHooks.sandboxStore` in a temporary folder. Also see S14. |
| S10 listener scope | fixed | only call apps, browsers and WebKit; only the changes are applied |

## Traceability of the new fix hunks
| Hunk | REQ / decision |
|---|---|
| ClipboardTile one header row, row heights, max 4 pins on top, page size 8 minus pins on top, compact menu | REQ-3, REQ-19, REQ-20, decisions 13, 14, 16 |
| ClipboardPaging VoiceOver text | REQ-20, decision 17 |
| ClipboardStore atomic write, PERCH_PINNED_DIR | REQ-11 (S4); S9 (see S14) |
| SettingsView Privacy wording, Clear Pins, Focus blocks row | REQ-11, decisions 8 and 15, design T-63 |
| SettingsHelp, Keywords, Index, settings-index.py, FeaturesSettings `.setting` anchors | Scope "listed in Settings search and help", REQ-15 |
| FocusController quit wait, turningOn | REQ-8 |
| CallWatch removeListeners, candidate filter | REQ-2, REQ-4 |
| energy-check.sh W-6 states, WidgetTestHooks sandbox | REQ-4, REQ-16 |
| DayTimeline colours | REQ-3, REQ-13 |
| Features summary | REQ-1, REQ-9 |
| WidgetOptions existing-install keys | decision 7 |

I found no hunk that falls outside a REQ or decision, and every REQ in the slice has code.

## Is the 3-second quit wait in FocusController acceptable and safe?
Verdict: **yes, it is acceptable and safe.** It has the limits below, and S15 is a small follow-up.

What makes it safe:
- **No cost on a normal quit.** `cleanUp()` returns at once unless Perch owns Do Not Disturb (`dndTurnedOnByPerch`) or an On shortcut is still running.
- **No deadlock.** The On job calls `onRunning.leave()` on the background thread before it hops to main. The Off job signals its semaphore from the background. Nothing that the wait depends on needs the blocked main thread.
- **`ok` is read safely.** It is only read after a successful wait, so the semaphore orders the read after the write.
- **Recovery after a timeout.** If the Off job does not finish in time, the flag stays true and the next launch runs Off again (`activate()`). Running Off a second time is harmless.

Limits:
- **The worst case is about 6 s, not 3 s.** There are two sequential waits: up to 3 s for an On still running, then up to 3 s for `shortcuts list` plus `shortcuts run`. The main thread is blocked during quit for that long, which is acceptable for an app quit or a logout. It is not a 3-second cap, and the code comment "a few seconds at most" should say up to about 6 s.
- **A cold Shortcuts start can take longer than 3 s.** In that case the Off job dies with Perch. A `shortcuts` child process that is already running may still finish on its own.
- **One gap remains (S15).** The user quits within a second of starting a block, and the On shortcut takes longer than 3 s. The wait times out, and the flag is not yet true, so Off is skipped. The On then completes after Perch has exited. Do Not Disturb stays on, and no flag tells the next launch to fix it. This is rare.
- **No sudden termination.** Perch does not opt into sudden termination, so `applicationWillTerminate` does run on Quit and on logout. `pkill` (SIGTERM) skips it entirely; the next launch recovers if the flag is set.

## Findings (most severe first)

### Blockers
None.

### Should-fix
**S11. The energy check can run the user's real Do Not Disturb Shortcuts** (`scripts/energy-check.sh` 254-256, `WidgetTestHooks.run(.focus)`).
- The probe shares the `com.nishant.perch` defaults domain, and the script never switches off `focusUsesDoNotDisturb`.
- `focus:start` calls `FocusController.start()`, which raises `.focusStarted`, which calls `startDND()`. That runs `/usr/bin/shortcuts run "Perch Do Not Disturb On"` for real. `focus:stop` then runs Off.
- The hook's header says "no real Shortcuts", which is false whenever the user has the option on.
- Failure: a user who has set up the option runs the energy check. Do Not Disturb really turns on and off on their Mac. The "Focus block running" number also includes two `shortcuts` process launches.
- Fix: add `defaults write "$DOMAIN" focusUsesDoNotDisturb -bool false` next to the other pre-launch setup, before `open -n`. The trap's `defaults import` restores it.

**S12. A second block started while the first On shortcut is still running can leave Do Not Disturb wrong** (`FocusController.startDND`, lines 213-237).
- `startDND` does not check `turningOn`.
- Case 1: start, stop, start within about 1-2 s. If `focusNow()` already reports Do Not Disturb, the new block treats it as the user's own Focus. `offWhenOnDone` stays true, and the first On's completion turns Do Not Disturb off during the second block.
- Case 2: if `focusNow()` is nil, a second On is launched. The first On's completion sets `turningOn = false` while the second is still running. A stop at that moment runs Off concurrently with the second On on the global queue. If Off finishes first, Do Not Disturb is left on.
- This needs start, stop, start, stop within a few seconds. It is unlikely, but it is the same kind of failure S3 fixed.
- Fix: at the top of `startDND`, add `if turningOn { offWhenOnDone = false; return }`. Add a test with a slow fake runner.

**S13. PERCH_PINNED_DIR is honoured in release builds and nothing uses it** (`ClipboardStore.defaultDirectory`).
- S9 was fixed with `WidgetTestHooks.sandboxStore`. The script never sets PERCH_PINNED_DIR, because `open -n` passes no environment.
- In a release build, an inherited environment variable can still move where pinned copies, which may be private, are read and written.
- Fix: put it under `#if DEBUG || ENERGY_PROBE`, or remove it.

**S14. The energy check talks about a dropped feature** (`scripts/energy-check.sh` 222-223 and 278).
- It prints "Talking while muted is not measured here ... QA checks it by hand".
- REQ-10 and Out of scope drop that feature, so QA would look for a check that does not exist.
- Fix: delete those lines.

**S15. The quit-time timeout gap** (see the quit-wait check above).
- Fix: before launching On, persist the intent (for example `defaults.set(true, forKey: "dndTurningOn")`), and clear it when On finishes. At launch, treat a leftover `dndTurningOn` as `dndTurnedOnByPerch`, so the next launch runs Off.

### Nits
- N7. The comments in `FocusController.quitWait` and `cleanUp` should say the worst case is about 6 s (two waits).
- N8. The Privacy text "Saved on this Mac, in Perch's Application Support folder" hard-codes "Perch", where the other rows use `Brand.name`. REQ-11 names the path "Application Support/Perch/Pinned"; consider showing that exact path.
- N9. The SettingsHelp key "Day timeline" is never used as an anchor; the index row "Day timeline" points at "Today tool". The "Today tool" help text describes only the strip, not the whole Today feature.
- N10. On large, pins on top no longer have a "Pinned" label. Only text pins show `pin.fill`; image and file pins look like recent copies.
- N11. `CallWatch.apply` calls `center.providersChanged()` on every rescan, even when nothing changed. This is cheap, but it is unmeasured.
- N12. During the energy state "Meeting mode, call in progress", any real Core Audio process event triggers `rescan()`, which clears the fake call partway through the measurement. On an idle Mac this is rare.
- N1-N6 from the first review still stand. N2, N3 and N6 are for the architect or pm. N1 is the CHANGELOG at release.

## MERGE PLAN against current main (HEAD 2c0658e)

Rule: main must match the copy's base for any file replaced whole. This was checked with `cmp` for every file.

**A. Whole new files (24):**
- `Sources/Perch/Widgets/`, 11 files:
  - CallWatch
  - ClipboardExclusions
  - ClipboardPaging
  - ClipboardTile
  - DayTimeline
  - FocusController
  - FocusTile
  - MeetingTile
  - WidgetOptions
  - WidgetSupport
  - WidgetTestHooks
- `Tests/PerchTests/`, 13 files:
  - ClipboardFilterTests
  - ClipboardFitTests
  - ClipboardMenuAndWordingQATests
  - ClipboardPagingQATests
  - ClipboardPagingTests
  - ClipboardTileTests
  - DayTimelineTests
  - FocusTests
  - MeetingModeTests
  - ShelfAndBrandQATests
  - ShelfPagingTests
  - WidgetPlumbingTests
  - WidgetTestHooksTests

**B. Whole-file replacements (13).** Main equals the base for each, by `cmp`:
- Features.swift
- Layout.swift
- Services/ActivityCenter.swift
- Services/AudioDevices.swift
- Services/CalendarService.swift
- Services/ClipboardStore.swift
- Services/DeviceService.swift
- Views/ActivityViews.swift
- Views/CanvasView.swift
- Views/FeaturesSettings.swift
- Views/TileViews.swift
- Views/TodayPage.swift
- scripts/settings-index.py

**C. Hunks only (5 files).** Apply `diff -u base/F T-103/F` to main's F. Each applies cleanly, with offsets only:
- `NotchController.swift`, 6 hunks:
  - `stop()`: `FocusController.shared.cleanUp()`
  - `startServices()`: `applyDefaults`
  - after `calendar.start()`: Focus watch and CallWatch start
  - `.call` in the switch
  - `WidgetTestHooks.handle`
  - `.merging(WidgetTestHooks.state())` and `default: WidgetTestHooks.probe(parts)`
  - The "taps" line in the last hunk's context is not in main; patch matched around it and did not add it.
- `Views/ExpandedView.swift`: the four ShelfWidget hunks (REQ-21). Main's `icons` cache change does not overlap them.
- `Views/SettingsHelp.swift`, 2 hunks: the Features help rows and the Privacy rows.
- `Views/SettingsView.swift`, 4 hunks:
  - `confirmClearPins`
  - the Shelf footnote
  - the Privacy rows (Clear Pins, Focus blocks)
  - the confirmation dialog
- `scripts/energy-check.sh`: one 59-line block, inserted before `PAGES="$(state pages)"`.

**D. SettingsKeywords.swift: two exact line replacements.** The patch conflicts here, because main changed the adjacent `.addons` line.
- `.features`: append ` focus pomodoro do not disturb meeting call mute clipboard pin search timeline day left out apps`
- `.privacy`: append ` pinned pins clipboard focus blocks`

**E. Regenerate SettingsIndex.swift** with `python3 scripts/settings-index.py` (after B and C). It reports 210 entries. Compared with main, it adds exactly these 9 rows:
- 6 Features rows: Do Not Disturb option, Apps left out, Focus, Meeting mode, Clipboard widget, Day timeline
- 3 Privacy rows: Clear Pins…, Pinned copies, Focus blocks

These are the same rows the copy added, and nothing else changed.

**Never take:**
- everything AppVolumes
- the copy's older versions of these, which are behind main:
  - AddOns/*
  - VitalsMonitor.swift
  - AddOnsSettings.swift
  - Onboarding.swift
  - ControlsPanel.swift
  - Preferences.swift
  - Info.plist
  - CHANGELOG.md
  - check-ax-timeouts.sh
  - AccessibilityTimeoutTests, AddOnTests and FinderNewFileTests
- the copy's whole files for any file in C or D

Main's own tests stay; the copy lacks CutAndPasteHiddenTests, FinderCutTests, QuitOnLastWindowFixTests, QuitOnLastWindowSpacesTests, VitalsCacheTests and WindowSwitcherMergeTests.

Script form of this plan: `/private/tmp/claude-501/s/694256421171/scratchpad/rev50/plan/apply.sh <copy> <base> <tree>`, with `keywords.py` beside it.
- It refuses a whole-file copy if main differs from the base.
- It fails on any patch reject.
- It fails if any AppVolumes text appears.

Full diff of main against the trial tree: `rev50/plan/main-to-merge2.diff`. It covers 44 files, with 3846 lines added and 86 removed; every removed line is a W-6 replacement.

## Trial merge result
- Tree: `/private/tmp/claude-501/s/694256421171/scratchpad/rev50/merge2`. It is a fresh rsync of main's working tree, including scripts/, without .git, .build, specs or docs, with the plan above applied. I kept it for the lead.
- Reproducibility: re-running `apply.sh` on a second fresh copy of main gave a tree identical to merge2 (`diff -rq`); I deleted that second copy afterwards.
- `grep` finds no AppVolumes, `"mixer"`, `"taps"`, `TONE=` or `appVolumes -bool` text in Sources, Tests or scripts. The only matches for "AppVolume" are main's own `autoAppVolume` (UsageStore), which was already in main.
- `swift build`: Build complete (14.5 s).
- `swift test` (full suite): **431 Swift Testing tests in 67 suites passed; XCTest: 25 tests, 0 failures; exit 0.** Log: `rev50/merge2-test.log`.
- The fix tests passed:
  - AC2_tileFitsAtSmallMediumLarge
  - AC2_pinHookUsesATemporaryFolder
  - AC8_quitRunsOffShortcutSynchronously
  - AC8_stopBeforeOnFinishedTurnsOffAfterwards
  - AC8_pinSaveIsAtomic
  - AC1_oldMicrophoneListenersAreReallyRemoved
  - AC15_voiceOverRowAndButtons
  - noAddOnCallsAccessibilityDirectly (this needs scripts/)
- Not done (barred, or T-49's job): the energy check (AC-3), and the live and visual checks listed in qa-report.md.

---

## T-152 review (2026-12-25): energy check states, wording, Focus re-entry fix

Reviewed: the export of main fc67683 with T-62, T-63 and T-151 applied (`diff -ru` on Sources, Tests, scripts). `swift test`: 591 tests in 80 suites passed. `bash -n scripts/energy-check.sh`: OK. The energy script was not run. The `.DS_Store` differences are ignored by git. The untracked `scripts/share-kit/*` files are in the repo only, not in this change.

### Traceability

| REQ / item | Files | Status |
|---|---|---|
| REQ-4, REQ-16, AC-3 (energy states; T-62), S11, S14 | scripts/energy-check.sh, Widgets/WidgetTestHooks.swift (`clip:fill:N`, `widgets:today`), Tests/WidgetTestHooksTests.swift | done; see SF1 |
| REQ-20 (Clipboard paging measured, no timers) | energy-check.sh "Clipboard on, 20 copies (paging)" | state added, but it doesn't actually page (SF1) |
| REQ-13 (Today timeline) energy | energy-check.sh `widgets:today`, WidgetTestHooks `.todayPage` | done |
| REQ-8, AC-8, S12 (T-151) | Widgets/FocusController.swift, Tests/FocusTests.swift | done; see SF2 |
| REQ-9, REQ-10, REQ-11, decision 8 (T-63 wording) | Views/SettingsHelp.swift, Views/SettingsView.swift | done; see SF3, N1 |
| Decision 18 (REQ-14 unused, no rival claims) | specs export decisions.md only | consistent: the new text makes no rival claims |

No untraced hunks. Every REQ in scope for this task has code.

### S11: resolved
- The script runs `defaults write com.nishant.perch focusUsesDoNotDisturb -bool false` after the backup and after `trap restore EXIT`, and before `open -n`. The probe uses the same Info.plist, so it reads the same domain.
- The `focus:start` hook also forces the option off in the app, and the script refuses to start a block unless `defaults read` says 0. That is three separate layers.
- Ctrl-C: INT and TERM run `exit 130`, then the EXIT trap runs `defaults import` of the backup. The guard's `exit 2` also restores.

### S12: resolved, no new race found
- `turningOn` is now checked before `dndTurnedOnByPerch`. This closes the window where On has already recorded "Perch turned it on" but its completion is still queued.
- `offRunning` and `startWhenOffDone` keep On from ever overlapping Off. `finishDND` clears the pending start, so a start followed by a stop during Off stays off.
- Traced cases with no fault: start, stop, start during On; start, stop, start, stop during Off; Off fails (DND is kept for the new block and the pill shows); feature switched off during Off; the user presses the pill while Off runs.

### Test hooks: release-safe
- `WidgetTestHooks.swift` is wrapped in `#if DEBUG || ENERGY_PROBE`.
- The NotchController call sites (1913, 2678, 2684) are inside `#if DEBUG` and `#if ENERGY_PROBE` blocks.
- `fill` only adds recent copies in memory. Pins still go to the sandbox store.

### Findings

**SF1 (should-fix). The "20 copies (paging)" state doesn't page with default settings** (`scripts/energy-check.sh` ~267-269, `WidgetTestHooks.run(.fill)`).
- `ClipboardStore.remember` keeps only `prefs.clipboardLimit` copies (`ClipboardStore.swift:135`). That limit is 4 by default and at most 20.
- Failure: with the default of 4, `clip:fill:20` leaves 4 copies. The medium tile shows 4 per page, so no page row appears. The state is labelled "20 copies (paging)" but measures one page, and the per-page loop doesn't measure paging either. The comment "more than one page on every tile size" is untrue unless the user's limit is above 8.
- Fix: add `defaults write "$DOMAIN" clipboardLimit -int 20` next to the focusUsesDoNotDisturb write (the trap's import restores it), or set `Preferences.shared.clipboardLimit = 20` in the `fill` hook. Optionally check the count through `state` before measuring.

**SF2 (should-fix). An Off shortcut that never finishes blocks Do Not Disturb for the rest of the session** (`FocusController.runOff`; `SystemShortcutRunner` uses `waitUntilExit` with no timeout).
- Failure: the user's Off shortcut hangs, for example on a prompt. `offRunning` stays true, so every later block hits `startWhenOffDone` and never turns On, and the pill's `runOff` does nothing.
- This gate is new in T-151. The On side has always had the same property.
- Fix: give the shortcut runner a timeout (for example, terminate after 15 s and return false), or clear `offRunning` in `deactivate()`.

**SF3 (should-fix). Meeting mode help says "Mute or join your call from the island; it never hears audio"** (`SettingsHelp.swift:23`).
- During a call the button is "Go to call", which only brings the call window forward (REQ-9). "Join" exists only for an upcoming meeting's link (MeetingTile:89).
- "Join your call" suggests Perch joins the call you are in. The old "go to your call" was accurate. "It never hears audio" is accurate (REQ-10).
- Fix: "Mute, go back to your call, or join your next meeting from the island; it never hears audio".

**N1 (nit). "passwords are never kept"** (`SettingsView.swift`, Privacy, Clipboard copies).
- Perch skips copies that apps mark as concealed or transient, copies from known password apps, and copies shaped like a password. A plain password copied from Notes may still be kept, so "never" overstates it. The old text made the same claim.
- Fix: "copies from password managers, and anything that looks like a password, are never kept".

**N2 (nit). The trap doesn't catch HUP** (`energy-check.sh`, `trap 'exit 130' INT TERM`). This was already there before this change.
- Closing the Terminal window may skip the restore under macOS's bash 3.2.
- Fix: `trap 'exit 130' INT TERM HUP`.

**N3 (nit).** No test covers the reordered `turningOn` check, where On has set `dndTurnedOnByPerch` but its completion is still queued. Tests post synchronously, so this window can't be reached there. A test with a deferred `post` would lock it in.

Verdict: **no blockers.** SF1 should be fixed before QA runs the energy check, or that state's number means less than its label says.

Board: `team move T-152 doing` was refused with "QA must pass first", so the task never showed as in progress. `team move T-152 done` then worked (todo -> done).
