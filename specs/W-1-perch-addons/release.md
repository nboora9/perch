# W-1 Perch add-ons: release prep (T-21)

Date 2026-12-24. Branch main, 4 commits ahead of origin (not pushed; nothing here pushes).
Status: READY TO COMMIT, GATED. T-21 is blocked on the QA gate (see "Gate" below). Nothing was staged, committed, tagged or pushed.

## Gate

The release procedure needs every other task done, all ACs passing in qa-report.md, and no blockers in review.md.

- T-19 (QA, all ACs) is blocked: AC-5 (Accessibility revoke/grant), AC-8, AC-9 (Finder live), AC-11, AC-12, AC-14 (⌥ hold/release), AC-30 (live conflict) not run; agent-animation energy states "wing: words" 1.10% and "Agent waiting for you" 1.30% over the 1% limit.
- T-42 (QA, energy speed-ups) is blocked: AC-32 (live ps count) and AC-38 (Ctrl-C) not run; the energy script exits 1 on the same two agent states.
- T-20 (review) is done: no blockers after the T-71 re-review.
- The user's hands-on keyboard check is in progress.

The lead's brief says the user agreed to commit the Add-ons work now, with the agent-animation energy fix as a separate commit after their check. That agreement is recorded here, but the board gate still fails, so T-21 is moved to blocked until the lead records the QA exception. The commit plan below is ready for that case.

Note on qa-report.md: it was written before T-71 and T-72 (it counts 244 tests). The current count is 256 Swift Testing tests in 48 suites plus 3 XCTest. Its energy footnote says "FAIL: 3 state(s)"; the table has two OVER rows and one "Mac in use" row that does not count.

## Checks run today (2026-12-24, working tree as it stands)

| Check | Result |
|---|---|
| `swift build` (after `swift package clean`) | Build complete |
| `swift test`, run 1 | 256 tests in 48 suites passed, plus 3 XCTest (VitalsCacheTests), 0 failures |
| `swift test`, run 2 | same: 256 passed, 0 failures |
| `swift build -c release` | Build complete |
| `strings` on the release binary (`.build/out/Products/Release/Perch`) | 0 hits for `AddOnDiagnostics`, 0 for `app.perch.test`, 0 for `addon:` |
| `scripts/check-ax-timeouts.sh` | exit 0 ("all Accessibility calls go through AXHelpers.swift") |
| `plutil -lint Resources/Info.plist` | OK |
| `python3 -I scripts/settings-index.py`, run twice | 201 entries both times; output byte-identical to the working-tree SettingsIndex.swift (idempotent) |
| Add-ons-only split build (scratch copy, energy files reverted to HEAD) | Build complete; 255 Swift Testing tests pass, 0 failures |

Not run: the energy check script (needs an idle Mac and about 6 minutes; QA already ran it and it failed on the agent-animation states), live keyboard checks, Ctrl-C.

## Release note (user-facing, plain words)

**Next Perch release: Add-ons from Windows, and a lighter island.** (Version number not set; the lead chooses it.)

- **Add-ons.** Six small optional tools for habits you may miss from Windows. All are off until you switch them on in Settings › Add-ons:
  - Cut and paste files in Finder (⌘X, then ⌘V).
  - Mouse wheel scrolls the Windows way.
  - Quit an app when you close its last window.
  - Snap windows with the keyboard.
  - New text file from Finder (⌃⌥N).
  - Window switcher (⌥Tab).
  The welcome tour offers them as its last step.
- **Copy Text in Image.** Right-click a picture on the Shelf to copy the text in it. It reads on your Mac, and says "No text found" when there is none.
- **Shortcut in use.** If another app already holds a shortcut Perch wants, Settings says so instead of doing nothing.
- **Lighter on energy.** The Vitals page reads the process list less often, the Today page updates once a minute, and the disk-space reading and app icons are reused. The island does less work when these pages are open.
- **Permission wording.** The Accessibility and Apple Events text now says what Perch does with Finder and audio.

Withdrawn: a volume slider for each app. It is not in this release. Its code is removed, and nothing from it runs.

## Changelog

Added to CHANGELOG.md under [Unreleased] as "Added (24 December)" and "Changed (24 December)". The entry is the release note above, in changelog form. CHANGELOG.md is listed in the second commit below.

## Files

### Commit A: Add-ons (files that belong to this commit)

Tracked, modified (from `git diff --stat`):
- Resources/Info.plist (permission wording, REQ-34)
- Sources/Perch/NotchController.swift (start AddOnCenter, test channel hooks, energy-probe state keys)
- Sources/Perch/Preferences.swift (addonsOn)
- Sources/Perch/Views/ExpandedView.swift (Copy Text in Image menu and caption; also contains the Last played icon cache hunk, REQ-39, which stays here, see note)
- Sources/Perch/Views/Onboarding.swift (add-ons tour step)
- Sources/Perch/Views/SettingsHelp.swift
- Sources/Perch/Views/SettingsIndex.swift (generated)
- Sources/Perch/Views/SettingsKeywords.swift
- Sources/Perch/Views/SettingsView.swift (Add-ons pane)
- scripts/settings-index.py

Untracked, new:
- Sources/Perch/AddOns/ (AXHelpers.swift, AddOn.swift, AddOnDiagnostics.swift, EventTaps.swift, FinderCut.swift, FinderNewFile.swift, MouseScroll.swift, QuitOnLastWindow.swift, ShortcutConflicts.swift, WindowSnap.swift, WindowSwitcher.swift)
- Sources/Perch/Services/TextGrab.swift
- Sources/Perch/Views/AddOnsSettings.swift
- Tests/PerchTests/AccessibilityTimeoutTests.swift
- Tests/PerchTests/AddOnTests.swift
- Tests/PerchTests/FinderNewFileTests.swift
- Tests/PerchTests/ShortcutConflictTests.swift
- Tests/PerchTests/TextGrabFeedbackTests.swift
- scripts/check-ax-timeouts.sh

Verified: the split scratch copy (this tree with SystemMonitor, VitalsMonitor, TodayPage, VitalsTests and VitalsCacheTests reverted to HEAD) builds and passes its tests, so commit A stands on its own. The ExpandedView icon-cache hunk is the only energy code in commit A. Splitting it out needs hunk-level staging (`git add -p`, which the environment does not support), and it compiles and passes in the split build, so it stays in A.

### Commit B: energy speed-ups and the release note (after the user's hands-on check and the energy fix)

- Sources/Perch/Services/SystemMonitor.swift (DiskSpace shared reading, REQ-37; battery read exposed)
- Sources/Perch/Services/VitalsMonitor.swift (system-process list and path caches, REQ-35, REQ-36)
- Sources/Perch/Views/TodayPage.swift (battery read once, minute clock, REQ-38)
- Tests/PerchTests/VitalsTests.swift (DiskSpaceCacheTests)
- Tests/PerchTests/VitalsCacheTests.swift (new, REQ-35, REQ-36; 3 XCTest)
- scripts/energy-check.sh (stricter reporting, REQ-40, REQ-41)
- CHANGELOG.md (both entries)

### Must NOT go in either commit

- scripts/share-kit/ (contactsheet.swift, grabframes.swift, walkvideo.swift are untracked marketing helpers; the spec puts them out of scope; the other share-kit files are already tracked and unchanged)
- docs/Perch proposed updates at a glance.pptx (untracked deck, not part of this release)
- specs/ as a whole: specs/W-3-perch-edit-gate/, specs/W-5-starter-packs/, specs/W-6-better-widgets/ belong to other work items. Specs for W-1 (specs/W-1-perch-addons/) are project records; commit them only if the lead wants them in history, and then as a separate docs commit.
- dist/ (gitignored; holds installers and beta zips)
- .claude/ (team hooks and settings; hooks/.feedback-read-lines and the edit-gate files are ignored; .claude/settings.json and hooks/perch-feedback.sh are tracked and unchanged)
- .build/, *.app, *.dmg (gitignored)

## Commands (prepared, NOT run; nothing is pushed or tagged)

Commit A, Add-ons:

```
cd "/Users/nishantboora/Documents/My Projects/Perch" && git add Resources/Info.plist Sources/Perch/NotchController.swift Sources/Perch/Preferences.swift Sources/Perch/Views/ExpandedView.swift Sources/Perch/Views/Onboarding.swift Sources/Perch/Views/SettingsHelp.swift Sources/Perch/Views/SettingsIndex.swift Sources/Perch/Views/SettingsKeywords.swift Sources/Perch/Views/SettingsView.swift scripts/settings-index.py scripts/check-ax-timeouts.sh Sources/Perch/AddOns Sources/Perch/Services/TextGrab.swift Sources/Perch/Views/AddOnsSettings.swift Tests/PerchTests/AccessibilityTimeoutTests.swift Tests/PerchTests/AddOnTests.swift Tests/PerchTests/FinderNewFileTests.swift Tests/PerchTests/ShortcutConflictTests.swift Tests/PerchTests/TextGrabFeedbackTests.swift && git commit -m "Add-ons from Windows: six optional tools and Copy Text in Image" -m "Six add-ons, all off until switched on in Settings > Add-ons: cut and paste files in Finder, Windows-style mouse wheel, quit an app when its last window closes, keyboard window snapping, New text file from Finder, and window switcher. Copy Text in Image on the Shelf. Shortcut conflicts are reported. Accessibility calls are time-limited and never stall the island. Debug-only test channel, not in release builds." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Commit B, energy speed-ups and changelog (run after the agent-animation energy fix and the user's hands-on check):

```
cd "/Users/nishantboora/Documents/My Projects/Perch" && git add Sources/Perch/Services/SystemMonitor.swift Sources/Perch/Services/VitalsMonitor.swift Sources/Perch/Views/TodayPage.swift Tests/PerchTests/VitalsTests.swift Tests/PerchTests/VitalsCacheTests.swift scripts/energy-check.sh CHANGELOG.md && git commit -m "Lighter on energy: Vitals caches, shared disk reading, Today page and icon reuse" -m "Vitals reads the system process list every 14 s and remembers each app's path. The Today page reads battery health once and updates the clock once a minute. Disk space is read once a minute and shared. Last played icons are looked up once. The energy check reports every state and exits non-zero when one is over the limit. Changelog updated." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Attribution: commits use the session attribution line, Co-Authored-By: Claude Opus 5.5.

Not prepared (for the lead, after the user approves): `git push` and any tag or publish step. Nothing here runs them.

## Open items (carried into the release, not fixed here)

1. Agent-animation energy: "Agent working, wing: words" 1.10% and "Agent waiting for you" 1.30%, both over 1%. Pre-existing: agent code is unchanged since HEAD. Separate task, after the user's check. Not a W-1 add-on or speed-up state.
2. Keyboard live checks (user hands-on, in progress): ⌘X and ⌘V cut, ⌃⌥N in Finder, ⌥Tab hold and release, snap frames, conflict message.
3. Withdrawn: volume for each app. Removed from code, UI, search and Info.plist. The spec's "Status note" still names the deleted AppVolumes and AppVolumeMenu files; fix it in the spec when the lead next edits it.
4. Review items still open (not blocking per review.md): R1 quit may rarely fire, because Core Graphics counts ordered-out windows (QA AC-11 live check); R2 the switcher's 0.5 s budget may cut the list on a busy desktop; R3 (5 s Accessibility timer) appears addressed by T-72 but is not re-reviewed.
