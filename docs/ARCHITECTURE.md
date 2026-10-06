# Perch architecture

How Perch is built today (October 2026), and where Phase 1 changes it. Paths are under
`Sources/Perch/` unless noted.

## 1. Shape of the app

- **One process, no Dock icon.** A SwiftUI/AppKit executable built with SwiftPM (`Package.swift`),
  packaged into `Perch.app` by `build.sh`. `LSUIElement` keeps it out of the Dock;
  `NSAppSleepDisabled` keeps App Nap from delaying pointer tracking (measured: no energy cost).
- **One helper subprocess.** `/usr/bin/perl` runs `Helpers/NowPlaying/perch-nowplaying.pl`, which
  loads `libPerchNowPlaying.dylib`. Since macOS 15.4 only Apple-entitled binaries can read
  MediaRemote; system perl is one of them. The helper streams JSON lines on stdout and takes
  commands (play, pause, seek…) on stdin.
- **Everything else is in-process services** that publish state to SwiftUI views.

```mermaid
flowchart LR
  subgraph App[Perch.app]
    NC[NotchController] --> IS[Island ×N\nNotchWindow + IslandState]
    NC --> SV[Services]
    SV --> PR[Preferences\nUserDefaults]
    IS --> V[SwiftUI views]
    V --> PR
  end
  SV -- stdin/stdout JSON --> H[/usr/bin/perl + libPerchNowPlaying/]
  H --> MR[(MediaRemote)]
  SV --> CA[(CoreAudio tap)]
  SV --> IO[(IOKit, IOBluetooth, EventKit)]
```

## 2. Windows and input

| Piece | File | Notes |
|---|---|---|
| `NotchWindow` | `NotchWindow.swift` | Borderless non-activating `NSPanel`, one per screen, full screen width × 420 pt, above the menu bar. Never resizes; the island inside it animates. |
| `HitTestHostingView` | `NotchWindow.swift` | Accepts hits only inside `interactiveFrame` (the island). `acceptsFirstMouse` true. |
| Click-through | `NotchController.updateClickThrough` | Global and local `mouseMoved` monitors toggle `ignoresMouseEvents` as the pointer crosses the island, so the rest of the menu bar stays usable. |
| Gestures | `NotchController.handleScroll`, pinch monitor, `NotchRootView` gestures | Every gesture maps through `Preferences.action(for:)` to a `PerchAction`. |
| Keys | `MediaKeyTap.swift`, `installHotkey` | Event tap for volume/brightness keys (needs Accessibility); ⌃⌥Space voice, ⌃⌥C Controls. |
| File drags | `installFileDragMonitor`, `NotchRootView.onDrop` | Opens the island as a drop target when a file nears the notch; accepts files and file promises (screenshots). |

## 3. State

| Type | File | Scope |
|---|---|---|
| `Preferences` | `Preferences.swift` | Singleton; every setting, persisted to UserDefaults (`com.nishant.perch`). |
| `IslandState` | `IslandState.swift` | One per screen: mode (collapsed, peek, expanded, controls, activity), page, transient alert, editing, moment, sizing. |
| `IslandDesign` | `Canvas.swift` | Every layout: resting, hover, hover-music, controls, unlock, lock, pages. Each is an `IslandCanvas` of `Placement`s (item, x from centre line, y from top, scale, optional free width/height). Tolerant decoding: new fields default. |
| `Magnet` | `Canvas.swift` | Pure geometry: snapping, size matching, tidy, used by the editor. |

## 4. Rendering

`NotchRootView` picks one content per state, in priority order: editor → voice → drop target →
alert (collapsed) → moment → Live Activity → mode (collapsed/peek canvas, controls, expanded
pages). Alerts during an open panel draw in the camera row over it instead of replacing it.

- `CanvasView` / `ItemView`: places items; widgets with a free size get `TileView(size:)`, which
  sets `\.tileSize` so widgets choose small, medium or large layouts (`TileFit`).
- `EditIslandView` (`CanvasView.swift`): on-island editor, palette by category, magnetic
  dragging, resize handles in their own layer (so layout switches can't cancel a drag).
- `TransientView`: HUDs and alerts, equal wings around the camera.
- Appearance (`Appearance.swift`): background materials, Liquid Glass on macOS 26, motion presets.

## 5. Plugins

- **Parts** (small items): `Plugins/Parts.swift`, one `PartPlugin` entry each, drawn by
  `PartView` (`CompactIsland.swift`). A `PartRequirement` hides a part with nothing to show.
- **Widgets** (tiles): `Tile` in `Layout.swift`, drawn by `TileView` (`TileViews.swift`,
  `ExpandedView.swift`, `WatchStyle.swift`, `PremiumWidgets.swift`).
- **Custom widgets**: user-made (note, world clock, countdown, launcher, shell command).

Adding a part = one registry entry + one `PartView` case. Adding a widget = one `Tile` case, its
token, width, name, symbol and view.

## 6. Services

| Service | Source of truth | Updates by |
|---|---|---|
| `MediaController` + `NowPlayingBridge` | MediaRemote via helper; AppleScript fallback | Helper events; 1 s tick that only advances position |
| `AudioSpectrum` / `AudioLevels` | CoreAudio process tap (opt-in) or Rhythm pattern | Only while a visualizer is on screen |
| `ActivityCenter` | Timers, Pomodoro, ~/Downloads, screen-recording window | File events; 1 s tick only while busy, else 3 s |
| `PowerService` | IOKit power sources | Notifications |
| `DeviceService`, `DeviceBatteries` | IOBluetooth, IORegistry, iCloud Shortcuts folder | Connect events; 30 s check |
| `FocusService` | Do Not Disturb assertions file | 2 s poll (Phase 1: file watcher) |
| `CalendarService` | EventKit | Store notifications; 120 s refresh |
| `SystemMonitor`, `SpeedTest` | host statistics, `getifaddrs`, IOKit battery, `networkQuality` | 2 s, only while a system widget is visible |
| `ControlsModel`, `SystemLevels` | Volume, brightness (CoreBrightness), keyboard backlight | 0.5 s only while Controls visible |
| `TimeService` | Apple NTP | 30 min |
| `UsageStore` | Front-app changes | Events; 60 s flush |
| `ShelfStore` | App Support/Perch/Shelf | User actions |
| `VoiceService`, `Jarvis` | Speech framework; Claude API with the user's key | User actions |
| `FeedbackService` | App Support/Perch/Feedback/inbox.md | Siri shortcut / menu |

## 7. Actions

`PerchAction` (`Actions.swift`) is the one vocabulary for gestures, voice, keys, Claude and
usage logs. `NotchController.perform(_:on:source:)` executes every action in one place.

## 8. Data on disk

| What | Where |
|---|---|
| Settings and layouts | UserDefaults `com.nishant.perch` |
| Shelf copies (screenshots, images) | `~/Library/Application Support/Perch/Shelf/` |
| Usage history | `~/Library/Application Support/Perch/Usage/` |
| Feedback inbox | `~/Library/Application Support/Perch/Feedback/inbox.md` |
| iPhone battery and Health files | iCloud Drive › Shortcuts › Perch |
| Claude API key | Keychain |

## 9. Permissions and entitlements

Entitlements (`Resources/Perch.entitlements`): Apple Events, Calendars, Bluetooth, audio input.
Usage strings in `Resources/Info.plist`: Calendars, Bluetooth, Microphone, Speech, Apple Events,
Audio Capture. Accessibility is requested at runtime (media keys, event taps, synthetic input).

## 10. Private API inventory

| API | Used for | Fallback |
|---|---|---|
| MediaRemote via system perl | Now Playing for every app | AppleScript for Music and Spotify |
| CoreBrightness `KeyboardBrightnessClient` | Keyboard backlight | Control hidden |
| `SACLockScreenImmediate` | Lock now | `pmset displaysleepnow` |
| `CGWindowListCreateImage` (dlsym) | Debug captures only | Debug only |
| IOBluetooth battery keys (KVC) | AirPods per-bud battery | Plain "Connected" alert |

## 11. Debug tooling

`NotchController.installDiagnostics` listens on the distributed notification
`app.perch.diagnostics`. It renders windows, writes `$TMPDIR/perch-diagnostics/state.json`, and
can synthesise clicks, drags, swipes and keystrokes. Any local process can post that
notification and so borrow Perch's Accessibility permission, so the whole channel, the
off-screen Settings renderer and `IslandState.log` compile **only into Debug builds**
(`#if DEBUG`, built with `./build.sh --debug`). Release binaries contain none of it (P1-02,
P1-03); check with `strings Perch.app/Contents/MacOS/Perch | grep app.perch.diagnostics`, which
must print nothing.

## 12. Licensing and feature tiers

Built in week 2 (P1-12, P1-29, P1-31). **Switched off** in every build until the free/paid
map and the store are decided: `LicensePolicy.enforced` is true only when Info.plist has
`PerchLicensing = enforced` (the 1.0 release), or in Debug when forced.

| Piece | File | What it does |
|---|---|---|
| `Capability` | `Licensing/Entitlements.swift` | Every paid capability, its tier and its one inline line. Since 6 Oct the only one is `intelligence` (the AI layer); the island is free. A unit test pins the paid set |
| `LicenseState` | same | `trial(until:)`, `free`, `licensed(License)`; `resolve` works it out; `allows(_:)` is the one gate |
| `License` | `Licensing/License.swift` | `<payload>.<signature>`, base64url, Ed25519. Verified offline with the embedded public key |
| `LicenseStore` | `Licensing/LicenseStore.swift` | Trial clock (recorded twice: preferences and a file, earliest wins), licence file, `allows`, `check` |
| `LockedLine` | `Views/LockedLine.swift` | The single line and Buy button a locked capability shows in Settings |

- **Where gates sit:** where something *starts*: `editIsland` and the island's own edit
  entry, `ActivityCenter.startTimer/startPomodoro`, `ShelfStore.add` and the drop handler,
  `MediaController.republish` (display only), device alerts and the batteries piece.
- **Data is never touched by a gate (P1-31).** A locked layout keeps showing; Shelf items
  over the free limit stay; Now Playing is hidden, not stopped; preferences are not written.
- **Locked attempt:** `check` posts `.perchCapabilityLocked`; the controller shows one quiet
  alert ("Layout editing · Part of Perch") for 2.4 s. No modal, no badge, no countdown.
- **Files:** `~/Library/Application Support/Perch/Licence/Perch.licence` and `.trial`.
- **Issuing licences:** `swift scripts/licence-tool.swift issue "Name" [id] [major]`. The
  private key is `~/.perch-keys/licence-signing.key`, outside the repo. Back it up.
- **Debug:** `perchpost license:trial|free|licensed|enforce|off|clear`,
  `license:activate:<file>`, `license:deactivate`.
- Not built yet: the licence pane (P1-13), the store and Buy link (P1-11), the agreed map (P1-30).

## 12b. Updates (interim, before Sparkle)

`Services/UpdateService.swift`. At launch (+20 s) and every 24 h (1 h tolerance) Perch fetches
`latest.feed` from `https://raw.githubusercontent.com/nboora9/perch-updates/main/`. The feed is
`<payload>.<signature>`: base64url JSON (`version`, `build`, `pkg`, `sha256`, `notes`, optional
`feed` to move the feed) signed with Ed25519; the public key is in the app, the private key in
`~/.perch-keys/update-signing.key`. A higher `build` is announced once on the island and in the
menu; Install downloads the pkg to `~/Library/Caches/Perch/Updates`, checks the SHA-256 and opens
it in Installer (no quarantine, so no Gatekeeper prompt). Off switch: Settings › General.
Replaced by Sparkle once builds are Developer ID-signed (P1-09).

## 13. Build and release

| Today | Phase 1 target |
|---|---|
| `build.sh`: SwiftPM release build (universal; `--debug` for development), assemble bundle, compile helper, sign with local identity | `release.sh`: same, plus Developer ID + hardened runtime, notarize, staple, DMG, Sparkle appcast, git tag |
| `scripts/make-beta.sh`: tests, Release build, unsigned DMG for testers | Replaced by `release.sh` |
| `Tests/PerchTests` (Swift Testing, pure logic, `swift test`) — done in P1-28 | Run by `release.sh` before every build |
| git, branch per task, on GitHub (private) — done in P1-01 | Releases tagged |
