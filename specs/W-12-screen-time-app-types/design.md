# Screen Time app types: design (W-12)

Spec: `spec.md` (approved cbb2ee2c0f97efc1). Decisions: `decisions.md` (four types; browsers count as one app and are Other; unknown apps are Other; no score; summary shows the top type in one line; source order is user choice, browser list, macOS category, rest of the built-in list, Other; apps under 30 s are hidden from the list but count toward their type).
Code read: main at 6a37e1f (`Services/ScreenTimeStats.swift`, `Services/UsageStore.swift`, `Views/ScreenTimePage.swift`, `Views/WatchStyle.swift` (`RingsTile`), `Views/PageKit.swift`, `Views/TodayPage.swift` (`PopMenu`), `Preferences.swift`, `Views/SettingsView.swift` (Insights pane, `search`), `Views/SettingsIndex.swift`, `Views/SettingsKeywords.swift`, `Views/SettingsHelp.swift`, `Views/SettingsRow.swift`, `scripts/settings-index.py`, `scripts/energy-check.sh`, `Services/MediaController.swift` (`browsers`), `Tests/PerchTests/ScreenTimeTests.swift`, `SettingsLayoutTests.swift`).
Checked on this Mac (`PlistBuddy`, `LSApplicationCategoryType`): Safari and Tor declare `productivity`, Terminal declares `utilities`, VS Code, Xcode and Claude declare `developer-tools`, WhatsApp, Messages and FaceTime declare `social-networking`, VLC, TV and QuickTime declare `video`, Music declares `music`, Teams and Office declare `productivity`. Brave, Podcasts, Calculator and Perch have no category.

## Approach

Types are worked out when the numbers are read, never stored per day. `UsageStore` stays exactly as it is (no new field, no new timer, no new observer). `ScreenTimeStats.make` takes one more argument, a `typeOf` function, and adds the time per type for today and the week. The function comes from a small lookup that checks, in order: the user's choice (from Preferences), Perch's browser list (Other), the app's own `LSApplicationCategoryType` (read once per app per launch, kept in memory), the rest of Perch's built-in list, and finally Other. Because the type is resolved on every read, a change applies at once to today and to the whole recorded history (REQ-6), and resetting it brings back the automatic type (REQ-7).

The page and the widget already rebuild once a minute through their existing `TimelineView`. They also rebuild when Preferences publishes, which is what makes a change show at once. Nothing new repeats (REQ-14).

Smallest set of changes: one new model file, one new view file, edits to `ScreenTimeStats`, `Preferences`, the page, the tile, `PopMenu` and the Settings files. Tests go in two new test files plus additions to `ScreenTimeTests`.

## Files to change

| File | What | REQ | Slice |
|---|---|---|---|
| `Sources/Perch/Services/AppTypes.swift` (new) | `AppType`, `AppTypeSource`, the category table, the browser list, the built-in list, the pure `resolve`, the cached `AppTypeLookup`, and `settingsApps` (which apps Settings lists) | 1, 2, 3, 4, 5, 13, 14 | T-163 |
| `Sources/Perch/Services/ScreenTimeStats.swift` | `App.type`; `todayTypes`, `weekTypes`; the `typeOf` argument; `split` (largest-remainder rounding) | 1, 8, 12 | T-163 |
| `Sources/Perch/Preferences.swift` | `appTypeOverrides: [String: String]` (UserDefaults key `appTypeOverrides`), `setAppType(_:for:)`, `resetAppTypes()` | 6, 7, 13 | T-163 |
| `Tests/PerchTests/AppTypeTests.swift` (new) | Lookup order, table, built-in list, browsers, cache, persistence, source scans | AC-1 to AC-6, AC-11, AC-12 | T-163 |
| `Tests/PerchTests/ScreenTimeTests.swift` | Type sums, the 30 s rule, the hour cap, the week, rounding | AC-1, AC-3, AC-5, AC-7 | T-163 |
| `Sources/Perch/Views/AppTypeViews.swift` (new) | `AppType.tint`, `TypeBreakdown` (segmented bar plus 2-column legend), `TypeChip`, `AppTypeMenu.show(for:)` (builds the `PopMenu`), `topTypeLine` | 8, 9, 10, 17, 18 | T-164 |
| `Sources/Perch/Views/ScreenTimePage.swift` | Pass `typeOf`; type block on Today and Week; type chip and menu on app rows; top-type line in the summary style; empty and off states | 6, 7, 8, 9, 10, 11, 17, 18 | T-164 |
| `Sources/Perch/Views/WatchStyle.swift` (`RingsTile.compact` only) | Pass `typeOf`; top-type line in the summary style, inside `ViewThatFits` so the tile never grows or clips | 10, 11 | T-164 |
| `Sources/Perch/Views/TodayPage.swift` (`PopMenu` only) | `Item.on: Bool` (checkmark, `NSMenuItem.state = .on`), default false so the existing callers are unchanged | 6, 7, 9 | T-164 |
| `scripts/energy-check.sh` | Before the probe starts: `defaults write "$DOMAIN" screenTimeStyle -string detailed` (restored by the existing trap); make sure a Screen Time page is among the measured pages (see the test plan) | 14 (AC-12) | T-164 |
| `Tests/PerchTests/AppTypeViewTests.swift` (new) | Legend and VoiceOver strings, the top-type line, the menu items, and a scan for banned words | AC-8, AC-9, AC-15, AC-16 | T-164 |
| `Sources/Perch/Views/SettingsView.swift` | Insights pane: an "App types" section; `search` also matches per-label keywords | 6, 7, 15, 16 | T-165 |
| `Sources/Perch/Views/SettingsKeywords.swift` | `SettingsView.labelKeywords` (label to extra words); add "app types productivity entertainment social work" to the Insights pane keywords | 15 | T-165 |
| `Sources/Perch/Views/SettingsHelp.swift` | Tooltips for the two new anchors; an ⓘ entry for "Change an app's type" | 16 | T-165 |
| `Sources/Perch/Views/SettingsIndex.swift` | Regenerated with `python3 scripts/settings-index.py` (not edited by hand) | 15 | T-165 |
| `Tests/PerchTests/SettingsLayoutTests.swift` | Search cases for the new words | AC-13, AC-14 | T-165 |

`UsageStore.swift` does not change.

## Interfaces, types and data flow

### Model (`AppTypes.swift`, T-163)

```swift
enum AppType: String, CaseIterable, Identifiable, Codable {
    case work, entertainment, social, other
    var id: String { rawValue }
    var title: String      // "Work", "Entertainment", "Social", "Other"
    var symbol: String     // "briefcase.fill", "play.tv.fill", "bubble.left.and.bubble.right.fill", "square.grid.2x2.fill"
}

enum AppTypeSource: Equatable {
    case yours            // the user's choice
    case browser          // Perch's browser list
    case app(String)      // the app's own category (the raw value, for tests and wording)
    case perchList        // the rest of Perch's built-in list
    case none             // nothing matched: Other
    /// The word shown after "Automatic: Work" ("from the app", "browser", "Perch's list", "").
    var words: String
}

enum AppTypes {
    static let categories: [String: AppType]          // the table below
    static func type(forCategory raw: String?) -> AppType?   // lowercased and trimmed; "-games" suffix -> .entertainment; nil when absent or not in the table
    static let browsers: Set<String>                  // MediaController.browsers plus the extras below
    static let builtIn: [String: AppType]             // bundle id -> type (no browsers)
    /// The whole order from REQ-2, pure.
    static func resolve(_ id: String, override: String?, category: String?) -> (type: AppType, source: AppTypeSource)
    /// The same without the user's choice: what "Automatic" means for this app.
    static func automatic(_ id: String, category: String?) -> (type: AppType, source: AppTypeSource)
    /// Apps Settings lists: used in the last 7 days (not ignored, at least 60 s), most used first,
    /// then any app with a user choice that isn't already listed, by bundle id.
    static func settingsApps(_ usage: [String: [String: [Int: Double]]], overrides: [String: String],
                             ignored: Set<String> = UsageStore.ignoredApps, now: Date = Date()) -> [String]
}

/// Reads each app's category once per launch and keeps it, including "none".
final class AppTypeLookup {
    static let shared = AppTypeLookup()
    init(read: @escaping (String) -> String? = AppTypeLookup.readCategory)
    func category(of id: String) -> String?            // cache hit, or read once and store (nil is stored too)
    func type(of id: String, overrides: [String: String]) -> AppType
    func explain(_ id: String, overrides: [String: String]) -> (type: AppType, source: AppTypeSource)
    func automatic(_ id: String) -> (type: AppType, source: AppTypeSource)
    private(set) var reads: Int                         // for tests: how many times `read` ran
    /// NSWorkspace.urlForApplication(withBundleIdentifier:) -> Bundle(url:)?
    ///   .object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String. Local only.
    static func readCategory(_ id: String) -> String?
}
```

`resolve` order (REQ-2, REQ-3, REQ-5):
1. `override` is a valid `AppType` raw value: that type, `.yours`. An unknown raw value is ignored.
2. `browsers.contains(id)`: `.other`, `.browser`.
3. `type(forCategory: category)` is not nil: that type, `.app(raw)`.
4. `builtIn[id]`: that type, `.perchList`.
5. Otherwise: `.other`, `.none`.

The cache is a `[String: String?]` behind an `NSLock`, so it is safe whatever thread calls it. In practice the callers are view bodies on the main thread. The category is read on first use only, during an existing refresh. No observer is added. An app installed after its first lookup keeps the cached result until Perch restarts (the result is "none", so it shows as built-in or Other until then).

### Category table (Apple's `public.app-category.*` to Perch types)

Only categories with a clear meaning are in the table. The others are deliberately left out so they count as "no category" (REQ-3) and fall through to the built-in list. This is what makes Terminal (`utilities`) come out as Work.

| Apple category (suffix after `public.app-category.`) | Perch type |
|---|---|
| `productivity`, `business`, `developer-tools`, `graphics-design`, `finance`, `education`, `reference` | Work |
| `entertainment`, `games`, every `*-games` (`action-games`, `adventure-games`, `arcade-games`, `board-games`, `card-games`, `casino-games`, `dice-games`, `educational-games`, `family-games`, `kids-games`, `music-games`, `puzzle-games`, `racing-games`, `role-playing-games`, `simulation-games`, `sports-games`, `strategy-games`, `trivia-games`, `word-games`), `music`, `video`, `sports`, `news` | Entertainment |
| `social-networking` | Social |
| Not in the table (fall through): `utilities`, `lifestyle`, `photography`, `healthcare-fitness`, `medical`, `travel`, `weather`, and anything unknown, misspelt or missing | (next source) |

### Built-in list (by bundle id; browsers are a separate list checked first)

- **Browsers (Other, checked before the category):** everything in `MediaController.browsers` (Safari, Safari Technology Preview, Chrome, Brave, Arc, Edge, Firefox, Opera, Vivaldi, Zen, Orion), plus `org.torproject.torbrowser`, `com.google.Chrome.canary`, `com.google.Chrome.beta`, `org.mozilla.firefoxdeveloperedition`, `org.mozilla.nightly`, `com.microsoft.edgemac.Beta`, `com.duckduckgo.macos.browser`. Exact bundle id match only. Web apps installed from a browser have their own bundle id and are separate apps already, so they go through the normal order.
- **Terminals (Work):** `com.apple.Terminal`, `com.googlecode.iterm2`, `dev.warp.Warp-Stable`, `com.mitchellh.ghostty`, `net.kovidgoyal.kitty`, `org.alacritty`, `com.github.wez.wezterm`, `co.zeit.hyper`.
- **Code editors and developer tools (Work):** `com.microsoft.VSCode`, `com.microsoft.VSCodeInsiders`, `com.todesktop.230313mzl4w4u92` (Cursor), `dev.zed.Zed`, `com.sublimetext.4`, `com.sublimetext.3`, `com.panic.Nova`, `com.barebones.bbedit`, `com.apple.dt.Xcode`, `com.jetbrains.intellij`, `com.jetbrains.pycharm`, `com.jetbrains.WebStorm`, `com.google.android.studio`, `com.apple.ScriptEditor2`, `com.github.GitHubClient`, `com.figma.Desktop`, `notion.id`, `md.obsidian`, `com.linear`.
- **Work chat and calls (Work):** `com.tinyspeck.slackmacgap`, `com.microsoft.teams2`, `us.zoom.xos`.
- **Chat (Social):** `com.hnc.Discord`, `ru.keepcoder.Telegram`, `org.telegram.desktop`, `net.whatsapp.WhatsApp`, `desktop.WhatsApp`, `org.whispersystems.signal-desktop`, `com.facebook.archon`, `com.apple.MobileSMS`, `com.apple.FaceTime`.
- **Video (Entertainment):** `com.apple.TV`, `com.apple.QuickTimePlayerX`, `com.colliderli.iina`, `org.videolan.vlc`, `com.netflix.Netflix`, `com.firecore.infuse`, `tv.plex.desktop`.
- **Music and podcasts (Entertainment):** `com.spotify.client`, `com.apple.Music`, `com.apple.podcasts`, `com.tidal.desktop`.
- **Games (Entertainment):** `com.valvesoftware.steam`.

Apps that declare a category in the table (for example VS Code, Teams and Messages) still get that category's type first, which matches. The list only matters for apps with no category, or one outside the table. Slack, Teams and Zoom are Work, not Social, because they are mostly work chat. The user can change any of them.

### Storage (REQ-6, REQ-7, REQ-13)

`Preferences.appTypeOverrides: [String: String]` (bundle id to `AppType.rawValue`), saved in UserDefaults on `didSet` and loaded with `d.dictionary(forKey:) as? [String: String] ?? [:]`, exactly like `vitalsAppRules`. It lives in Perch's own preferences on this Mac, survives restart and does not sync.
- `setAppType(_ type: AppType?, for id: String)`: nil removes the entry (Automatic). A choice equal to the automatic type is still stored, because the user chose it.
- `resetAppTypes()`: empties the dictionary.
- Clearing usage history in Privacy & Data does not touch the choices (they are settings, like Vitals app rules). Help text says so.

Nothing else is stored. Categories are cached in memory only.

### Stats by type (`ScreenTimeStats`, T-163)

```swift
struct App: Equatable, Identifiable { let id: String; let seconds: Double; let peakHour: Int; var type: AppType = .other }
struct TypeTime: Equatable, Identifiable { let type: AppType; let seconds: Double; var id: AppType { type } }
let todayTypes: [TypeTime]   // largest first; on a tie, AppType.allCases order; only types with seconds > 0
let weekTypes: [TypeTime]    // the same, over `week`
static func make(_ usage: ..., ignored: ..., now: ..., calendar: ...,
                 typeOf: (String) -> AppType = { _ in .other }) -> ScreenTimeStats
/// Whole units shared out by largest remainder, so the parts add up to `whole` exactly.
static func split(_ parts: [Double], into whole: Int) -> [Int]
```

Rules (REQ-1, REQ-8, REQ-12):
- Ignored apps are filtered out first, as now (`apps(d)`), so they count in no type and no total.
- **Today:** for each hour `h`, `raw = Σ apps seconds[h]`, `f = raw > 3600 ? 3600 / raw : 1`, and each app adds `seconds[h] × f` to its type. This uses the same cap as `hourly`, so `Σ todayTypes == today` exactly (up to floating error, under 0.001 s). Apps under 30 s are not in `apps` but do count in their type.
- **Week:** for the six past days, add each app's raw total to its type. This is what `Day.seconds` uses for those days. For today, add `todayTypes`. So `Σ weekTypes == weekTotal`. The Week tab shows no app list today and this design adds none. The 30-second rule per app over the week therefore never hides anything there, and every app's time counts toward its type. If a week app list is ever added, it filters apps with `< 30` s summed over the 7 days.
- `App.type = typeOf(id)`. `typeOf` is called once per app id per `make` (keep a local dictionary).

Display rounding (AC-7 equality on screen): the page shows the total as `short(today)` (whole minutes, rounded down). The type minutes shown are `split(todayTypes.map(\.seconds), into: Int(today / 60))`, and the shares are `split(..., into: 100)`. So the minutes on screen add up to the total on screen, and the shares add up to 100. The same applies to Week with `weekTotal`. A type that rounds to 0 minutes shows "under a minute".

### The callers

```swift
let lookup = AppTypeLookup.shared
let overrides = prefs.appTypeOverrides
let s = ScreenTimeStats.make(usage.appUsage, now: ctx.date, typeOf: { lookup.type(of: $0, overrides: overrides) })
```
This is used in `ScreenTimePage.body` and in `RingsTile.compact`. Both already observe `prefs`, so a change re-renders at once.

## Screen Time page and widget (T-164)

The page size stays 480 × 226. Every layout below must be checked with frames at that size, in light and dark, at the default text size.

- **Detailed, Today:** the ring and hour chart row stays. Below it, a `TypeBreakdown`:
  - one segmented bar, 5 pt tall, full width, in type colours, largest first;
  - under it, a legend in two columns (row-major, largest first). Each item is a coloured dot, the type symbol, the name, the time and the share ("Work  2 h 10 · 48%").
  The app list drops from three rows to two to make room (still `apps.prefix(2)`, most used first). Each app row is `HStack { PageRow(...) ; TypeChip }`:
  - The `PageRow` subtitle becomes "Work · 38% of today · most around 3 PM".
  - The chip is a small capsule with the type's name and a `chevron.down`.
  - Clicking the chip opens `AppTypeMenu`, a `PopMenu` with Work, Entertainment, Social and Other. The current choice has a checkmark when the user set it. Then a separator, then "Automatic: Work (from the app)" (or "(browser)", "(Perch's list)", "Automatic: Other"), checked when there is no user choice.
  - Clicking the rest of the row still opens the app, as now. `PageKit.PageRow` is not changed.
- **Detailed, Week:** `WeekChart` height goes from 150 to about 104. The same `TypeBreakdown` for `weekTypes` sits under it, in the chart's column. The facts column (128 wide) is unchanged.
- **Summary style (page):** one line under the existing detail line, above the hour chart: "Most time: Work · 2 h 10" (type symbol plus text, 10.5 pt, `lineLimit(1)`). Nothing else moves. There is no percent in this line.
- **Summary style (standard tile, `RingsTile.compact`, style `.summary` only):** the same line, after the "usual" line. It is wrapped in `ViewThatFits(in: .vertical)`, which first tries the version with the line, then the existing layout. So the tile never grows or clips (REQ-10). It is not shown when the tile is `small` (the text column is hidden there already).
- **Rings style (page and tile):** not touched (AC-9).
- **Empty and off (REQ-11):** the type block, chips and top-type line show only when `prefs.learnFromUsage` is on and the total for that view is at least 60 s (Today: `today`; Week: `weekTotal`; summary line: `today`). Otherwise the existing `off` view, "No apps yet today", or "No screen time yet today" header shows unchanged, and nothing from types is drawn. This also covers the summary style, which today does not check `learnFromUsage`: with learning off, the type line is hidden there too.
- **Colours and labels (REQ-17):** Work `PKTint.blue`, Entertainment `PKTint.purple`, Social `PKTint.yellow`, Other `PKTint.grey`. Every item always shows its name and symbol, so colour is never the only cue. No green or orange (they mean under and over goal elsewhere), and no red.
- **VoiceOver (REQ-17):**
  - `TypeBreakdown` is a container labelled "Screen time by type, today" (or "this week"). The bar is `accessibilityHidden`.
  - Each legend item is one element: label is the type name, value is "2 hours 10 minutes, 48 percent of today" (or "of the week").
  - The chip: label "Type: Work", hint "Changes this app's type", plus `accessibilityAction(named: "Change type")` that opens the menu.
  - The summary line: label "Most time: Work, 2 hours 10 minutes".
- **No judgement (REQ-18):**
  - No score, ranking, "productive" or "wasted", and no good or bad colour.
  - Shares appear only as each type's share of the total, the same for every type. There is no headline percent.
  - The word "productivity" appears only as a search keyword, not on screen.
- **Browsers (REQ-5):** a browser row shows the app's name and its type, like any app. No tab title or site is read for Screen Time. `BrowserTabTitles` is not used here.

## Settings, search and help (T-165)

In the Insights pane, a new section after the goal and widget style section:
- Header `Text("App types")`. The generator anchors it to the section's first row.
- First row: the list of `AppTypes.settingsApps(...)`. Each row has the app's icon and name, then a `Picker(name, selection:)` with "Automatic: Work (from the app)" and then Work, Entertainment, Social and Other. Choosing Automatic calls `setAppType(nil, for:)`. The `VStack` of rows gets `.setting("Change an app's type")`. The picker labels are variables, so the generator does not index each app.
- `Button("Reset All App Types to Automatic…")` with `.setting("Reset All App Types to Automatic…")`, a `confirmationDialog` ("Every app goes back to its automatic type. Recorded time is kept."), and then `prefs.resetAppTypes()`. It is disabled when there are no choices.
- Empty list: "No app time recorded yet." (the wording already used in the pane). With learning off, the list still shows the apps that have choices, so they can be reset.
- Footnote (REQ-16): "Each app's type comes from your choice first. Browsers count as one app and are Other: Perch never sees which sites you visit. Otherwise it comes from the category the app's maker gave it, then Perch's own list of common apps, and anything else is Other. Change a type here or from the app's row on the Screen Time page; it applies to every day recorded. Types are worked out on this Mac and nothing is sent. Clearing history keeps your choices."

Search (REQ-15):
- Add `static let labelKeywords: [String: String]` in `SettingsKeywords.swift`:
  - `"Change an app's type": "app types type kind category work entertainment social other productivity productive"`
  - `"Reset All App Types to Automatic…": "reset app type types automatic"`
- `SettingsView.search` matches each entry's text as `label + pane title + (labelKeywords[label] ?? "")`.
- Add "app types productivity entertainment social" to the Insights pane keywords.
- With this, "app types" finds the "App types" header (anchor: the list); "entertainment" and "productivity" find "Change an app's type"; "reset app type" finds the reset button. Each result has an anchor, so jumping lights the row.
- Regenerate `SettingsIndex.swift` with the script.

Help: `SettingsHelp.tips` gets "Change an app's type" ("Work, Entertainment, Social or Other, for every day recorded") and "Reset All App Types to Automatic…" ("Forget your choices; time is kept"), each one short line as the existing test requires. `SettingsHelp.info["Change an app's type"]` gets the full source order and privacy text (default "Automatic", recommended "Automatic").

## Edge cases and risks

- **Browsers that declare a category** (Safari, Tor declare productivity): the browser list wins (REQ-2). Tested with exactly those ids.
- **App not installed any more, or the lookup fails:** no category (cached as none), then built-in, then Other. A row with no icon still shows its type.
- **iOS and iPad apps on Apple Silicon, and Catalyst apps:** `Bundle(url:)` reads the outer bundle. If the key is not found there, they fall through. Acceptable; the user can change them.
- **Odd category values** (capitals, spaces, an unknown suffix): lowercased and trimmed. Unknown values fall through (REQ-3).
- **Override value from an older or newer build that isn't a type:** ignored, so the app is Automatic. The entry stays in the dictionary until reset.
- **Hours over 3600 s** (overlapping flushes): today's types are capped in proportion, so they still add up to the capped total.
- **Rounding:** the per-type minutes and shares use largest remainder, so what is on screen adds up. Totals of seconds are exact in tests.
- **Shares as percent vs REQ-18 "no percent of work":** REQ-8 requires a share per type. We show it the same for every type, never as one headline number. QA must confirm the user reads it this way (AC-16). If not, the share can become a bar only, a one-line change in `TypeBreakdown`.
- **Space:** Today loses one app row (three to two) and the Week chart gets shorter. The frames must show no clipping, including with the style switch in the bottom right corner. If the legend's longest item ("Entertainment 12 h 30 · 30%") does not fit a column, it uses `minimumScaleFactor(0.85)` and then drops "· 30%" from the visible text (VoiceOver keeps it).
- **Menus in the island:** `PopMenu` already works from the open island (the Today page timer). The island must not fold while the menu is open. Check this in the visual pass.
- **Cost:** `typeOf` runs once per app per rebuild, on a cache hit after the first time. The `make` work grows by one pass over 7 days of buckets (a few hundred numbers). The first lookup per app is one LaunchServices query and one Info.plist read, each only once per launch.
- **Privacy:** no network. LaunchServices and `Bundle` are local. No new permission: reading another app's Info.plist needs none.
- **Strict concurrency:** `AppTypeLookup` uses a lock rather than `@MainActor`, so `make` can stay nonisolated and testable.

## Test plan

Unit tests run with `swift test`. Visual checks use frames from the user's Mac build in scratch (never the installed app), the same way earlier widget work was checked.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: five apps over 30 s, `com.apple.dock` (ignored) and a 20 s app. Each listed app has one type; the 20 s app is not in `apps` but its 20 s is in its type; the ignored app is in no type; `Σ todayTypes == today`. | `ScreenTimeTests.typesCoverEveryAppButIgnoredOnes` |
| AC-2 | Unit on `AppTypes.resolve`: `productivity` gives Work (`.app`); `developer-tools` gives Work; `social-networking` gives Social; `video` gives Entertainment; `board-games` gives Entertainment; nil and `utilities` and `nonsense` fall through to built-in (`com.apple.Terminal` gives Work, `.perchList`) or, if not listed, Other (`.none`). `com.apple.Safari` and `org.torproject.torbrowser` with `productivity` give Other (`.browser`). | `AppTypeTests.sourceOrder`, `categoryTable` |
| AC-3 | Unit: an override `entertainment` for an app with `productivity` gives Entertainment. `make` over a 7-day history with that `typeOf` puts every past day's time in Entertainment (`weekTypes`). | `AppTypeTests.choiceWins`, `ScreenTimeTests.choiceAppliesToEveryDay` |
| AC-4 | Unit: a fixed set (Terminal, iTerm, VS Code, Zed, Slack, Discord, WhatsApp, VLC, IINA, Spotify) with no category, each with the expected type. Also checks no id appears in both `browsers` and `builtIn`. | `AppTypeTests.builtInListCoversCommonApps` |
| AC-5 | Unit: Safari 3600 s in one hour gives exactly one `TypeTime(.other, 3600)` and one app. Source scan: `ScreenTimePage.swift` and `AppTypeViews.swift` do not reference `BrowserTabTitles`, `BrowserTabs` or tab titles. Visual: the page with Safari used shows one row, "Other". | `ScreenTimeTests.browserCountsOnce`, `AppTypeViewTests.noSitesOnPage`, frames |
| AC-6 | Unit: `Preferences` on a test `UserDefaults` suite. `setAppType(.social, for:)`, then a new `Preferences` on the same suite reads it back. `setAppType(nil, ...)` gives the automatic type again (`.app` or `.perchList`). Manual: set a type on the page, quit Perch, reopen it: the type is still there; choose Automatic: it reverts. Check `defaults read com.nishant.perch appTypeOverrides`. | `AppTypeTests.choiceSurvivesReload` (if `Preferences` cannot take a suite, test the encode and decode of the dictionary and do the restart by hand), manual |
| AC-7 | Unit: mixed apps today and over 7 days, including the hour cap and a 20 s app. Largest first; `Σ todayTypes == today`, `Σ weekTypes == weekTotal`; `split` sums equal `Int(total / 60)` and 100. Visual: Today and Week frames, where the minutes shown add up to the total shown. | `ScreenTimeTests.typesAddUpToTotal`, `splitAddsUp`, frames |
| AC-8 | Unit: the menu items built for an app (four types plus Automatic, checkmarks right). Visual: each row shows its chip; clicking it opens the menu; choosing a type changes the row at once. | `AppTypeViewTests.menuItems`, frames |
| AC-9 | Unit: the `topTypeLine` text. Visual: summary style page and standard tile before and after, the same size; rings style frames pixel-compare unchanged against main. | `AppTypeViewTests.topTypeLine`, frames |
| AC-10 | Visual and manual: learning off shows the existing off view, with no type block, chip or line in any style. No use today shows the existing empty text and no type block. | frames |
| AC-11 | Source scan test: `AppTypes.swift` and `AppTypeViews.swift` contain no `URLSession`, `URLRequest`, `NWConnection` or `http`. Manual: `nettop -p <pid>` (or the user's firewall log) while opening the page for the first time and changing a type shows no connection. Storage: only the `appTypeOverrides` key in Perch's preferences. | `AppTypeTests.noNetwork`, manual |
| AC-12 | Source scan: the new files contain no `Timer`, `asyncAfter`, `DispatchSource`, `addObserver`, `TimelineView` or `publisher(`, and `ScreenTimePage.swift` and `WatchStyle.swift` keep the same count of `TimelineView` as main. Unit: `AppTypeLookup` with a counting reader: `reads` stays 1 per id across three `make` calls. Energy: `scripts/energy-check.sh` on main 6a37e1f and on the feature build, in the same idle window when the user says the Mac is idle. The Screen Time page row (Detailed style, set by the script) and "Resting" are each at or under 1% and within the check's normal margin of main. | `AppTypeTests.noNewTimers`, `categoryReadOnce`, energy report |
| AC-13 | Unit: `SettingsView.search("app types")`, `("entertainment")`, `("productivity")` and `("reset app type")` each return an Insights entry with a non-nil anchor. The existing help tests (a tooltip for every anchor, one short line) pass. Visual: selecting a result opens Insights and lights the row. | `SettingsLayoutTests.appTypeSearch`, frames |
| AC-14 | Review: the footnote and the ⓘ text cover the sources, browsers, how to change a type and privacy. Unit: the footnote text contains "Browsers", "this Mac" and "Screen Time page". | `SettingsLayoutTests.appTypeHelp`, review |
| AC-15 | Unit: the legend item's accessibility label and value strings. Manual: VoiceOver on the Today and Week breakdowns reads the name, time and share; the chip reads "Type: Work" with a "Change type" action. | `AppTypeViewTests.voiceOver`, manual |
| AC-16 | Source scan of the new and changed view files and the help text: no "score", "productive", "wasted", "good", "bad" (case-insensitive, outside comments), and no headline percent. Visual: every style, Today and Week. | `AppTypeViewTests.noJudgement`, frames |

Energy check setup (T-164):
- Before the probe starts, `scripts/energy-check.sh` sets `screenTimeStyle` to `detailed`; the existing trap restores the settings afterwards.
- Make sure the Screen Time page is measured: `post "addpage:rings"` before the page loop, if the probe's post channel reaches `NotchController`'s `addpage:` handler. Verify this first. If it doesn't, QA adds a Screen Time page in the probe by hand and notes it in the report.
- Each run quits the user's Perch for a few minutes. Tell the user before each run.

## Parallel slices

The slices touch separate files. T-163 goes first, because the other two use its types and functions. After T-163 is merged, T-164 and T-165 can run in parallel.

- **T-163 Model and storage** (REQ-1 to 5, 13, 14, plus the storage part of 6 and 7): `Sources/Perch/Services/AppTypes.swift` (new), `Sources/Perch/Services/ScreenTimeStats.swift`, `Sources/Perch/Preferences.swift`, `Tests/PerchTests/AppTypeTests.swift` (new), `Tests/PerchTests/ScreenTimeTests.swift`.
- **T-164 Page and widget** (REQ-8 to 11, 17, 18, plus the page part of 6, 7 and 9, and the energy check): `Sources/Perch/Views/AppTypeViews.swift` (new), `Sources/Perch/Views/ScreenTimePage.swift`, `Sources/Perch/Views/WatchStyle.swift` (only `RingsTile`), `Sources/Perch/Views/TodayPage.swift` (only `PopMenu`), `scripts/energy-check.sh`, `Tests/PerchTests/AppTypeViewTests.swift` (new).
- **T-165 Settings, search and help** (REQ-6 and 7 in Settings, 15, 16): `Sources/Perch/Views/SettingsView.swift`, `Sources/Perch/Views/SettingsKeywords.swift`, `Sources/Perch/Views/SettingsHelp.swift`, `Sources/Perch/Views/SettingsIndex.swift` (generated), `Tests/PerchTests/SettingsLayoutTests.swift`.
