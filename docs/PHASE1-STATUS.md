# Phase 1 status

Updated 3 October 2026 (end of week 2). Requirements and acceptance tests are in [PRD.md](PRD.md); this page
says where each one stands and how it was checked.

## Summary

| | Tasks |
|---|---|
| **Done** | P1-01, P1-02, P1-03, P1-04, P1-28 (week 1); P1-12, P1-29, P1-31 (week 2, built and switched off) |
| **Partly done** | P1-08: shareable disk image exists, unsigned (signing needs P1-05) |
| **Deferred** | P1-32: minimum macOS 26, until we know which macOS the beta testers run |
| **Not started** | Everything else, as planned in the [timeline](PRD.md#8-timeline-estimate-re-planned-for-enrolment-later) |

Weeks 1 and 2 are complete apart from the deferred P1-32. The week 2 licensing is built and
tested but **switched off** until decisions 7–11 in the [PRD](PRD.md#6-decisions-3-october-2026) are made.

## Done

| Task | What was done | How it was checked |
|---|---|---|
| **P1-01** Version control | git repository, private GitHub repo (`nboora9/perch`), `.gitignore`, `.gitattributes`, `.editorconfig`, a branch per task merged into `main` | `git log` shows the history; `Perch.app`, `.build`, `dist/`, media and signing files are not tracked. *Release tags start with the first release.* |
| **P1-02** Test channel only in Debug | The diagnostics channel (synthetic clicks, drags, keys), its state dump and the off-screen Settings renderer compile only with `#if DEBUG`. `./build.sh --debug` makes development builds | `strings` on the Release binary finds no `app.perch.diagnostics`, `dragpath` or `hovertest`; the Debug build still answers `perchpost snapshot`. `scripts/make-beta.sh` refuses a binary that contains the channel |
| **P1-03** Debug logging out of Release | `IslandState.log` does nothing in Release and takes an autoclosure, so trace messages are never even built | Release binary contains none of the trace strings |
| **P1-04** README | Rewritten: features, requirements, build, permissions, layout, docs. Plus `CONTRIBUTING.md` and `CHANGELOG.md` | *Acceptance asks for a second reviewer: needs your read-through* |
| **P1-28** Unit tests | `Tests/PerchTests`, Swift Testing: 46 tests, 89 cases | `swift test` green; the beta script runs them and stops on a failure |

| **P1-12** Licence states | Trial (14 days), Perch Free, licensed; Ed25519 licence files checked offline; trial start kept in two places | Live: forged licence rejected; genuine licence activates and survives a restart; trial begun 15 days ago settles into Free; clearing preferences doesn't restart it. *"Survives Wi-Fi off": verification has no network code at all* |
| **P1-29** Feature gating | Five capabilities declare paid; one gate; trial allows everything | Live: forcing Free locks exactly the five, Licensed unlocks them; editing, timers (including by voice) and Brave's Now Playing refused; all four Settings panes show one line and Buy. Unit test pins the paid set |
| **P1-31** Downgrade keeps data | Gates sit where things start, never on saved data | Live: Licensed → Free → Licensed, design checksum identical throughout, Shelf item kept. Unit tests: Free never evicts Shelf items |

### What the tests cover

| Suite | Covers |
|---|---|
| Canvas geometry | Frames, camera housing, moving off the camera by the shortest route, settling a drop without overlaps, island size and symmetry, the page-dot footer, notchless screens |
| Magnet | Edge and centre snapping, the 12 pt gap, no snap when far, 4 pt resize grid, matching a neighbour's width, tidy: even gaps, centring, reading order, wrapping, menu-bar parts left alone |
| Layout model | Every widget and part token round-trips; unknown tokens rejected; a design encodes and decodes unchanged; **a design saved by an older Perch still loads** (data safety); widget size classes |
| Now Playing | Music apps, video apps, songs and videos in browsers, the reported media type, unknown apps, paused position |
| Voice grammar | Timers in seconds, minutes and hours; levels with caps and "%"; 9 common phrases; "and then" chains; one unreadable clause hands the whole sentence to the assistant; settings, apps, feedback |
| Live Activities | Partial-download names, final names, the countdown clock, activity priority |
| Licensing (16) | Trial length and expiry, licence beats trial, Free locks exactly the paid set, the paid set is the agreed one, every paid capability has its line, genuine/forged/foreign-key/wrong-version/garbage licences, email line breaks, the shipped key is valid, Shelf admission under Free and licensed |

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

## Added 5 October: share kit and built-in updates

- One-click installer with requirement checks and self-explaining pages (`scripts/make-installer.sh`).
- Built-in updater: signed feed, verified download, the same installer (interim for P1-09).
  Tested live against a local server: update found and announced; download verified and opened
  in Installer; a tampered download refused. *Not yet tested: a full install with an admin
  password, and the public feed (the `perch-updates` repo doesn't exist yet).*
- Share kit: 15-article help wiki, 17-slide deck, 2-minute narrated video, readme. Beta build 3.

## Fixed during week 2

- `build.sh --install` didn't restart Perch, so installs kept running the old process. This
  also meant the P1-02 check "Debug still answers the test tools" had hit the previous
  build; re-checked against a fresh process and it holds.
- The island's own "Edit Island…" and pencil skipped the gate; both now go through it.

## Open items for you

1. Read the README (completes P1-04).
2. Collect each tester's macOS version; that settles P1-32.
3. Decisions 7–11 (week 2): which already-free features become paid, Now Playing, the free
   Shelf, unlisted features, the signing key. Plus price, beta group and "Reflexes".
4. Back up `~/.perch-keys/licence-signing.key` (a password manager is fine).

## Next

Week 3: P1-30 free/paid map (needs decisions 7–10), P1-13 licence pane, P1-11 store; P1-14
onboarding starts.
