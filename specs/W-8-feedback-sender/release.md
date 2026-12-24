# W-8 Feedback sender: release notes for the lead (T-92)

Status: release checks run in the trial tree. Nothing committed, pushed, tagged, uploaded or published.

Trial tree: /private/tmp/claude-501/s/694256421171/scratchpad/w8/merge (main b3a464f plus W-8, built from a clean `.build`).
Commit file list: /private/tmp/claude-501/s/694256421171/scratchpad/w8/commit-files.txt (30 paths, relative to the repo root).

## Checks run

| Check | Result |
|---|---|
| `swift build` (clean, `.build` removed first) | Build complete. No warnings in the W-8 files. Existing warnings only, in QuitOnLastWindow.swift, TextGrab.swift, VitalsMonitor.swift, AddOnsSettings.swift. |
| `swift test`, run 1 | 567 tests in 81 suites passed. Exit 0. |
| `swift test`, run 2 | 567 tests in 81 suites passed. Exit 0. |
| `scripts/check-ax-timeouts.sh` | ok: all Accessibility calls go through AXHelpers.swift |
| `./build.sh` (release, universal arm64 and x86_64, signed "Perch Local Signing") | Built /private/tmp/claude-501/s/694256421171/scratchpad/w8/merge/Perch.app (release). Only the known "x86_64 deprecated for macOS 27.2" notice. |
| Release binary, test-channel strings | Absent. Searched for `app.perch.diagnostics`, `feedback:open`, `log:burst`, `ENERGY_PROBE`: 0 hits each, in the binary and in the bundled dylib. Positive controls ("Send feedback", "Waiting for your OK") do hit, so the search works. |
| `bash -n scripts/energy-check.sh` | ok (syntax only) |
| `scripts/energy-check.sh` | NOT run. It launches a separate energy build (Perch-Energy.app). |

Not run in this pass: `scripts/publish-update.sh`, `scripts/make-beta.sh`, `scripts/make-installer.sh`. They package or publish, so they belong to the lead's step.

## Changelog

`CHANGELOG.md` in the trial tree (not main): new "Added (25 December)" and "Changed (25 December)" blocks under [Unreleased], written in plain words from the spec. Main's CHANGELOG.md is unchanged, so the lead copies it across with the commit.

## File list summary (commit-files.txt, 30 paths)

New (17):
- Sources/Perch/Services: FeedbackBundle, FeedbackDelivery, IslandPicture, MacNames, PerchLog, ReportText, SendFeedbackModel (.swift)
- Sources/Perch/Views: SendFeedbackView.swift
- Tests/PerchTests: FeedbackBundleTests, FeedbackDeliveryTests, FeedbackQAPrivacyTests, FeedbackQAViewTests, FeedbackSafetyTests, IslandPictureTests, PerchLogTests, ReportTextTests, SendFeedbackTests (.swift)

Modified (13):
- CHANGELOG.md
- Sources/Perch: Brand.swift (comment only: "Where Send feedback addresses its email."), IslandState.swift, NotchController.swift, main.swift
- Sources/Perch/Services: ReportService.swift, UpdateService.swift
- Sources/Perch/Views: SettingsHelp.swift, SettingsIndex.swift (regenerated, 211 entries), SettingsKeywords.swift, SettingsView.swift
- Tests/PerchTests/FinderNewFileTests.swift (test-only timing fix, see below)
- scripts/energy-check.sh (wake-ups/s column, log off/on states, --wake-tolerance)

Deletions: none. Every tracked file in main (outside specs/ and .claude/) is present in the trial tree.

Main-only, not part of this change and not in commit-files.txt (the trial tree is `git archive HEAD`, so these untracked or ignored files are simply absent there):
- dist/ (gitignored)
- docs/Perch proposed updates at a glance.pptx (untracked)
- scripts/share-kit/contactsheet.swift, grabframes.swift, walkvideo.swift (untracked)

Items the lead should look at before committing:
- FinderNewFileTests.swift: `returnPostedWhenFinderStillFront` waited a fixed 0.3 s for a 0.05 s timer. It failed 4 of 6 full runs once the feedback tests ran in the same process. It now polls up to 5 s. Not a W-8 feature file. The reviewer (T-116, N1) said to keep it and record it here.
- Brand.swift: comment only.

## Proposed commit (not run)

Commands for the lead, in this order, from the main project folder. Do not run them without the user's yes.

```
git add <the 30 paths in commit-files.txt>   # copied from the trial tree into main first
git commit -F <file holding the message below>
git tag <version>                             # version to be decided by the lead
git push origin main                          # and the tag, if one is made
```

Before staging, copy the 30 paths from the trial tree into main and check `git status` shows only those paths (plus the untouched specs/ and main-only files).

Proposed commit message:

```
Feedback sender: send a bug, idea or glitch report from Perch

One "Send feedback" window replaces "Send Feedback..." and "Send Crash
Report..." in the menu and in Settings. Pick Bug, Glitch or Idea, write
what happened, and send it to the feedback address.

Nothing leaves your Mac until you press Send. "See exactly what will be
sent" shows the full report, the island picture, the activity log text
and the crash file names first. Cancel sends and saves nothing.

Optional extras, all off by default: a picture of the island only, the
small activity log, and the crash file (ticked when the window opens from
the crash prompt). Only crash reports are ever attached; hang and
diagnostic files are not, because they hold the computer name and app list.

Send opens a new mail to the feedback address with the zip attached. If
no mail app can take it, the zip is saved to Downloads and shown in
Finder with the address to email. Reports over 10 MB are trimmed, never
the typed text.

The readable report opens with a title, the send time, the words as
typed, what Perch noticed and a plain "This Mac" line. The activity log
keeps about 10 minutes of Perch's own fixed lines (at most 100 KB) and
never records clipboard, window titles, file names, web addresses, song,
calendar or message text. It is saved at most every 30 seconds, so it
adds no wake-ups. No server and no key are involved.

Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>
```

Attribution note: the task asked for "Claude Opus 5.5" on the last line. The model that prepared this is Haiku 5.5, so the line above says that. Change it if the lead wants a different line.

## Checks not done live (still open)

- Real Mail hand-off: the Send path was tested with a fake sharing service only. No mail was sent and Mail was not opened.
- Downloads fallback and Finder reveal: tested with fakes. Not run on the real Finder.
- Keyboard and VoiceOver: Command-Return, Return and Tab-in-the-text-box are covered by tests. Tab order across all controls, Space, Escape and VoiceOver labels were not checked live.
- Energy run: `scripts/energy-check.sh` not run. The log's no-timer and batched-write behaviour is covered by unit tests only.
- The window itself was not seen on screen in QA (no screen-recording access there). The island picture's accuracy and the crash prompt click were not run live.
- The changelog wording was checked by reading, not by a reader test.
