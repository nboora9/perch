# Changelog

Notable changes to Perch. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Added (25 December)
- **Send feedback:** one window replaces "Send Feedback…" and "Send Crash Report…" in the Perch
  menu and in Settings. Pick Bug, Glitch or Idea, write what happened, and send it to the feedback
  address. Keyboard friendly: Tab moves between controls, Command-Return sends, Escape cancels.
- **You see it before anything leaves:** "See exactly what will be sent" shows the full report,
  the island picture, the activity log text and the names of any crash files. Nothing leaves your
  Mac until you press Send. Cancel, or closing the window, sends and saves nothing.
- **Optional extras, all off by default:** a picture of the island only (it may show what the
  island shows at that moment, such as the current song or a meeting), the small activity log,
  and the crash file. The crash file is ticked when you open the window from the crash prompt.
- **Email with the report attached:** Send opens a new mail addressed to the feedback address,
  with the report zip attached. You still press Send in Mail. If no mail app can take the files,
  Perch saves the same zip to Downloads, shows it in Finder and says which address to email it to.
  A report over 10 MB is trimmed (never your words), and the preview says what was left out.
- **A report you can read:** the report opens with its title, the time it was sent, your words
  exactly as typed, "What Perch noticed" and "This Mac" (for example "MacBook Air, Apple M4,
  16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)"). Times are on your Mac's clock. A machine-readable
  copy sits next to it in the zip.
- **Crash prompt:** after a crash or a freeze, the existing "send a report?" prompt opens this
  window with Bug selected. Only crash reports are offered or attached. Hang, spin and diagnostic
  files are never attached, because they hold your computer's name and app list.
- **A small activity log:** about the last 10 minutes (at most 100 KB) of Perch's own lines: start
  and quit, pages and settings by name, and errors. Lines are fixed wording only. It never records
  clipboard contents, window titles, file or folder names, web addresses, song, calendar, contact or
  message text, or anything you typed. It is saved at most every 30 seconds, so it adds no wake-ups.
- **Privacy rules:** nothing is sent without Send; the zip is built in a private temporary folder
  and removed when Perch quits; leftovers older than a day are cleared at launch; no server and no
  key is involved.

### Changed (25 December)
- "Send Crash Report…" is gone from the menu. Its job is now in Send feedback.

### Added (24 December)
- **Add-ons from Windows (Settings › Add-ons, all off until you switch them on):** Mouse wheel
  scrolls the Windows way; quit an app when its last window closes; snap windows with the
  keyboard; New text file from Finder (⌃⌥N); window switcher (⌥Tab). The welcome tour offers them as its last step.
- **Copy Text in Image:** right-click a picture on the Shelf to copy the text in it to the
  clipboard. Reads on this Mac only; says "No text found" when there is none.
- **Shortcut in use:** a shortcut another app already holds is reported in Settings instead of
  failing silently.
- Settings search finds the add-ons.
- Settings › Add-ons shows a tip for moving files in Finder: copy a file, then press ⌥⌘V.

### Changed (24 December)
- Lighter on energy: the Vitals page reads the system process list at most every 15 s instead of
  every sample, and remembers each app's path; the Today page reads battery health once when opened
  and updates the clock once a minute; the disk-space reading is shared and kept for a minute;
  app icons on the Last played card are looked up once.
- Accessibility-dependent add-ons never block the island: a slow or unresponsive app is
  skipped after a short wait.
- Info.plist permission text now describes exactly what Perch does with Finder and audio.

### Fixed (24 December)
- A song change from a browser (YouTube Music in Brave, and the other browsers Perch lists)
  no longer shows two covers. It plays the same single next or previous animation as Music and
  Spotify, once per song, even when the browser reports the title, artist and cover at different times.
- A late cover from a browser appears without a second animation. A missing cover shows the
  placeholder once. An old cover that the browser sends again during a change is not animated back in.
- AI Agents: Allow and Deny answer the request while Perch's connection to the agent is open, and
  the card closes. Allow no longer does nothing when it can't reach the agent.
- When Perch cannot answer a request, the card no longer shows a dead Allow. It says
  "Waiting for your OK in" the app (for example Visual Studio Code, for Claude Code run there), and
  its button brings that app forward.
- Other activity from the same agent session (a tool finishing, for example) no longer cancels a
  request that is waiting for your answer.
- AI Agents settings say "Needs reinstall" when Claude Code or Codex hooks are missing or out of
  date, and the button there reinstalls them.

### Changed (6 October)
- **The whole island is free.** The five week 2 gates are gone; the paid tier is the AI
  layer, **Perch Intelligence** (placeholder capability; nothing checks it yet) (P1-30).
- All user-facing names go through `Brand` (`Brand.name`, `Brand.intelligence`) so the
  product can be renamed in one line. Siri phrases, file names and the Shortcut name stay.
- Minimum macOS 14 (P1-32, decision 14); on-device AI will need macOS 26.
- Claude models: Opus 5.5, Sonnet 5.5, Fable 5.1, Haiku 4.5; older saved choices move up.
- Debug test commands no longer count as usage in Insights.
- No compiler warnings.
- **Send Feedback…** (menu and Settings › Feedback) opens an email to the developer with
  version, macOS and Mac model filled in. The Siri "tell Claude" inbox is Debug-only.
- **Crash reports (P1-23):** after a crash, Perch says so once; Send Report opens an email
  with the macOS report attached (Mail), or a pre-filled email with the report shown in
  Finder (other mail apps). Nothing is sent without a click.
- **Skins:** 18 original skins in three collections (Heroes, Wizarding, Great Houses), each
  with its colours, rim glow, accent and a pattern Perch draws itself. A skin colours
  whichever material is chosen (Liquid Glass tint, Solid/Tinted gradient, Clear rim) and has
  a pale version for Light appearance. Each has a matching icon, used as Perch's running app
  icon and in Settings, with its symbol in the menu bar. Inspired by, never named after, other
  franchises; a test guards against trademarked names.
- **Feature Health (P1-24):** every private macOS feature (every-app Now Playing, display
  brightness, keyboard light, lock screen, screen-sharing detection) and the key permission
  are checked; Settings › General lists each as working or with its fallback. A simulated
  failure hides the feature without a crash.
- **Accessibility (P1-21):** VoiceOver labels on every island control (shared buttons,
  transport, Controls toggles); the Controls sliders are adjustable ("Volume, 40 percent");
  album art, Shelf items, the clock face and Smart Stack have VoiceOver actions; alerts are
  announced. Reduce Transparency makes glass and clear islands solid; Reduce Motion is
  honoured everywhere. Keyboard: ⌃⌥I opens the island, then ← → ↑ ↓ Space Esc drive it
  through a key tap that exists only while it's open, so focus stays in your app.
- **Settings search (P1-20):** a search field above the 14 panes finds any setting by its
  name or by what a pane covers ("volume" → Gestures, Media & HUDs); choosing a result
  opens its pane. The index is generated from the Settings code (`scripts/settings-index.py`).
- **Welcome tour (P1-14…16):** a card under the notch teaches hover, click, swipe and
  Controls by doing them, offers three starting layouts (Minimal, Music, Productive), then
  asks for Accessibility and Calendar one at a time with a live status. Replaces opening
  Settings on first launch; replay from Settings › General.
- **Quiet modes (P1-17…19):** the island steps aside while an app is full screen on its
  screen (per-app exceptions) and while the screen is shared or recorded; alerts wait and
  come back as one summary ("2 alerts while you were sharing"). Volume and brightness still
  show; ⌃⌥C still opens Controls; a hidden island is click-through. Settings › Alerts › Quiet.

### Added
- Version control, repository structure, contributing guide and this changelog (P1-01).
- Engineering documents: Phase 1 PRD, architecture, rules.
- `./build.sh --debug` for development builds (P1-02).
- App icon, drawn from the Settings mark (`scripts/make-icon.swift`).
- `scripts/make-beta.sh`: a shareable disk image for friends-and-family testing, with
  install steps for testers. Version set to 0.9.0 for these builds.

- Unit tests (`swift test`, Swift Testing): canvas geometry, Magnet snapping and tidy,
  layout tokens and saved-design compatibility, widget size classes, music/video
  classifier, voice grammar, download and timer helpers (P1-28). The beta script won't
  package a build unless they pass.

- Licensing (P1-12, P1-29, P1-31): trial, Perch Free and licensed states; licences signed
  with Ed25519 and checked offline; every paid capability gated where it starts, with one
  inline line and Buy in Settings and a quiet alert on the island; downgrades never touch
  data. **Switched off in all builds** until the free/paid map and store are decided.
- `scripts/licence-tool.swift` to make the signing key and issue licences.
- Beta build 2.

- **Built-in updates** (`UpdateService`): Perch checks a signed feed about once a day, says
  so once on the island, and Install Update downloads the installer, checks its SHA-256
  against the Ed25519-signed feed and opens it. Off switch in Settings › General. Tampered
  feeds and downloads are refused. `scripts/publish-update.sh` and `scripts/update-tool.swift`
  sign releases; the key stays in `~/.perch-keys`. Interim until Sparkle (P1-09).
- **One-click installer** (`scripts/make-installer.sh`): checks macOS 14+, architecture and
  the Now Playing component; quits an older Perch; installs to /Applications (never
  relocated); clears quarantine; opens Perch. Its pages explain each step with real screenshots.
- **Share kit** (`scripts/share-kit/`): help wiki, slides, narrated video and readme, built
  from real captures. Beta build 3.

### Fixed
- `build.sh --install` and `--run` now quit the running Perch first; before, `open` only
  re-activated the old process, so a fresh install kept running the previous build.
- `build.sh` shipped Apple-silicon-only builds with newer Swift toolchains, which moved the
  universal build folder; it now asks SwiftPM for the path.

### Security
- The diagnostics test channel, which could drive clicks and keystrokes through Perch's
  Accessibility permission, now exists only in Debug builds (P1-02).
- Hover and gesture trace logging compiled out of Release, including building the
  messages (P1-03).

### Existing before version control (3 October 2026)
- Island on the notch and virtual islands on other displays; free-form layout editor with
  resizable widgets, magnetic snapping and tidy.
- Universal Now Playing through a MediaRemote helper; visualizer (Rhythm, or real audio opt-in).
- Controls panel, HUD replacement, alerts, Live Activities (timers, Pomodoro, downloads, AirDrop,
  screen recording), Shelf with screenshot drops.
- Widgets: clock faces, calendar, Smart Stack, Mac Rings, System, Network, Speed Test, Battery
  Health, Storage, Activity.
- Voice commands, optional Claude assistant, usage insights, lock and unlock animations.
