# Agent animation energy: design (W-11)

Spec: `spec.md` (approved 82e199e43631f09f). Decisions: `decisions.md` (team decides visible changes, listed with frames; target 0.8% for agent rows; no product change if the clean baseline passes; baseline and after-run only when the user says the Mac is idle).
Code read: main at 6a37e1f (`Sources/Perch/Views/AgentViews.swift`, `IslandState.swift`, `NotchController.swift` probe section, `Services/AgentCenter.swift`, `Services/AgentModel.swift`, `Services/AgentLink.swift`, `Views/NotchRootView.swift`, `scripts/energy-check.sh`).

## Approach

Three steps, in this order:

1. **Measure what is not measured yet (script only).** Extend `scripts/energy-check.sh` with the folded waiting dot, the question card and the approval card as their own rows. Add a separate agent limit (0.8) and an agents-only mode for quick per-process runs. This needs no Swift change: the question and approval cards are driven through Perch's real hook client (`Perch --agent-hook claude`), which the probe build already contains.
2. **Clean baseline** on an idle Mac, when the user says so (REQ-1, REQ-10). If every agent row is at or under 0.8%, stop: no product code changes (REQ-3, AC-4).
3. **Only if a row is over 0.8%:** fix the suspects below, cheapest and most invisible first, in `AgentViews.swift` only. Re-measure per process after each fix, and stop as soon as the row has a safe margin. Then take the after-run on an idle Mac.

The smallest design that meets every requirement: one script file, plus at most one Swift view file and one new test file.

## What runs while an agent is working or waiting (read from the code)

| State in the check | What is on screen | What repeats while nothing happens |
|---|---|---|
| Agent working, wing: bird | Ring and count on the left. On the right, the bird (only when the resting island is empty, so the agents take both wings; otherwise the small `AgentsPart` badge with the ring) | Core Animation ring spin (1.1 s per turn, `repeatCount = .infinity`). `TimelineView(.periodic(by: 3))` re-evaluates the whole bird `ZStack`, including `keyframeAnimator`, `rotationEffect` and the symbol `contentTransition`, every 3 s, only to notice "thinking" after 12 s. |
| ... wing: words | Ring plus `AgentStepWords` | The ring only. The words' `.id(steps)` and `.transition(.push)` run only when a step arrives; in the check a single step arrives before the window starts. |
| ... wing: trail | Ring plus `AgentStepTrail` | The ring only. |
| ... wing: timer | Ring plus `AgentTurnTimer` | The ring, plus `TimelineView(.periodic(by: 1))` re-evaluating icon and clock text every second. |
| ... wing: nothing | Ring and count | The ring only. |
| Agent waiting for you | The probe's `Notification`/`agent_needs_input` makes an *input* wait. `card.halts` is true, so `AgentCardView` (question kind) shows for its first minute. The measured window (6 s settle plus 20 s) falls entirely inside that minute. | The card's clock: `TimelineView(AgentElapsedSchedule)`, which ticks every 1 s for the first 60 s and then every 60 s (REQ-7). Each tick re-renders "waiting N s" in the card's top row (`HStack` with `Spacer`), so the row's text width can change and trigger layout. |
| Agent finished, not yet seen | A done card for 9 s, if "show finished" is on and Agents is Important; then the right wing shows a check and the count | The done card's clock also ticks at 1 s through `AgentElapsedSchedule`, but its text ("took N") never changes. |
| Folded waiting dot (new row) | After 60 s the card folds (`IslandState.scheduleFold`, one-shot `asyncAfter`). The resting island then shows a hand and the count | Nothing. Expected cheap. |
| Question card (new row) | A question-kind wait (`AskUserQuestion`) with a header chip, two lines and "Answer in ..." | The same 1 s clock as the waiting card. |
| Approval card (new row; it is a separate state: different form, Allow and Deny buttons, no fold) | `kind == .approval` | The same 1 s clock. |

Not per tick, but worth knowing:
- `NotchRootView`, `AgentCompactView`, `AgentCardView` and `AgentsPart` all observe `AgentCenter.shared`. Any `@Published` change (ledger, approvals, lastHeard) re-runs the root body, including `state.size(...)`, `LiveContext.current` and `restingShown`. In steady states nothing publishes, except the 300 s prune timer, which reassigns the ledger every 5 minutes (negligible).
- `.animation(.islandFast, value:)` and `.contentTransition(.numericText())` cost only on change.
- Every display has its own island, so on a Mac with two displays each cost appears twice. The report must record the number of displays and their refresh rates (ProMotion runs the ring at 120 Hz).
- The check's own `post state` every 5 s is the same for every row. Compare agent rows against the "Resting, nothing happening" row from the same run.

## Suspects, ranked by likely cost

1. **S1: The 1 s card clock** (waiting, question and approval cards; and the "Agent waiting for you" row, 1.30% last time). Each tick wakes the process and runs a SwiftUI graph update, a text layout (which may spread to the top row because the width changes), text rasterising and a Core Animation commit for a large window. It is the only per-second SwiftUI work in that state. Most likely real.
2. **S2: The Core Animation ring** (every working row). The rotation runs in Core Animation. It is not certain how much of each frame the Perch process pays on this macOS version (render-server work versus in-process display cycles), especially at 120 Hz. It is common to all five wing rows, so it is the first thing to check if all of them sit near the limit.
3. **S3: The 1 s turn timer** (`AgentTurnTimer`). The same kind of cost as S1 but in a small view. The icon and its `.symbolEffect(.replace)` content transition sit inside the timeline closure, so they are re-evaluated every tick.
4. **S4: The 3 s bird timeline.** 0.33 wake-ups per second, each re-evaluating the whole bird, including the keyframe animator.
5. **S5: The done card's useless 1 s clock** (finished row, for 9 s of the window).
6. **S6: "Words" itself.** Nothing in `AgentStepWords` repeats. The 1.10% reading was taken on a Mac that was not idle, and "nothing" (same ring, no wing view) passed, so this is most likely noise. Confirm with a per-process A/B run (words against nothing in the same run). Fix it only if it stays measurably above "nothing".
7. **S7: Root re-evaluation on `AgentCenter` publishes.** Only on events. Not a target unless `sample` shows root-body work during a quiet row.

## Measuring before the idle window (per process)

Only the idle-window runs count as final (REQ-10, AC-12). Everything here is for finding and comparing suspects, and is reported as "per-process, not final".

- **Why the energy script and not a second Perch.** A second Perch next to the user's would take over `agents.sock` (the server unlinks and rebinds it), write the same `com.nishant.perch` preferences, and draw a second island. So per-process runs use `scripts/energy-check.sh`, which quits the user's Perch and puts it and the settings back afterwards. **Each run quits the user's Perch for a few minutes: the lead tells the user before each run.** No idle Mac is needed. Never run it from `/Applications` or against the installed app.
- **Quick runs:** `scripts/energy-check.sh --agents-only --seconds 30` (new option, see below). It measures the "Resting" control row plus every agent row, in about 6 minutes. Run it from the developer's scratch copy: the script uses `./Perch-Energy.app` relative to its own repository root, so variant builds stay separate.
- **Use wake-ups, not just CPU, while the Mac is in use.** The script already prints `wake/s` per row (from `top -stats idlew`). Wake-ups are far less sensitive to the user's activity than CPU %. A 1 s timeline shows as about +1 wake/s over "Resting". The 3 s bird shows as about +0.33.
- **A/B within one run, repeated.** Build variant probes in scratch, with one suspect switched off in each (for example the spin not added, or the card clock replaced by static text). These are temporary experiment edits in scratch only, never committed. Run baseline, variant, baseline with `--skip-build` after swapping `Perch-Energy.app`. Compare each agent row minus that run's Resting row.
- **Where the time goes:** during a row, in another shell, run `sample $(pgrep -f 'Perch-Energy.app/Contents/MacOS/Perch$' | head -1) 10 -file <scratch>/sample-<row>.txt`. Main-thread time in `AttributeGraph`/`ViewGraph` update means SwiftUI work (S1, S3, S4, S7). `CA::Transaction::commit` or display-cycle observers without graph updates point to S2. `sample` works on your own processes without sudo.
- **Second by second:** `top -l 30 -s 1 -pid <pid> -stats pid,cpu,idlew,power`.
- `powermetrics` needs sudo: not used.

## Fix options per suspect (only if the baseline shows a row over 0.8%)

Apply them in this order and stop when the row is at or under about 0.7% per process (margin for noise). Invisible fixes come first. Each one keeps or lowers the number of timelines and repeating animations (REQ-6). None changes the clock's rate (REQ-7).

**S1, card clock (invisible):**
- F1a: Make the clock not depend on `self`. Compute `since`, `turnStarted` and the kind outside the closure. Use `ctx.date` instead of `Date()`. Put the text in a new pure `static func clockText(kind:since:turnStarted:now:) -> String`. This also stops the ledger lookup (`agents.ledger.sessions.first`) running every tick.
- F1b: Contain the layout. Give the clock text `.fixedSize()` inside a trailing-aligned frame, so a tick does not re-lay out the top row. Pixel-compare before and after frames; it must look the same.
- F1c: Done and failed cards get a static `Text` with no `TimelineView`. Their text never changes. This removes one timeline instance per card.

**S2, ring:**
- F2a (invisible on 60 Hz screens, slight on ProMotion): set `a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)` on the spin animation (macOS 12+; Perch needs 14). On a 120 Hz screen the ring then turns at 60 fps. List it as a visible change, with frames from a ProMotion screen.
- F2b (visible, only if F2a is not enough): `preferred: 30`. List it with frames.
- Build state (T-192, review S-3): the build ships F2b as `CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)`. Whether 60 fps (F2a) or 30 fps is final is decided by the T-159 measurement: if 30 passes with headroom, try 60 there and keep 60 if it also passes.
- The same rotation speed (1.1 s per turn), track, arc and colour. The Reduce Motion guard in `spin()` stays as it is.
- Not chosen: slowing the turn (does not reduce frames); a static ring (a redesign, out of scope).

**S3, turn timer:**
- F3a (invisible): move the icon and its `contentTransition` out of the `TimelineView`, so only the clock `Text` is inside the closure.
- F3b (possibly visible; measure first): replace the `TimelineView` with `Text(timerInterval: start...Date.distantFuture, countsDown: false)`. It removes one timeline. The format must stay "0:42" and "1:02:33", with monospaced digits. Any difference in width or format goes on the visible-change list. Use it only if per-process numbers show it is cheaper.

**S4, bird:**
- F4 (nearly invisible): replace `.periodic(from: .now, by: 3)` with `.explicit([thinkingAt])`, where `thinkingAt = (stepAt ?? since) + 12`. This is one entry, so the bird redraws once when "thinking" begins, not every 3 s. The ellipsis appears at exactly 12 s instead of 12 to 15 s. List that timing as a visible change, with frames. The number of timelines is unchanged (one replaces another). Extract `static let thinkingAfter: TimeInterval = 12` and `static func thinkingAt(_ s: AgentSession) -> Date` for the test.

**S5:** covered by F1c.

**S6, words:** no change unless the A/B run shows a real gap. If it does, `sample` first, and add the finding to this design before changing anything.

**S7:** no change planned.

Not allowed (REQ-6, REQ-7): new `Timer`, `Timer.publish`, `DispatchSourceTimer`, `CADisplayLink`/`displayLink`, `repeatForever`, `phaseAnimator`, repeating `asyncAfter` loops, new `TimelineView`s, or any change to `AgentElapsedSchedule.gap`.

## Files to change

### Slice A: `scripts/energy-check.sh` (T-156 builds it; T-161 uses it for the runs and report; the two never edit it at the same time)

(REQ-1, REQ-2, REQ-3, REQ-10)
- `--agent-limit N` (default `0.8`): rows whose label starts with `Agent ` are judged against it; every other row against `--limit` (default 1.0). Each row prints the limit it was judged against. The final line says both limits, for example `PASS: agent states at or under 0.8%, others at or under 1.0%`.
- `--agents-only`: run "Resting, nothing happening" and every agent row, nothing else, for per-process runs. Exit codes are unchanged.
- **Before the probe starts:** `defaults write "$DOMAIN" agentsApproveFromNotch -bool true`, so the approval card can show. The existing `defaults import` restores it.
- `hook_event <file>`: runs the probe's own hook client so that its parent is launchd, not the user's terminal. Otherwise `AgentCenter.host(among:)` would match Terminal, and with Terminal in front the card would be held back as "app in front":
  `( ( sleep 0.5; "$PROBE_APP/Contents/MacOS/Perch" --agent-hook claude <"$1" >/dev/null 2>&1 ) & )`
  The JSON payloads are written to `$WORK`. Example question payload: `{"hook_event_name":"PermissionRequest","session_id":"energy-question","cwd":"/tmp/energy-check","tool_name":"AskUserQuestion","tool_use_id":"energy-q1","tool_input":{"questions":[{"header":"Branch","question":"Which branch should I use?"}]}}`. The approval payload uses `tool_name` `Bash` and `tool_input` `{"command":"echo energy"}`. That hook stays connected waiting for an answer, and the script kills it after the row (`pkill -f 'Perch-Energy.app/Contents/MacOS/Perch --agent-hook'`), which releases the request and closes the card.
- `pointer_over_island`: reads `NSEvent.mouseLocation` through `osascript -l JavaScript` (no permission needed) and reports whether the pointer is within the top-centre island area of the main screen. While the pointer is there, folding is postponed every 2 s, so the folded row would measure the card.
- **New order of the agent block** (existing rows keep their names):
  1. The five working rows, unchanged.
  2. "Agent waiting for you": unchanged; note the time the Notification was sent.
  3. **"Agent waiting, folded dot"**: sleep until at least 64 s after the Notification. If the pointer is over the island, or `state waiting` is not 1, the row is `not_measured`. Otherwise measure it.
  4. "Agent finished, not yet seen", then `SessionEnd`: unchanged.
  5. **"Agent question card"**: `agent:UserPromptSubmit:energy-question`, then `hook_event` with the question payload. Check `state waiting` = 1, else `not_measured "hook didn't arrive"`. Then measure, then `agent:SessionEnd:energy-question`.
  6. **"Agent approval card"**: `agent:UserPromptSubmit:energy-approve`, then `hook_event` with the approval payload in the background. Check `waiting` = 1. Measure, kill the hook, then `agent:SessionEnd:energy-approve`.
- Any row that cannot be measured is written as `NOT MEASURED` with a reason, so the script exits 3 (AC-2).
- Update the header comment: the new options, the two limits, and that the agent rows take about 2 minutes longer.

### Slice B (only if the baseline shows an agent row over 0.8%): `Sources/Perch/Views/AgentViews.swift` (T-158)

(REQ-3, REQ-4, REQ-5, REQ-6, REQ-7, REQ-8). Apply only the fixes the measurements need, from F1a, F1b, F1c, F2a/F2b, F3a/F3b and F4 above. Do not touch `AgentElapsedSchedule`, the fold logic in `IslandState`, `AgentCenter`, or anything outside this file.

Plus a new test file, `Tests/PerchTests/AgentEnergyTests.swift` (T-158): unit tests for the new pure helpers, and the source-count guard for AC-8 (see the test plan).

`IslandState.swift` and `NotchController.swift`: no change planned. If the developer finds a cost there, it goes back to the architect first.

## Interfaces and data flow

- Script: `energy-check.sh [--agent-limit N] [--agents-only] [existing options]`. Row labels are as above. `results.tsv` gets a sixth column with the limit the row was judged against; existing columns stay in the same order.
- Hook path for the new rows: `hook client` → `agents.sock` → `AgentCenter.receive` (needs Agents on, as the existing rows already do) → `apply`/`handle` → `onCard` → `NotchController.showAgentCard` → `IslandState.showAgentCard` → `NotchRootView` → `AgentCardView`.
- Swift (only if slice B runs):
  - `AgentCardView.clockText(kind: AgentCard.Kind, since: Date, turnStarted: Date?, now: Date) -> String`: "waiting N" for approval and question cards, "took N" otherwise, with the same text as today's `elapsed`.
  - `AgentBird.thinkingAfter: TimeInterval = 12` and `AgentBird.thinkingAt(_: AgentSession) -> Date`.
  - No new public state, no new `@Published`, and no change to `AgentCenter` or `IslandState`.

## Edge cases and risks

- **Wing rows measure the wing only when the resting island is empty** (`agentsTakeOver`). With the user's own resting items, all five wing rows show the `AgentsPart` badge and are the same. The script cannot tell which (no probe state for it). The first per-process run includes a screenshot of the notch to record which applies, and the report says so.
- **The done card needs "show finished" on and Agents set to Important;** otherwise the finished row has no card. The report records both settings.
- **The probe rewrites `~/Library/Application Support/Perch/bin/perch-hook`** to point at itself (`AgentLink.writeLauncher`). This already happens today. If the user's Perch was not running before the check, the launcher keeps pointing at the probe until Perch next starts. It is harmless (same client code), but it is noted for QA. No change in this work.
- **Folding** is postponed while the pointer is on the island: handled by `pointer_over_island`.
- **The question card can replace the waiting card**, since there is one card at a time. The order above finishes each session before the next one starts.
- **Reduce Motion** (REQ-5): `spin()` keeps its guard. The peck and push run only when a step arrives, not on their own, as today. If Reduce Motion is switched on while an agent is already working, the ring already spinning keeps spinning until the view is rebuilt. That is today's behaviour and is out of scope; QA notes it under AC-7.
- **`preferredFrameRateRange`:** the effect depends on the display. Frames for AC-5 come from the built-in ProMotion screen if the Mac has one.
- **Noise:** non-idle per-process numbers can move by ±0.3 points. Decisions use wake/s and same-run A/B comparisons, never single CPU readings.
- **Baseline passes:** slice B is not done at all (AC-4).

## Test plan

| AC | How | Where / evidence |
|---|---|---|
| AC-1 | Idle-window run of the unchanged build (6a37e1f plus slice A only): `scripts/energy-check.sh --seconds 30`. Table of every agent row with CPU and wake/s. The report states the date, window length, user's idle confirmation, nothing playing, displays and refresh rates, and whether the wing view took over. | `specs/W-11-agent-animation-energy/qa-report.md` (baseline section), `last-results.tsv` copy |
| AC-2 | Script check: run `--agents-only`. The output has "Agent waiting, folded dot", "Agent question card" and "Agent approval card" rows. Force a failure (for example probe Agents off, or the pointer held over the island) and confirm `NOT MEASURED` and exit 3. Also `bash -n scripts/energy-check.sh`. | Script run log in the report |
| AC-3 | Idle-window run of the fixed build with the default `--agent-limit 0.8`. Every `Agent ` row prints `ok` against 0.8. | qa-report (after section) |
| AC-4 | The same after-run: every non-agent row ok at 1.0, or failures listed as non-agent. If the baseline passed: `git diff --stat` shows only `scripts/energy-check.sh` and spec files. | qa-report plus diff stat |
| AC-5 | For each wing style, and for the waiting, question and approval cards: screen recording or frame grabs of the previous and fixed builds, side by side (`scripts/share-kit/grabframes.swift` and `contactsheet.swift` can make the sheets). Every difference is listed (expected only from the F2a/F2b, F3b and F4 items that were used). Anything not listed fails. | qa-report "Visible changes" table with frame images in the spec folder |
| AC-6 | Unit tests: the existing `AgentQuestionTests` fold and unfold tests (`IslandState.foldDelay` short). Manual: a Debug build with a real or injected wait left over 60 s folds, and unfolds on click and on hover. | `Tests/PerchTests/AgentQuestionTests.swift`; manual note in qa-report |
| AC-7 | Manual: Reduce Motion on, agent working, each wing. The ring is still and nothing moves without a step (recording 10 s). Code: `spin()` guard unchanged in the diff. | qa-report |
| AC-8 | Unit test in `AgentEnergyTests`: reads `Sources/Perch/Views/AgentViews.swift` and counts `TimelineView(` (≤ 4 at 6a37e1f), `repeatCount` (≤ 1), and `Timer(`/`Timer.publish`/`DispatchSource.makeTimerSource`/`CADisplayLink`/`displayLink(`/`repeatForever`/`phaseAnimator` (0, matching whole calls so `AgentTurnTimer(` does not count). Plus a review grep of the whole diff for the same words. | `Tests/PerchTests/AgentEnergyTests.swift`; review |
| AC-9 | Existing `AgentElapsedSchedule` gap and entries tests (AgentQuestionTests lines 232-236) stay and pass. Add a check that entries stay 1 s apart until 60 s and 60 s apart after, from a start of 30 s. If F1a is used: `clockText` gives "waiting 5 s" and "waiting 2 min" for those times. Manual: watch a card's clock for 70 s. | AgentQuestionTests, AgentEnergyTests; manual note |
| AC-10 | `swift test` (all agent suites: AgentTests, AgentQuestionTests, AgentAllowTests, AgentQALiveTests) passes. | Test log in qa-report |
| AC-11 | Compare the baseline and after full runs, non-agent rows: none rises by more than 0.2 points, and none that passed is over 1.0%. | qa-report comparison table |
| AC-12 | Until the user says the Mac is idle, the qa-report holds only build, unit and per-process results, marked "per-process, not final". | qa-report |

## Parallel slices

| Slice | Task | Files (only these) | When |
|---|---|---|---|
| A: check rows, agent limit, agents-only mode | T-156, then T-161 for the runs and report | `scripts/energy-check.sh` | Now. T-161 starts after T-156 is merged, never alongside it. |
| B: view fixes, only if needed | T-158 | `Sources/Perch/Views/AgentViews.swift`, new `Tests/PerchTests/AgentEnergyTests.swift` | Per-process investigation (scratch builds, wake/s, `sample`) can start now. Committed changes only after the clean baseline shows an agent row over 0.8%. |

The two slices touch disjoint files. The qa-report and frame images in the spec folder belong to the runs and QA (T-161 and the QA task), not to either developer slice.
