# Changelog

Notable changes to Perch. Versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Added
- Version control, repository structure, contributing guide and this changelog (P1-01).
- Engineering documents: Phase 1 PRD, architecture, rules.
- `./build.sh --debug` for development builds (P1-02).

### Security
- The diagnostics test channel, which could drive clicks and keystrokes through Perch's
  Accessibility permission, now exists only in Debug builds (P1-02).
- Hover and gesture trace logging compiled out of Release (P1-03).

### Existing before version control (3 October 2026)
- Island on the notch and virtual islands on other displays; free-form layout editor with
  resizable widgets, magnetic snapping and tidy.
- Universal Now Playing through a MediaRemote helper; visualizer (Rhythm, or real audio opt-in).
- Controls panel, HUD replacement, alerts, Live Activities (timers, Pomodoro, downloads, AirDrop,
  screen recording), Shelf with screenshot drops.
- Widgets: clock faces, calendar, Smart Stack, Mac Rings, System, Network, Speed Test, Battery
  Health, Storage, Activity.
- Voice commands, optional Claude assistant, usage insights, lock and unlock animations.
