# Perch engineering rules

These rules come from what went wrong and what worked while building Perch. They apply to
every change, by anyone, human or AI.

## 1. Verify on screen, never from code alone
- Build, install to `/Applications`, relaunch, and look at the result before calling it done.
- Use the Debug capture tools (window capture, `state.json`, settings pane renders) and attach
  what you checked to the pull request.
- Say plainly what was not tested and why.

## 2. Polish is engineering work
- When one alignment or spacing problem is found, audit every Settings pane and every island
  state, not just the one reported.
- Island rules: equal wings either side of the camera; level indicators centred; panel margins
  include the shape's flare; hit targets at least 26–28 pt; footers inset by the corner radius.
- Settings rules: section footers use `Footnote`; custom grid rows get their own section with
  explicit height; no truncated labels.

## 3. Energy is a feature
- At rest Perch stays at or below 1% CPU (today ~0.3%). Measure with `top -stats cpu,idlew,power`
  before and after any change that adds a timer, an observer or animation.
- Prefer events (notifications, file watchers, KVO) to polling. A timer must have a tolerance,
  and stop when nothing visible needs it.
- Animated or frequently changing state lives in its own observable object, observed only by the
  view that draws it, never on a model the whole island watches.

## 4. Private APIs
- Load at runtime (`dlopen`/`dlsym`, `NSClassFromString`), never link.
- Check availability at launch; if missing, hide the feature. Never crash, never show a broken
  control.
- Record every private API in `docs/ARCHITECTURE.md` §10 with its fallback.

## 5. Privacy and trust
- Local first. Nothing leaves the Mac unless the user starts it (Claude with their key, speed
  test, update check).
- No recording. Audio taps turn sound into levels in memory and discard it.
- Anything that sends, deletes, locks or runs code asks first, on a device the user holds.
- Secrets go in the Keychain, never in UserDefaults or files.
- Debug and test hooks never ship in Release builds.

## 6. Respect the user's Mac while testing
- Never control the user's own playback, apps or settings in a test. Start your own muted
  playback, and restore volume and mute afterwards.
- Back up layouts (`design` in UserDefaults) before a test that changes them, and restore after.
- Remove temporary files you create (Downloads, iCloud folders).

## 7. Apple design
- Use system materials, SF Symbols, system colours and springs. Motion follows the Motion and
  Reduce Motion settings.
- Gestures: hover never does anything destructive; one swipe is one action; every gesture is
  remappable; haptics confirm and never surprise.
- Copy: plain words from the user's side ("Mute", not "Toggle input gain"). Settings changes are
  confirmed on the island.

## 8. Pricing and licensing
- Trial → free → licensed. Gate features by tier at runtime; never by "trial expired".
- No launch modals, no countdown badges, no nag screens. A locked capability shows one inline
  line and a Buy button, nothing more.
- Nothing shipped free ever becomes paid in a later version.
- Downgrading never deletes data: paid features pause, their data stays.
- Licences verify offline. Perch must keep working if our servers disappear.

## 9. Accessibility
- Every control has a VoiceOver label and a keyboard path.
- Never rely on colour alone; respect Reduce Transparency and Reduce Motion.

## 10. Code
- Match the surrounding code: naming, comment density, structure.
- Comments explain why, not what.
- Pure logic (layout, parsing, classification) gets unit tests.
- New items on the island go through the plugin registry, not special cases in views.

## 11. Git and releases
- One branch per task (`p1-02-debug-gating`), small commits, a pull request with screenshots.
- `main` always builds. Releases are tagged and built only by `release.sh`.
- A release ships only when all quality gates pass: energy, layout audit, real-device checklist,
  a week of Beta without crashes, notarization accepted.

## 12. Definition of done
Built · installed · checked on screen · energy unchanged or better · audit clean · tests pass ·
docs updated if behaviour or architecture changed · what wasn't tested is written down.
