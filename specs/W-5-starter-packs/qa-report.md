
## QA 2026-12-24: trial merge tree (main d43f620 + W-5), T-58

Tree: /private/tmp/claude-501/s/694256421171/scratchpad/w5/merge. No app launched, no energy run, no defaults touched.

Runs: `swift build` Build complete. `swift test` run twice: "Test run with 488 tests in 71 suites passed" both times (0 failures; XCTest groups 0 failures). After adding QA tests (Tests/PerchTests/WelcomePackQATests.swift, merge tree only): 491 tests in 72 suites passed, twice. `scripts/check-ax-timeouts.sh`: ok, exit 0.

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1,2,3 | pass | test_AC1 (6 packs, 4-7 pages, unique, nine known pages) |
| AC-2 | 4 | pass | test_AC2 (order, 5 pages, detailed) |
| AC-3 | 5 | pass | test_AC3 (pages, styles, Music resting identical to old Creator) |
| AC-4 | 6 | pass (design) / not verified (Edit Island opens after tour) | test_AC4; Edit Island open is `.scratch` branch in code only |
| AC-5 | 7,8 | not verified (UI); descriptions pass | test_AC5 descriptions name every page; QA test shows tour and Settings share Preset.allCases. Icons, Standard preselected, chips, toggle-only-pending read in code, not seen |
| AC-6 | 9 | pass | test_AC6 |
| AC-7 | 10,11 | not verified live | Code read: WelcomePackList alert names pack, "Your current island layout will be replaced", Cancel sets pending nil; search entry "Choose a Welcome Pack" present in SettingsIndex/Keywords. Not seen in the app |
| AC-8 | 12,13 | pass (logic) / not verified live | 5 AC8 tests: needsAsk, addMissing keeps pages/ids/hidden, customs untouched, applied() pure so nothing removed before answer. Alert is three-way when needsAsk. Live alert not exercised |
| AC-9 | 14 | pass (pure) / not verified live | 6 AC9 tests incl. old save, deleted custom pruned. Real defaults undo not run |
| AC-10 | 15 | pass | test_AC10; Preferences.init uses Preset.standard.design for fresh installs |
| AC-11 | 16 | pass | test_AC11 |
| AC-12 | 17,18 | not verified | energy-check.sh --packs not run (forbidden); only `bash -n` ok |
| AC-13 | 19 | pass | 20 pack tests cover AC-1..4, 6, 8, 9; all pass |

Interactions checked: welcome tour Add-ons step unchanged (AddOn.offered, 5 add-ons, cut and paste hidden: AddOnTests and CutAndPasteHiddenTests pass in merged tree). Better widgets: a pack turns on only Vitals/Mac/Today/Agents; new QA test proves Focus, Meeting mode, Clipboard, Meetings, Markets switches are never changed by apply or undo, in either mode, for all 6 packs. Only the DEBUG energy probe `pack:` sets featuresOff = [] (turns Focus/Meeting mode/Clipboard on for measurement; fine, but pack energy numbers include those watchers). Focus pack has no Focus widget tile (spec decision 5). Today timeline: packs reference the Today page, no code interaction; needs the energy run. Custom widgets: apply/undo never write customWidgets (code read: WelcomePacks.write touches design, screen time style, wing, featuresOff only); needsAsk is true whenever customs exist; replace asks first unless layout untouched and no customs.

Observations (not failures): undo is one step only, a second apply overwrites the saved "before" (as spec says one undo). Tour panel is 460 high for all steps.

AC tests added (merge tree only, for the lead to copy): Tests/PerchTests/WelcomePackQATests.swift (3 tests: switches untouched, same pack list, addMissing never shrinks).

Outstanding live items: tour visual at 460 pt (6 packs, 3 columns, Add-ons step height, in-card 3-way ask); Settings > Layout chooser and alert wording; live apply/undo on a real layout with custom widgets; `energy-check.sh --packs` for all 6 packs (AC-12).

Verdict: no failures found; AC-5, AC-7, AC-12 (and live parts of AC-4/8/9) not verified, so not done.
