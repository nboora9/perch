# Phase 1 status

Updated 3 October 2026. Requirements and acceptance tests are in [PRD.md](PRD.md); this page
says where each one stands and how it was checked.

## Summary

| | Tasks |
|---|---|
| **Done** | P1-01, P1-02, P1-03, P1-04, P1-28 |
| **Partly done** | P1-08: shareable disk image exists, unsigned (signing needs P1-05) |
| **Deferred** | P1-32: minimum macOS 26, until we know which macOS the beta testers run |
| **Not started** | Everything else, as planned in the [timeline](PRD.md#8-timeline-estimate-re-planned-for-enrolment-later) |

Week 1 of the timeline (P1-01 to P1-04, P1-28, P1-32) is complete apart from the deferred P1-32.

## Done

| Task | What was done | How it was checked |
|---|---|---|
| **P1-01** Version control | git repository, private GitHub repo (`nboora9/perch`), `.gitignore`, `.gitattributes`, `.editorconfig`, a branch per task merged into `main` | `git log` shows the history; `Perch.app`, `.build`, `dist/`, media and signing files are not tracked. *Release tags start with the first release.* |
| **P1-02** Test channel only in Debug | The diagnostics channel (synthetic clicks, drags, keys), its state dump and the off-screen Settings renderer compile only with `#if DEBUG`. `./build.sh --debug` makes development builds | `strings` on the Release binary finds no `app.perch.diagnostics`, `dragpath` or `hovertest`; the Debug build still answers `perchpost snapshot`. `scripts/make-beta.sh` refuses a binary that contains the channel |
| **P1-03** Debug logging out of Release | `IslandState.log` does nothing in Release and takes an autoclosure, so trace messages are never even built | Release binary contains none of the trace strings |
| **P1-04** README | Rewritten: features, requirements, build, permissions, layout, docs. Plus `CONTRIBUTING.md` and `CHANGELOG.md` | *Acceptance asks for a second reviewer: needs your read-through* |
| **P1-28** Unit tests | `Tests/PerchTests`, Swift Testing: 46 tests, 89 cases | `swift test` green; the beta script runs them and stops on a failure |

### What the tests cover

| Suite | Covers |
|---|---|
| Canvas geometry | Frames, camera housing, moving off the camera by the shortest route, settling a drop without overlaps, island size and symmetry, the page-dot footer, notchless screens |
| Magnet | Edge and centre snapping, the 12 pt gap, no snap when far, 4 pt resize grid, matching a neighbour's width, tidy: even gaps, centring, reading order, wrapping, menu-bar parts left alone |
| Layout model | Every widget and part token round-trips; unknown tokens rejected; a design encodes and decodes unchanged; **a design saved by an older Perch still loads** (data safety); widget size classes |
| Now Playing | Music apps, video apps, songs and videos in browsers, the reported media type, unknown apps, paused position |
| Voice grammar | Timers in seconds, minutes and hours; levels with caps and "%"; 9 common phrases; "and then" chains; one unreadable clause hands the whole sentence to the assistant; settings, apps, feedback |
| Live Activities | Partial-download names, final names, the countdown clock, activity priority |

Not covered by unit tests (by design): views, windows, private APIs and system services.
Those are checked on screen and on the device test day (P1-27).

## Also done (outside the PRD)

- **App icon** from the Settings mark (`scripts/make-icon.swift`); Finder shows it in the system shape.
- **Beta disk image** for friends: `scripts/make-beta.sh` → `dist/Perch-0.9.0-beta1.dmg`
  (universal, Release, tests must pass, install steps inside).
- **Fixed:** `build.sh` had been making Apple-silicon-only builds with newer Swift toolchains.

## Crash and hang reports

Checked `~/Library/Logs/DiagnosticReports` on the development Mac on 3 October 2026.

| Date | What | Cause | Status |
|---|---|---|---|
| 2 Oct 2026, 11:37 | Crash (SIGABRT) in `NotchController.writeDiagnostics` | The test channel wrote a NaN into JSON; `NSJSONSerialization` throws on NaN | Fixed 2 Oct (numbers cleaned before writing). That code is now Debug-only, so it can't reach testers |

No other crash or hang reports. Testers' crashes can't reach us yet: opt-in reporting is
P1-23 (week 5). Until then, ask testers to send anything from
`~/Library/Logs/DiagnosticReports` named `Perch-…`.

## Open items for you

1. Read the README (completes P1-04).
2. Collect each tester's macOS version; that settles P1-32.
3. Still open from the decisions: the free/paid map (P1-30, week 3), price, the beta group, and "Reflexes".

## Next

Week 2: P1-29 feature gating, P1-31 data-safe downgrade, P1-12 licence states.
