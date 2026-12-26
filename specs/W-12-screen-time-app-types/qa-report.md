# W-12 Screen Time app types: QA report (T-166)

Build under test: /private/tmp/claude-501/s/694256421171/scratchpad/w12/build (T-163 + T-164 + T-165). Full suite: 620 tests in 83 suites, all pass (run twice, once before and once after the QA seam was removed).
Frames: /private/tmp/claude-501/s/694256421171/scratchpad/w12/qa/ (112 PNGs, light and dark). Render harness kept at .../qa/W12QAFramesTests.swift.txt (needs a scratch-only data seam; not left in the build).

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | 1, 12 | pass | ScreenTimeTests typesCoverEveryAppButIgnoredOnes, typesAddUpToTotal; frame page-four-detailed-today-*: dock (ignored) in no type, 20 s app counted in Other, 4 types add to 3 h 45 |
| AC-2 | 2, 3 | pass | AppTypeTests categoryTable, sourceOrder (Safari/Tor with productivity -> Other) |
| AC-3 | 2, 6 | pass | AppTypeTests choiceWins; ScreenTimeTests choiceAppliesToEveryDay; settings frame shows Terminal overridden to Entertainment |
| AC-4 | 4 | pass | AppTypeTests builtInListCoversCommonApps |
| AC-5 | 5 | pass | browsersAreOther, browserCountsOnce, AC5_noSitesOnPage; no site text in any frame; Safari menu says "Automatic: Other (browser)" (qa/menu-items.txt) |
| AC-6 | 6, 7 | pass (unit level) | choiceSurvivesReload (store round trip, reset restores source). Real quit/reopen of Perch NOT run (user's app in use) |
| AC-7 | 8 | pass | AC7_itemsAddUp; frames page-four-detailed-today/week: Today 2h10+50+25+20 = 3h45, shares 58/22/11/9; Week sums to 17h55 total; largest first |
| AC-8 | 9 | pass | AC8_menuItems; frame shows type in each row subtitle plus a chip with chevron; menu (qa/menu-items.txt) lists 4 types + Automatic with checkmark. The popup menu was not clicked on screen |
| AC-9 | 10 | pass | frames page-*-summary and tile-four-summary-standard: "Most time: Work · 2 h 10" on one line, tile 271x130 not clipped, small tile unchanged (ring only), rings style identical to before (no type text) |
| AC-10 | 11 | pass | page-learnoff-detailed (off message), page-learnoff-summary (existing "Off" text, no type line), page-empty-detailed (no apps message, no type bar); tile-learnoff |
| AC-11 | 13 | pass (code scan) | no URLSession/URLRequest/NWConnection/http in AppTypes.swift or view code; noNetwork test. Live traffic monitor NOT run |
| AC-12 | 14 | partial | No new Timer, asyncAfter, observer, TimelineView in new/changed code (scan + noNewTimers, AC12_viewsAddNoTimers); category read once (categoryReadOnce). Energy check: PENDING, deliberately not run (idle window) |
| AC-13 | 15 | pass | AppTypeSettingsTests appTypeSearch ("app types", "entertainment", "productivity", "reset app type" give anchored hits in Insights). On-screen jump/highlight NOT exercised |
| AC-14 | 16 | pass | footnote visible in settings frame covers sources, browsers, how to change, nothing leaves Mac; help text test |
| AC-15 | 17 | pass (code and text) | AC15_voiceOver: label+value "2 hours 10 minutes, 93 percent of today"; each legend item has name + symbol. VoiceOver itself NOT run |
| AC-16 | 18 | pass | no score/productive/wasted/good/bad in code; no such wording in any frame (only type shares, as spec requires) |

## Frames reviewed (what I saw)
- Detailed Today, 1/2/4 types, light and dark: bar and legend fit, nothing overlaps; one type shows a single legend item.
- Long app name: truncated with an ellipsis, chip stays visible.
- Under a minute: no type bar or chip (by design); row shows "0 min / 100% of today" (old wording).
- Summary and tile: type line fits; standard tile fine; medium-short tile (271x100) fine.
- Settings "App types": rows, Automatic labels, reset button, footnote all fit at 820 wide, light and dark.

## Findings (cosmetic, none fail an AC)
1. Week tab, 2-column legend: "Entertainment" is cut to "Entertainm..." (page-four-detailed-week-light.png/-dark.png). Text label is still present for VoiceOver but the visible name is truncated.
2. Today tab with the Entertainment chip on the second row: the subtitle truncates ("most...") and the chip's lower edge nearly touches the style switcher in the corner (page-four-detailed-today-light.png).
3. Under one minute of use, no chip, so a type cannot be changed from the page until a minute is reached (Settings still can).
4. Pre-existing: Settings "Most used apps" shows raw names like "MobileSMS" for apps without a saved name.

## Not run
- Energy check (AC-12), real Perch restart (AC-6), network monitor (AC-11), VoiceOver (AC-15), clicking the popup menu and Settings search jump on screen.

## Repro for the render
Harness sets sample data through a temporary one-line seam in UsageStore (removed; original restored and suite re-run green). Defaults keys it touched are removed at test end; the user's Perch, prefs and /Applications were not touched.
