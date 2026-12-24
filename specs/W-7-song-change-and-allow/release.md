# W-7 Release prep (T-84)

Prepared 2026-12-24 by the release role. Nothing in main was edited and no git write, launch, install or energy check was run. The trial tree is `/private/tmp/claude-501/s/694256421171/scratchpad/w7/merge`.

## Status: not ready to commit yet
- T-98 ("Fix review items") is in review. Its fixes were not re-reviewed and QA did not re-test them (see "T-98 status"). The release gate in the release procedure requires every other task to be done, so T-84 is set to blocked until T-98 is reviewed and re-tested.
- The commit plan below is ready to run once that gate is cleared.

## Which copy is final
- `w7/combined` is the final code. It is identical to `w7/T-98` across the whole tree (`diff -rq` empty, excluding `.build`). T-98 was folded into combined at 08:42, after QA (08:36) and review (08:41) had already run on the T-80 + T-81 code.
- `w7/T-80` and `w7/T-81` are superseded for every file they share with combined.

## Seed base
- Base is commit `8a15afe` (2026-12-21). The copies were seeded at 03:17 on 2026-12-24 and contain no commit after 8a15afe, so that is the last commit before seeding.
- Main equals the base for all 8 modified W-7 files: `git diff 8a15afe HEAD -- <those 8 files>` is empty. Byte-equal check: `w7/base/` (from `git show 8a15afe:<path>`) matches main for each of them.
- The copies also carry older, unrelated pre-seed work (AddOns, TextGrab, Preferences, NotchController, VitalsMonitor, SystemMonitor, Settings panes, TodayPage, scripts, Info.plist, CHANGELOG, and many tests). None of it is taken. Main has since moved past it in 2c0658e and 3be06e7.
- No AppVolumes code is in the W-7 files. (AppVolumes exists on main in NotchController, Preferences, SettingsView and UsageStore; those are not touched.)

## Merge plan against current main
Whole-file replacements (main equals the base for each, so no main changes are lost; content from `w7/combined`):
1. `Sources/Perch/Services/MediaController.swift`
2. `Sources/Perch/Services/MediaLog.swift`
3. `Sources/Perch/Services/AgentCenter.swift`
4. `Sources/Perch/Services/AgentLink.swift`
5. `Sources/Perch/Services/AgentModel.swift`
6. `Sources/Perch/Services/AgentIntegrations.swift`
7. `Sources/Perch/Views/AgentViews.swift`
8. `Sources/Perch/Views/AgentsSettings.swift`

New files (none exist on main):
9. `Sources/Perch/Services/AgentLog.swift`
10. `Tests/PerchTests/AgentAllowTests.swift`
11. `Tests/PerchTests/SongChangeTests.swift`

Shared-file hunks: none needed. No W-7 file changed on main after the base, so there is nothing to merge hunk by hunk. The apply script checks each replaced file against the base and aborts if it differs: `w7/apply-plan.sh`.

Changed files in the trial tree versus main: those 11 files plus `CHANGELOG.md` (the new section below). Nothing else.

## Trial results (trial tree, fresh copy of main including scripts/, excluding .git and .build)
- `swift build`: Build complete, exit 0 (fresh build, 68.6 s user). 5 compiler warnings, all in files outside W-7 (AddOnsSettings.swift, VitalsMonitor.swift, TextGrab.swift, QuitOnLastWindow.swift). Zero warnings in the 11 W-7 files.
- `swift test` (full suite): exit 0, **462 tests in 69 suites passed**, no failures, no recorded issues. Log: `w7/test.clean.log`.
- W-7 suites on their own (`swift test --filter 'SongChangeTests|AgentAllowTests'`): **27 tests in 2 suites passed** (SongChangeTests 12, AgentAllowTests 15).
- `scripts/check-ax-timeouts.sh`: `ok: all Accessibility calls go through AXHelpers.swift`, exit 0.
- Not run, on purpose: energy-check.sh, any Perch launch, `./build.sh --install`, defaults.

## T-98 status
- Board note on T-98 (developer): "F-1..F-7 fixed in AgentCenter, AgentLog, MediaLog, MediaController, AgentViews; tests: SongChangeTests (@MainActor), AgentAllowTests +2 (AC8 stop replay, AC9 expiry)".
- Reviewed: no. review.md (T-83) covers the T-80 + T-81 code only and has no section for T-98. T-98 has no reviewer note.
- QA re-test: no. qa-report.md (T-82) tests the T-80 + T-81 code. Its test run (311 tests) predates T-98.
- What I did: the trial run above is the only full test run on the T-98 code. It is my own check, not QA, and it does not verify the review fixes' behaviour beyond the tests passing.
- Review items F-1 to F-5 in review.md: the developer says they are fixed. The reviewer has not confirmed this. F-6 and F-7 (nits) and the test-controller leftovers in F-8 are not covered by any note.
- AC-6 golden literal: the T-80 note says it was recorded before the isWebPlayer change ("AC-6 golden recorded pre-fix"). I could not check that from the copies (no history); it rests on the developer's note.

## Manual and energy checks (not run)
- M-1 to M-5 from qa-report.md (DEBUG replay, Brave + YouTube Music, Music/Spotify look, VS Code card, VoiceOver, stale hook file) are not run.
- scripts/energy-check.sh before and after (idle, agent states, song change) is not run.
- The user's OK on 2026-12-24 ("okay on the song change" and the Allow hand checks) is recorded on T-84. I cannot tell which build the user checked. If it was before T-98, the user should re-check the T-98 build before the release.

## Known gaps to report
- Review F-2 (expired request now shows the Waiting form, per REQ-9) and F-1 (a Stop during a live request) need the reviewer's confirmation on T-98.
- VS Code: whether the VS Code extension honours the hook's answer is not proven from code; the unanswerable-host rule is the user-approved fallback. M-3 decides whether the VS Code entry can be dropped.
- Intermittent "1 issue" seen once by QA (not in the W-7 tests per the reviewer) did not reproduce in my single full run. Not attributed.
- `docs/RULES.md` names `release.sh`, which does not exist in scripts/. The release script in scripts/ is `publish-update.sh`, which needs `CFBundleVersion` raised in Resources/Info.plist first. Neither is done here.

## CHANGELOG entry (added to the trial tree's CHANGELOG.md, not to main)
Section placed under `[Unreleased]`, before `### Changed (6 October)`:

```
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
```

Trial CHANGELOG.md differs from main only by this section (`diff` shows a single added block at line 26). The lead copies it into main when committing.

## User-facing release note
Song changes in browsers (YouTube Music in Brave, for example) now look the same as in Music and Spotify: one cover animation per song, with no doubled cover. In AI Agents, Allow and Deny work whenever Perch can reach the agent. When Perch can't answer a request, such as Claude Code running in VS Code, the card says "Waiting for your OK in" that app and its button takes you there, rather than showing an Allow that does nothing. Stale Claude Code or Codex hooks are reported in AI Agents settings with a reinstall button.

## Files to commit (exact, from main's working tree)
```
Sources/Perch/Services/AgentLog.swift              (new)
Sources/Perch/Services/AgentCenter.swift
Sources/Perch/Services/AgentLink.swift
Sources/Perch/Services/AgentModel.swift
Sources/Perch/Services/AgentIntegrations.swift
Sources/Perch/Services/MediaController.swift
Sources/Perch/Services/MediaLog.swift
Sources/Perch/Views/AgentViews.swift
Sources/Perch/Views/AgentsSettings.swift
Tests/PerchTests/AgentAllowTests.swift             (new)
Tests/PerchTests/SongChangeTests.swift             (new)
CHANGELOG.md                                       (copy the trial tree's file over main's first)
specs/W-7-song-change-and-allow/spec.md
specs/W-7-song-change-and-allow/design.md
specs/W-7-song-change-and-allow/decisions.md
specs/W-7-song-change-and-allow/qa-report.md
specs/W-7-song-change-and-allow/review.md
specs/W-7-song-change-and-allow/release.md
```
Do not add anything else. In particular, not `.claude/`, `Perch.app/`, `scripts/share-kit/`, the untracked `specs/W-3…`, `W-5…`, `W-8…`, `specs/plans/`, `specs/research/`, `specs/TODO.md`, or the `docs/*.pptx`. Those belong to other work.

## Commit message (repo style: "Area: summary")
```
Song change and Allow: one animation in browsers, Allow that works

Browser song changes (YouTube Music in Brave, and the other listed browsers
and their web apps) now run the same single animation as Music and Spotify.
A change reported in steps (title, then artist and album, then cover) is one
change; a late cover appears without a second animation; an old cover sent
again is not animated back in. Music and Spotify are unchanged.

AI Agents: Allow and Deny answer a request only while Perch's connection to
the agent is open. When Perch cannot answer (Claude Code in VS Code, chat
apps, scripts, a closed connection), the card says "Waiting for your OK in
<app>" and its button brings that app forward. Other activity from the same
session no longer cancels a waiting request. Settings say "Needs reinstall"
for stale hooks.

Tests use fake feeds and stub connections; they never touch real media,
agents or VS Code.

Co-Authored-By: Claude Haiku 5.5 <noreply@anthropic.com>
```
Attribution note: the lead's brief asked for `Co-Authored-By: Claude Opus 5.5`. The attribution reminder for this session asks for Haiku 5.5, and the model that wrote this is Haiku 5.5, so I used Haiku. Change the line if the lead has a different instruction from the user.

## Commands to run (listed, NOT run)
```
cd "/Users/nishantboora/Documents/My Projects/Perch"
cp "/private/tmp/claude-501/s/694256421171/scratchpad/w7/merge/CHANGELOG.md" "./CHANGELOG.md"
git add Sources/Perch/Services/AgentLog.swift Sources/Perch/Services/AgentCenter.swift Sources/Perch/Services/AgentLink.swift Sources/Perch/Services/AgentModel.swift Sources/Perch/Services/AgentIntegrations.swift Sources/Perch/Services/MediaController.swift Sources/Perch/Services/MediaLog.swift Sources/Perch/Views/AgentViews.swift Sources/Perch/Views/AgentsSettings.swift Tests/PerchTests/AgentAllowTests.swift Tests/PerchTests/SongChangeTests.swift CHANGELOG.md specs/W-7-song-change-and-allow/
git commit -F <file holding the commit message above>
# Not yet, and only if the lead decides so:
# git tag v<version>                       (no version chosen; RULES.md expects release.sh, which is absent)
# git push origin main
# scripts/publish-update.sh "<one line>"   (needs CFBundleVersion raised first; publishes to the public updates repo)
```
Note: `git add specs/W-7-song-change-and-allow/` adds the folder, which holds only the six files listed above at the moment of writing. Check `git status` before committing.

## Outstanding before commit
1. T-98 reviewed and re-tested (reviewer and QA), or the lead explicitly accepts the gap.
2. The user confirms the T-98 build (or re-checks the song change and VS Code Allow card) if the 2026-12-24 OK predates T-98.
3. M-1 to M-5 and energy-check.sh run, or the lead accepts them as not run.
4. Version and tag decision, and whether to publish.
