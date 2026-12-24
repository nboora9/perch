# W-8 Feedback sender: review of the merged trial tree (T-116: new report format, Mac names, merge onto main)

Spec: approved d6020e03830431e6 (REQ-1 to REQ-25).
Reviewed tree: `/private/tmp/claude-501/s/694256421171/scratchpad/w8/merge`, diffed with `diff -ruN` (leaving out `.build` and `Perch.app`) against `git archive HEAD` of main b3a464f. 28 files differ: 17 new W-8 files, 10 shared files, and 1 test file outside W-8. I read every hunk. Merge notes: `scratchpad/w8/MERGE-PLAN.md`.

Checks I ran in the tree:
- `swift build` (debug): passed.
- `swift build -c release`: passed.
- Full `swift test` twice: 566 tests in 81 suites plus 25 XCTest tests, 0 failures, exit 0 both times. The second run's capture was cut short, so I ran it again cleanly and it passed.
- `bash -n scripts/energy-check.sh`: passed.
- `scripts/settings-index.py` run in a copy: 211 entries, and the output matches the tree's SettingsIndex.swift byte for byte.

Board: T-116 could not be moved to doing because the board says "QA must pass first" (T-115 is still in review).

## Verdict: no blockers, 0 should-fix, 5 nits

The merge keeps main's newer work, and every hunk traces to a REQ. The one exception is the FinderNewFileTests test-only change; I recommend keeping it (see N1). The new report sentences are safe: they come only from closed tables. The preview and report.txt are the same string. Errors are listed when the log box is unticked, and activity.log is not attached in that case.

## Traceability (whole change set vs main)

| REQ | Files |
|---|---|
| REQ-1 | `main.swift` (`makeMenu`, one "Send feedback…", no crash item), `SettingsView.swift` (About › Feedback, `onSendFeedback`), `SettingsHelp.swift`, `SettingsKeywords.swift`, `SettingsIndex.swift`, `NotchController.makeSettingsView/showSendFeedback` |
| REQ-2, 3, 4 | `SendFeedbackModel.swift`, `SendFeedbackView.swift` |
| REQ-5 | `SendFeedbackView.preview` → `model.plan.readableText`, the same string `FeedbackBundle.build` writes to report.txt and `FeedbackDelivery.send` puts in the email body |
| REQ-6 | `FeedbackBundle.swift` (`SystemInfo`, neutral crash names), `ReportService.isAttachable`, model notes |
| REQ-7 | `IslandPicture.swift`, `NotchController.showSendFeedback` (`takePicture`) |
| REQ-8, 10, 11 | `FeedbackDelivery.swift`, `SendFeedbackModel.send`, `NotchController.start` (`onLateOutcome`) |
| REQ-9, 12 | `FeedbackBundle.plan/write/build/reduced/zipName` |
| REQ-13 | `ReportService.swift` (scan, `offeredCrash`, `isAttachable`, `recentCrashFiles`; old email code removed), `IslandState.Transient.Target.sendFeedback`, `NotchController.offerCrashReport/openTarget`, crash section removed from `SettingsView` (folded into the window) |
| REQ-14, 15, 16 | `PerchLog.swift`, `UpdateService.swift` (2 fixed error lines), `NotchController` (`start`, `stop` flush, `watch`, `showSettings` note) |
| REQ-17 | `PerchLog` (no timer, 30 s batching), `NotchController` ENERGY_PROBE `log` case and state keys, `scripts/energy-check.sh` |
| REQ-18 | `SendFeedbackView.swift` (`TabLeavingTextView`, labels, shortcuts), DEBUG `feedback:ax` |
| REQ-19 | `ReportText.build/title/sentLine`, `FeedbackBundle.readableText`, `FeedbackReport` v2 |
| REQ-20 | `ReportText.build` puts `text` in unchanged; `SendFeedbackModel.canSend` trims only for the check |
| REQ-21 | `ReportText.clock/sentLine/abbreviation/isoLocal` (en_US_POSIX, `HH:mm:ss`, `xxx` offset, never "Z") |
| REQ-22 | `ReportText.sentence(for:)`, `settingNames`, `Feature(rawValue:)` titles, `crashSentence` |
| REQ-23 | `FeedbackBundle.assemble/reduced` (errors from `entries` whatever `includeLog` is), `ReportText.noticed` ("Nothing unusual") |
| REQ-24 | `MacNames.swift` (list now includes the M5/M6 codes from T-121, fallback "Mac"), `SystemInfo.chip/memoryGB/described` |
| REQ-25 | `FeedbackDelivery.workRoot` (0700, one UUID folder per send), `removeSessionWork` in `stop()`, `sweepLeftovers` (1 day), `saveToDownloads` move |
| none | `Tests/PerchTests/FinderNewFileTests.swift`: see N1 |

Every REQ has code and tests (ReportTextTests AC-18 to AC-23, FeedbackDeliveryTests AC-24, FeedbackQAPrivacyTests). Apart from N1, no hunk is outside the spec.

## Focus checks

- **Privacy of the new sentences: OK.** `ReportText.sentence(for:)` returns only literals or names from closed tables: the `settingNames` dictionary and `Feature.title` looked up by raw value. Anything it doesn't recognise falls back to "Changed a setting", "Moved to another page", "Something went wrong inside Perch" or "Perch noted something", and the input is never echoed. PerchLog's API is `StaticString`-only. The only interpolated `append` calls carry a `Feature.rawValue` or a Preferences property name, never a value. Crash sentences use neutral names ("crash-1.ips"). The sent line uses the Mac's own time zone name and abbreviation, which REQ-19 requires.
- **Unticked log: OK.** `assemble` builds `errors` from `inputs.entries` whether or not the log is ticked. `log` (the timeline and activity.log) is set only when `includeLog` is on, and `files` lists activity.log only when `log != nil`. The model reads `entries` when the window opens and again when the box is ticked, so the preview and Send use the same snapshot.
- **Preview == report.txt: OK.** Both come from one `readableText`, and the email body uses it too. N2 covers the one difference, the "Sent" seconds.
- **Merge kept main's work: OK.**
  - `stop()` keeps `FocusController.shared.cleanUp()` first.
  - The probe switch keeps `case "pack"`.
  - The probe state keeps `pack`/`packPages` and `.merging(WidgetTestHooks.state())`.
  - In NotchController, the diff against main is additions only, apart from the crash prompt hunk.
  - SettingsKeywords keeps main's `.privacy` line.
  - energy-check.sh keeps `PACKS`/`PACK_IDS`/`--packs`. The log check sits in the non-packs branch, and the help range 2–23 matches the new header.
  - SettingsIndex regenerates identically.
- **report.json formatVersion 2: OK for release.** Version 1 never reached main or a tester, and nothing in the app decodes report.json (only `FeedbackBundleTests`). The new keys are non-optional, so a future server reader must switch on `formatVersion` before decoding. Note this for the later server item; it doesn't block this one.
- **Debug and test channels in release: OK.**
  - `feedback:open`, `feedback:open:crash` and `feedback:ax` sit inside the `#if DEBUG` block (NotchController 1798–2429).
  - The `log:` probe commands and the state keys sit inside `#if ENERGY_PROBE`.
  - The `Logs-probe` folder is `#if ENERGY_PROBE` only.
  - No `print`, `NSLog`, TODO or FIXME in the W-8 files. The release build passes.
  - The injectable `var`s on `FeedbackDelivery` (`makeEmail`, `downloads`, `reveal`, `workRoot`) are internal test seams with production defaults. That's fine.

## Findings

### Blockers
None.

### Should-fix
None.

### Nits

- **N1** `Tests/PerchTests/FinderNewFileTests.swift:96` (outside W-8). This change is test-only and does not alter product behaviour. The old fixed 0.3 s wait was flaky once the W-8 window tests added about 1 s of main-thread work to the same run. The new poll still checks "exactly once" by waiting another 100 ms. **Keep it**, but put it on record: add one line in decisions.md, or note it on T-117/T-92 ("test timing fix needed by the W-8 suite"), so it isn't unexplained scope.
- **N2** `SendFeedbackModel.swift:73` (`sentAt: now()`). `plan` is computed again at Send, so report.txt's "Sent …" seconds (and, at the 10-minute edge, whether a crash line is in the timeline) can differ from what the preview showed. A later Send can drop content but never add any, so this isn't a privacy risk. Fix if wanted: take the moment once when the preview opens or when Send is pressed, and pass it to both.
- **N3** `FeedbackBundle.swift:167-176`. A crash file left out as too big gets no "What Perch noticed" sentence. It is named under "Left out" instead. REQ-23 says "one sentence for each crash file". Arguably this means attached files, but a left-out crash is still something Perch noticed. Fix: build the noticed list from all ticked crash names, and keep "Left out" as well.
- **N4** design.md is stale against the v2 format. §9 says the JSON keys are exactly formatVersion plus five fields and the crash files are named `Perch-…`. The AC-9 row says `formatVersion == 1`. The code and tests are right (12 keys, neutral names, version 2). Update the design text.
- **N5** `Sources/Perch/Brand.swift:11`. The comment still says "Send Feedback and Send Report". Make it "Send feedback".

---

# W-8 Feedback sender: re-review of the B2, B3, S9, S10 and nit fixes (T-91, after T-101 round 4)

Spec: re-approved version 18035b241d38ccf2. REQ-13 now offers the prompt after a crash or a hang, and only .ips/.crash files are ever attached.
Reviewed copy: `/private/tmp/claude-501/s/694256421171/scratchpad/w8/T-101` (W-8 files only). The copy has no git, so I found the files changed since the last review by mtime: `NotchController.swift`, `FeedbackDelivery.swift`, `SendFeedbackModel.swift`, `ReportService.swift`, `SendFeedbackTests.swift` and `PerchLogTests.swift`. I read all of them in full, and diffed `NotchController.swift` and `PerchLogTests.swift` against the older `.../w8/combined` copy. Line numbers refer to the T-101 copy.

Checks I ran in the copy: `swift build`, plus the full `swift test` twice (340 tests in 58 suites, all passed both times). I also ran `swift test --filter` on the suites in `LayoutModelTests.swift`, with a before-and-after comparison of the preference files (see "Test isolation" below).

## Verdict: no blockers, 3 should-fix, 4 nits

B2, B3, S9 and S10, and the nits from the last round, are all fixed. The fixes add no blocker. There are 3 should-fix items:
- R1: the crash prompt for a hang alone ticks older crash files when the window is already open.
- R2: the delegate lookup can hand a callback to the wrong send.
- R3: the spec's privacy note still says "deleted after hand-off", but the code now deletes at quit.

Fix them before release (T-92), or record them as accepted.

## Traceability

| REQ | Files |
|---|---|
| REQ-1 | `main.swift` (`makeMenu`), `SettingsView.swift`, `SettingsHelp/Keywords/Index.swift`, `NotchController.swift` (`showSendFeedback`, `makeSettingsView`) |
| REQ-2 | `SendFeedbackModel.swift` (`kind`, `canSend`), `SendFeedbackView.swift` |
| REQ-3 | `SendFeedbackModel.swift` (`include*`, `showsCrashBox`), `ReportService.recentCrashFiles`, `NotchController.showSendFeedback` |
| REQ-4 | `SendFeedbackModel.collectedLine`, `SendFeedbackView.form` |
| REQ-5 | `SendFeedbackView.preview`, `FeedbackBundle.plan` |
| REQ-6 | `FeedbackBundle.swift` (`neutralName`/`crashNames`), `ReportService.isAttachable`, `SendFeedbackModel.pictureNote`/`crashNote` |
| REQ-7 | `IslandPicture.swift`, `NotchController.showSendFeedback` (`takePicture`) |
| REQ-8 | `SendFeedbackModel.send/canSend` (**changed**: brackets fixed), `FeedbackDelivery.send` |
| REQ-9 | `FeedbackBundle.write/build/zipName` |
| REQ-10 | `FeedbackDelivery.send` (**changed**: one `Active` entry and one UUID work folder per send), `didShareItems` (**changed**: no longer deletes), `removeSessionWork` (**new**) and the call in `NotchController.stop` |
| REQ-11 | `FeedbackDelivery.saveToDownloads/didFailToShareItems/onLateOutcome`, `NotchController.start` (**changed**: copies the address to the pasteboard on a late save) |
| REQ-12 | `FeedbackBundle.plan`, `reduced`, `write` |
| REQ-13 | `ReportService.scan` (**changed**: crash and hang both trigger, `pending` holds only files that can be attached), `recentCrashFiles` (attachable files only), `NotchController.showSendFeedback` (**changed**: uses only `pending` when opened from the prompt; `reuseForCrash` on an open window; close reads `model.fromCrash`), `SendFeedbackModel.reuseForCrash` (**changed**: resets `outcome`/`sending`) |
| REQ-14 | `PerchLog.swift`, `PerchLogTests` (**changed**: ignores "setting changed" lines when comparing) |
| REQ-15 | `PerchLog` (StaticString API) |
| REQ-16 | `PerchLog.start/pruneLocked/writeLocked` |
| REQ-17 | `PerchLog`, `NotchController` ENERGY_PROBE block, `scripts/energy-check.sh` |
| REQ-18 | `SendFeedbackView.swift`, `NotchController` DEBUG `feedback:ax` |

Every hunk in this round traces to REQ-8, 10, 11, 13 or 14, or to the privacy note. `TokenBox` is cleanup for the REQ-1/13 window. There is no scope creep, and no REQ is left without code.

Merge note, unchanged: carry over only the W-8 files. The copy still has older versions of some non-W-8 tests.

## Status of earlier findings

| Finding | Status | Evidence |
|---|---|---|
| B2 `canSend` precedence / double send | **Fixed** | `SendFeedbackModel.swift:58` is now `!sending && (hasText \|\| (includeCrash && showsCrashBox))`. Test `B2_doubleSendWithCrashTickedRunsOnce` covers it. |
| B2 one send deleting another's folder | **Fixed** | `FeedbackDelivery.swift:52` makes a UUID folder for each send, and `active` keeps one entry per service. `didShareItems` no longer deletes anything. Test `B2_separateSendsKeepSeparateFolders` covers it. See R2 for the fallback lookup. |
| B3 hang gets no prompt | **Fixed** | `ReportService.scan` (`:51-55`): every report kind sets "new found" and moves the seen date forward, so the prompt is offered once. `pending` keeps only `.ips`/`.crash` files. A hang alone opens the window with Bug selected and no crash box, because `showSendFeedback` uses `reports.pending` when `fromCrash` is set (`NotchController.swift:1678`). `recentCrashFiles` also filters to attachable files, so no path can attach a hang, spin or diag file. Detection and attachment are now separate. Tests: `AC13_hangAlone`, `AC13_onlyCrashFileIsBundled`. See R1 for one gap. |
| S9 delete on `didShareItems` without a live check | **Fixed** (the fallback design from the last review) | `didShareItems` only removes the entry (`:112-115`). `removeSessionWork()` runs in `stop()` (`NotchController.swift:89`), and the launch sweep removes folders more than a day old. Mail can no longer lose the attachment while Perch is running. See R3 for the spec wording. |
| S10 address can't be copied after a late failure | **Fixed** | `NotchController.swift:51-57`: on a late `.saved`, the address is put on the pasteboard and the notice says "The address is copied." (shown for 10 s). See N2. |
| Nit `fromCrash` captured at open | **Fixed** | The close handler reads `sendFeedbackModel?.fromCrash` (`:1698`), and `reuseForCrash` sets it. |
| Nit `reuseForCrash` on the "saved" note | **Fixed** | It resets `outcome` and `sending` (`SendFeedbackModel.swift:85-86`). Test `nit_reuseForCrashLeavesSavedNote` covers it. |
| Nit order of `.emailOpened` and `perform` | **Fixed** | `completion(.emailOpened)` now runs before `email.perform` (`FeedbackDelivery.swift:73-74`). |
| Nit `controlLabels` checked against itself; VoiceOver and Tab order not run live | Open | Unchanged. AC-17 still has items NOT RUN live (qa-report). |
| Nit island sinks pile up; size guard drops all crash files at once | Open (nit) | Unchanged. |

## Findings

### Should-fix

**R1. Clicking the prompt after a hang alone ticks older crash files on a window that is already open.** `SendFeedbackModel.swift:88-90`
```swift
crashFiles = pending.filter { !known.contains($0.path) } + crashFiles
includeCrash = !crashFiles.isEmpty
```
- Problem: for a hang alone, `pending` is empty, but a window opened from the menu already holds `recentCrashFiles` (crash files from the last 7 days, unticked). `reuseForCrash(pending: [])` then sets `includeCrash = true` and ticks those old files. REQ-13 says the box is ticked only "if a crash report is among the new files". The fresh-window path gets this right.
- Scenario: the tester has a crash from 3 days ago. They open Send feedback from the menu, Perch hangs and is force-quit, and they relaunch with the window restored or reopened before the prompt. They click the prompt, and the 3-day-old crash file is now ticked for a hang report. It is visible in the preview and nothing goes out without Send, so the impact is low, but this does not match the spec.
- Fix: `let added = pending.filter { !known.contains($0.path) }; crashFiles = added + crashFiles; if !pending.isEmpty { includeCrash = true }`. Add a test where a window opened from the menu with one old crash file gets `reuseForCrash(pending: [])` and the box stays unticked.

**R2. When the delegate lookup finds no match, it takes the newest send's entry.** `FeedbackDelivery.swift:42-45`
```swift
guard let i = active.firstIndex(where: { $0.service === service }) ?? active.indices.last else { return nil }
```
- Problem: the `?? active.indices.last` fallback exists only so that tests can call the delegate with a different `NSSharingService` instance (`SendFeedbackTests.swift:337,355,379`, `FeedbackDeliveryTests.swift:108`). In the app, any callback that does not match takes another send's entry. This defeats the "one send's callback can never touch another send's folder" goal stated at `:31`.
- Scenario: send A (compose window 1) and then send B (compose window 2) are both in `active`. A stray or repeated delegate callback arrives for A after A's entry was already taken, for example `didShareItems` followed by `didFailToShareItems`. The fallback takes B, so `didFailToShareItems` moves B's zip to Downloads while Mail window 2 still references it, and B's completion and `onLateOutcome` report a failure that did not happen. B's email can then lose its attachment, which is the B2 data-loss case again through a different route.
- Fix: match by identity only (`active.firstIndex { $0.service === service }`, and return nil otherwise). In the tests, capture the service the fake `makeEmail` returns and pass that object, or have the fake be an `NSSharingService` subclass. Add a test where an unknown service's callback leaves the other entry and its folder untouched.

**R3. The spec's privacy note no longer matches when the copy is deleted.** `spec.md:77` against `FeedbackDelivery.swift:71-72,112-122`
- Problem: the note says "the temporary copy is deleted after hand-off or fallback save". The fallback save does delete it (`:92`). After a Mail hand-off, the copy now stays until Perch quits, or until a launch more than a day later if Perch crashed. This is the safe choice I recommended in S9, but the spec text and the code now disagree.
- Scenario: a tester sends with Mail and keeps Perch running for days. The zip (note, versions, and the crash file if ticked) sits in `$TMPDIR/Perch-feedback/<uuid>` (0700, so only this user can read it) until Perch quits. If Perch then crashes, it stays until a launch more than a day later.
- Fix: have the lead ask the user to reword the privacy note to "deleted when Perch quits, and leftovers older than a day are removed at launch; a fallback save moves it to Downloads". Alternatively, do the live Mail check from S9 and delete after hand-off again. The code is acceptable as it is. Only the spec text needs changing.

### Nits

- **N1. The prompt title is wrong for a hang.** `NotchController.swift:218`: the title is always "Perch quit unexpectedly". A `.spin` or `.diag` file (slow response, too many wake-ups) is written when Perch did not quit at all. Use a neutral title such as "Perch had a problem last time" when `pending` is empty.
- **N2. The S10 copy replaces the tester's clipboard without asking.** `NotchController.swift:53-54`: the copy happens maybe minutes after Send, when the tester may have copied something else in the meantime. The 10 s notice says so, and the value is Perch's own address, so there is no privacy issue. If this is a concern, copy only when the notice is clicked (make it `.actionable`). Acceptable as it is.
- **N3. The PerchLogTests filter hides a coupling but is correct.** `PerchLogTests.swift:43-45`: the test log observes the process-wide `UserDefaults.standard` keys (`PerchLog.observeSettings`, `PerchLog.swift:170-179`), so other suites that change `Preferences.shared` in parallel add "setting changed: X" lines between `flushAtQuit()` and `text()`. Removing those lines from both sides still checks that disk and memory agree for every other line, and the regex and "peek" checks are unaffected (no Preferences key contains "peek" that would trip this test, and the extra lines match the regex). The root cause is that `PerchLog` cannot be given its own defaults. A cleaner fix is a `defaults:` init parameter, which the test sets to a suite of its own. `test_AC14_settingChangeLogsNameNotValue` also calls `removeObject` on `showNowPlaying` instead of restoring the old value, which is safe only because of the test domain (below).
- **N4. Tests leave values behind in the shared SwiftPM test domain (predates W-8).** A full `swift test` run changed the `design` key in `~/Library/Preferences/swiftpm-testing-helper.plist` and did not restore it. That domain holds about 40 Perch keys left by earlier runs. This is not the user's real settings, but it is shared by every SwiftPM package tested on this Mac, so the state carries across runs. Tests that write `Preferences.shared` should save and restore their values, as `SwipeDirectionTests` does.

## Test isolation: do LayoutModelTests write the real `com.nishant.perch` settings?

**No.** No finding is needed.
- `LayoutModelTests.swift` writes preferences in one suite only, `SwipeDirectionTests` (`:83-98`). It uses `Preferences.shared`, which is backed by `UserDefaults.standard` (`Preferences.swift:9`). The tests restore both values in `defer`.
- Under `swift test`, the process is `swiftpm-testing-helper`, so `UserDefaults.standard` resolves to the `swiftpm-testing-helper` domain, not `com.nishant.perch`. The keys `swipeRightForNext` and `gestureMap` appear in `swiftpm-testing-helper.plist`.
- No source or test file names the `com.nishant.perch` domain through `suiteName:`, `CFPreferences*` or `persistentDomain(forName:)`. The only "com.nishant.perch" strings are a queue label and log subsystems.
- Measured: I hashed every key of `~/Library/Preferences/com.nishant.perch.plist` (values not read out), ran the `LayoutModelTests.swift` suites and then the full 340-test suite, and hashed again. The real domain had **0 changed keys** both times, and the file's mtime did not move during the second run.
- Caveat: a Perch build from the scratchpad was running during the review (`.../scratchpad/handson/app/Perch.app`). It writes that domain itself, and it explains one mtime change at 12:45 during my first full run, before the hash check. That first run was not covered by the hash comparison, but the identical second run was, and it showed no writes.
- This also covers S1 from the earlier review: the tests do not touch the real `activity.log` or the real settings.

## Checked and OK

- **canSend** is guarded in both `send()` and the button. `sending` is cleared only on `.failed`, or by `reuseForCrash`, which also clears `outcome`, so the form is live again by design.
- **Per-send work folders:** each is a 0700 UUID folder under a 0700 root. A folder that fails to build is removed (`:60`), and `saveToDownloads` removes the work folder on success and on failure. `sessionWorks` grows by one URL per send and is cleared at quit, which is harmless.
- **removeSessionWork** runs in `stop()` after the log flush. It deletes only this run's folders, by exact path.
- **Launch sweep:** `start()` and the opening of the window call it. It removes only top-level entries under `Perch-feedback` whose mtime is more than a day old. A send in flight in this run is minutes old, so it is never at risk. There is no timer.
- **Late failure path:** `takeActive`, then `saveToDownloads`, then both the window completion and `onLateOutcome`, all on main. `.failed` also shows a notice. `[weak self]` is used throughout.
- **B3 privacy:** a hang, spin or diag file can never reach `crashFiles`. `pending` and `recentCrashFiles` both pass through `isAttachable`, and `reuseForCrash` takes only `pending`. The bundle is limited to `.ips`/`.crash` by construction. Neutral names are unchanged from the last round.
- **Once per crash or hang:** `scan()` moves `reportsSeenUntil` forward whenever anything new is found, including a hang alone. Closing a window opened from the prompt calls `dismissReports()`.
- **TokenBox / close observer:** it removes itself on the first close. The reused window keeps a single observer.
