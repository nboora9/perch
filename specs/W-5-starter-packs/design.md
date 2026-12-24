# W-5 Welcome starter packs: design

Spec: `spec.md` (approved), decisions: `decisions.md` (all recommended choices: Creator renamed Music, Minimal added, Focus at 5 pages, three-way ask, nine existing pages only, Standard stays 7, chooser in Settings > Layout).

## Approach

Keep the pack definitions where they are (`Onboarding.Preset` / `Onboarding.PageChoice` in `Views/Onboarding.swift`) and change only their data: rename Creator to Music, grow Focus to 5 pages, add Minimal. Move everything about *applying* a pack (deciding whether to ask, replace, keep-mine-and-add-missing, feature switches, styles, the saved "before" layout and its undo) into one new file, `Sources/Perch/WelcomePacks.swift`, built as pure functions over a small value type so it can be unit-tested without touching the user's settings. The tour and the new Settings chooser both call that one entry point, so the tour and Settings behave the same.

`Preferences.swift` is **not** edited (keeps W-5 out of the file W-1 and W-6 both touch). The "untouched" check needs no new stored property there: it compares the current design to the design the last pack produced (a new UserDefaults key owned by `WelcomePacks`), or, when no pack was ever applied, to a fresh Standard design (what `Preferences.init` gives a fresh install).

## Files to change

| File | Change | REQ |
|---|---|---|
| `Sources/Perch/Views/Onboarding.swift` | `Preset`: case `creator` renamed `music` (title "Music"), new case `minimal`, Focus pages, updated `detail` texts, Minimal design/agents style; `allCases` order. Pack step: 3-column grid of pack buttons, accessibility labels; `applyPicked()` calls `WelcomePacks`; in-card three-way ask when needed. Panel height if the grid needs it. | 1-9, 12, 15, 16 |
| `Sources/Perch/WelcomePacks.swift` (new) | `PackState`, `PackMode`, `WelcomePacks` (pure plan/apply/merge/undo + live wrappers on `Preferences.shared`), arrangement comparison. | 12, 13, 14, 15, 16 |
| `Sources/Perch/Views/WelcomePackSettings.swift` (new) | `WelcomePackList` view: one row per pack (icon, title, description, page list, "Use..." button), confirmation alert (two-way) or three-way alert. | 10, 11, 12 |
| `Sources/Perch/Views/SettingsView.swift` | `layoutPane` only: new `Section("Choose a Welcome Pack") { WelcomePackList() }` after the Edit Island section; undo button renamed "Put Back the Layout from Before", calls `WelcomePacks.undo()`, footer reworded. | 10, 14 |
| `Sources/Perch/Views/SettingsIndex.swift` | Regenerated with `python3 scripts/settings-index.py` (never hand-edited). | Settings search |
| `Sources/Perch/Views/SettingsKeywords.swift` | `.layout` line gains: `welcome pack starter packs standard music developer focus minimal your own undo put back`. | Settings search |
| `Sources/Perch/Views/SettingsHelp.swift` | Tip key renamed to "Put Back the Layout from Before"; add "Choose a Welcome Pack": "Start again from a ready-made island; asks before replacing your pages". | Settings search |
| `Sources/Perch/NotchController.swift` | Energy probe only (`#if ENERGY_PROBE`): `pack:<id>` command, `pack`/`packPages` keys in the state report. Nothing else. | 17, 18 |
| `scripts/energy-check.sh` | `--packs [all\|id,id]` option: for each pack apply it, check it took, measure resting and every page. | 17, 18 |
| `Tests/PerchTests/WelcomePackTests.swift` (new) | All pack unit tests (see Test plan). | 19 |

Not changed: `Preferences.swift`, `ExpandedView.swift`, `main.swift`, `Canvas.swift`, existing tests (`LayoutModelTests.packsBuildTheirIslands` and `FeaturesTests.everyStyleHasPagesAndEachPageFitsTheIsland` reference only `.standard`, `.builder`, `.scratch` and keep passing; the debug command `tour:choose:<rawValue>` keeps working, now with `music` / `minimal`). `scripts/settings-index.py` needs no change because the indexed label (`Section("Choose a Welcome Pack")`) lives in `SettingsView.layoutPane`.

## Interfaces / types / data flow

### Pack data (Onboarding.swift)

```swift
enum Preset: String, CaseIterable, Identifiable {
    case standard, music, builder, focus, minimal, scratch   // tour/Settings order; Your Own last
}
```

| Preset | title | symbol | pages | screenTimeStyle | agentsWing | resting / hover |
|---|---|---|---|---|---|---|
| standard | Standard | sparkles | media, shelf, today, screenTime, mac, vitals, agents | summary | bird | default |
| music | Music | music.note | media, shelf, today, screenTime, calendar | rings | bird | Music's song + controls resting (today's `.creator` branch) |
| builder | Developer | chevron.left.forwardslash.chevron.right | agents, vitals, mac, today, shelf, media | summary | words | default |
| focus | Focus | graduationcap.fill | today, calendar, screenTime, smartStack, media | detailed | bird | default |
| minimal | Minimal | circle.dotted (or `minus.circle`) | today, media, calendar, screenTime | summary | nothing | default resting (song beside the camera), default hover (date, clock) |
| scratch | Your Own | square.dashed | [] | summary | bird | empty resting, empty hover, one empty page |

The raw value of Music changes from `creator` to `music`. Presets are never persisted (checked: only `Preferences.init` uses `.standard`, tests use `.standard/.builder/.scratch`), so nothing saved breaks.

Descriptions (REQ-8) must name every page the pack has, using these words so the test can check them: media "music" or "song"; shelf "Shelf"; today "Today" or "your day"; screenTime "screen time"; smartStack "Smart Stack"; calendar "calendar"; mac "your Mac"; vitals "Vitals"; agents "agents". Proposed texts:
- Music: "For music and making things: the song and its controls beside the camera, the Shelf for files, your day and your calendar, and screen time as rings."
- Focus: "For students and deep work: Today first, then your calendar, screen time in detail against a goal, the Smart Stack and music."
- Minimal: "Just the essentials, quietly: Today, music, your calendar and screen time. Only the song rests beside the camera."
- Standard, Developer, Your Own: unchanged.

`design(pages:customs:)` gains `case .minimal:` nothing extra (defaults are already the quiet state); `.music` takes the old `.creator` branch. `agentsWing`: `.builder -> .words`, `.minimal -> .nothing`, else `.bird`.

### Apply logic (WelcomePacks.swift, new)

```swift
/// What a pack touches, as plain values (testable without Preferences).
struct PackState: Equatable {
    var design: IslandDesign
    var screenTimeStyle: String?        // UserDefaults ScreenTimeStyle.key
    var agentsWing: AgentWingStyle
    var featuresOff: [String]
}

enum PackMode { case replace, addMissing }

/// Saved with each apply, for the one-step undo.
struct PackBefore: Codable, Equatable {
    var screenTimeStyle: String?
    var agentsWing: String
    var featuresTurnedOn: [String]      // only the switches this apply turned on
}

enum WelcomePacks {
    static let beforeKey = "designBeforeTour"     // unchanged key, same IslandDesign JSON (compatibility)
    static let beforeExtrasKey = "packBefore"     // PackBefore JSON, new
    static let appliedKey = "packAppliedDesign"   // IslandDesign JSON the last pack produced, new

    // Pure
    static func isUntouched(_ current: IslandDesign, lastApplied: IslandDesign?) -> Bool
    static func needsAsk(current: IslandDesign, lastApplied: IslandDesign?, customs: [CustomWidget]) -> Bool
        // = !isUntouched(...) || !customs.isEmpty
    static func isPresent(_ page: Onboarding.PageChoice, in design: IslandDesign) -> Bool
    static func applied(_ preset: Onboarding.Preset, pages: [Onboarding.PageChoice], mode: PackMode,
                        to state: PackState, customs: [CustomWidget]) -> (state: PackState, before: PackBefore)
    static func undone(_ state: PackState, before design: IslandDesign, extras: PackBefore?,
                       customs: [CustomWidget]) -> PackState

    // Live (Preferences.shared + UserDefaults.standard); main thread
    static var needsAskNow: Bool
    static func apply(_ preset: Onboarding.Preset, pages: [Onboarding.PageChoice], mode: PackMode, saveUndo: Bool = true)
    static var canUndo: Bool                       // beforeKey present
    static func undo()
}

extension IslandDesign {
    /// Same items in the same places on every canvas, ignoring ids (0.5 pt tolerance).
    func sameArrangement(as other: IslandDesign) -> Bool
}
```

Rules inside `applied`:
- `.replace`: `design = preset.design(pages: pages, customs: customs)`.
- `.addMissing`: start from the current design; for each page in `pages` (pack order) where `!isPresent(page, in:)`, `design.addPage(page.canvas(customs:))` (lands before a trailing empty page). Resting, hover, controls, lock, unlock, hover-music and all existing pages, including hidden ones, are left as they are.
- Both modes: set `screenTimeStyle = preset.screenTimeStyle.rawValue`, `agentsWing = preset.agentsWing`, and for each page in `pages` that has a feature (`vitals`, `mac`, `today`, `agents`), remove it from `featuresOff`, recording it in `before.featuresTurnedOn` only if it was off. (Pure equivalent of today's `prefs.setOn(_, true)`; the page already exists, so `setOn`'s "add a page" branch never fires.)
- Never reads or writes `customWidgets` (REQ-13). Custom widget *definitions* live in `Preferences.customWidgets`, separate from the design; replacing the design only removes their placements, they stay in the Edit Island palette.

`isPresent`: screenTime = a page containing `.tile(.rings)` but not `.tile(.smartStack)`; smartStack = `.tile(.smartStack)`; media, shelf, today, calendar, mac, vitals, agents = `design.pageIndex(containing: .tile(<that tile>)) != nil`.

`isUntouched`: `current.sameArrangement(as: lastApplied ?? Onboarding.Preset.standard.design(customs: []))`. A fresh install's design is exactly `Preset.standard.design` (see `Preferences.init`), so first run is untouched; any move, add, remove, resize or hide afterwards is "touched". Comparison covers all canvases (resting, pages incl. `hidden`, controls, hover, hoverMusic, lock, unlock), because Replace replaces all of them.

Live `apply`:
1. Read `PackState` from `prefs.design`, `UserDefaults ScreenTimeStyle.key`, `prefs.agentsWing`, `prefs.featuresOff`.
2. `let (new, before) = applied(...)`.
3. If `saveUndo`: write the *old* design to `designBeforeTour` (same format as today) and `before` to `packBefore`.
4. Write back: `prefs.design`, style key, `prefs.agentsWing`, `prefs.featuresOff` (one assignment each).
5. Write `new.design` to `packAppliedDesign`.

Live `undo`: decode `designBeforeTour` (required) and `packBefore` (optional: old saves from earlier versions have only the design; then only the design is restored). `undone` sets design = before design pruned to current customs (a custom widget deleted since then can't come back), restores style and wing, and puts back into `featuresOff` only the `featuresTurnedOn`. Then remove both keys and `packAppliedDesign` (after undo the layout is the user's own again, so a later pack asks). Exactness: ids are kept (the JSON round trip preserves every `Placement.id` and `IslandCanvas.id`), so `prefs.design == before` holds with `==`.

### Flows

**First run (REQ-15, AC-10).** `Onboarding.applyPicked()`:
```
guard preset valid
if WelcomePacks.needsAskNow { askingPack = true; return }   // card shows the three-way
WelcomePacks.apply(preset, pages: pickedPages, mode: .replace)
editWhenDone = preset == .scratch; advance()
```
On first launch the design is the untouched Standard and there are no custom widgets, so Continue ("Use This Pack") applies straight away.

**Tour on a customized layout (re-run from Settings, or an older install).** New `@Published var askingPack = false` on `Onboarding`. While true, the action row of the layout step is replaced by: text "Your island has your own changes. Replace everything with <Pack>, or keep your pages and add the pack's missing ones?" and three buttons: "Replace Everything" (`.replace`), "Keep Mine, Add Missing" (`.addMissing`), "Cancel" (`askingPack = false`, nothing changed). Choosing either mode calls `apply` then `advance()`. `pick()` and `toggle()` reset `askingPack = false`. Nothing is written before a button is pressed. For Your Own, `.addMissing` adds nothing (no pages) but still opens Edit Island when the tour ends.

**Settings > Layout (REQ-10, 11, 12; AC-7, AC-8).** `WelcomePackList` (state: `@State var pending: Onboarding.Preset?`):
- Rows for `Preset.allCases`: icon, title, detail, pages as "Today · Calendar · ..." (Your Own: "One empty page; Edit Island opens"), and a `Button("Use…")` with `.accessibilityLabel("Use the \(title) pack")`. Row `.accessibilityElement(children: .combine)` except the button.
- Tap sets `pending`. If `!WelcomePacks.needsAskNow`: `.alert("Use the \(title) pack?")`, message "Your current island layout will be replaced. You can put it back with Put Back the Layout from Before.", buttons "Use \(title)" (default) and "Cancel" (`.cancel`). Else: three-way `.alert("Replace your island with \(title)?")`, message "You've changed your island since a pack was applied. Nothing is removed unless you choose Replace Everything; your custom widgets are always kept.", buttons "Replace Everything" (`.destructive`), "Keep My Pages, Add Missing Ones", "Cancel" (`.cancel`).
- Confirm calls `WelcomePacks.apply(pending, pages: pending.pages, mode:)`; Your Own also calls `onEditIsland` (passed from SettingsView, already available there) so it behaves like the tour's end. Cancel clears `pending` only.
- Alerts are keyboard-operable (Return = default, Esc = cancel) and VoiceOver reads title and message.

**Undo (REQ-14, AC-9).** Settings > Layout section shown when `WelcomePacks.canUndo`: `Button("Put Back the Layout from Before") { WelcomePacks.undo() }`, `.setting("Put Back the Layout from Before")`, footer "Undoes the last welcome pack, from the tour or here, with every page as you had it." Because the visibility reads UserDefaults (not published), the section view should hold a `@State var canUndo` refreshed on appear and after apply/undo (today's code has the same staleness; fix it here).

**Energy probe (REQ-17, 18).** `pack:<id>`: `prefs.featuresOff = []` (out-of-box switches, so every pack is measured as a new user would have it), then `WelcomePacks.apply(preset, pages: preset.pages, mode: .replace, saveUndo: false)`, remember `probePack = id`. State report adds `"pack": probePack ?? ""` and `"packPages": preset.pages.count` (Your Own: 1). The script restores the user's settings at exit as it already does.

`scripts/energy-check.sh --packs [all|music,focus,...]` (default `all` = every `Preset` raw value incl. `scratch`; the list is kept in the script and must match `allCases`; a test-free check: the script prints the probe's reported pack id so a typo shows as NOT MEASURED):
- With `--packs`, run only the pack section (skip add-ons, volume, agent states) so a pack run takes about 15 minutes; without it the script is unchanged. Release check = a normal run + a `--packs` run.
- For each pack: `post "pack:$id"`, `post close`, sleep; if `state pack` != id or `state pages` != `state packPages` -> `not_measured "<Title>: resting" "pack didn't apply"` and skip its pages; else `measure "<Title>: resting"` and for each page `post open:$i; measure "<Title>: page $((i+1)) ($name)" $i`.
- Labels use the pack title so the QA report can list every pack x state.

## Edge cases and risks

- **Six pack buttons in a 400 pt card.** One row of six makes "Developer" cramped. Use a 3-column grid (two rows). The card grows about 60 pt; the panel is a fixed 400x400 (`Onboarding.show()`), so the layout step may clip at the bottom with 9 page chips. Developer must check visually and raise the panel height if needed (memory rule: verify UI by frames before calling it done).
- **Minimal "quiet" (REQ-9).** The pack sets the agents wing to `nothing` and uses default resting (song) and hover (date, clock). It does not switch AI Agents off, so a running agent still shows its count on the left of the camera. Packs never switch features off (as today). QA should confirm this matches "nothing extra"; if the user wants zero, that's a spec change via the pm.
- **"Untouched" false positives.** If a future release changes a default canvas (e.g. `defaultControls`), a never-customized old install compares unequal and is asked. That fails safe (asks, never removes). Old installs that applied a pack before this version have no `packAppliedDesign` and will usually be asked: also safe.
- **Custom widgets placed only in the resting/hover/controls.** Replace removes their placements (they stay in the palette, REQ-13). The ask's message says so. Undo brings the placements back if the widget still exists.
- **Undo is one level.** Applying a second pack overwrites the "before" with the state just before that second apply, as the tour does today. "Exactly" means the design (ids included), Screen Time style, agents wing, and the switches the pack turned on. Feature switches the user changed by hand after applying are left alone.
- **Hidden pages count as present** in keep-mine mode (no duplicate page is added; the hidden one stays hidden).
- **Screen Time vs Smart Stack detection.** The Smart Stack page also holds rings; `isPresent(.screenTime)` excludes pages with Smart Stack.
- **`featuresOff` writes.** Writing the whole array once (not per feature through `setOn`) avoids several `@Published` updates; the result equals today's `setOn(_, true)` calls because the pages exist.
- **W-6 naming.** W-6 is building a "Focus" widget; the Focus pack keeps its name. When W-6 lands, adding its widgets to packs is a spec change (decision 5).
- **Energy.** Packs add no timers. Costly states are Vitals, Your Mac and AI Agents pages (Standard, Developer). W-6's Today timeline will change the Today page cost; packs with Today (all but Your Own) must be re-measured after W-6 merges.
- **Tests and the shared singleton.** Unit tests must use the pure functions only; never call the live `apply`/`undo` (they write the developer's real UserDefaults).

## Test plan

New file `Tests/PerchTests/WelcomePackTests.swift` (Swift Testing, like the existing suites), pure functions only.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: for every preset except `.scratch`: `4...7 ~= pages.count`, `Set(pages).count == pages.count`, every page in `PageChoice.allCases` and `PageChoice.allCases.count == 9`. Plus `Preset.allCases == [.standard, .music, .builder, .focus, .minimal, .scratch]`. | WelcomePackTests |
| AC-2 | Unit: Focus pages `== [.today, .calendar, .screenTime, .smartStack, .media]`; `applied(.focus, ..., .replace)` design pages' first tiles in that order; style `detailed`. | WelcomePackTests |
| AC-3 | Unit: Standard/Music/Developer pages and order equal the inventory table; styles `summary/rings/summary`, wings `bird/bird/words`; Music title "Music", resting equals the old Creator compact layout. | WelcomePackTests |
| AC-4 | Unit: Your Own design has one empty page, empty resting and hover (existing `packsBuildTheirIslands` keeps this too). Edit Island after the tour: manual (tour re-run with Your Own). | WelcomePackTests + manual |
| AC-5 | Manual/visual: re-run the tour (debug `tour:start`, `tour:choose:<id>`), check six buttons with icons, Standard preselected, description and chips change per pack, toggling a chip changes only chips, island unchanged until Use This Pack; VoiceOver reads pack names and selected state. Unit for REQ-8: each preset's `detail` contains a word for each of its pages (word list above). | QA + WelcomePackTests |
| AC-6 | Unit: Minimal pages `[.today, .media, .calendar, .screenTime]`, wing `.nothing`, resting `== defaultResting()` arrangement, hover `== defaultHover()`. Visual check of resting state: QA. | WelcomePackTests + QA |
| AC-7 | Manual: Settings > Layout, pick a pack on an untouched layout: alert names it and says the layout will be replaced; Cancel: compare `defaults read com.nishant.perch design` before/after (identical); Use: pages change. Keyboard: Tab to "Use…", Return, Esc. Settings search "welcome pack" finds the row. | QA |
| AC-8 | Unit: `needsAsk` true after moving one placement, removing a page, adding a page, or with a non-empty customs list; false for a fresh Standard design and for exactly the last applied design. `.addMissing`: every original page and placement still present with the same ids, only missing pack pages appended, nothing else changed. `.replace` and `.addMissing` leave the passed `customs` untouched (function never returns or mutates them) and a custom widget placed before replace is still decodable in customs afterward. Nothing-before-answer: manual in Settings and the tour (Cancel leaves `design` bytes identical). | WelcomePackTests + QA |
| AC-9 | Unit: `undone(applied(state).state, before: state.design, extras: before)` `== state` (design with ids, style, wing, featuresOff) for both modes; with `extras == nil` (old save) only design is restored; a deleted custom widget's placement is pruned. JSON round trip of `IslandDesign` keeps `==`. Manual: Put Back from Settings after a tour apply and after a Settings apply. | WelcomePackTests + QA |
| AC-10 | Unit: `needsAsk(current: Preset.standard.design(customs: []), lastApplied: nil, customs: []) == false`. Manual: fresh user (new defaults domain) tour: Use This Pack applies with no question. | WelcomePackTests + QA |
| AC-11 | Unit: `applied` with `featuresOff = ["vitals","mac","today","agents"]` for Standard removes all four and records them in `featuresTurnedOn`; Minimal removes only `today`; styles match the pack. | WelcomePackTests |
| AC-12 | `scripts/energy-check.sh --packs` on an idle, silent Mac: every pack's resting and pages at or under 1.0%, none NOT MEASURED; results copied into `qa-report.md`. If the Mac is not idle: report NOT RUN. | QA (T-58) |
| AC-13 | `swift test` runs all of the above green. | CI / QA |

## Parallel slices and file ownership

Every file has exactly one owner. Developers work in scratchpad copies seeded from `main`; the lead merges. Move the task to doing before any merge (Edit lock).

| Task | Owns (only these files) | Wave |
|---|---|---|
| T-55 Ask-first, merge, undo | `Sources/Perch/WelcomePacks.swift` (new) | 1 |
| T-53 Pack definitions + tour | `Sources/Perch/Views/Onboarding.swift` | 1 (data, grid, texts) then 2 (wire `applyPicked` to `WelcomePacks`, in-card three-way) |
| T-56 Tests | `Tests/PerchTests/WelcomePackTests.swift` (new) | 2 (needs T-53 wave-1 and T-55 merged) |
| T-54 Settings chooser | `Sources/Perch/Views/WelcomePackSettings.swift` (new), `Views/SettingsView.swift` (layoutPane only), `Views/SettingsIndex.swift` (regenerate only), `Views/SettingsKeywords.swift` (`.layout` line only), `Views/SettingsHelp.swift` (Layout entries only) | 2 |
| T-57 Energy per pack | `scripts/energy-check.sh`, `Sources/Perch/NotchController.swift` (energy probe block only) | 2 |

Wave 1 compiles on its own: T-55 uses only `Preset.pages/design/screenTimeStyle/agentsWing`, `PageChoice.canvas` and the `.standard` case, which exist on both sides; T-53 wave 1 leaves `applyPicked()` as it is. After the wave-1 merge, wave-2 slices touch disjoint files and all build against the merged API. T-55's note in the board ("Edits Preferences.swift") is superseded: no Preferences change is needed.

## Sequencing against W-1 (Add-ons) and W-6 (Better widgets)

W-1 is uncommitted in the working tree and edits five W-5 files: `Onboarding.swift` (addons tour step), `SettingsView.swift` (addons pane, appVolumes row, Shelf footer), `SettingsIndex.swift`/`SettingsKeywords.swift` (addons entries), `NotchController.swift` (probe `addon`, `mixer`, `testonly`), `scripts/energy-check.sh` (add-on and volume states), plus `Preferences.swift` (W-5 doesn't touch it). Scratch copies seeded from `main` would not contain any of that, so W-5 merges would collide in every shared file.

W-6 (design in progress) plans shared plumbing in `Preferences.swift`, Settings files and `ExpandedView.swift`, and its own energy states (T-62) in `scripts/energy-check.sh` and probably the probe in `NotchController.swift`.

Recommended order:
1. **W-1 commits first** (T-19/T-42 QA, T-20 review, T-21 release). Until then only T-52 (this design) proceeds. If W-1 is delayed, T-55 (new file only) can start from `main` since it touches no W-1 file; everything else waits.
2. **W-5 wave 1** (T-55, T-53 part 1) seeded from `main` *after* the W-1 commit; merge.
3. **W-5 wave 2** (T-53 part 2, T-54, T-56, T-57); merge, QA (T-58), review (T-59), commit (T-60).
4. **W-6 implementation** seeded from `main` after the W-5 commit. W-6 is the larger, later-designed piece; it rebases onto W-5's small layoutPane change and the `--packs` block. Rules for W-6 to avoid conflicts: put its Settings rows in feature panes, not `layoutPane`; add its energy states as a separate block in `energy-check.sh` (not inside the `--packs` section); regenerate `SettingsIndex.swift` after merging rather than hand-merging it; re-run `energy-check.sh --packs` after its Today timeline lands.

If W-6 must run in parallel with W-5 anyway: the only true shared files are `SettingsIndex.swift` (generated: regenerate after both), `SettingsKeywords.swift` (different lines), `SettingsHelp.swift` (different sections), `energy-check.sh` and the probe in `NotchController.swift` (separate blocks; merge W-5 first, W-6 rebases).
