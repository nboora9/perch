# W-11 QA report (T-190): view fix, offline checks

Build under test: /private/tmp/claude-501/s/694256421171/scratchpad/w11m/build (W-11 fix merged onto main 4890084). Energy ACs are not run here (pending T-159).
Frames: `qa-frames/sheet-*.png` (contact sheets). All 59 individual PNGs are in /private/tmp/claude-501/s/694256421171/scratchpad/qa-out/fixed (fixed build) and /private/tmp/claude-501/s/694256421171/scratchpad/qa-out/main (main 4890084); the QA render test is saved as `qa-frames/W11QARenderTests.swift.txt` (QA-only, not in Tests/).

Method: offscreen NSHostingView in an unshown NSWindow (no window on screen), same test file run on both builds; the 59 PNGs from the two builds are pixel-identical (0 differ).

| AC | REQs | result | evidence |
|---|---|---|---|
| AC-1 baseline | 1,10 | pending (T-159) | idle-Mac run |
| AC-2 new rows, exit 3 | 2 | pass (read + syntax; not run, per instruction) | bash -n OK; rows "Agent waiting, folded dot", "Agent question card", "Agent approval card" present; NOT MEASURED -> exit 3 at the INCOMPLETE branch. Not executed. |
| AC-3 agent rows <= 0.8 | 3,10 | pending (T-159) | |
| AC-4 non-agent <= 1.0 | 3 | pending (T-159) | |
| AC-5 visible differences | 4 | pass | Ring: animation still 1.1 s, endless, 0 to -2pi, same geometry; only change is frame rate range 15-30 (preferred 30), main had none (invisible in a still, is the one listed visible change on 60/120 Hz screens). Wings (5 styles x light/dark), bird 5/11/13/40 s, cards (11 ages, done, approval) x light/dark: pixel-identical to main. Bird thinking: ellipsis from 12 s (unit test: exactly 12 s; main showed it at 12 to 15 s). |
| AC-6 fold | 4,8 | pass (suite) | AgentQuestionTests pass in the full run; fold code not in the diff. Not exercised on screen. |
| AC-7 Reduce Motion | 5 | pass | With the system flag forced on in-process: ring has no spin animation, and the whole compact view has 0 animated layers (QA ringReduceMotion). Guard in spin() unchanged. |
| AC-8 no new timers | 6 | pass | AC8 test passes; TimelineView( count in AgentViews: 4 (<= 4), repeatCount 1; the diff swaps one periodic bird timeline for an explicit one, moves the turn-timer icon out, adds none. |
| AC-9 clock schedule | 7 | pass | AC9 test (1 s to 60 s, then 60 s; clockText "waiting 5 s", "waiting 2 min", "took 2 min"). Live: the clock region (x763-775, y90-107 of 840 px) is the only area that changes between ticks about 1.1 s apart; frames identical to main. |
| AC-10 existing tests | 8 | pass | see run below |
| AC-11 non-agent comparison | 9 | pending (T-159) | |
| AC-12 no final numbers early | 1,10 | pass | nothing recorded here |

## What I saw
- Ring (sheet-ring.png): purple arc about 2/3 of a circle on a faint track, at four phases it turns clockwise-looking rotation steps (arc start at top, then upper-left, then left-bottom, then right), sharp edges, no clipping, same on light and dark.
- Bird (sheet-bird.png): at 5 s and 11 s the bird has a small terminal icon above its head; at 13 s and 40 s it shows "..." instead. Perch bar beneath. Light and dark both legible.
- Wings (sheet-wings.png): ring plus count 1 on the left; right side shows bird, "Thinking" words, trail dots, "0:01" timer, or nothing. In this fake session the step had not registered so they show the thinking state; same on main.
- Cards (sheet-cards-*.png): "waiting 1 s", "9 s", "10 s", "59 s", "1 min", "2 min" sit right-aligned at the same place on the top row; the rest of the card (tool name, hand icon, sentence) does not move at any age. Done card: "took 2 min" static, Open and Later buttons. Approval card: "waiting 20 s" and a Bash chip.
- Turn timer (sheet-timer.png): 0:59, 1:00, 1:01 advancing one per second, icon unchanged.

## Failures
1. FAIL (scripts/energy-check.sh, W-13 rows): the merged script ignores ROW_LIMIT. In `measure()` the local `limit="${ROW_LIMIT:-$LIMIT}"` is now unused and the verdict uses `limit_for "$label"`, which gives 0.8 only for labels starting with "Agent ". The three W-13 rows ("Result card, then the time after it: success/failed" and "Result card showing for the whole window: needs-decision (AC-13)", set to 0.8 with ROW_LIMIT) are now judged at 1.0 instead of 0.8. On main 4890084 the verdict was `$pct > $limit`. Reproduce: `diff <(git show 4890084:scripts/energy-check.sh) scripts/energy-check.sh` around lines 189/218 (main) and 314/343 (merged). Fix: make `limit_for` return $ROW_LIMIT when set (or start those labels with "Agent "), and print that limit.
2. Restore guard is intact (`backup_ok` checked before the `defaults delete`), not a failure.

Other checks: `bash -n scripts/energy-check.sh` OK; per-row limit column added; agent rows present. Release build (`swift build -c release`) succeeded; `strings` on the Release binary: 0 occurrences of `app.perch.diagnostics` (the string exists only in source behind the probe build).

## Test run
`swift test --no-parallel`, merged build with my 7 QA render tests added: "Test run with 679 tests in 92 suites passed" (672 plus 7 QA). Not added to main.

## Not verified
Real on-screen ring frame rate (30 fps cap) and any energy number; fold/unfold on screen; Reduce Motion with the real system setting (simulated in-process).
