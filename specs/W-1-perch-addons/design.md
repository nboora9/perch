# W-1 design: revision-2 fixes (REQ-28..34) and energy-probe safety (REQ-25 / AC-22)

Spec: specs/W-1-perch-addons/spec.md (approved, cf006c2636e760d2). Board task T-10.
REQ-1..24, 26, 27 are already built; T-18 verifies them and changes nothing. This design covers only the fixes.

## Approach

Seven small, independent changes. Each one stays inside the type it fixes, and each developer task owns its own files, so they never edit the same file.

- **REQ-28, new file (T-11):** names are compared case-insensitively, and the file is created with `O_CREAT|O_EXCL`. If the name already exists (`EEXIST`), Perch tries the next name. Listing the folder only gives a first guess; the exclusive create is what guarantees nothing is overwritten.
- **REQ-29/30, Accessibility (T-12):** every Accessibility call made by the add-ons goes through one helper file, `AXHelpers.swift`. Each element gets the 0.25 s timeout before it is used, including elements read from other elements. Each read returns one of three answers: value, absent, or unknown. "Unknown" never makes Perch act: the quit add-on does not quit, and Finder cut passes the key through. The quit add-on's test-only restriction is also compiled into the energy probe, where it is always on.
- **REQ-31, volume toggle (T-13):** `AppVolumes.start()` subscribes to `Preferences.shared.$appVolumes`, following the pattern `AddOnCenter.start()` already uses. When the setting is off, Perch resets every app to 100%, stops every tap, clears the saved levels and removes its listeners. Every entry point checks the setting first. Because the subscription lives inside `AppVolumes`, NotchController.swift line 418 stays as it is.
- **REQ-32, "No text found" (T-14):** a small `ObservableObject` holds the message for one file. The Shelf item shows it, and the Shelf menu adds it as a row. Starting a new attempt clears it, and so does a single 4 s timer. Tests pass their own pasteboard, so the user's clipboard is never touched.
- **REQ-33, shortcut conflicts (T-15):** `HotKeys` registers with `kEventHotKeyExclusive`, because the non-exclusive registration it uses today hides conflicts. It records the key combinations that failed and publishes them. A new file maps each add-on to its key combinations. The Settings card works out "Shortcut in use" from that map, so no add-on file needs to change.
- **REQ-34, permission text (T-16):** wording changes to two usage strings in Info.plist.
- **REQ-25, energy probe (T-17):** the script sets `appVolumes` on for the probe. The test tone is made long enough to last the whole measurement window. The script checks `taps == 1` and `testonly` at the start and at the end of a measurement. A state that could not be measured is reported as NOT MEASURED, and the script exits non-zero.

## FILE OWNERSHIP (authoritative)

Every file a fix touches has exactly one owner. A file not in this table is frozen for T-11..T-17, including Preferences.swift, AddOnTests.swift, SettingsIndex.swift and settings-index.py.

| File | Owner | Notes |
|---|---|---|
| Sources/Perch/AddOns/FinderNewFile.swift | **T-11** | T-15 does not touch it (the combo table lives in T-15's new file) |
| Tests/PerchTests/FinderNewFileTests.swift (new) | **T-11** | |
| Sources/Perch/AddOns/AXHelpers.swift (new; the `AX` enum moves here) | **T-12** | |
| Sources/Perch/AddOns/AddOn.swift | **T-12** | only to delete the `AX` enum (moved). `AddOnCenter`, `KeyPoster` and `FrontAppWatch` stay as they are |
| Sources/Perch/AddOns/QuitOnLastWindow.swift | **T-12** | includes the probe-only restriction for REQ-25 |
| Sources/Perch/AddOns/WindowSwitcher.swift | **T-12** | only lines ~169-172 (`focus`) change to AX helper calls |
| Sources/Perch/AddOns/FinderCut.swift | **T-12** | one line: unknown editing state means pass the key through |
| scripts/check-ax-timeouts.sh (new) | **T-12** | the AC-27 script check |
| Tests/PerchTests/AccessibilityTimeoutTests.swift (new) | **T-12** | |
| Sources/Perch/Services/AppVolumes.swift | **T-13** | adds `isListening` |
| Tests/PerchTests/AppVolumeToggleTests.swift (new) | **T-13** | |
| Sources/Perch/Services/TextGrab.swift | **T-14** | adds `TextGrabStatus` |
| Sources/Perch/Views/ExpandedView.swift | **T-14** | only `ShelfItemView` (caption and menu row) |
| Tests/PerchTests/TextGrabFeedbackTests.swift (new) | **T-14** | |
| Sources/Perch/AddOns/EventTaps.swift | **T-15** | `HotKeys` only; `EventTap` stays as it is |
| Sources/Perch/AddOns/ShortcutConflicts.swift (new) | **T-15** | |
| Sources/Perch/Views/AddOnsSettings.swift | **T-15** | |
| Sources/Perch/AddOns/AddOnDiagnostics.swift | **T-15** | **all** test-channel edits: `shortcutConflicts`, `listening` (reads T-13's API), `ocr`/`ocrMessage` (uses T-14's API). This is T-15's last step and waits until T-13 and T-14 are merged |
| Tests/PerchTests/ShortcutConflictTests.swift (new) | **T-15** | |
| Resources/Info.plist | **T-16** | |
| Tests/PerchTests/UsageStringTests.swift (new, optional) | **T-16** | |
| Sources/Perch/NotchController.swift | **T-17** | only the `#if ENERGY_PROBE` section (`handleEnergyProbe` "state": add `testonly`) |
| scripts/energy-check.sh | **T-17** | |

How this settles the overlaps the pm flagged:
- **Preferences.swift (T-13 and T-15):** neither task edits it. `appVolumes` already exists and defaults to on. T-13 subscribes to it from AppVolumes.swift. T-15 needs no new preference.
- **The add-ons code (T-12 and T-17's probe quit restriction):** T-12 owns QuitOnLastWindow.swift and implements the probe restriction there. T-17 only reads `QuitOnLastWindow.onlyBundlePrefix` in the probe state (NotchController.swift) and checks it in the script. T-17 has to wait for T-12 before it can build.
- **AddOnDiagnostics.swift (`listening`, `shortcutConflicts`, OCR message):** T-15 owns it alone. T-13 exposes `AppVolumes.isListening` and T-14 exposes `TextGrabStatus`, both with the exact signatures given below. T-15 writes the diagnostics edit last, after T-13 and T-14 are merged. The board text for T-13 ("add 'listening' test field") means T-13 provides the API and T-15 adds the field.
- **NotchController.swift (T-13 and T-17):** T-13 does not touch it, because `AppVolumes.start()` handles the setting itself. Only T-17 edits it, and only the probe section.
- **FinderNewFile.swift (T-11 and T-15):** T-15 does not touch it, because the conflict for New text file comes from the combo table, failures recorded by `HotKeys`, and a check that Finder is the front app.

## Interfaces / types / data flow

### T-11: FinderNewFile (REQ-28)
- `static func uniqueName(base: String = "untitled", ext: String = "txt", taken: Set<String>) -> String`. The signature does not change, because AddOnTests uses it. Inside, both sides are compared after `folding(options: .caseInsensitive, locale: nil)`, so "Untitled.txt" counts as taking "untitled.txt".
- `static func candidate(_ n: Int, base:ext:) -> String`: n == 1 gives "untitled.txt", n ≥ 2 gives "untitled n.txt".
- `makeFile(in:rename:)`:
  1. `taken` = the folder's listing, or `[]` if it cannot be listed.
  2. Start at the first free n from `uniqueName`.
  3. Loop with a cap of 10 000. Call `beforeCreate?(url)` (test hook), then `open(url.path, O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC, 0o644)`.
  4. On success, `close` and use that name. On `EEXIST`, try n+1. On any other errno, return nil.
  - Never use `FileManager.createFile`, which truncates an existing file.
- The test hook: `#if DEBUG var beforeCreate: ((URL) -> Void)? #endif`.

### T-12: AXHelpers.swift (REQ-29, REQ-30, REQ-10)
```swift
enum AXRead<T> { case value(T), absent, unknown }   // absent = .noValue / .attributeUnsupported
struct AXBackend {                                   // the real one calls AXUIElement*; tests swap it
    var setTimeout: (AXUIElement, Float) -> Void
    var copy: (AXUIElement, String) -> (AXError, AnyObject?)
    var set: (AXUIElement, String, AnyObject) -> AXError
    var perform: (AXUIElement, String) -> AXError
    static let live: AXBackend
}
enum AX {
    static let timeout: Float = 0.25
    static var backend = AXBackend.live          // internal; only AccessibilityTimeoutTests swaps it
    static func adopt(_ el: AXUIElement) -> AXUIElement   // sets the timeout; every element passes here
    static func app(_ pid: pid_t) -> AXUIElement          // adopt(AXUIElementCreateApplication)
    static func read(_ el: AXUIElement, _ attr: String) -> AXRead<AnyObject>
        // .success gives .value, .noValue/.attributeUnsupported give .absent, anything else (incl. .cannotComplete) gives .unknown
    static func element(_ el, _ attr) -> AXRead<AXUIElement>   // the child is adopted before it is returned
    static func elements(_ el, _ attr) -> AXRead<[AXUIElement]> // every child is adopted
    // These keep their current signatures and return values for existing callers; unknown becomes nil or []:
    static func value(_:_:) -> AnyObject?, string(_:_:) -> String?, windows(_ pid:) -> [AXUIElement],
                frame(_:) -> CGRect?, setFrame(_:_:) -> Bool, focusedWindow() -> AXUIElement?
    static func set(_ el, _ attr, _ v: AnyObject) -> Bool ; static func perform(_ el, _ action: String) -> Bool
    // Three-state answers:
    static func documentWindowCount(_ pid: pid_t) -> Int?   // nil = unknown
    static func isEditingText(pid: pid_t) -> Bool?          // nil = unknown
}
```
- `documentWindowCount`:
  - The windows list must come back as `.success`. Any other result means unknown, including `.absent`; this conservative choice is a known risk, listed below.
  - For each window, read the subrole. `.value` or `.absent` counts as a definite answer. `.unknown` on any window makes the whole answer unknown, except `.invalidUIElement`, which means the window is already gone and does not count.
  - The answer is the number of windows for which `QuitOnLastWindow.countsAsWindow` is true.
- `isEditingText`:
  - If the focused element cannot be read, the answer is unknown.
  - If it reads as absent, the answer is false.
  - Otherwise the answer comes from its role, and an unknown role makes the answer unknown.
- **QuitOnLastWindow:**
  - The signature becomes `shouldQuit(bundleID:windowsLeft: Int?, hadWindows:)`, where nil means do not quit. Existing tests that pass `0` still compile.
  - `windowsLeft(_:) -> Int?` uses `AX.documentWindowCount`.
  - Both checks, at 0.5 s and at 1.0 s, need a definite `0`.
  - `quitIfEmpty` checks the probe prefix again before calling `terminate()`.
- **FinderCut:** `editingText: AX.isEditingText(pid:) ?? true`, so an unknown answer passes the key through and REQ-10 is kept.
- **WindowSwitcher.focus:** uses `AX.set` and `AX.perform`. It must not call `AXUIElement*` directly.
- **Probe restriction (REQ-25):**
  - The guard changes from `#if DEBUG` to `#if DEBUG || ENERGY_PROBE`, around `onlyBundlePrefix` and the check in `watch()`.
  - Under `ENERGY_PROBE`:
    - the stored default is `"app.perch.test."`;
    - setting it to nil or "off" is ignored, so the restriction cannot be turned off in the probe;
    - `quitIfEmpty` also refuses any bundle ID without the prefix.
  - Debug behaviour stays as it is: the default is nil, and `testonly:` sets it.
- **scripts/check-ax-timeouts.sh:**
  - It greps `Sources/Perch/AddOns/*.swift` for `AXUIElement(CopyAttributeValue|CopyAttributeValues|SetAttributeValue|PerformAction|CreateApplication|CopyElementAtPosition|CopyParameterizedAttributeValue)`.
  - It exits 1 if any match is outside `AXHelpers.swift`, and 0 otherwise.
  - AXObserver calls are allowed: they register notifications and read nothing.

### T-13: AppVolumes (REQ-31)
- `init(defaults: UserDefaults = .standard)`: internal, so tests can create their own instance. `shared` uses `.standard`. Levels are loaded from `defaults`.
- `func start(enabled: AnyPublisher<Bool, Never> = Preferences.shared.$appVolumes.eraseToAnyPublisher())`:
  - It subscribes once, applying `removeDuplicates` and then `receive(on: main)`.
  - A first value of `false` immediately calls `setEnabled(false)`, so nothing is listened to or tapped.
- `private(set) var enabled = false`.
- `setEnabled(true)` sets `enabled = true` and then calls `refresh()` only if `levels` is non-empty. Because turning it off has already cleared the levels, it starts with every app at 100%.
- `setEnabled(false)` sets `enabled = false` and then calls `resetAll()`. `resetAll()` empties `levels`, removes the defaults key, stops every tap and runs `relisten()`; with no levels, that removes every listener.
- `refresh()`, `setLevel`, `apply`, `relisten` (which adds listeners) and `debugSet` all start with `guard enabled`. Removing listeners is always allowed.
- `var isListening: Bool { systemBlock != nil || processBlock != nil }`: always compiled and read-only.
- Listener blocks check `enabled` before calling `refresh()`. This handles a late callback that arrives after the setting is turned off.

### T-14: TextGrab feedback (REQ-32)
```swift
final class TextGrabStatus: ObservableObject {
    static let shared = TextGrabStatus()
    static let noText = "No text found"
    @Published private(set) var message: String?
    @Published private(set) var url: URL?                         // which file the message belongs to
    func message(for url: URL) -> String?
    func copy(from url: URL, pasteboard: NSPasteboard = .general, clearAfter: TimeInterval = 4,
              done: @escaping (Int) -> Void = { _ in })
}
```
- `copy`:
  - It clears the message at once (a new attempt) and bumps a generation counter.
  - It reads the picture off the main thread with `TextGrab.text(in:)`.
  - Back on the main thread, if there is text, it puts it on the pasteboard passed in.
  - If there is no text, or the file is not a readable picture, it sets the message to `noText` for that URL and schedules one `asyncAfter(clearAfter)` that clears the message only if the generation has not changed.
  - It never runs a repeating timer.
- `TextGrab.copy(from:done:)` stays for compatibility and forwards to `TextGrabStatus.shared`.
- **ExpandedView `ShelfItemView`:**
  - `@ObservedObject private var grab = TextGrabStatus.shared`.
  - While `grab.message(for: item.url)` is set, the name caption is replaced by "No text found" in secondary/orange.
  - The menu adds the row `("No text found", false, {})` right after "Copy Text in Image".
  - The Copy action calls `TextGrabStatus.shared.copy(from:)`.

### T-15: Shortcut conflicts (REQ-33)
- **EventTaps.swift `HotKeys`:**
  - It becomes an `ObservableObject`, with `struct Combo: Hashable { let key: Int; let modifiers: UInt32 }`.
  - `@Published private(set) var failed: Set<Combo>`.
  - `init(registrar: @escaping (Combo, EventHotKeyID) -> (OSStatus, EventHotKeyRef?) = HotKeys.carbon)`: internal, so tests can create an instance with a fake registrar; `shared` uses Carbon.
  - `HotKeys.carbon` calls `RegisterEventHotKey(..., OptionBits(kEventHotKeyExclusive), &ref)`.
  - `register` keeps its signature. A failure inserts the combo into `failed` and returns nil. A success removes the combo from `failed`.
- **ShortcutConflicts.swift:**
  - `extension AddOn { var hotKeyCombos: [HotKeys.Combo] }`:
    - snap: the four arrows and Return with ⌃⌥;
    - newFile: N with ⌃⌥;
    - windowSwitcher: Tab with ⌥, and Tab with ⇧⌥ (not ⌥Esc, which is registered only while the list shows);
    - all other add-ons: no combos.
  - `enum ShortcutConflicts { static func conflicts(failed: Set<HotKeys.Combo>, running: Set<AddOn>, finderInFront: Bool) -> Set<AddOn> }`:
    - an add-on is listed when it is running and at least one of its combos is in `failed`;
    - `.newFile` is listed only when `finderInFront` is true.
- **AddOnsSettings.swift:**
  - `@ObservedObject hotKeys = HotKeys.shared`.
  - Each card is passed `conflict: Bool` and shows "Shortcut in use" (caption, orange) when it is true.
  - While the pane is visible, it re-renders on `NSWorkspace.didActivateApplicationNotification`, using `.onReceive` (there is no timer), so New text file's warning follows Finder coming to the front or leaving it.
  - When an add-on is switched off it is no longer in `running`, so its warning clears.
- **AddOnDiagnostics.swift** (after T-13 and T-14 are merged):
  - New state fields:
    - `shortcutConflicts`: sorted raw values of `ShortcutConflicts.conflicts(...)`;
    - `listening`: `AppVolumes.shared.isListening`;
    - `ocrMessage`: `TextGrabStatus.shared.message ?? ""`.
  - `ocr:<path>` changes to `TextGrabStatus.shared.copy(from:pasteboard: NSPasteboard(name: .init("app.perch.test.ocr")))`. When it finishes, `ocr` is set to that pasteboard's string, or "<none>", and the state is written. The user's clipboard is never written by the test channel.
  - Optional fallback for AC-30: `hotkeyhold:<key>:<mods>:on|off` registers or releases a combo directly through Carbon (exclusive, outside `HotKeys`), standing in for "another process holds it" when QA has no helper app.

### T-16: Info.plist (REQ-34)
- `NSAudioCaptureUsageDescription`: should mention both the visualizer and volume for each app. Suggested: "Perch's visualizer moves to the music you're playing, and Volume for each app sets each app's own level. Audio is processed on this Mac and never recorded."
- `NSAppleEventsUsageDescription`: keep the current text and add: "…and New text file asks Finder which folder is open so it can make the file there."

### T-17: Energy probe (REQ-25, AC-22)
- **NotchController probe "state":** add `"testonly": QuitOnLastWindow.onlyBundlePrefix ?? ""`. The `"taps"` field is already there.
- **energy-check.sh:**
  1. After `defaults export` (the backup) and before `open -n "$PROBE_APP"`, run `defaults write "$DOMAIN" appVolumes -bool true`. The trap's import puts the backup back afterwards.
  2. Make the tone 3 s of silence followed by `SETTLE + SECONDS_PER_STATE + 30` s of tone. The length is computed in bash and passed to the python generator.
  3. For the volume state:
     - before calling `measure`, require `taps == 1` and a non-empty `testonly`;
     - after `measure`, check `taps` again;
     - if either check fails, replace the row with `NOT MEASURED (tap ended)`.
  4. For the add-ons state:
     - require `testonly` to start with `app.perch.test.` before measuring;
     - if the add-ons do not start, record a `NOT MEASURED` row and keep the existing notice.
  5. Report: a state that is not measured makes the script print `INCOMPLETE` and exit 3, which is distinct from OVER (exit 1). Exit 0 needs every state measured and at or under the limit.
- The script stays the only thing that runs the probe. Developers never run it from a worktree, because it quits the user's Perch and rewrites the `com.nishant.perch` defaults domain.

## Edge cases and risks

1. **The baseline is uncommitted.** `git worktree add` would check out 8a15afe, which has none of the W-1 code.
   - Seed each developer worktree from the working tree, without committing, stashing or resetting. For example: `mkdir -p $WT && rsync -a --exclude .git --exclude .build --exclude '*.app' --exclude dist "$REPO/" "$WT/"`. A `git worktree add --detach $WT HEAD` followed by the same rsync over it also works.
   - To merge back, copy only the owned files into the main tree, in wave order, then run `swift build && swift test` in the main tree after each merge.
2. **The live test channel is global.** Two Debug Perch builds would both answer `app.perch.diagnostics`, and the test channel's `keys:` command posts real key presses. Developers in worktrees only run `swift build` and `swift test`. Live checks run only by QA (T-19), on the merged main tree, with one Debug Perch running, while the Mac is idle. Never install to /Applications (`./build.sh --install` is forbidden in worktrees).
3. **Unit tests must not touch the user's session.** Specifically:
   - AX tests use the fake backend, and their suite is `.serialized` because `AX.backend` is a global.
   - HotKeys tests use a fake registrar. Any real-Carbon test must use an unusual combo (for example F19 with ⌃⌥⇧⌘), never ⌃⌥ arrows or ⌥Tab.
   - AppVolumes tests use a separate `UserDefaults(suiteName:)` and fake bundle IDs (`app.perch.test.none`), so no real app is ever tapped. They may register Core Audio property listeners, which is harmless.
   - TextGrab tests use a private `NSPasteboard(name:)`.
   - FinderNewFile tests use a temp folder and restore its permissions in `defer`.
4. **Exclusive hot keys (T-15).**
   - Perch's shortcuts now block other apps from registering the same keys while an add-on is on. That is acceptable, because the add-on is opt-in.
   - Carbon reports a failure only against another exclusive registration or one in the same process. A shortcut taken by another app's event tap or its non-exclusive registration may not be detected. The spec accepts this: "only what Carbon reports".
   - The combo table must stay in step with the `register` calls in WindowSnap, WindowSwitcher and FinderNewFile. A unit test checks that every add-on with `keys != nil`, except finderCut (which uses an event tap), has combos.
5. **Windows list answered as `.noValue`.** If an app answers "no value" for its windows list instead of an empty list, it is never quit. This is conservative and matches REQ-29 ("definitively"). QA notes any app where this happens.
6. **Unknown editing state means pass the key through.** REQ-30 says unknown is never treated as a positive answer, and REQ-10 forbids changing typed text. The only reading that satisfies both: unknown makes Perch take no action, so Finder cut passes ⌘X and ⌘V through. If Finder's Accessibility is hung, file cut does nothing that time, which is the safe failure. This is recorded as the design's reading of the spec, not a change to it.
7. **Volume toggle at launch while off with saved levels:** the levels are cleared (they are not kept for later), which REQ-31's "switching back on starts from 100%" requires.
8. **Late Core Audio callbacks** after the setting is turned off are dropped by `guard enabled`.
9. **New file:** the 10 000-name cap returns nil and does not loop forever. A file in a folder that cannot be listed still gets the first free name through the `EEXIST` retry.
10. **Energy:** T-14 uses one `asyncAfter` per attempt, T-15 an observer only while the pane is visible, and T-13 no new listeners. None of the fixes adds a recurring timer, so REQ-6 still holds.

## Test plan (AC → check)

Builds: `swift build` and `swift test` in each worktree; on main after each merge as well.
- Live checks: QA only, on main, with a Debug build (`./build.sh --debug`, not installed), and only while the Mac is idle. Live key checks post only to the stand-in or test apps, as the `keys:` guard requires.
- The energy check (`scripts/energy-check.sh`) runs only while the Mac is idle and nothing is playing. Nothing pauses, skips or taps the user's media.
- Tests that need a permission (Accessibility or Finder) use `.enabled(if: AXIsProcessTrusted())`, with a comment explaining why.

| AC | Check | Where / who |
|---|---|---|
| AC-1 | `everyAddOnExplainsItself`, `settingsHasAnAddOnsPane`; screenshot of the pane | AddOnTests (existing); T-18 / T-19 |
| AC-2 | test channel `addon:<id>:on/off` then `addons:state` (`running`); relaunch | live, T-19 |
| AC-3 | `welcomeTourOffersAddOnsLast`; manual check that the switch stays in sync | existing; T-19 |
| AC-4 | `running`, `snapKeys`, `quitWatched`, `switcherShowing` stay at zero; `sample` shows no "Perch add-on tap" thread | live, T-19 |
| AC-5 | Accessibility removed or granted: banner, "Waiting…", then running within 5 s; footnote text present | manual, T-19 |
| AC-6 | `python3 scripts/settings-index.py` gives no diff on SettingsIndex.swift; search tests | T-18 / T-19 |
| AC-7 | `renamingKeepsTextCutAndPaste`, `otherShortcutsPassThrough`; live rename check with `keys:` | existing, plus live, T-19 |
| AC-8 | `finderCutTurnsCommandXIntoACut`, `finderPasteMovesOnlyAfterACut`; live `keys:7:c:com.apple.finder` and `finderCutPending` | existing, plus live, T-19 |
| AC-9 | `front` is not Finder, so there is no tap | live, T-19 |
| AC-10 | `aWheelNotchIsTurnedRound`, `smoothScrollingIsLeftAlone`; `scroll:` and `scrollFlipped` | existing, plus live |
| AC-11 | `quitsOnlyAnAppThatJustLostItsLastWindow`, `finderAndMediaPlayersAreLeftAlone`, `onlyDocumentWindowsKeepAnAppOpen`; live `testonly:app.perch.test.` with a stand-in app, then `quitCount` | existing (must still pass after T-12), plus live |
| AC-12 | `snapsFillHalvesWithoutGaps`, `snapsWorkOnASecondScreen`; `snap:<kind>:<pid>`, `lastSnap`, `snapKeys` | existing, plus live |
| AC-13 | `newFilesNeverOverwrite`, `newFileIsMadeEmptyBesideOthers`; `newfile:<tmp>`; live ⌃⌥N in Finder and in another app | existing, plus live |
| AC-14 | `switcherListsTheStackFirstThenTheRest`, `switcherSelectionWraps`; `switcher:show`; ⌥Tab, release and ⌥Esc with `hold:` | existing, plus live |
| AC-15..16 | Controls button shown or hidden with the toggle; menu rows / "No app is playing sound right now" (`mixer:render`) | manual, T-19 |
| AC-17 | `levelScalesInterleavedSound`, `levelWorksAcrossLayouts`, `zeroIsSilence`, `helpersBelongToTheirApp`; `mixer:<standin pid>:0.5` and `taps` in/out | existing, plus live with a stand-in tone only |
| AC-18 | `listening` false with no levels, true with a level; `taps` 0 for an app that isn't playing; output-device change | live (field added by T-15), T-19 |
| AC-19 | `mixer:reset` gives `taps` 0 and `volumeLevels` empty | live |
| AC-20 | `offeredForPicturesOnly`; manual Shelf menu check | existing, plus manual |
| AC-21 | `readsTextOnThisMac`, `aBlankPictureHasNoText`; `ocr:<path>` | existing, plus live |
| AC-22 | `scripts/energy-check.sh` on an idle Mac, with Accessibility granted to Perch-Energy: both new states ≤ 1.0%, no "Mac in use" or "media playing" notes, exit 0; the output shows `testonly` = `app.perch.test.` and `taps` 1 at the start and end | T-17 implements it; the lead or QA runs it once |
| AC-23 | `swift test` with 0 failures | everyone; T-19 final |
| AC-24 | `swift build -c release`, then `nm` on the binary contains no `AddOnDiagnostics`; a debug command has no effect | T-19 |
| AC-25 | `newFileNameCheckIgnoresCase`, `newFileCreationIsExclusive` (the `beforeCreate` hook writes the chosen name first; the file is untouched and the next name is used), `newFileSurvivesUnlistableFolder` (chmod 0o300; the existing file's bytes are unchanged) | FinderNewFileTests.swift (T-11) |
| AC-26 | `accessibilityErrorMeansDontQuit` (the fake backend returns `.failure` for the windows list), `accessibilityTimeoutMeansDontQuit` (`.cannotComplete`); also a definite empty list twice gives `shouldQuit` true; live stand-in with `quitCount` | AccessibilityTimeoutTests.swift (T-12), live T-19 |
| AC-27 | `scripts/check-ax-timeouts.sh` exits 0. `childElementCallsTimeOut`: the fake backend copies the real Accessibility timing, waiting min(the element's timeout, or 6 s if none was set) before returning `.cannotComplete`. Reading a child element's subrole must return `.unknown` in under 0.5 s, which proves the child was adopted. Also `unknownEditingStatePassesKeysThrough`. Live: SIGSTOP a stand-in app; ⌘X in Finder still responds in under 0.5 s | T-12; live T-19 |
| AC-28 | `turningVolumeOffResetsEverything` (own defaults with a saved level for `app.perch.test.none`, subject true then false: `levels` empty, key removed, `isListening` false, no taps), `startWithVolumeOffDoesNothing` (subject false at start with saved levels: `isListening` false, levels cleared). Live: toggle off within 1 s gives `taps` 0, `listening` false, the stand-in back at full level; relaunch while off | AppVolumeToggleTests.swift (T-13), live T-19 |
| AC-29 | `blankPictureReportsNoText`, `unreadableFileReportsNoText` (a text file named .png), `noTextMessageSurvivesMenuClosing` (the message is held on the status object with no view; it clears on the next attempt and after `clearAfter: 0.2`); the private pasteboard's change count is unchanged in every case. Live: `ocr:<path>` gives `ocrMessage` | TextGrabFeedbackTests.swift (T-14), live T-19 |
| AC-30 | `failedRegistrationIsReported` (the fake registrar returns `eventHotKeyExistsErr`, so the combo is in `failed` and `conflicts` lists the add-on; turning it off removes it from `running`, so it is no longer listed), `newFileShortcutOnlyKnownInFinder`, `everyShortcutAddOnHasCombos`. Live: a helper process (or `hotkeyhold:`) holds ⌃⌥←, snap is switched on, and `shortcutConflicts` contains `snapWindows`; after switching it off the field is empty | ShortcutConflictTests.swift (T-15), live T-19 |
| AC-31 | `plutil -extract NSAudioCaptureUsageDescription raw Resources/Info.plist` matches /volume for each app/i; NSAppleEventsUsageDescription contains "Finder"; optional unit test reading the plist through `#filePath` | T-16 / T-19 |

## Parallel slices and waves

**Wave 1** (start together; every file belongs to one task):
- T-11: FinderNewFile.swift and FinderNewFileTests.swift
- T-12: AXHelpers.swift (new), AddOn.swift, QuitOnLastWindow.swift, WindowSwitcher.swift, FinderCut.swift, scripts/check-ax-timeouts.sh, AccessibilityTimeoutTests.swift
- T-13: AppVolumes.swift and AppVolumeToggleTests.swift
- T-14: TextGrab.swift, ExpandedView.swift (ShelfItemView only), TextGrabFeedbackTests.swift
- T-15 (part 1): EventTaps.swift, ShortcutConflicts.swift (new), AddOnsSettings.swift, ShortcutConflictTests.swift
- T-16: Info.plist (and optionally UsageStringTests.swift)
- T-17 (part 1): energy-check.sh edits; it can write the NotchController probe-state line but cannot build it yet
- T-18: verify only, reading files; it edits nothing.

**Merge order on main:** T-16, T-11, T-14, T-13, T-12, then T-15 part 1. Any order works, because the files do not overlap. Run `swift build && swift test` after each merge.

**Wave 2:**
- T-15 part 2: AddOnDiagnostics.swift. It needs T-13's `isListening` and T-14's `TextGrabStatus` merged.
- T-17 part 2: NotchController.swift probe `testonly`, then `./build.sh --energy` to check the build compiles. It needs T-12 (the probe restriction) and T-13 (the volume setting honoured) merged. The full energy run happens on main, on an idle Mac, by the lead or QA (AC-22).

**Then:** T-19 QA (all ACs, live checks only while the Mac is idle), T-20 review, T-21 release.
