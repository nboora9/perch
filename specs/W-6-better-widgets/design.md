# Better widgets: design (W-6, first slice)

Spec: `spec.md` (approved, revised version ae33a736b9a9348a with REQ-18, REQ-19, AC-13, AC-14). Decisions: `decisions.md` (Focus, Meeting mode, Clipboard tile, Today day timeline; Do Not Disturb through the user's own Shortcut; all free; the timeline replaces "+N more today"; no Weather).
This design depends on nothing from the competitor research task (T-61). If that research changes the spec, the change goes through the pm and this design is revised after it.

## Approach

Build on what Perch already has. Do not add a second widget system.

- **On/off.** Each new widget becomes a `Feature` (Settings > Features card: name, summary, cost line, switch). Focus, Meeting mode and Clipboard are new features. The timeline is part of the existing Today feature. When a feature is off, its tiles show as "Off" chips in the picker (existing behaviour), and its service has no timers, observers or listeners.
- **Widgets.** Three new `Tile` cases (`.focus`, `.meeting`, `.clipboard`) use the existing picker, canvas and resize path. They lay out for small, medium and large through `TileFit` (the same way SystemTile does) and are listed in `TileView.adapts`.
- **On the island.** Focus uses the existing Pomodoro Live Activity. Meeting mode adds a `.call` Live Activity kind. `ActivityCenter` gets two generic hooks so that no widget task needs to edit it: activities supplied by other services ("providers"), and a stream of Pomodoro events.
- **Privacy while sharing.** This follows the existing behaviour: the whole island steps aside while the screen is shared or recorded, or while full-screen quiet mode applies (`QuietWatch`/`IslandState.quiet`). One addition: if the user calls the island back while sharing (`summoned`), personal content inside the new widgets is replaced with "Hidden while you share your screen". This applies to clipboard text, calendar titles and the timeline, and to the call's title and mic state.
- **Permissions.** Only one new permission is possible, the microphone, and only for the opt-in "talking while muted". A shared `PermissionAsk` component shows Perch's own plain reason first, then calls the system request, and handles denial by keeping the widget in reduced form. Nothing asks for permission at launch.
- **Options.** The few new settings live in a new `WidgetOptions` store (UserDefaults, same keys style as Preferences). This keeps `Preferences.swift`, which W-1 and W-5 are both changing, untouched by this work.

### API availability (deployment target macOS 14, `Package.swift`)

| Need | API | Availability | Plan |
|---|---|---|---|
| Mic in use, event-driven | `kAudioDevicePropertyDeviceIsRunningSomewhere` + property listener on the default input device | all supported macOS | listener, no polling |
| Which app uses the mic | `kAudioHardwarePropertyProcessObjectList`, `kAudioProcessPropertyIsRunningInput`, `kAudioProcessPropertyBundleID`, `kAudioProcessPropertyPID` | process objects exist at runtime from macOS 14.2 (constants carry no annotation in the SDK; Process taps in `AudioHardwareTapping.h` are marked `macos(14.2)`) | gate with `#available(macOS 14.2, *)`; below 14.2 Meeting mode is shown as "Needs macOS 14.2 or later" and cannot be switched on |
| Mic mute state and change | `kAudioDevicePropertyMute` (input scope) + listener; existing `AudioDevices.micMuted / setMicMuted` | all | reuse |
| Talking while muted | `AVAudioInputNode.setMutedSpeechActivityEventListener` (macOS 14.0) or HAL `kAudioDevicePropertyVoiceActivityDetectionEnable/State` (SDK note: "works when a process mute is used, but not with hardware mute") | 14.0 | **spike first**, see Risks 1 |
| Mic permission | `AVCaptureDevice.authorizationStatus/requestAccess(for: .audio)`; `NSMicrophoneUsageDescription` already in Info.plist (voice) | all | wording extended |
| Leave a call | posting the app's own leave shortcut (`KeyPoster`, needs Accessibility, which Perch already asks for in its tour/settings) | all | only when Accessibility is already allowed and the app is in a verified table; otherwise "Go to call" (activate the app) |
| Do Not Disturb | `/usr/bin/shortcuts run "<name>"` (pattern already used in DeviceBatteries/FeedbackService); current Focus read by existing `FocusService` (Assertions.json) | macOS 12+ | no new permission |
| Clipboard | `NSPasteboard.changeCount` (existing 0.5 s check while clipboard history is on) | all | reuse |
| Calendar | EventKit `requestFullAccessToEvents` (existing, already asked by CalendarService) | 14 | reuse; no new prompt |

## Files to change

Paths are under `Sources/Perch/` unless they start with `Tests/`, `scripts/` or `Resources/`. "New" means the file does not exist yet.

### Shared plumbing, T-44 (part 1 can start now; part 2 waits, see Sequencing)

Part 1:
- `Features.swift`: add `.focus`, `.meetingMode`, `.clipboard` with title, summary, cost, symbol and tint. Add `var tiles: [Tile]` (page tile plus widget tiles) and generalise `owning(_:)` to use it. Add `var isSupported: Bool` (Meeting mode needs 14.2), so `isOn` is false when unsupported. Bridge `.clipboard` to the existing `clipboardHistory` preference in `isOn/setOn`, so there is one switch, kept in sync with Settings > Shelf. `canAlert` stays false for all three. (REQ-1, REQ-2)
- `Layout.swift`: `Tile` cases `.focus`, `.meeting`, `.clipboard`; `builtIns`; tokens `"focus"`, `"meeting"`, `"clipboard"`; widths 230, 300, 300 (height 132). (REQ-1, REQ-3)
- `Views/CanvasView.swift`: `tileName` ("Focus", "Meeting mode", "Clipboard"), `tileSymbol`, picker groups (Focus and Meeting mode under "Time", Clipboard under "Files"). (REQ-1)
- `Views/TileViews.swift`: switch cases that point to a temporary `WidgetPending` view (part 2 replaces it); add the three tiles to `adapts`. (REQ-3)
- `Services/ActivityCenter.swift`: (REQ-6, REQ-7, REQ-9)
  - Add `Kind.call`: title "Calls", symbol `phone.fill`, priority 90 (above timer, below recording). Write `allCases` by hand so that it excludes `.call`. This keeps the Settings > Live list and the Preferences default unchanged; calls are governed by Meeting mode. `top` and `others` let `.call` through without checking `liveActivityKinds`.
  - `LiveActivity` gains `actions: [LiveAction]` (id, title, symbol, destructive, perform). Equality uses ids only. It also gains `personal: Bool`.
  - Providers: `register(provider id: String, _ make: @escaping () -> LiveActivity?)`, `unregister(provider:)`, `providersChanged()`. `refresh()` appends what the providers return, and `schedule()` treats a provider activity as busy (1 s tick).
  - `pomodoroEvents: PassthroughSubject<PomodoroEvent, Never>` with `focusStarted(round)`, `focusCompleted(round, minutes)`, `stopped(duringFocus: Bool)`. Sent from `startPomodoro`, `advancePomodoro`, `stopPomodoro`.
- `Views/ActivityViews.swift`: `ActivityDetailView` draws `activity.actions` as pills for any kind that has them. If `activity.personal && state.quiet == .sharing`, the compact and detail views replace title, detail and value with the shield text. (REQ-6, REQ-9)
- New `Widgets/WidgetSupport.swift`: (REQ-2, REQ-5, REQ-6, REQ-15)
  - `PersonalShield`: a view modifier `.personal()` plus a pure `static func hides(_ quiet: IslandState.Quiet?) -> Bool` (true only for `.sharing`). Redacted state: a lock glyph and "Hidden while you share your screen". It uses a solid fill when Reduce Transparency is on.
  - `PermissionGate`: a pure state machine (`notAsked`, `explaining`, `granted`, `denied`) with an injectable `requester` and `status` closure. `PermissionAsk` is the view for it: one plain reason, a Continue button that triggers the system prompt, and Not Now. When denied: one line plus "Open Privacy Settings".
  - `Preferences.featureIsOn(_:) -> AnyPublisher<Bool, Never>`: a publisher built from `$featuresOff` (and `$clipboardHistory` for clipboard). Services use it to start and stop themselves.
  - `protocol WidgetService { var isRunning: Bool { get } }`, used by tests and probe state.
- New `Widgets/WidgetOptions.swift`: `ObservableObject` singleton on `UserDefaults.standard`. Keys: `focusUsesDoNotDisturb` (false), `focusShortcutOn` ("Perch Do Not Disturb On"), `focusShortcutOff` ("Perch Do Not Disturb Off"), `talkingWhileMuted` (false), `clipboardExcludedApps` ([]). (REQ-8, REQ-10, REQ-18)
- New `Tests/PerchTests/WidgetPlumbingTests.swift`.

Part 2 (after the W-1 release commit and after T-45, T-46 and T-47 are merged):
- `NotchController.swift`, three small edits:
  - In `startServices`, start `FocusController.shared`, `CallWatch.shared` (and give it `calendar.today` as its upcoming-events source) and `ClipboardStore.shared` (already started).
  - At terminate, `FocusController.shared.cleanUp()`.
  - One line in the DEBUG handler, `if WidgetTestHooks.handle(command) { return }`, and one line in the ENERGY_PROBE handler (`default: WidgetTestHooks.probe(parts)`), plus merging `WidgetTestHooks.state()` into the probe's state dictionary. (REQ-2, REQ-4, REQ-8)
- `Views/TileViews.swift`: map the tiles to `FocusTile`, `MeetingTile`, `ClipboardTile`. Delete `WidgetPending`.
- `Views/FeaturesSettings.swift`: in `FeatureCard`, show the "Needs macOS 14.2 or later" line and disable the switch when unsupported. Below the card for each new feature, add an options row:
  - Focus: a "Turn on Do Not Disturb during a block" toggle, the shortcut names, and an "Add the Shortcuts…" button.
  - Meeting mode: a "Tell me when I talk while muted" toggle, which goes through `PermissionAsk`.
  - Clipboard: "How many copies to keep" links to Settings > Shelf.

  This file is already indexed by `scripts/settings-index.py`. (REQ-1, REQ-5, REQ-8, REQ-10)
- New `Widgets/WidgetTestHooks.swift` (`#if DEBUG || ENERGY_PROBE` only, never in release):
  - Commands:
    - `feature:<id>:on|off`
    - `focus:start|stop|complete`
    - `call:fake:on|off` (injects a call from the test bundle id `app.perch.test.call`; no real audio)
    - `clip:pin:<text>`
    - `widgets:page` (adds a page with focus+meeting+clipboard)
  - State keys:
    - `features` (on list)
    - `widgetWork` (names of W-6 services with `isRunning == true`)
    - `focusRunning`, `callActive`, `pinned` (count)

### Focus, T-45 (REQ-7, REQ-8)
- New `Widgets/FocusController.swift`:
  - `FocusLog` stores completion times in UserDefaults `focusLog`, pruned to 14 days. `count(on:calendar:)` and `minutes(on:)` are pure.
  - `FocusController` subscribes to `ActivityCenter.pomodoroEvents` only while the Focus feature is on. It records completed focus phases and drives Do Not Disturb through a `ShortcutRunner` protocol (real one: `/usr/bin/shortcuts list/run` on a background queue; tests: a fake).
  - It persists `dndTurnedOnByPerch`. `start()`, `pause()`, `stop()` forward to `ActivityCenter`.
- New `Widgets/FocusTile.swift`, by size:
  - Small: ring + time left + Start/Pause.
  - Medium: ring, time left, Start/Pause/Stop, "Today: 3 blocks · 75 min".
  - Large: adds today's blocks as a row of dots and the Do Not Disturb state line.
  - Idle state: "Start 25 min focus".
  - `TimelineView` runs only while the tile is visible.
- `Services/DeviceService.swift`, `FocusService` section only: `static func current() -> String?` and `static var isReadable: Bool` (file readable), wrapping the existing private reader.
- New `Tests/PerchTests/FocusTests.swift`.

### Meeting mode, T-46 (REQ-9, REQ-10)
- New `Widgets/CallWatch.swift`:
  - While the feature is on and the OS is supported: listeners on the default input device's `DeviceIsRunningSomewhere` and `Mute`, the system's default-input-device change and `ProcessObjectList`, plus `IsRunningInput` on process objects that belong to a known call app or browser. Nothing polls.
  - `CallDetector.detect(processes:runningApps:meetingNow:ownBundle:) -> CallApp?` is pure.
    - Known apps (table): Zoom, Teams (new and classic), Webex, FaceTime, Slack, Discord, Skype, Whereby, Around.
    - Browsers (Safari, Chrome, Arc, Edge, Firefox, Brave) count only while a calendar event with a call link is in progress (from 10 min before its start to its end).
    - Perch's own bundle never counts.
  - Registers a `.call` provider with `ActivityCenter`:
    - title = app name;
    - value = elapsed time;
    - detail = "Mic on" / "Muted", and "Next: <title> in 4 min" when an event starts within 10 min;
    - `personal = true`;
    - actions = Mute/Unmute (`AudioDevices.setMicMuted`), then Leave if the app is in the verified leave-shortcut table and `AXIsProcessTrusted()`, otherwise "Go to call".
  - When the call ends, it unregisters and the island goes back to what it was showing.
- New `Widgets/TalkingWhileMuted.swift`: runs only when `WidgetOptions.talkingWhileMuted` is on, the microphone is authorised, a call is active and the mic is muted. It uses whichever mechanism the spike proves (see Risks 1). It never stores or sends audio, and with the option off nothing here is constructed.
- New `Widgets/MeetingTile.swift`, by size:
  - Small: "No call" or app + elapsed + mic button.
  - Medium: adds Mute, Leave/Go to call, and the next meeting with Join.
  - Large: adds the next 3 meetings with Join and the talking-while-muted line.
  - Uses `.personal()`.
- `Services/AudioDevices.swift`: make `defaultDevice(_:)` internal (visibility only).
- New `Tests/PerchTests/MeetingModeTests.swift`.

### Clipboard tile, T-47 (REQ-11, REQ-12)
- `Services/ClipboardStore.swift`:
  - `Clip` gains `pinned`.
  - New `@Published pinned: [Clip]`, kept out of `clipboardLimit`.
  - `pin/unpin`.
  - Pinned clips persist in `~/Library/Application Support/Perch/Pinned/`: `pins.json` (text, file paths) plus one PNG per image, files mode 0600. Unpinned clips stay in memory only, as today.
  - `init(directory:)` for tests.
  - `static func matching(_ clips:, query:)`: case- and diacritic-insensitive, on text and file names.
  - `copy(_:to pasteboard: NSPasteboard = .general)` never posts a key and never pastes.
  - `isWatching` for `WidgetService`.
  - `clear()` keeps pins; new `clearPins()`.
  - Capture filters are unchanged (concealed, transient, password apps, password shape).
- New `Widgets/ClipboardTile.swift`, by size:
  - Small: the newest 2 clips.
  - Medium: search field + 4 rows.
  - Large: search + pinned section + 8 rows.
  - Click copies it back and shows "Copied".
  - Pin and forget buttons have labels.
  - Uses `.personal()`.
- New `Tests/PerchTests/ClipboardTileTests.swift`.

### Clipboard: leave apps out, and filter by type, T-64 (REQ-18, REQ-19; REQ-11 still holds)
T-64 works in T-47's files (`ClipboardStore.swift`, `ClipboardTile.swift`). It starts only after T-47 is merged, so the two never hold a file at the same time.

**Where the exclusion list is stored.**
- `WidgetOptions.clipboardExcludedApps: [String]`: bundle IDs in UserDefaults key `clipboardExcludedApps`, default empty. T-44 adds the key in part 1, so T-64 needs no Preferences edit.
- It is a list of app identifiers only. No clip content is stored.

**How copies are kept out.**
- `Clip` gains `sourceApp: String?`, the bundle ID of the frontmost app at capture.
- `capture(_:frontApp:excluded:)` checks in this order:
  1. Private pasteboard types (concealed, transient).
  2. Password apps.
  3. The excluded list.
  4. Password shape.

  Steps 1 and 2 come first and cannot be switched off, so a concealed item is never recorded whatever the list says (REQ-11).
- Removing an app from the list only changes the check for later copies. Nothing already recorded is touched, and nothing earlier is restored.

**What happens to clips already recorded.**
- Adding an app has two choices beside the control, in plain words: "Copies already in history stay until you clear them" (default), and an "Also remove its existing copies" button.
- That button calls `ClipboardStore.removeClips(from: bundleID)`. It removes recent clips from that app. It does not remove pins, because pins were chosen on purpose; the sentence says so.

**The control.**
- New `Widgets/ClipboardExclusions.swift`, owned by T-64: a list of apps with Add (an app picker from running apps plus "Choose…" for `/Applications`), Remove, and "Remove all".
- It is shown in Settings > Features, in the Clipboard options row. T-44 part 2 embeds it with one line in `FeaturesSettings.swift`. It is never in the Layout pane, per the Starter packs design.
- The tile's clip menu also offers "Don't record copies from <App>", which adds the app with the default choice.

**How the type is detected.** `Clip.kind` is computed from the content, with no new stored data:
- `.image`: image content.
- `.link`: text whose trimmed form is a single URL. Use `NSDataDetector` with the match covering the whole string, scheme http, https or mailto, or a `www.` host. Text from a pasteboard that also carries `public.url` counts too.
- `.text`: any other text.
- `.files`: file copies. These show under All only.

**The filter.**
- `enum ClipFilter { all, text, links, images }`, plus a pure `static func filtered(_ clips:, filter:, query:) -> [Clip]` that applies the type filter and search together.
- The tile shows a segmented control in medium and large sizes. In small size it is a menu.
- When nothing matches, the tile shows one line: "Nothing here" plus what was asked, for example "No links match "invoice"". The choice is kept in memory for the session.
- New `Tests/PerchTests/ClipboardFilterTests.swift`, owned by T-64.

### Today day timeline, T-48 (REQ-13)
- `Services/CalendarService.swift`: new `@Published today: [Item]` holds all of today's timed events from the start of the day, capped at 40. It is filled in `reload()` from one extra predicate. `events` stays as it is, so the other widgets don't change.
- New `Widgets/DayTimeline.swift`:
  - `DayTimelineModel.build(events:now:calendar:joinAllowed:)` is pure and returns:
    - a window: from the earlier of the first start and now, to the later of the last end and now, rounded to hours, at least 4 h;
    - blocks: x0/x1 as 0...1, a lane (0 or 1 for overlaps; a third overlap is drawn in lane 1 and listed in the block's accessibility text), and `hasJoin`;
    - free gaps of 15 min or more;
    - `nowX`;
    - the largest gap's text ("Free 2:00–4:00").
  - `DayTimelineStrip` view: one 14 pt strip of tappable blocks, a now marker and gap hatching. Each block is a button with a label like "Design review, 2:00 to 3:00 PM, has a call link".
- `Views/TodayPage.swift`:
  - Replace the "+N more today" line with the strip at the bottom of the next card.
  - Tapping a block selects it, and the card shows that event with Join when it has a link. Tapping again or "Next" goes back.
  - Without calendar access, one line, "Allow Calendars to see your day", becomes a button that opens Privacy & Security > Calendars.
  - Wrap the card in `.personal()`.
  - No new timer; it uses the page's existing `TimelineView(.everyMinute)`.
- New `Tests/PerchTests/DayTimelineTests.swift`.

### Energy guard, T-62 (REQ-4, REQ-16)
- `scripts/energy-check.sh` only. New states, using the T-44 probe hooks:
  1. "New widgets off, resting": `feature:focus|meetingMode|clipboard:off`. Also check that `widgetWork` is empty, else NOT MEASURED "something still running while off".
  2. "Focus on, resting (no block)".
  3. "Focus block running, island closed" (`focus:start`; `focus:stop` after).
  4. "Meeting mode on, no call".
  5. "Meeting mode, call in progress, island closed" (`call:fake:on`, then off).
  6. "Clipboard on, resting" (`clip:pin:energy` so the pins file is loaded).
  7. "Every new widget on, resting" (all on together).
  8. `widgets:page` before the page loop, so the existing per-page loop also measures a page holding the three tiles. The Today page with the timeline is already measured by that loop.
- Talking while muted is not measured unattended (it needs a microphone grant and speech). The script prints a note and does not count it as NOT MEASURED. QA measures it by hand.
- Exit codes and limit are unchanged.

### Wording and claims, T-63 (REQ-14, REQ-17, REQ-15 wording)
- `Views/SettingsView.swift`:
  - Privacy pane rows: "Clipboard copies" now says pinned copies are kept on this Mac until unpinned, with a "Clear Pins…" button. New row "Focus blocks: when each finished, last 14 days".
  - Text only, plus the one button.
- `Views/SettingsHelp.swift`: tips for the new rows.
- `Views/SettingsKeywords.swift`: add these words to the `.features` keywords: "focus pomodoro do not disturb meeting call mute leave clipboard pin search timeline".
- `Views/SettingsIndex.swift`: regenerate with `python3 scripts/settings-index.py`. The script itself is unchanged.
- `Resources/Info.plist`: extend `NSMicrophoneUsageDescription` to cover "notice you talking while muted in a call, if you turn that on; audio is never recorded or kept".
- Wording pass, strings only, after T-44..T-48 are merged: the new widgets' user-visible strings in the W-6 files. Check that no rival comparison appears anywhere (see AC-11 test).
- Record in the board note that REQ-14 is unused in this slice.

## Interfaces / types / data flow

```swift
// Features.swift (T-44)
enum Feature { ...; case focus, meetingMode, clipboard }
extension Feature { var tiles: [Tile]; var isSupported: Bool }

// ActivityCenter.swift (T-44)
struct LiveAction: Identifiable { let id: String; let title: String; let symbol: String; var destructive = false; let perform: () -> Void }
extension LiveActivity { var actions: [LiveAction]; var personal: Bool }       // stored, default [] / false
enum PomodoroEvent: Equatable { case focusStarted(round: Int), focusCompleted(round: Int, minutes: Int), stopped(duringFocus: Bool) }
final class ActivityCenter {
  let pomodoroEvents: PassthroughSubject<PomodoroEvent, Never>
  func register(provider id: String, _ make: @escaping () -> LiveActivity?)
  func unregister(provider id: String)
  func providersChanged()
}

// WidgetSupport.swift (T-44)
protocol WidgetService: AnyObject { var isRunning: Bool { get } }
enum PersonalShield { static func hides(_ quiet: IslandState.Quiet?) -> Bool }
struct PermissionGate { enum State { case notAsked, explaining, granted, denied }
  init(status: @escaping () -> Bool?, requester: @escaping (@escaping (Bool) -> Void) -> Void) }

// FocusController.swift (T-45)
protocol ShortcutRunner { func exists(_ name: String) -> Bool; func run(_ name: String) -> Bool }
struct FocusLog { static func count(_ log: [Date], on day: Date, calendar: Calendar) -> Int }

// CallWatch.swift (T-46)
struct AudioProcess { let bundleID: String?; let pid: pid_t; let runningInput: Bool }
enum CallDetector { static func detect(_ procs: [AudioProcess], runningApps: [String], meetingNow: Bool, ownBundle: String) -> CallApp? }

// DayTimeline.swift (T-48)
struct DayTimelineModel { let window: DateInterval; let blocks: [Block]; let gaps: [DateInterval]; let nowX: Double?
  static func build(events: [CalendarService.Item], now: Date, calendar: Calendar, joinAllowed: Bool) -> DayTimelineModel? }
```

Data flow:
- **Focus.** A tile button, the timer menu or the Live Activity pills call `ActivityCenter`. It emits `pomodoroEvents`, and `FocusController` reacts:
  - `focusStarted`: if Do Not Disturb is chosen and no Focus is on (`FocusService.current() == nil`), run the On Shortcut and set `dndTurnedOnByPerch`.
  - `focusCompleted`: log the block. The existing `onFinish` notice already shows "Focus done · 5 min break". If `dndTurnedOnByPerch`, run Off and clear it.
  - `stopped`: if `dndTurnedOnByPerch`, run Off.
  - At launch or terminate, if `dndTurnedOnByPerch` is set and no block is running, run Off.
- **Meeting mode.** A Core Audio listener fires, then `CallWatch.reevaluate()` reads the process list and calls `CallDetector`. When the result changes, it registers or unregisters the `.call` provider and calls `providersChanged()`. The island takes over through the existing `takeover(prefs:)`. A mute listener calls `providersChanged()`.
- **Clipboard.** Unchanged watcher → `remember`. The tile reads `clips + pinned`. `pin` moves a clip into `pinned` and writes `pins.json`.
- **Timeline.** `CalendarService.reload()` (existing 120 s timer plus `EKEventStoreChanged`) fills `today`. `TodayTile`'s minute timeline calls `DayTimelineModel.build`, which feeds the strip.

## Edge cases and risks

1. **Talking while muted may not be possible with the mute Perch uses.** `AudioDevices.setMicMuted` sets the device mute (or input volume to 0). The SDK says voice activity detection "works when a process mute is used, but not with hardware mute", and a device mute gives every app zeroed input. T-46 starts with a spike of at most half a day, on the built-in mic and on AirPods: does either `setMutedSpeechActivityEventListener` or HAL VAD report speech while `kAudioDevicePropertyMute` is set?
   - If yes, build it.
   - If no, T-46 ships everything else (REQ-9, plus the off-by-default switch and the no-permission guarantee of REQ-10), hides the switch, and the lead takes the question to the pm as a spec change.

   Do not improvise another mute method. Voice processing can also duck other audio, so set `voiceProcessingOtherAudioDuckingConfiguration` to minimum, and run it only while muted in a call.
2. **The Leave shortcuts per call app are not verified.** The table lists only apps the developer has checked by hand. Leave needs Accessibility (an existing permission, never newly asked here). The key is posted only if the call app is frontmost after activation; otherwise Perch only activates it ("Go to call").
3. **Do Not Disturb "only if Perch turned it on" depends on `FocusService` reading `~/Library/DoNotDisturb/DB/Assertions.json`.** If `FocusService.isReadable` is false, Perch never turns Do Not Disturb off by itself. At the end of a block it shows the notice with a "Turn Off Do Not Disturb" pill instead. This is the reduced form, and it keeps REQ-8 true. The "Add the Shortcuts…" generator builds signed shortcuts like `DeviceBatteries` does, but the Set Focus action's identifiers are not verified. If generation fails, the row shows two-line manual instructions. If a shortcut is missing when a block starts, the block still runs and the notice says "Do Not Disturb shortcut not found".
4. **macOS 14.0 and 14.1** lack process objects, so Meeting mode shows "Needs macOS 14.2 or later" (spec: hide cleanly).
5. **Browser calls** (Meet in a tab) count only while a calendar call is in progress. Ad-hoc browser calls are missed. That is better than treating dictation in a browser as a call.
6. **Default on.** New features follow the existing rule (on unless switched off). For people upgrading, this means Meeting mode starts surfacing call controls without being asked. If the pm or user prefers it off by default, add `meetingMode` to `featuresOff` once on upgrade (a one-line migration in WidgetOptions). Flagged, not decided here.
7. **Privacy promise.** Settings > Privacy says copies are "in memory only". Pinning changes that for pinned items, so T-63 must change the wording in the same release. Pinned images are stored as files on this Mac.
8. **Sharing detection only works when "Quiet while sharing" is on**, the same as for existing personal widgets. If the user switched it off, nothing is hidden (spec: "in the same way").
9. **User choices can hide the island countdown.** If the user turned off Live Activities taking over the island, or the Pomodoro kind, the Focus time does not show on the closed island. It still shows on the Focus tile and when the island opens. This is a user choice and is respected.
10. **Today page height is fixed at 176.** The strip must fit inside the next card without pushing the batteries row. If the page is resized shorter than 176, the strip drops its labels and becomes a 6 pt bar. Verify visually at every size.
11. **Overlapping events** use two lanes. A third overlapping event is drawn in lane 1 and spoken in the accessibility label. All-day events are left out (as today).
12. **Midnight.** A block that finishes after midnight counts for the new day. The count is computed from the log on every read, so it is zero after midnight without any timer.
13. **Feature off while running.** Switching Focus off stops listening to Pomodoro events. A running Pomodoro keeps going as an ordinary timer, because it existed before this work. If Perch had turned Do Not Disturb on, it runs Off first. Switching Meeting mode off during a call removes the call activity and all listeners at once.
14. **Shared-file contention with W-1 and W-5**: see Sequencing.

## Test plan (every AC)

| AC | How | Where |
|---|---|---|
| AC-1 | Unit tests for each of Focus, Meeting mode and Clipboard: switch the feature off, then check `isRunning == false` (`FocusController` not subscribed, `CallWatch` has zero listeners, `ClipboardStore.isWatching` false). Switch it on: running. The picker palette contains each tile; `Feature` has a non-empty title, summary and cost; `Feature.owning(.tile(.focus)) == .focus` etc.; with the feature off the item is unavailable (`isAvailable == false`). Energy state "New widgets off" requires `widgetWork` to be empty. | `WidgetPlumbingTests.swift` (T-44), per-widget tests (T-45/46/47), `energy-check.sh` (T-62) |
| AC-2 | Visual, through the DEBUG test channel: `addpage:focus,meeting,clipboard`, `tilesize:` to small (150x110), medium (natural) and large (natural width x 200), `pref:theme=light` and `dark`, `snapshot`. Check the PNGs for clipping and overlap. Today page snapshots at its sizes with 0, 3 and 8 events. VoiceOver walk with Accessibility Inspector: every button reads its label. Reduce Motion and Reduce Transparency on: no ring animation, solid fills. | QA T-49 (manual/visual) |
| AC-3 | `scripts/energy-check.sh` new states 1-8 each at or under 1.0%; exit 0, nothing NOT MEASURED; "Every new widget on" included. Run only on an idle, silent Mac. | T-62 builds, QA T-49 runs |
| AC-4 | Unit: on startup paths nothing calls `PermissionGate`'s requester (fake requester counts 0 after `FocusController.start`, `CallWatch.start`, `ClipboardStore.start`); turning on talking-while-muted moves `notAsked → explaining` before any request; denied leaves `talkingWhileMuted` false and Meeting mode working. Manual: fresh DEBUG bundle (own bundle id) with `tccutil reset Microphone <debug id>`. Launch: no prompt. Turn the option on: Perch's sheet first, then macOS. Deny: tile still shows calls. Never reset the user's real Perch permissions. | `WidgetPlumbingTests.swift`, `MeetingModeTests.swift`; QA |
| AC-5 | Unit: `PersonalShield.hides(.sharing) == true`, `hides(nil) == false`, `hides(.fullScreen) == false` (fullScreen steps aside like existing widgets). Live: DEBUG `quiet:sharing`, then `open:<page with the tiles>` and `snapshot`: clipboard, meeting and Today card show "Hidden while you share your screen". `quiet:off`: content returns. Real check: start a QuickTime screen recording: the island steps aside. | T-44 tests; QA |
| AC-6 | Unit with a fake `ShortcutRunner`, fake Focus reader and injected clock: start a block with Do Not Disturb when Focus is off, so On runs. `focusCompleted` logs 1 and Off runs. With Focus already on, neither runs. Stop mid-block: Off runs and no count. Flag set at launch: Off runs. Unreadable Focus: Off never auto-runs and the notice has the pill. Count at 23:59 = n, at 00:01 = 0. Event order from `ActivityCenter` (`focusStarted`, `focusCompleted`, `stopped`). Live: 1-minute block (`pomodoroFocusMinutes` via `pref:`), countdown visible on the closed island, notice at the end. | `FocusTests.swift` (T-45); QA |
| AC-7 | Unit: `CallDetector` for: Zoom running input → Zoom; Chrome input with no calendar call → nil; Chrome with a calendar call in progress → Chrome; Perch's own bundle → nil; nothing running input → nil. Provider activity has elapsed time, "Muted"/"Mic on" and `personal`. Unregistering on end leaves `ActivityCenter.activities` without `.call`. With `talkingWhileMuted` false, the mic requester count is 0 and `TalkingWhileMuted` is never built. Live: `call:fake:on/off`, and a real FaceTime call to self. | `MeetingModeTests.swift` (T-46); QA |
| AC-8 | Unit: `capture` with `org.nspasteboard.ConcealedType` → nil; front app `com.1password.1password` → nil (extends the existing ActivityTests cases). Pin persistence: store A pins one of two clips; store B from the same temp directory has 1 pinned, 0 recent. `copy(clip, to: NSPasteboard(name: "app.perch.test.clip"))`: the pasteboard holds the content and a fake key poster was never called. `matching` search cases. Live: copy from Passwords → absent; pin, quit, relaunch → pin remains. | `ClipboardTileTests.swift` (T-47); QA |
| AC-13 | Unit, via `capture(_:frontApp:excluded:)` and the store's `remember` path: an app on the list has its text copy not recorded; another app's copy is recorded; after the app is removed from the list a later copy from it is recorded and earlier clips are unchanged; an empty list excludes nothing; `ConcealedType` in an app not on the list is not recorded; `removeClips(from:)` removes only that app's recent clips and keeps pins. Live: add TextEdit to the list, copy there, check nothing appears. | `ClipboardFilterTests.swift` (T-64); QA T-65 |
| AC-14 | Unit on `filtered`, with one text clip, one link and one image: Links shows only the link, Images only the image, Text only the text, All all three; a search word plus a filter shows only clips matching both; no match gives an empty result and the tile's empty-state text is "Nothing here" (view-model check). Live: snapshot of each filter. | `ClipboardFilterTests.swift` (T-64); QA T-65 |
| AC-9 | Unit: three timed events today → 3 blocks, `nowX` between 0 and 1, gaps between them, the event with a link and Meetings on → `hasJoin`, Meetings off → no Join; all-day excluded; overlaps use 2 lanes; no access → the model's caller shows the one access line (view-model test on `TodayTimelineState.noAccess`). Live: snapshot with three test events in a test calendar; tap a block → Join shows. | `DayTimelineTests.swift` (T-48); QA |
| AC-10 | No picked widget is outside REQ-7..13. T-63 notes "REQ-14 unused in this slice" on the board; the reviewer confirms. | T-63, reviewer T-50 |
| AC-11 | `grep -rniE "notchnook\|boring\.?notch\|alcove\|vorssaint\|notchnest\|notchbuddy\|atoll\|dynamic notch island" Sources Resources docs README*` (pipes escaped for the table; drop the backslashes when running) gives no output, except anything marked verified in the spec changelog. The reviewer runs it. | T-63 runs it, reviewer T-50 |
| AC-12 | `swift test` green, including the six new test files. | every developer task; QA |

## Parallel slices and sequencing

### File ownership (one owner per file at a time)

| File | Owner | When |
|---|---|---|
| Features.swift, Layout.swift, Views/CanvasView.swift, Services/ActivityCenter.swift, Views/ActivityViews.swift | T-44 | part 1, now |
| Views/TileViews.swift | T-44 | part 1 (placeholder) and part 2 (real mapping) |
| Widgets/WidgetSupport.swift (new), Widgets/WidgetOptions.swift (new), Tests/PerchTests/WidgetPlumbingTests.swift (new) | T-44 | part 1 |
| NotchController.swift, Views/FeaturesSettings.swift, Widgets/WidgetTestHooks.swift (new) | T-44 | part 2 |
| Widgets/FocusController.swift, Widgets/FocusTile.swift, Tests/PerchTests/FocusTests.swift (new); Services/DeviceService.swift (FocusService section only) | T-45 | after T-44 part 1 |
| Widgets/CallWatch.swift, Widgets/TalkingWhileMuted.swift, Widgets/MeetingTile.swift, Tests/PerchTests/MeetingModeTests.swift (new); Services/AudioDevices.swift (visibility only) | T-46 | after T-44 part 1 |
| Services/ClipboardStore.swift, Widgets/ClipboardTile.swift, Tests/PerchTests/ClipboardTileTests.swift (new) | T-47 | after T-44 part 1 |
| Services/ClipboardStore.swift, Widgets/ClipboardTile.swift (shared with T-47, handed over once T-47 is merged); Widgets/ClipboardExclusions.swift, Tests/PerchTests/ClipboardFilterTests.swift (new) | T-64 | after T-47 is merged |
| Services/CalendarService.swift, Widgets/DayTimeline.swift, Tests/PerchTests/DayTimelineTests.swift (new) | T-48 | part A, now (does not need T-44 except `.personal()`, which can be added in part B) |
| Views/TodayPage.swift | T-48 | part B, after the W-1 release commit |
| scripts/energy-check.sh | T-62 | after the W-1 release and after W-5's energy task (T-57) |
| Views/SettingsView.swift, SettingsHelp.swift, SettingsKeywords.swift, SettingsIndex.swift (regenerated), Resources/Info.plist | T-63 | after the W-1 release and after W-5's Settings task (T-54) |
| W-6 files above, wording only | T-63 | last, after T-44..T-48 are merged |

This work never touches: `Preferences.swift`, `Views/ExpandedView.swift`, `Views/Onboarding.swift`, `Views/ControlsPanel.swift`, `AddOns/*`, `Services/AppVolumes.swift`, `scripts/settings-index.py`.

### Waves
- **Wave 1 (start now; no W-1 or W-5 file involved):** T-44 part 1; T-48 part A.
- **Wave 2 (after T-44 part 1 is merged; parallel, disjoint files):** T-45, T-46 (starts with the talking-while-muted spike), T-47, then T-64 after T-47 (same files). T-48 part A continues if not done.
- **Wave 3 (after the W-1 release commit T-21 and the Starter packs commit; NotchController, TodayPage and Info.plist are W-1 files with uncommitted changes, and Starter packs also uses the probe in NotchController):** T-44 part 2 (needs T-45..T-47 and T-64 merged; embeds `ClipboardExclusions` in FeaturesSettings); T-48 part B.
- **Wave 4 (after W-5's T-54 Settings task and T-57 energy-check task are merged; W-5 restructures the script per pack and adds the Settings chooser, so W-6's smaller edits go on top):** T-62; T-63 (Settings files and Info.plist, then the wording pass).
- **Then:** QA T-49 (energy only on an idle, silent Mac), review T-50, release T-51.

**Agreement with the Starter packs design (specs/W-5-starter-packs/design.md).** That design recommends that Better widgets be built from `main` after the Starter packs commit, and this plan follows it:
- Every shared-file task (waves 3 and 4) starts after that commit.
- Waves 1 and 2 touch only files neither W-1 nor W-5 edits, plus new files. They may start earlier on a separate copy if the lead wants. Otherwise they also start from the post-W-5 `main`.
- Better widgets puts no Settings rows in the Layout pane. Its rows go in Settings > Features (`FeaturesSettings.swift`) and the Privacy pane.
- T-62 adds its states as a separate block in `energy-check.sh`, outside the `--packs` section.
- `SettingsIndex.swift` is regenerated after merging, not merged by hand.
- After the Today timeline lands, QA re-runs `energy-check.sh --packs`, because every pack except Your Own has the Today page.

If W-5 slips, the lead may swap the wave 4 order with W-5's tasks. Whichever goes second rebases onto the first. Two tasks must never hold `energy-check.sh` or a Settings file at the same time. `SettingsIndex.swift` is regenerated once, by whichever task merges last.
