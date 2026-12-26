# W-11 review (T-160)

Build reviewed: /private/tmp/claude-501/s/694256421171/scratchpad/w11m/build (W-11 merged onto main 4890084), diffed against a clean archive of 4890084.
Files changed: `Sources/Perch/Views/AgentViews.swift`, `scripts/energy-check.sh`, new `Tests/PerchTests/AgentEnergyTests.swift`. Also present in the build tree: `Tests/PerchTests/W11QARenderTests.swift` (QA-only, see S-4).
Energy (AC-1 after-run, AC-3, AC-4, AC-11) is **pending T-159** and not judged here. The 2026-12-25 per-process baseline (`baseline-2026-12-25.txt`) shows "Agent working, wing: nothing" at 0.86% against 0.8%, so a product change (slice B) is justified under REQ-3, and the ring is the cost every working row shares.

## Traceability

| REQ | Where |
|---|---|
| REQ-1, REQ-10 | energy-check.sh: `conditions()` start/end report (date, window, idle seconds, audio, displays, busy processes), `last-conditions.txt`, idle/audio notes at the end; `--agents-only` for per-process runs |
| REQ-2 | energy-check.sh `agent_rows`: "Agent waiting, folded dot", "Agent question card", "Agent approval card"; `not_measured` reasons, exit 3 path unchanged |
| REQ-3 | energy-check.sh `AGENT_LIMIT`/`--agent-limit`/`limit_for` (agent rows 0.8, ROW_LIMIT wins for the W-13 rows, limit column in results.tsv); AgentViews.swift ring frame-rate cap (L116, L128), card clock (L364, L491-522), bird (L818-830), turn timer (L894-906) |
| REQ-4 | ring cap is the one visible change (listed in qa-report AC-5); bird "thinking" at exactly 12 s (listed); everything else pixel-identical per QA |
| REQ-5 | `spin()` Reduce Motion guard unchanged |
| REQ-6 | bird periodic(3 s) replaced by explicit (same count); done-card timeline removed; timer icon moved out of its timeline; AgentEnergyTests AC8 guard |
| REQ-7 | `AgentElapsedSchedule` untouched; `clockText` pure helper; AgentEnergyTests AC9 |
| REQ-8 | `clockText` gives the same strings as the old `elapsed`; no change to AgentCenter/IslandState/fold |
| REQ-9 | pending T-159 |

No hunk outside these REQs, apart from S-4. The 3-way merge was recomputed (`git merge-file` of the W-11 tree, base and 4890084): the three conflicts (header comment, restore comment, verdict block) were resolved keeping both sides, plus the T-191 `limit_for` ROW_LIMIT fix. AgentViews.swift merged cleanly and matches. Nothing from W-11 or W-13 was lost; the W-13 rows still run in the full mode and are judged at 0.8 through ROW_LIMIT.

## Safety of the energy check (as asked)

- Backup verified before any change: yes. `backup_ok` (lint plus dict check) runs at L131 before the first `defaults write` (L153). `restore` deletes the domain only if `backup_ok` still holds.
- Perch reopened: yes. EXIT trap is `reopen` until the backup is verified, then `restore` (which calls `reopen`). INT/TERM/HUP turn into exit 130, so the trap runs. (SIGKILL can't be covered.)
- Do Not Disturb Shortcuts: `focusUsesDoNotDisturb` is forced false (L153) before the probe opens; nothing in the W-11 rows touches Focus. OK.
- Hook client and real Claude sessions: **not fully safe**, see B-1 and S-1.

## Findings

### B-1 (blocker): `kill_hooks` kills the user's real Claude hook processes
`scripts/energy-check.sh:232` `pkill -f 'Perch-Energy.app/Contents/MacOS/Perch --agent-hook'`.
While the probe runs, `AgentCenter.start()` calls `AgentLink.writeLauncher()`, so `~/Library/Application Support/Perch/bin/perch-hook` execs the probe binary: every real Claude Code hook during the run has the command line `.../Perch-Energy.app/Contents/MacOS/Perch --agent-hook claude`, which this pattern matches.
Scenario: a background Claude session (the team's own agents often run during an idle window) asks for permission during the run. Its hook connects to the probe and waits (up to 585 s). At the question row and the approval row, `kill_hooks` kills it. The session's hook dies with a signal and that session falls back to its own prompt. Nothing is wrongly allowed, but the check touches a real session, which the task says it must not.
Fix: kill only the hook the script started. In `hook_event`, record the pid from inside the outer subshell and `exec` the client so the pid is the hook's own:
`( ( sleep 0.5; exec "$PROBE_APP/Contents/MacOS/Perch" --agent-hook claude <"$1" >/dev/null 2>&1 ) & echo $! >"$WORK/hook.pid" )`
and in `kill_hooks`: `[ -s "$WORK/hook.pid" ] && kill "$(cat "$WORK/hook.pid")" 2>/dev/null; rm -f "$WORK/hook.pid"`.

### S-1 (should-fix, older than W-11 but made wider by it): real sessions go to the probe for the whole run
`scripts/energy-check.sh:134` `pkill -f "Perch-Energy.app/Contents/MacOS/Perch"` in `restore` has the same over-match as B-1 (it also kills real hook processes). More broadly, because of the launcher rewrite, real Claude sessions send all their events to the probe while it runs. W-11 adds `defaults write agentsApproveFromNotch -bool true` (L172): if the user has approve-from-notch turned off, their real permission requests will now be held by the probe's notch card for the run instead of going straight to the terminal prompt. It also spoils the agent rows: a real session's wait makes `state waiting` read 2 or 0, so the folded, question and approval rows show as NOT MEASURED or measure a different card.
Fix: in `restore`, `kill "$PID"` instead of the `pkill -f`. Record in the report (Conditions) the number of agent sessions the probe sees at the start (`state` already reports counts), and mark agent rows "real agent active" when it is not 0. The full fix (the probe not rewriting the launcher, under `#if ENERGY_PROBE`) is a Swift change outside this design, so send it back to the architect if wanted.

### S-2 (should-fix): bird "thinking" reads the wall clock, not the timeline date
`Sources/Perch/Views/AgentViews.swift:830` `let thinking = Date() >= at`.
With an explicit schedule there is only one redraw, at `at`. If SwiftUI fires that entry a hair early (it aligns updates to display frames), `Date()` is still just under `at`, `thinking` stays false, and with no later entry the bird never shows "..." until the next step arrives. Main used `ctx.date`, which is exactly the entry date.
Fix: `TimelineView(...) { ctx in let thinking = ctx.date >= at`. On the `now` entry, ctx.date is `now`, and on the `at` entry it is `at`, so this is exact. QA rendered fixed ages (5/11/13/40 s) and the unit test checks the helpers only; nobody watched the live 11 s to 13 s change on screen. Add that to QA.

### S-3 (should-fix): the ring went straight to the visible cap, with a 15 fps floor
`AgentViews.swift:128` `CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)`.
The design says to try F2a first (`minimum: 30, maximum: 60, preferred: 60`, invisible on 60 Hz) and use F2b (`preferred: 30`) only if F2a is not enough. REQ-4 says "only as much as needed". There is no per-process A/B in the spec folder showing that 60 fps was not enough. The 15 fps floor is also below both options in the design: under load the system may drop the ring to 15 fps, which visibly stutters on a 14 pt arc turning every 1.1 s.
Fix: record a same-run per-process comparison (wake/s and CPU, "nothing" row, 60 vs 30) in the qa-report, or use F2a. Either way set `minimum: 30`. For AC-5, a still frame can't show a frame rate, so attach a short screen recording, from the ProMotion screen if there is one.

### S-4 (should-fix; must not be committed): QA render test in the build tree
`Tests/PerchTests/W11QARenderTests.swift` is in the merged tree. No REQ covers it. It writes PNGs to a hard-coded scratch path on every `swift test`. The qa-report says it is QA-only and "not added to main". Delete it from the tree before the commit (the copy in `qa-frames/W11QARenderTests.swift.txt` stays). If it is committed, it becomes a blocker (scope creep).

### N-1 (nit): `.fixedSize()` without the trailing frame from F1b
`AgentViews.swift:521`. With `fixedSize`, a long clock ("waiting 1 h 5 min") no longer truncates; the tool name shrinks instead. QA shows identical pixels at every age it tested, so this is fine. Only noting that the design's trailing-aligned frame was not used.

### N-2 (nit): `--agents-only` skips the W-13 result-card rows
They are judged at 0.8 but are not labelled "Agent ...", so a per-process agents-only run does not cover them. This matches the design's definition. Mention it in the help text if per-process runs are meant to cover every row at 0.8.

## Checked and fine
- Clock hoist: `kind`, `since` and `turnStarted` are read once outside the closure, and the tick uses `ctx.date`. Wait kinds keep `AgentElapsedSchedule` (REQ-7). Done, failed and W-13 `.result` cards get static text that matches the old `elapsed` default branch exactly.
- Turn timer: only the `Text` is inside the 1 s timeline. The icon's `.symbolEffect(.replace)` still fires on step change because the body re-runs when `session` changes.
- Timeline count: 4 `TimelineView(` before and after (bird periodic replaced by explicit, done-card instance now conditional). No new timers or repeating animations (AC-8 test plus my grep of the diff).
- `thinkingEntries` / `thinkingAt` are correct, and `stepAt ?? since` matches main.
- Script: `bash -n` clean per QA. `set -uo pipefail` is safe with `${ROW_LIMIT:-}`. The `conditions` helpers are defined before use. The question hook exits at once (`shouldWait` is false for AskUserQuestion), and the approval hook is held, then released. The payloads use their own session ids (`energy-question`, `energy-approve`) and `/tmp/energy-check`. No probe command can answer Allow or Deny.

## Verdict
Blockers: B-1 (energy-check `kill_hooks` over-match). Energy: pending T-159, not a blocker.

## Re-review (T-192 fixes)

Build: same scratch tree. Read-only; the energy check was not run.

- **B-1: fixed.** `hook_event` (L245) records the pid of the inner subshell, which `exec`s into the hook client, so the recorded pid is the hook's own. `kill_hooks` (L247-253) kills only the pids in `$WORK/hook.pids` (`$WORK` is a fresh `mktemp -d`, so no stale pids carry over). No `pkill` remains that can match a hook.
- **S-1: fixed for the kill part. The routing part is warned about, as agreed.** `restore` kills `$PID`. The fallback pattern `Perch-Energy\.app/Contents/MacOS/Perch$` is used only when no pid is known. Patterns checked:
  - The probe is started with `open -n` and no arguments, so its command line ends in `.../Perch-Energy.app/Contents/MacOS/Perch`. The anchored `$` matches it (L138, L180).
  - Real hooks run `exec "$P" --agent-hook "$@"` (AgentLink.swift:34), so their command line always ends in `--agent-hook` or its arguments. They never match `Perch$`, whether they run against the probe or against /Applications.
  - L109 and L125 `^/Applications/Perch\.app/Contents/MacOS/Perch$` match the running app's real command line (checked with read-only `pgrep -fl`: one match, the app; its perch-nowplaying.pl helper and any hooks don't match). L125 no longer kills real hooks to the user's own Perch. Main's unanchored pattern did.
  - The real-session count goes into Conditions at start and end, and is sampled before the question and approval rows. The waiting, folded, finished, question and approval rows get the "real agent active" note. A warning prints when the probe starts. `--agents-only` now runs the W-13 result rows (help text updated).
- **S-2: fixed.** The bird uses `isThinking(at:date: ctx.date)`. The unit test covers both entries.
- **S-3: accepted.** The floor is raised: `min = max = preferred = 30`. design.md now records that 30 vs 60 is decided by the T-159 measurement (try F2a if 30 passes with headroom). The T-159 qa-report must carry that A/B and the on-screen recording.
- **S-4: fixed.** W11QARenderTests.swift is gone from the tree.
- Nits N-1 and N-2 are unchanged or covered.

New nits (none blocking):
- N-3 `energy-check.sh:250`. The question hook exits on its own at once, but its pid is still killed about one window later. PID reuse within seconds is very unlikely on macOS (pids are handed out in order), but a `ps -o command= -p "$p" | grep -q -- '--agent-hook claude$'` guard before `kill` would rule it out.
- N-4 `energy-check.sh:368`. The "real agent active" note skips the "Agent working" rows and the W-13 result rows. A real working session (an extra ring) or a real finished turn (a result notice) spoils those too. The start count in Conditions does show it. Widen the `case` to `"Agent "*|"Result card"*`.
- N-5 `qa-report.md` AC-5 row still says "frame rate range 15-30". Update it to 30-30 when T-159 re-runs QA.

Verdict: **no blockers.**
