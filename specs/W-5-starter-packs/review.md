# W-5 Starter packs: code review

## Review 2026-12-24 (T-59), trial merge: main d43f620 + W-5

Read: spec.md (approved), decisions.md, design.md, qa-report.md (T-58), MERGE-PLAN.md, `w5/patches/w5-shared-files.patch`, the three new files and all 21 shared hunks in `w5/merge` (read only). No git writes, no build, no launch, no energy run, no defaults.

Merge checks done here:
- The patch applies cleanly to a fresh `git archive HEAD` export, and HEAD + patch matches `w5/merge` byte for byte for all 7 shared files. The 3 new files in `w5/final` match `w5/merge`.
- Compared with HEAD, the merge tree changes only the 7 shared files and adds the 3 new ones. The main working tree has 2 uncommitted non-W-5 edits (`Features.swift`, `ClipboardMenuAndWordingQATests.swift`). The merge tree has HEAD's copy of those files. Merge with the patch and do not copy whole files, so those edits survive.
- Nothing older than main was pulled in. The Add-ons tour step and `ForEach(AddOn.offered)` (Onboarding.swift:426/437) are still main's. The probe's `addon` case still uses `AddOn.offered`. `WidgetTestHooks` (state `.merging` and `default:` probe) is still there. There are no `AppVolumes`/`appVolumes`/`case "mixer"` references in Sources.
- Both NotchController conflict resolutions are correct. (1) The probe has only `case "pack"` added, with no `mixer`. (2) The `pack`/`packPages` keys sit inside main's dictionary, and `].merging(WidgetTestHooks.state())` is kept. Compared with HEAD, NotchController has only 3 additive hunks.
- Feature switches and add-ons: a pack writes only `design`, the Screen Time style, `agentsWing` and `featuresOff`. In `featuresOff` it only removes `vitals`/`mac`/`today`/`agents`, and undo puts back only the ones it turned on. Add-ons (`addonsOn`) and Clipboard (`clipboardHistory`) are never touched. Focus, Meeting mode, Meetings and Markets are never touched outside the energy probe.
- Energy: no timers, observers or polling are added. `needsAskNow` runs only when a button is pressed.

### Traceability

| REQ | Where |
|---|---|
| REQ-1, 2, 3 | Onboarding.swift `Preset.pages` (Focus 5, Minimal 4, others unchanged); WelcomePackTests AC1 |
| REQ-4 | Onboarding.swift `pages`/`screenTimeStyle` (.focus) |
| REQ-5 | Onboarding.swift creator -> music (title/raw value only; pages, resting, styles unchanged) |
| REQ-6 | Onboarding.swift `design()` `.scratch`, `confirmPack` `editWhenDone` |
| REQ-7, 8 | Onboarding.swift pack step (3-column grid, `detail` texts) |
| REQ-9 | Onboarding.swift `.minimal` (default resting/hover, wing `.nothing`) |
| REQ-10, 11 | WelcomePackSettings.swift; SettingsView.swift layoutPane section |
| REQ-12 | WelcomePacks.swift `needsAsk`/`applied(.addMissing)`; Onboarding.swift `askingPack` in-card ask; WelcomePackSettings three-way alert |
| REQ-13 | WelcomePacks.swift (never writes `customWidgets`) |
| REQ-14 | WelcomePacks.swift `apply(saveUndo:)`/`undo`/`undone`; SettingsView.swift "Put Back the Layout from Before" |
| REQ-15 | WelcomePacks.swift `isUntouched` vs `Preset.standard.design` (= Preferences.init fresh design) |
| REQ-16 | WelcomePacks.swift `applied` (features, styles) |
| REQ-17, 18 | NotchController.swift probe `pack:`; scripts/energy-check.sh `--packs` (code only; not run, AC-12 open) |
| REQ-19 | Tests/PerchTests/WelcomePackTests.swift (20 tests) |
| NFR Settings search | SettingsIndex.swift (regenerated), SettingsKeywords.swift, SettingsHelp.swift |
| NFR Accessibility | accessibility labels and keyboard shortcuts in Onboarding.swift and WelcomePackSettings.swift (see S2) |

Every hunk traces to a requirement, the design or a non-functional item. No scope creep found. Every REQ has code. REQ-17/18 are not proven until `energy-check.sh --packs` runs (QA, AC-12).

### Blockers

None in the code. These gates are still open (QA's, not the code's): AC-12 energy run for all 6 packs, and the live/visual parts of AC-5, AC-7, AC-8 and AC-9. The board does not allow T-59 to start or finish until QA passes.

### Should-fix

S1. Trying packs one after another loses the user's own layout without warning.
WelcomePacks.swift:139-142 (`apply`) always overwrites `designBeforeTour`.
Failure: in Settings, a user with a hand-built island picks Music and chooses Replace Everything. Their layout is saved for undo. Then they try Minimal. The island now equals the Music pack exactly, so `needsAskNow` is false and they get the two-way alert: "...You can put it back with Put Back the Layout from Before." They press Use Minimal. The saved "before" is now the Music pack, and their hand-built layout can no longer be recovered. Nothing told them this would happen.
The approved design accepts a one-step undo, so this is not a blocker. But it goes against "nothing is removed without asking", and trying packs one after another is the main way the Settings chooser will be used.
Fix: when a saved "before" already exists and the current state is untouched since the last apply (the island equals `appliedKey`), keep the existing `designBeforeTour` and `packBefore`. Merge the new `featuresTurnedOn` into the old ones, and update only `appliedKey`. Add a unit test for apply A, then apply B, then undo, ending at the original layout.

S2. The selected pack is not announced in the tour.
Onboarding.swift:348 (pack buttons): there is no `.accessibilityAddTraits(on ? .isSelected : [])` and no label. The spec's non-functional section requires "the selected pack is announced", and design AC-5 says VoiceOver reads the selected state.
Failure: a VoiceOver user hears "Standard, button" for every pack and cannot tell which one is picked.
Fix: add `.accessibilityAddTraits(on ? [.isSelected] : [])` and `.accessibilityHint(preset.detail)`. Do the same for the page chips, which currently say "checkmark" or the page's symbol name.

S3. The "ask" wording is not true in every case.
Onboarding.swift:385 says "Your island has your own changes..." and WelcomePackSettings.swift:72 says "You've changed your island since a pack was applied...". `needsAsk` is also true when the island is untouched but custom widgets exist, and when no pack was ever applied. In those cases the message states something false.
"Your custom widgets are always kept" is also misleading after Replace Everything. The widget definitions stay in the Edit Island list, but their places on the island are removed.
Fix: use neutral wording, for example: "Your island isn't the plain pack layout (your own changes or custom widgets). Replace everything with Focus, or keep your pages and add the missing ones? Custom widgets stay in Edit Island either way."

S4. One alert is attached to every row in Settings.
WelcomePackSettings.swift:40: `.alert` is applied to the `ForEach`, and SwiftUI applies modifiers on a ForEach to each row. That gives 6 alert presenters sharing one `pending` binding.
Failure: there may be "already presenting" warnings, or the alert may appear twice or from the wrong row. This is unverified, and QA has not seen the alert live.
Fix: wrap the ForEach in a `VStack`/`Group { }` inside a single container view, or move the `.alert` to the single `WelcomePackList` root (for example `VStack(alignment: .leading) { ForEach ... }.alert(...)`). Then check that exactly one alert opens and that Esc/Cancel leaves `defaults read com.nishant.perch design` unchanged.

S5. A `--packs` run measures the user's own add-ons and Clipboard switch.
scripts/energy-check.sh:260 onward (pack branch) never runs `post "addon:all:off"`, and the probe's `pack:` sets only `featuresOff = []`. Add-ons live in `addonsOn` and Clipboard in `clipboardHistory`, so both keep the backed-up user values.
Failure: someone with Window switcher or Snap on gets pack numbers that include those add-ons. A pack could show OVER for reasons that have nothing to do with the pack, and two people's results can't be compared.
Fix: at the start of the pack branch, add `post "addon:all:off"; sleep 1`. Either set Clipboard on in the probe to match a fresh install (`prefs.clipboardHistory = true`) or record that it is left as is. The merge plan (item 6) and the QA report both say the probe "turns Clipboard on". It does not, so correct those notes.

### Nits

N1. Onboarding.swift:410: the label "Use this pack" doesn't name the pack. Use "Use the \(preset.title) pack" to match Settings.
N2. Button wording differs between the tour ("Replace everything", "Keep my pages and add the missing ones") and Settings ("Replace Everything", "Keep My Pages and Add the Missing Ones"). Title case in alerts follows the platform convention, but the words should match.
N3. The two-way alert message "You can put it back with Put Back the Layout from Before." reads awkwardly. Suggest: "You can undo this in Settings > Layout."
N4. SettingsView.swift: `canUndoPack` refreshes only on appear and after Settings actions. If Settings is open while the tour (re-run) applies a pack, the Put Back button stays hidden until Settings is reopened. This is minor.
N5. Onboarding.swift:28 `hasCustomLayout` (pages > 1) is true for the fresh 7-page Standard, so "Keep My Current Layout" appears on the very first run. This predates W-5. It could now use `WelcomePacks.needsAskNow`.
N6. WelcomePackTests AC9 compares `featuresOff` as a Set because undo appends at the end. Equal in meaning, not in order. This is fine.

### Verdict

No blockers in the code. S1 to S5 should be fixed before the commit, or explicitly accepted. S1 and S3 affect the "ask first / nothing lost" promise. T-59 cannot be marked done on the board until QA (T-58) passes. AC-12 (energy for every pack) and the live UI checks are still open.
