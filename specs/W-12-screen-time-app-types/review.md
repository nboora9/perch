# W-12 Screen Time app types: review (T-167)

Build reviewed: /private/tmp/claude-501/s/694256421171/scratchpad/w12/build, diffed against main 6a37e1f (Sources, Tests, scripts).
`swift test`: 620 tests in 83 suites, all pass.
Settings index: running scripts/settings-index.py on a copy of the build gives a SettingsIndex.swift that matches the one in the build exactly, so the index was regenerated correctly.

Verdict: **no blockers.** There are 3 should-fix items (2 are QA's cosmetic findings, 1 is about the energy check) and a few nits.

## Traceability

| REQ | Files |
|---|---|
| 1 | AppTypes.swift (`AppType`), ScreenTimeStats.swift (`App.type`, `kind`) |
| 2, 3 | AppTypes.swift (`resolve`, `automatic`, `type(forCategory:)`, `categories`), AppTypeLookup (`readCategory`) |
| 4 | AppTypes.swift (`builtIn`, `browsers`) |
| 5 | AppTypes.swift (`browsers` checked first); no site or tab reads anywhere in the diff |
| 6, 7 | Preferences.swift (`appTypeOverrides`, `setAppType`, `resetAppTypes`), AppTypeViews.swift (`AppTypeMenu`), SettingsView.swift (`appTypeRow`, the reset button and its dialog), TodayPage.swift (checkmark on `PopMenu.Item`) |
| 8 | ScreenTimeStats.swift (`todayTypes`, `weekTypes`, `split`), AppTypeViews.swift (`TypeBreakdown`, `AppTypeText.items`), ScreenTimePage.swift (today and week) |
| 9 | ScreenTimePage.swift (`appRow` typed), AppTypeViews.swift (`TypeChip`, `rowSubtitle`) |
| 10 | ScreenTimePage.swift (summary `TopTypeLine`), WatchStyle.swift (`tileText` in `ViewThatFits`) |
| 11 | ScreenTimePage.swift (`off` branch; `learnFromUsage` guard), WatchStyle.swift (`showType`) |
| 12 | ScreenTimeStats.swift (the `ignored` filter is used for type sums; apps under 30 s still count; hour cap applied in proportion) |
| 13 | Only the `appTypeOverrides` UserDefaults key is stored; the category cache is in memory; there is no network code |
| 14 | AppTypeLookup cache; no new timers or observers; scripts/energy-check.sh (`screenTimeStyle` write) |
| 15 | SettingsIndex.swift (regenerated), SettingsKeywords.swift (`labelKeywords`, Insights words), SettingsView.swift (`search`) |
| 16 | SettingsHelp.swift (`appTypesFootnote`, info, tips) |
| 17 | AppTypeViews.swift (title, symbol, VoiceOver label and value on every legend item and chip) |
| 18 | Shows shares only; no score or judgement wording |
| Tests | AppTypeTests.swift, AppTypeViewTests.swift, ScreenTimeTests.swift, SettingsLayoutTests.swift |

Every hunk traces to a REQ, and design.md covers each one (including the drop from 3 to 2 app rows, ViewThatFits and the energy-check write). There is no scope creep.

## What I checked and found correct
- **Lookup order:** user choice, then the browser list, then the app's macOS category, then the built-in list, then Other. A stored choice with an unknown value is ignored. Safari and Tor resolve to Other even when they declare productivity.
- **Category table:** a missing, blank or unknown category falls through to the next source. "-games" categories count as Entertainment. The `public.app-category.` prefix is stripped and the match ignores case.
- **Sums:** today's types use the same 3600 s hour cap as `hourly`, scaled in proportion, so they add up to `today`. Week = today (capped) plus days 1-6 (uncapped, through `apps(d)`, which filters ignored apps), which matches `weekTotal`. Apps under 30 s count. Ignored apps don't.
- **Rounding:** minutes are split with the largest-remainder method into `Int(total/60)`, the same flooring that `short()` uses for the header total, so the legend minutes add up to the shown total. Shares add up to 100.
- **Thread safety:** `AppTypeLookup` takes an NSLock around the cache. The read runs outside the lock and a second check keeps the first result, so a race causes at most one extra read and never a torn cache. A "none" result is cached too (`String??`). The first read of each app runs on the main thread, once per launch (one Bundle plist read); acceptable.
- **No new timers or network:** the only TimelineViews are the existing ones. Nothing new is persisted besides `appTypeOverrides`.
- **energy-check.sh:** the `screenTimeStyle` write comes after `defaults export` and after `trap restore EXIT`, so the existing `defaults import` puts it back, the same as `clipboardLimit`. The key matches `ScreenTimeStyle.key`. Safe.
- **Settings search:** "app types", "entertainment", "productivity" and "reset app type" each give an anchored Insights result (tested). Both anchors exist in the view whether or not any apps are listed.
- **Accessibility:** each legend item reads as name + "X hours Y minutes, N percent of today". The chip has a label, a hint and a named action. The top-type line has a spoken form. The bar is hidden from VoiceOver.
- **No judgement wording:** only the type name, time and share are shown.

## Findings

### should-fix
1. **AppTypeViews.swift:111-118: the Week legend cuts "Entertainment" to "Entertainm…" (QA finding 1).**
   - Problem: the title, the time and the share compete for half of the narrow week column.
   - When it shows: any week with Entertainment time. The type's text label (REQ-17) is then not fully visible.
   - Fix:
     - Give the type name priority: `Text(item.type.title).lineLimit(1).fixedSize()` (or `.layoutPriority(1)`), and let the time/share text shrink (it already has `minimumScaleFactor(0.8)`).
     - Drop the 6 pt dot and tint the symbol with `item.type.tint` instead. The symbol already carries the meaning, and this saves about 10 pt per item.
     - If it still doesn't fit, use a single-column legend on Week (at most 4 short rows).
2. **ScreenTimePage.swift:195-207 and AppTypeViews.swift:65-67: on the detailed Today tab, the second row's subtitle truncates and its chip nearly touches the style switcher (QA finding 2).**
   - Problem: the subtitle repeats the type that the chip already shows ("Work · 38% of today · most around 3 PM"), and the last row ends where `ScreenTimeStyleSwitch` is overlaid in the bottom-trailing corner.
   - Fix:
     - Drop the type name from `rowSubtitle` when the chip is shown, so it reads "38% of today · most around 3 PM", as before. REQ-9 is still met by the chip.
     - Reserve the switcher's footprint below the list, for example `.padding(.bottom, 12)` on the app `VStack` in `today(_:)`, or a trailing inset on the last row.
     - Re-render page-four-detailed-today light and dark to confirm.
3. **AC-12 is still open: the energy check has not been run.**
   - Problem: the script comment admits the probe has no `addpage:`, so the detailed Screen Time page is only measured if the layout already has a Screen Time tile of at least 400x180 (smaller tiles render `compact`).
   - Failure scenario: a run whose layout has no such tile reports "pass" without measuring the new views.
   - Fix: before running, confirm the probe's layout has a large Screen Time tile, and record that in the energy report. Compare against a main baseline taken with the same `screenTimeStyle`.
   - This is not a code defect, but the work should not be marked shipped until it is done.

### nit
4. **ScreenTimePage.swift:169, 178: no chip when today's total is under a minute (QA finding 3).**
   - Problem: during the first minute of the day, an app with 30-59 s shows a row without its type, which strictly falls short of REQ-9.
   - Fix: keep the breakdown gated on `s.today >= 60`, but always pass `typed: true` (and `prefix(2)`) whenever `s.apps` is non-empty. Settings remains the other way in either case.
5. **SettingsView.swift appTypeRow: it rebuilds the "Automatic: …" title by hand.** This duplicates `AppTypeText.automaticTitle`. Call the helper so the menu and Settings can't drift apart.
6. **SettingsView.swift ~1398: two blank lines in a row before the next Section.** Cosmetic.
7. **AppTypes.swift:5: `Codable` on `AppType` is unused.** Storage is by raw value. Harmless.
8. **AppTypeLookup: categories are cached for the whole launch.** An app installed or updated mid-session keeps its first result (including "none") until Perch restarts. This is per spec ("read once"); mention it in the help text only if users report it.
