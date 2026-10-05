# Perch

**The Dynamic Island the Mac should have shipped with, and yours to arrange.**

Perch turns the MacBook notch into a living island: what's playing, live activities,
controls, alerts and widgets, all arranged however you like. On Macs or displays without a
notch it draws a virtual one. Native Swift (SwiftUI and AppKit), no web views.

> **Status:** Phase 1 (*Ship-ready*) in progress. Perch runs daily on the development Mac but is
> not yet signed for distribution. See [`docs/PRD.md`](docs/PRD.md).

---

## What it does

| Area | Highlights |
|---|---|
| **Island** | Lives on the real notch or as a virtual pill; one per screen; hover for a Glance, click or pull down to open, swipe between pages |
| **Your layout** | Drag any piece or widget anywhere on the island, resize widgets to any shape; they snap into line and re-arrange their content for their size |
| **Now Playing** | Every app: Music, Spotify, Podcasts, songs in Safari or Chrome. Artwork, seek bar, transport, a visualizer, a swinging track-change animation |
| **Controls** | Brightness, volume, keyboard light and quick toggles. Pull down on the right of the notch, or ⌃⌥C |
| **HUDs and alerts** | Replaces the volume and brightness HUDs; charging, AirPods with per-bud battery, Bluetooth, Focus |
| **Live Activities** | Timers, Pomodoro, downloads, AirDrop, screen recording |
| **Shelf** | Drop files or screenshot thumbnails onto the notch; keep them until you drag them out |
| **Widgets** | Clock faces, calendar, Smart Stack, Mac Rings, System, Network, Speed Test, Battery Health, Storage, Activity |
| **Voice** | Offline commands ("volume 40", "set a timer for 10 minutes"); optional Claude with your own key |
| **Lock and unlock** | Short, designable animations for both |

Everything is configurable in Settings, and every gesture can be remapped.

## Requirements

- Apple silicon or Intel Mac. **Perch 1.0 targets macOS 26 Tahoe** (decided 3 Oct 2026); the code
  currently builds for macOS 13+, raised in task P1-32.
- Xcode or the Command Line Tools (`xcode-select --install`), Swift 6.x.

## Build and run

```bash
./build.sh             # builds Perch.app in the project folder
./build.sh --run       # builds and launches it
./build.sh --install   # builds, copies to /Applications, launches
./build.sh --debug --install   # development build with the on-screen test channel
swift test             # unit tests for the layout engine, parsers and classifiers
```

`build.sh` compiles a universal binary with SwiftPM, builds the Now Playing helper, assembles the
app bundle and signs it. It signs with a local identity called **Perch Local Signing** if your
keychain has one, which keeps macOS permissions across rebuilds; otherwise it signs ad hoc.
Debug builds include a test channel that can drive the island; never distribute one.

To share a build, run `scripts/make-installer.sh dist` for a one-click installer (the older
`scripts/make-beta.sh` makes a drag-to-install disk image), and see `scripts/share-kit/` for
the readme, slides, video and help pages. Until the app has a Developer ID (P1-05), people
approve the installer once in System Settings.

Shared copies update themselves: raise `CFBundleVersion`, run
`scripts/publish-update.sh "what's new"`, and push `dist/updates/` to the public
`perch-updates` repo. Every copy finds it within a day.

## Permissions

Perch asks only for what a feature needs, when it's first used.

| Permission | Used for | Without it |
|---|---|---|
| Accessibility | Volume and brightness keys, keyboard shortcuts, mouse gestures | System HUDs stay; island still works |
| Calendars | Calendar widget, Up Next | Calendar pieces hide |
| Bluetooth | Device connect alerts and batteries | No device alerts |
| Automation | Fallback control of Music and Spotify | Universal Now Playing still works |
| Microphone, Speech Recognition | Voice commands | Voice off |
| System Audio Recording (optional) | Real-audio visualizer | Rhythm visualizer, no permission |

Nothing leaves the Mac unless you start it (Claude with your key, a speed test, update checks).

## Project layout

```
Perch/
├── Sources/Perch/        The app
│   ├── NotchController   Owns the islands, input, gestures and every action
│   ├── IslandState       Per-screen state: mode, page, alerts, sizing
│   ├── Canvas, Layout    Layout model: placements, widgets, Magnet snapping
│   ├── Plugins/          Registry of island pieces
│   ├── Services/         Media, activities, power, devices, calendar, voice, usage, shelf…
│   └── Views/            SwiftUI: island, editor, widgets, Settings
├── Helpers/NowPlaying/   Small library run by system perl to read Now Playing for every app
├── Tests/PerchTests/     Unit tests (Swift Testing)
├── Resources/            Info.plist, entitlements
├── docs/                 PRD, architecture, rules, product plans, presentations, audits
├── scripts/              App icon generator, beta disk image
├── build.sh              Build, bundle and sign
└── Package.swift         SwiftPM manifest
```

## Documentation

| Read this | For |
|---|---|
| [`docs/PRD.md`](docs/PRD.md) | Phase 1 goals, requirements with acceptance tests, decisions, timeline |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | How Perch is built: windows, state, plugins, services, data, private APIs |
| [`docs/RULES.md`](docs/RULES.md) | How we work: verification, polish, energy, privacy, definition of done |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Branches, commits, building and checking a change |
| [`docs/README.md`](docs/README.md) | Index of product plans, presentations and audits |

## License

Copyright © 2026 Nishant Boora. All rights reserved. Perch is proprietary software; this
repository is not open source. Written from scratch: no code, assets or resources from other notch
apps are used.
