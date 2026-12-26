# W-13 review (T-176)

Code reviewed: /private/tmp/claude-501/s/694256421171/scratchpad/w13/build, `diff -ruN` against main 6a37e1f on Sources, Tests, scripts. W13QARenderTests.swift ignored (QA-only).
`swift test` in the build: "Test run with 638 tests in 87 suites passed" (637 + the QA render test).
Board: `team move T-176 doing` was refused ("QA must pass first"); the review went ahead anyway. The task stays where it is until QA passes.

## Traceability

| REQ | Files / hunks |
|---|---|
| REQ-1 | AgentLink.swift `notifyPayload` (`--result`, `--result=`); AgentModel.swift `noticeStatus`, `parseNotify`, `AgentNotice`, `AgentEvent.Kind.notice`; AgentCenter.swift `receiveNotice`, `.notice` announce |
| REQ-2 | AgentLink.swift unknown -> `["status":"unknown"]`; AgentCenter.swift `notice ignored reason=unknown-type` |
| REQ-3 | AgentModel.swift `oneLine` (140 / 40, clean); AgentViews.swift `resultWords`, `resultLead`, `resultCard`; AgentStyle card size |
| REQ-4 | AgentCenter.swift `handle` `.script` -> `channel.reply(nil)`; AgentViews.swift Open / "Check your terminal" + close, no Allow/Deny |
| REQ-5 | AgentCenter.swift `AgentCard.halts` for `.result(.needsDecision)`, `card(for:)`, `oldestWaitingCard`, `reshowHiddenWaits`, `hostQuit`, `putAwayNotice`, `decisionCleared`, `remove`; AgentModel.swift `isHalted`, `putAway`, `endWaiting`, `.started`/`.ended` clears, `waiting`/`ordered`; IslandState.swift `dismissDecisionCard`; NotchController.swift `onDecisionCleared`, `unfoldWait` `isHalted`; AgentViews.swift `AgentRow` pending decision |
| REQ-6 | AgentModel.swift `joinResult`/`joinTarget`/`normalizePath`, `s.cwd`, `duringTurn`, `.finished` line; AgentCenter.swift re-key in `receiveNotice`, `.finished`/`.failed` skip cases |
| REQ-7 | AgentCenter.swift `recentNotices` (hash, 10 s, pruned on arrival); ambiguous -> no join |
| REQ-8 | No code reads `last_assistant_message` for a type; `.finished` path unchanged apart from the REQ-6 skip |
| REQ-9 | NotchController.swift `showAgentCard` via `AgentCardGate` (watched/focus/call/editing/quiet/panel), fixed `word(kind)` log, `holdWhileWatched` for halts |
| REQ-10 | Preferences.swift `agentsResultNotices` (default true); AgentsSettings.swift toggle; AgentCenter.swift `resultNoticesOn` seam; gate `results-off`; `finish-off` only for `.done` |
| REQ-11 | AgentsSettings.swift `resultCommand`, `agentInstruction`, copy buttons, footer; SettingsHelp.swift, SettingsIndex.swift |
| REQ-12 | Fixed-word logs (`AgentCardGate.word`, notice lines); transient line uses fixed words + project/"Script"; text only in `AgentSession.notice/line` |
| REQ-13 | No new timer; `recentNotices` pruned per call; result card has no TimelineView; NotchController ENERGY_PROBE `notice:`; energy-check.sh rows + `ROW_LIMIT` |
| REQ-14 | AgentLink.swift `run`: nil -> `exit(0)`; `shouldWait` false for notify; nothing printed |
| REQ-15 | AgentLink.swift alias flags; AgentModel.swift old status words; AgentTests / AgentQuestionTests updated for alias behaviour (decision 7) |
| REQ-16 | scripts/agent-live-check/* (kit only; the live run T-174 and live-check.md are still pending) |
| REQ-17 | `AgentCardGate.decide` `alwaysShows` (halts, failed, needs-decision) |
| REQ-18 | AgentLink.swift `env["PERCH_NOTIFY"] == "off"` exact, checked first |
| (tests infra) | Tests/PerchTests/AgentLogTapTests.swift + nesting of AgentAllowTests, W7QARecheckTests, AgentResultTests, AgentResultPrivacyTests under one `.serialized` parent: needed so the new tap-using suites (REQ-2/9/12 tests) do not race the shared `AgentLog.tap`. Accepted as test support for those REQs. |
| debug only | NotchController.swift DEBUG `notice:` command: QA driver named in design "Debug and test hooks". |

No REQ without code except REQ-16's live run (a pending task, not code). No product hunk without a REQ.

## Findings

No blockers.

### Should-fix

S-1. scripts/energy-check.sh:215-226, the "Result card showing: success/failed" rows mostly measure no card. A success card stays 9 s and a failed card 14 s (IslandState.swift:486). `measure` sleeps `SETTLE`=6 s and then samples for 20 s, so the card is gone for most of the window. The success card also shows only when AI agents is Important, and the probe uses the user's imported prefs; the script sets neither that nor `agentsResultNotices`. Failure: the row reads "ok" and looks like proof that a visible card costs nothing, but nothing was on screen. Fix: rename the two rows to "after a result card", or check the prefs and print NOT MEASURED when the success card cannot show. Keep the needs-decision row, which halts, as the AC-13 evidence.

S-2. AgentModel.swift `joinResult`, a notice that came from somewhere else can hide a finished card. A Claude Code turn is open in Terminal tab A in folder /p. The user's own build script in Terminal tab B, in the same /p, runs `perch-hook notify --result success "Build ok"`. Both tabs have the same Terminal pid, so the notice joins A's turn. A's Stop is then skipped, and A's list row shows "Build ok" instead of Claude's summary. The user never sees "Claude finished". This follows the spec (REQ-6 defines a join as same folder and same host app) and design risk 3, so the code needs no change. But it is the one way a finished card is wrongly hidden, so put it on the user's known-gap list in live-check.md (T-174) next to LIVE-4 (an exact session id would fix it).

### Nits

N-1. AgentModel.swift `prune`: a hooked session that is done and still has a pending decision is pruned after 2 h with no `onDecisionCleared`. The `foldedWait` and `hiddenWhileWatched` entries it leaves are not visible, and the next unfold or reshow clears them, so nothing sticks. A script decision (state `.waiting`) is never pruned and stays until Open, close or removal from the list, as REQ-5 says. Clear paths checked: Open, close, `.started`, `.ended`, host quit, list remove, and a replacing notice (the before/after pending check in `apply`). No path leaves a visible card behind for good.

N-2. IslandState.swift:562 `dismissAgentCard(session:)`: when a W-9 wait clears, it clears `foldedWait` for that session whatever its kind, so it can also drop a folded decision card of the same session. The decision stays pending and still counts as waiting. The hover/click fallback (`oldestWaitingCard`) brings it back. To fix, check `kind == .question` before clearing, as `dismissDecisionCard` already does.

N-3. Stale `duringTurn` if a Stop can arrive without a UserPromptSubmit first (design LIVE-6). A later turn's finished card would then be skipped. This waits on the live check.

N-4. Merge hygiene: the build tree has different `Tests/.DS_Store`, `scripts/.DS_Store` and `scripts/installer/.DS_Store` files (do not copy them). It also lacks the user's untracked `scripts/share-kit/{contactsheet,grabframes,walkvideo}.swift` (do not sync with delete). Leave W13QARenderTests.swift out unless QA wants it kept.

## Focus points checked, no finding
- REQ-4: script payloads always get `channel.reply(nil)` before anything else. The client's `shouldWait` is false (no `hook_event_name`), so it never reads or prints a reply. `cardForm` gives `.answer` only for approvals.
- Client: the `PERCH_NOTIFY` check is exactly `== "off"` and comes before parsing and the socket. Nil payload -> `exit(0)`. Every failure path exits 0 with no output. An unknown type sends `["status":"unknown"]` only.
- Join: needs a known host, an exact normalised folder and a hooked tool. pid wins over bundle. More than one open turn -> no join (two cards possible, never fewer). Otherwise the newest closed candidate, with `duringTurn=false`, so nothing is skipped.
- Skips: finished is skipped only when `duringTurn`. StopFailure is skipped only after a failed notice in the same turn. A success or decision notice followed by StopFailure still shows red.
- Show rules: switch, watched, Important (success only), editing, focus, call, quiet, panel. All are fixed-word log lines with no title or text. A decision held back because its app was in front is held and shown again later.
- Privacy: no file, network or transcript access on the notice path. The repeat table holds `Hasher` Ints. The transient line over an open panel uses fixed words plus the project or "Script".
- Timers: none added. The one-shot fold is reused, and the result card has no TimelineView.
- W-9: hooked question and plan behaviour is unchanged (same `halts` rule; `reshowHiddenWaits` and `oldestWaitingCard` give the same result for waits). Only `notify --needs` changed, on purpose (decision 7).
- Test serialization: every suite that sets `AgentLog.tap` now sits under one `.serialized` parent. `MediaLog.tap` (W7QARecheck vs SongChange) was already unserialized before this change, so it is not a regression.
- energy-check.sh: `ROW_LIMIT` falls back to `LIMIT` when empty and is reset after the block. Settings are still restored by the existing export/import trap, and W-13 adds no defaults writes.

## Follow-up review (T-184)

Code reviewed: /private/tmp/claude-501/s/694256421171/scratchpad/combo/build (W-13 + W-12 merged on main 6a37e1f), against a clean `git archive 6a37e1f` and the earlier copies scratchpad/w13/build and scratchpad/w12/build. Nothing was run against /Applications, the running Perch or the real com.nishant.perch domain. The `defaults` behaviour below was checked on throwaway domains only (com.reviewer.fake.*, deleted afterwards).

### Traceability (follow-ups)

| Task | Covers | Files |
|---|---|---|
| T-179 | test support for REQ-2/9/12 | Tests/PerchTests/AgentLogTapTests.swift; AgentAllowTests, W7QARecheckTests, AgentResultTests, AgentResultPrivacyTests nested as `extension AgentLogTapTests`. Every test file that sets `AgentLog.tap` sits under the `.serialized` parent |
| T-180 | REQ-5 (fixes N-2) | IslandState.swift:562 `dismissAgentCard(session:)` clears `foldedWait` only when `kind == .question`; test AgentResultCardTests `test_AC5_questionClearKeepsFoldedDecision`. FeedbackQAViewTests `ocr`: forced light appearance, white background, 240 px bands every 160 px; the writes to scratchpad/w8/qa2 are gone |
| T-181 | test support (test hygiene) | Tests/PerchTests/Support.swift `TestScratch`, `Scratch`, `ScratchTrait`/`.scratch`; ScratchCleanupTests.swift; 13 test files moved to `Scratch.defaults`/`Scratch.pasteboard`. No `UserDefaults(suiteName:)` is left in Tests |
| T-182 | test-only | FeedbackQAViewTests: no `orderFrontRegardless`/`makeKey`/`orderOut`. W13QARenderTests `.enabled(if: PERCH_QA_RENDER)`; QA-only, not for main (it hard-codes scratchpad/combo/qa/w13/) |
| T-183 | release tooling, raised by QA (no spec REQ; an explicit board task, so not counted as scope creep) | scripts/make-installer.sh, scripts/make-beta.sh |
| T-185 | REQ-13 (energy evidence) + fixes S-1 | scripts/energy-check.sh restore (`defaults delete` then `defaults import`), result-row labels, `agentsResultNotices`/`featuresImportant` writes |
| Merge | W-12 + W-13 | Preferences.swift, SettingsHelp.swift, SettingsIndex.swift, energy-check.sh |

Merge check: I re-ran `git merge-file` (ours = w13, base = 6a37e1f, theirs = w12) for the four files. Preferences.swift, SettingsHelp.swift and SettingsIndex.swift merge cleanly and are byte-identical to the combo copies. Both sides are present: `appTypeOverrides`/`setAppType`/`resetAppTypes` plus their load line, `agentsResultNotices` plus its default-true load, and the index rows from both sides. energy-check.sh has one conflict, the prefs block before `open -n`. The combo keeps both sides (the W-13 notices/Important writes and the W-12 `screenTimeStyle detailed`) plus the T-185 restore. Every other file in combo matches w13 or w12 exactly, and no file from either side is missing. Nothing was lost.

### Findings

#### Blocker

B-1. scripts/energy-check.sh:93 and :99-104. The backup is never checked, so the new `defaults delete` can wipe the user's settings with no good copy. `defaults export` returns exit 0 even when it writes nothing. Checked on a throwaway domain: export into a read-only folder gives rc=0 and no file; export to `/nonexistent-dir/x.plist` gives rc=0; export to `""` gives rc=0. So the `|| { echo "Couldn't back up settings"; exit 2; }` guard never fires. The trap is installed only after the export, which is right, but the export "succeeding" proves nothing. Failure scenario: the backup file is not written (disk full, `$TMPDIR` not writable, or `mktemp` failing and leaving `WORK` empty, which `set -u` does not catch, so the path becomes `/prefs-backup.plist`). The check runs. On exit the trap runs `defaults delete com.nishant.perch`, `defaults import` fails ("Could not parse"/no file), and the user's whole Perch setup is gone: layout, widgets, agents and every other setting. Before T-185 the same failure only left the probe's five overrides behind, because `import` merges (checked: import without delete keeps extra keys, so the delete is needed for an exact restore).
Fix, both parts:
1. Right after the export: `plutil -lint -s "$WORK/prefs-backup.plist" >/dev/null 2>&1 || { echo "Couldn't back up settings"; exit 2; }`. Also `[ -n "$WORK" ] && [ -d "$WORK" ]` after `mktemp`, or `WORK="$(mktemp -d -t perch-energy)" || exit 2`.
2. In `restore`, only delete when the backup still parses: `if plutil -lint -s "$B" >/dev/null 2>&1; then defaults delete "$DOMAIN" 2>/dev/null; defaults import "$DOMAIN" "$B" && echo "==> Settings restored" || echo "!! ..."; else echo "!! Backup unreadable; settings left as they are (probe overrides may remain)"; fi`.
Optional: if `defaults read "$DOMAIN"` had keys before the run but the backup holds 0 keys (`plutil -p` shows `{}`), refuse to run. An empty but valid backup is otherwise correct: export of a missing domain writes a valid empty plist, and restoring that is exact.

#### Should-fix

S-3. scripts/energy-check.sh:91-93 vs :107-111. The backup is taken while the user's Perch is still running, and Perch is quit afterwards. Anything Perch saves between the export and its quit (a setting changed in those seconds, state written at quit) is now dropped for good by the exact restore. Before T-185, keys new since the backup survived the merge. Fix: quit the user's Perch first, then export. Keep a small reopen-only trap for the quit-to-export window, and install the full restore trap only after a validated export.

S-4. scripts/make-installer.sh / make-beta.sh: `swift test --no-parallel` has no time limit. W13QARenderTests is gated because Vision "now and then never returns", but FeedbackQAViewTests still runs Vision in the default suite, now 4-5 band passes instead of 1. A Vision hang makes packaging hang forever rather than refuse. That is safe (nothing gets packaged) but confusing. Fix: wrap the test run in a watchdog (for example a background `sleep 900; kill` on the test pid) and treat a timeout as "did not finish". The exit-0 plus summary-line check is correct: `&& TEST_RC=0 || TEST_RC=$?` is safe under `set -e`, and the grep pattern matches "Test run with N tests in M suites passed".

#### Nits

N-5. IslandState.swift:563 and :573. `closedWaits.remove(key)` is per session, not per kind. When a question clears, it also clears a "closed" mark left by a closed decision of the same session, and the other way round. Effect: a hover can bring back a still-pending card of the other kind that the user had closed. The card is real and still waiting, so nothing wrong is shown. Fix if it matters: key `closedWaits` by session plus kind.

N-6. Tests/PerchTests/Support.swift `Scratch.scope()`. Without the trait it records an Issue and hands out a scope that is never cleaned. The Issue fails the run, so this is caught, not silent. Fine as is. ActivityTests' two named pasteboards are released inline (`releaseGlobally`), so T-181's "no pasteboards left behind" holds.

N-7. W13QARenderTests.swift hard-codes /private/tmp/claude-501/.../combo/qa/w13/. Keep it out of main as planned.

### Checked, no finding
- T-179: all five tap-setting test files (AgentResultPrivacy, AgentAllow, AgentResult, W7QARecheck and the parent) are under the `.serialized` parent. `MediaLog.tap` in SongChangeTests is unchanged from before (noted in the first review).
- T-180: the fix mirrors `dismissDecisionCard`, and the new test covers it. `dismissAgentCard(_ id:)` (close and approval-gone) still clears any fold of that session, which is correct because the user closed it.
- T-181: domains live in `$TMPDIR/perch-test-domains-<pid>/`, never ~/Library/Preferences, and are removed per test case. Nested suites reuse the outer scope. No test writes com.nishant.perch, `UserDefaults.standard` (only reads) or `NSPasteboard.general`.
- T-182: the key-equivalent test no longer puts a window on screen. The QA render file is off unless PERCH_QA_RENDER is set.
- T-185 trap order: export, then `trap restore EXIT`, then the INT/TERM/HUP trap. An early exit or Ctrl-C before the export never runs `restore`, so the trap cannot delete before an export has at least been attempted (B-1 is about the export not being verified). `restore` runs once on INT (`exit 130` -> EXIT). `$WORK` is never removed, so the backup stays for manual recovery.

Verdict: 1 blocker (B-1).

## Re-review (T-184, fixes made under T-187)

Code: scratchpad/combo/build (energy-check.sh, make-installer.sh, make-beta.sh, IslandState.swift, AgentResultCardTests.swift) and scratchpad/w11/build/scripts/energy-check.sh. Nothing was run against /Applications, the running Perch or com.nishant.perch. Bash behaviour was checked with throwaway scripts in scratchpad/rr only.

| Finding | Status | Where |
|---|---|---|
| B-1 | Fixed | energy-check.sh:63-64 `mktemp` checked and `WORK` must be a folder; :114-116 `backup_ok` (lints, and the root is a `<dict`) or exit 2 before anything is written; :125-131 `defaults delete` only runs when `backup_ok` passes again at restore time |
| S-3 | Fixed | :102 reopen-only EXIT trap, :106-110 quit, then :115 export, then :134 full `restore` trap |
| S-4 | Fixed, with two gaps (S-8, N-9) | make-installer.sh:21-35, make-beta.sh same block |
| N-5 | Fixed | IslandState.swift:199-203 `ClosedWait(session, decision)`; :485, :567, :577, :585; test `test_AC5_closedMarkIsPerKind` |

Answers to the lead's questions:
- Deleting settings without a verified backup: no path is left. The only `defaults delete` is at :126, inside `if backup_ok`. The full `restore` trap is installed only after a backup passed `backup_ok`. Exits before that (build, poster, quit, failed backup) run only `reopen`. No later `trap` overrides EXIT. An empty domain exports as `<dict/>`, which passes, and restoring it is exact. A second Ctrl-C during `restore` (checked with bash 3.2, `/bin/bash`, sending SIGINT to the process group) cuts the current child short, but bash does not leave the EXIT trap, so the delete/import and `reopen` still run.
- Reopening the user's Perch: `WAS_RUNNING` is read before the quit. Every exit after :102 reaches `reopen`, either straight from the first trap or at the end of `restore`. If Perch was not running it is not opened.
- w11 copy: lines 63-64 and the whole "your Perch and your settings" block match combo. The only difference is the comment listing which keys get added (W-11 adds agentsApproveFromNotch), which is correct for each branch.
- N-5: the marks are now kept per kind. The fallback still excludes sessions with a mark of either kind (`closedWaitSessions`). That is the same as before N-5 and is the safe direction: in the N-5 case (decision closed, then the question clears) the session stays excluded, so the closed decision does not come back. Fold logic is unchanged apart from the key type: `showAgentCard` clears only the shown kind's mark, `dismissAgentCard(id)` sets the closed card's kind, and the two `dismiss...(session:)` clear their own kind. Tests: t1/t2/t3.log each end with "Test run with 669 tests in 91 suites passed", have no failures, and include the new test passing.

### New findings

S-8 (should-fix). make-installer.sh:25 / make-beta.sh, same line. The watchdog subshell inherits `set -e`. `pkill -P "${TEST_PID}"` returns 1 when swift-test has no child process at that moment, and that aborts the subshell before `kill "${TEST_PID}"` runs. Checked: with `sleep 30` as the "test" and a 2 s limit, the script waited the full 30 s. If swift-test hangs while it has no child (in its own build/driver phase rather than in the test runner), packaging hangs forever, which is the S-4 behaviour again. It is still safe: the `timed-out` marker is already written, so nothing gets packaged. The targeted Vision hang happens in a child test runner, so pkill finds it and that case works (checked). Fix: `pkill -P "${TEST_PID}" 2>/dev/null || true; kill "${TEST_PID}" 2>/dev/null || true; ...`, or start the subshell with `set +e`.

N-9 (nit). The same line. `kill "${WATCHDOG_PID}"` ends the subshell but not its `sleep 900`, which is left running and keeps the script's stdout open. Checked: `script | cat` with a 20 s limit took 20 s although the tests ended after 1 s. A caller that pipes or captures the output (`| tee`, CI) waits up to 15 minutes after a successful package. Fix: send the watchdog's output elsewhere (`( ... ) >/dev/null 2>&1 &`), or also run `pkill -P "${WATCHDOG_PID}"` before killing it.

Verdict: no blockers. S-8 and N-9 can be fixed on the next pass over the packaging scripts.
