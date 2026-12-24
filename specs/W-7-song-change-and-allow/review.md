# W-7 Review (T-83)

Reviewed: the combined copy `/private/tmp/claude-501/s/694256421171/scratchpad/w7/combined` against `main`, for MediaController.swift, MediaLog.swift, AgentCenter.swift, AgentLink.swift, AgentModel.swift, AgentIntegrations.swift, AgentLog.swift (new), AgentViews.swift, AgentsSettings.swift, SongChangeTests.swift (new), AgentAllowTests.swift (new). Line numbers below are in the combined copy.

**Verdict: no blockers.** Every change maps to a requirement and every requirement has code and a test. There are five should-fix items below, and the manual checks (M-1..M-5) and the energy check are still open from QA.

## Traceability

| REQ | Files (combined copy) | Test |
|---|---|---|
| REQ-1 | MediaController.swift: `MediaKind.isWebPlayer`, used in `settle`, `apply` (linger), `republish` (artworkID) | SongChangeTests AC1_* |
| REQ-2 | MediaController.swift: `artworkID = bundle|title` for web players, so later artist/album only re-arm `settle` | AC2_aStepByStepChangeIsOneChange |
| REQ-3 | MediaController.swift `settle`/`commitTrack` (unchanged logic, now reached by web apps); MediaClock seam | AC3_* |
| REQ-4 | MediaController.swift `receive` (new "old-again ignored" rule after commit; `isWebPlayer` in the pre-commit rule) | AC4_* |
| REQ-5 | No view change. One `artworkKey` change per song, so each `TrackArtwork` swaps once | AC5_* (model level only) |
| REQ-6 | MediaController.swift: Music/Spotify take none of the changed branches | AC6_musicAndSpotifyAreUnchanged (golden) |
| REQ-7 | AgentLink.swift (`AgentReplyChannel`, `isOpen`), AgentCenter.swift `handle`, `answer -> .sent`; AgentViews.swift `answer()` closes on `.sent` | AC7_* |
| REQ-8 | AgentCenter.swift `apply` (only `.started`/`.ended` release); AgentModel.swift `AgentLedger.apply(holdWaiting:)` | AC8_* |
| REQ-9 | AgentModel.swift `AgentAnswerPolicy`, `AgentHost`; AgentCenter.swift `cardForm`, `hostName`, `canOpen`, `goThere`, `activate`; AgentViews.swift go-there form, `waitingText`, `rowLine` | AC9_* |
| REQ-10 | AgentCenter.swift `answer` (closed: nothing sent, `drop(closeCard: false)`, `.couldNotAnswer`); AgentViews.swift | AC10_* |
| REQ-11 | AgentModel.swift `installState`; AgentIntegrations.swift `.needsReinstall`; AgentsSettings.swift button and status line; AgentViews.swift `AgentsTile.words` | AC11_* |
| Test safety / M-3 evidence | MediaController.swift `live`, `MediaClock`, DEBUG `feedTrack`/`feedArtwork`; MediaLog.swift `tap`; AgentLog.swift (new); AgentCenter.swift seams (`isFront`, `approveFromNotch`, `activateHost`), DEBUG `injectRequest` | aTestControllerDoesNotControlMedia, debugLogNeverHoldsTheCommand |

Scope: no unexplained changes. The small extras are all in design.md: `AgentCenter.stop()` now clears `onClose` before replying, there is a `name(_:)` helper for log lines, and `open(_:)` was refactored onto `goThere`/`activate`.

## Specific checks requested

- **Socket `isOpen` peek (AgentLink.swift:200-210): thread-safe.** `finished` is read and `recv(MSG_PEEK|MSG_DONTWAIT)` runs inside `queue.sync`, on the same serial queue that sets `finished` and closes the fd (the cancel handler). So the code never peeks a closed or reused fd. Callers are on main (`handle` via `DispatchQueue.main.async` from `acceptAll`, and button presses). Nothing on the agents queue does `DispatchQueue.main.sync`, so main→queue sync cannot deadlock. The check runs once on arrival and once per press, never per frame. EOF→closed, data or EAGAIN/EINTR→open, and any other error→closed are all correct. The race left after the peek is the one accepted in design risk 10.
- **No command text logged: confirmed.** AgentLog lines hold only the tool, event name, host bundle id, reason and outcome. `debugLogNeverHoldsTheCommand` asserts this. In release builds `note` is an empty `@autoclosure`, so the string is never even built. The log is DEBUG-only and lives in the per-user `$TMPDIR`.
- **Hook reply format: unchanged.** Allow and Deny still send `AgentHookConfig.decision(allow:tool:)` and every other path sends `reply(nil)`. The socket is still mode 0600 with a `getpeereid` uid check.
- **Tests never touch real media, agents or VS Code: confirmed.** `MediaController(live: false)` skips the bridge, polling, observers, BrowserTabTitles, isFullScreen, every transport command, UserDefaults writes and AudioLevels. `next()`/`previous()` reach the guarded `command`. AgentAllowTests build `AgentCenter()` without `start()`, use `StubChannel` and stub `activateHost`/`isFront`/`approveFromNotch`, and write settings only to temp files. Two small leftovers are listed under F-8.

## Findings (most severe first)

### F-1 should-fix: a Stop that arrives while a request is live is dropped for good
`AgentModel.swift:305-308` (`if hold { return s }`) and `AgentCenter.swift:165-168`.
Problem: with a live request, `.finished`/`.failed` are discarded, not deferred. When the request later ends through `withdraw` (connection closed), `ledger.resume` sets the session to `.working`, and nothing replays the lost result.
Scenario: the hook stays open after the turn ends. Examples are an interrupt in the agent that doesn't kill the hook process, or an agent whose answer UI doesn't cancel the hook. The Stop is swallowed. 585 s later the hook times out, and the session shows "Working" with a spinner until the next prompt. The done card and result line are never shown.
Fix: remember the swallowed `.finished`/`.failed` event per session and apply it in `withdraw`/`release` once no request is left. Simpler alternative: treat `.finished`/`.failed` as "request over" (release and close the card). That would need a spec change, because AC-8 names "finished" explicitly.

### F-2 should-fix: an expired request closes the card instead of showing the "Waiting for your OK" form
`AgentCenter.swift:128-131` → `withdraw` → `drop(id)` (closeCard true).
Problem: REQ-9 lists "the request was ... expired" as a case where the card shows "Waiting for your OK in <app>" with Open. When the hook gives up at 585 s, the connection closes and the card is removed. Perch then also marks the session working (`withdraw` → `ledger.resume`), even though the agent is now waiting on its own prompt.
Scenario: the user leaves the card for 10 minutes. The hook times out, Claude Code shows its own prompt, and the island shows nothing about it.
Fix: Perch cannot tell "answered in the agent" from "expired". One option: on close, if `Date() - approval.asked` is close to the hook timeout (585 s), use `drop(closeCard: false)` and leave the session waiting. The other option is to record that this case closes the card on purpose (design.md says "drop and close the card") and update REQ-9 through the pm. No AC covers it today.

### F-3 should-fix: the test controller still applies the Preferences rules
`MediaController.swift:515-525`.
Problem: design.md says `live == false` means "no Preferences gating". The code forces `kind = .music` but still reads `Preferences.shared.nowPlayingSources`. If that is ever `.musicApps` in the test process (another test sets it, or the test runner's defaults domain has it), every browser song test hides the track and fails. Today the default is `.music` and no test sets it, so the tests pass.
Fix: `if live { ...reason checks... }`, or treat `!live` as `.everything`.

### F-4 should-fix: shared static log taps and an off-main song suite
`MediaLog.swift:12`, `AgentLog.swift:12`, `SongChangeTests.swift` (`SongRig.init`/`deinit`), `AgentAllowTests.swift` (`init`).
Problem: both taps are unsynchronised global `static var`s. The "Song change" suite is not `@MainActor`, so MediaController, which is documented main-queue-only, and AppKit image drawing (`fingerprint`, `cover()`) run on pool threads. `MediaLog.tap` is also set and cleared from those threads. `AgentLog.tap` is never reset after AgentAllowTests. Any other suite running in parallel that logs (now, or a future TrackArtwork or agent test) would write into another test's array from a different thread. That is a data race that can corrupt the array or change `keyLines` counts.
Fix: mark the Song change suite `@MainActor`, reset `AgentLog.tap = nil` when done (a `deinit` on a final-class helper), and make the taps `@MainActor` or lock-protected.

### F-5 should-fix (energy): an app lookup on every redraw
`AgentCenter.swift:224-228` (`hostName`), called from `AgentCardView.headline`/`buttons` (`form` is computed twice per render) and `AgentRow.rowLine` (AgentViews.swift:451).
Problem: `hostName` always calls `displayName(bundle:)`, which is `NSWorkspace.urlForApplication`, a LaunchServices query. It does this even for bundles in the fixed table, where the result is thrown away. AgentRow now does it for every waiting session on each re-render.
Fix: check `AgentHost.isKnown` first and look up only for unknown bundles, or cache names per bundle id. This also removes the LaunchServices lookup for `com.microsoft.VSCode` from the tests.

### F-6 nit: two different words for the same connection status
`AgentViews.swift:582`: AgentsTile still says "Connected" for `.on`, while Settings now says "Working". Use one word in both places.

### F-7 nit: `canAnswer` is only "the request still exists"
`AgentCenter.swift:209`: design said "exists && channel open (cached)". In practice it's the same, because a closed connection withdraws the request. The row's `if let approval, agents.canAnswer(...)` check is therefore redundant. Fine as is; worth a comment.

### F-8 nit: the test controller still reads a few things
- `MediaController` property initialisers still read `UserDefaults.standard` `recentPlayed`/`lastPlayed` before `init` clears them. In `swift test` that is the test runner's defaults domain, not Perch's, so the user's history is not read.
- `appName` calls NSWorkspace, a read-only lookup.

Both are harmless, but they don't match the design's "no UserDefaults reads".

### F-9 note (merge): the combined copy has older add-on files
The copy's `AddOns/AddOnDiagnostics.swift`, `FinderCut.swift`, `QuitOnLastWindow.swift`, `WindowSwitcher.swift` and their tests are older than the working tree (other unmerged work). Merge only the 11 W-7 files, and re-run `swift test` on the merged tree.

## Intermittent "1 issue" (QA)

I ran `swift test` in the copy 12 times: 6 normal runs and 6 with every CPU core loaded (`yes` × ncpu). All 12 passed 311/311, so I could not reproduce or attribute the failure.
- The W-7 tests run on a virtual clock and stubs and have no wall-clock assertions. F-4 is the only theoretical W-7 race.
- QA's failure happened on the first run after a build (a cold process). The suite has several wall-clock assertions in other work (add-ons) that are the likely cause:
  - `FinderNewFileTests.newFileRequestRunsOffMainAndReportsFailure`: `#expect(Date().timeIntervalSince(start) < 0.2)`. This is the most likely one, because a cold first call can exceed 0.2 s.
  - `AccessibilityTimeoutTests.switcherListHasATotalTimeCap` (`took < 0.85`) and `childElementCallsTimeOut` (`< 0.5`, twice).
  - `TextGrabFeedbackTests.messageClearsAfterTimeout` (a 0.2 s timer checked after a 0.7 s sleep) and `nextAttemptClearsAndOldTimerIsIgnored`.

Recommendation: those owners should widen the bounds or use an injected clock. Next time it fails, rerun with `swift test 2>&1 | tee` and grep for `recorded an issue`.

## Still open (not code)
- M-1..M-5 manual checks and `scripts/energy-check.sh` were not run.
- The AC-6 golden literal cannot be confirmed as recorded before the `isWebPlayer` change, because the copy has no history.
- The VS Code entry in the unanswerable-hosts list (design risk 1) still needs the user's M-3 check.

---

# Re-review of T-98 (fixes for F-1..F-7), 2026-12-24

Reviewed: the T-98 changes (the diff between the pre-T-98 copies `w7/T-80` and `w7/T-81` and the final `w7/combined`), the 11 W-7 files in the trial tree `w7/merge` compared with main at 3be06e7, and the merge plan in release.md. I only read files. I did not run a build or tests, because QA is re-testing in the merge tree at the same time. The release role's full run (462 tests passed) is the latest test evidence.

**Verdict: no blockers.** F-1 to F-7 are fixed. Two new nits are listed below.

## Merge plan check
- For all 8 replaced files, `git diff 8a15afe HEAD` is empty, main's working tree equals HEAD, and `w7/base` equals `git show 8a15afe`. Replacing each whole file therefore loses nothing from main.
- In `w7/merge`, all 11 W-7 files are byte-equal to `w7/combined`. None of the 3 new files exist at HEAD.
- `diff -rq` between main and merge (ignoring .git and .build) shows only those 11 files plus CHANGELOG.md, which gains one added block. The merge takes no older pre-seed work.
- No AppVolumes code appears in any of the 11 files (checked with grep).

## Fix check
| Item | Fix (combined copy) | Verdict |
|---|---|---|
| F-1 Stop lost during a live request | AgentCenter.swift:54,164-171,215,257-283: `pendingStop` records a Stop or failure that arrives while a request is open. It is replayed through `apply` when the last request of that session is released or withdrawn. It is cleared on a new prompt, on session end, and on Allow or Deny sent. Test: `AC8_stopDuringARequestShowsWhenTheConnectionCloses`. | Fixed. Only `Stop` and `StopFailure` map to finished/failed (subagent stops are excluded, AgentModel.swift:171-176), so a parallel tool cannot cause a false "done". The `.started` and `.ended` paths clear `pendingStop` before `release`, so nothing is replayed twice. |
| F-2 expired request closed the card | AgentCenter.swift:275-283: if the request was asked at least 570 s ago (`hookTimeout - 15`), the card stays open in the go-there form and the session stays waiting. Test: `AC9_expiredRequestKeepsTheCardAndTheSessionWaiting`. | Fixed, and it matches REQ-9. The 15 s margin covers the gap between the hook's own 585 s deadline (AgentLink.swift:107) and Perch's `asked` time. |
| F-3 test controller used the source preference | MediaController.swift:524-526: `if !live {}` skips every "hide" rule. | Fixed. |
| F-4 log taps not thread-safe, song suite off main | MediaLog.swift and AgentLog.swift: the tap sits behind an NSLock. SongChangeTests: `SongRig` and the suite are `@MainActor`. AgentAllowTests: `LogSink.deinit` clears `AgentLog.tap`. | Fixed. |
| F-5 app lookup on every redraw | AgentCenter.swift:237-246: known hosts come from the fixed table with no LaunchServices call. Unknown hosts are looked up once and cached in `hostNames`. | Fixed. Nothing new is polled. |
| F-6 "Connected" vs "Working" | AgentViews.swift:582 now says "Working", matching AgentsSettings.swift:138-140. | Fixed. |
| F-7 `canAnswer` meaning | AgentCenter.swift:220-222: a comment now says what it means. | Fixed (comment, as suggested). |
| F-8 nits | Not addressed. | Accepted; still harmless. |

Safety checks on the T-98 changes:
- **Media:** no change to the playback command path. The only media change is the `!live` gating branch.
- **Allow/Deny:** an answer still goes only to `approvals.first { id }` over that request's own channel. `pendingStop` only updates Perch's display; it never sends anything.
- **Data:** nothing new is sent or written anywhere.
- **Energy:** no new timers or polling.
- **Scope:** every hunk maps to F-1/REQ-8, F-2/REQ-9, the test-safety requirement, or the energy requirement.

## New findings

### N-1 nit: `asked` uses the real clock while the expiry check uses `now()`
AgentCenter.swift:134 builds `Approval(... asked: Date() ...)`, but line 279 compares that time with `now()`.
- **Why it matters:** this has no effect in the shipped app, where both are `Date()`. The AC9 test only works because the test sets its fake clock from `Date()` first. A future test that sets `now` to a fixed past date would see every request as expired and would break in a confusing way.
- **Fix:** use `asked: now()`.

### N-2 nit: an answer given in the agent after about 570 s looks like "expired"
AgentCenter.swift:279. If you answer in the agent's own prompt between 570 s and 585 s, the closed connection is treated as expired.
- **What you'd see:** the card stays on "Waiting for your OK in <app>" and the session stays waiting until the agent's next event. For Codex, which has no PostToolUse hook, that may not come until Stop.
- **Fix:** none needed now. Perch cannot tell these two cases apart. The window is 15 s, and the button still just brings the app forward. A related edge, also harmless: in `answer`'s closed-connection path (line 204-209), `pendingStop` is not replayed and stays until the next prompt or session end.

### N-3 nit: `LogSink.deinit` clears the tap whoever set it
AgentAllowTests.swift `LogSink`. Clearing on deinit is safe today because the suite is `.serialized` and no other suite sets `AgentLog.tap`.
- **Risk:** if a later test's sink were created before the earlier one was freed, its lines would go to the DEBUG log file in `$TMPDIR` instead of the test.
- **Fix:** clear the tap only if it is still this sink's own, for example with a token.

## Still open (not code, unchanged)
- M-1 to M-5 and `scripts/energy-check.sh` have not been run.
- The user should re-check the T-98 build if their OK on 2026-12-24 was given on an earlier build.
- The AC-6 golden literal's history and the VS Code entry still need the user's M-3 check.
- QA's re-test of T-98 is in progress at the time of writing.
