# W-11 Agent animation energy

## Summary
Perch's energy check failed in two agent states on the last QA run: "Agent working, wing: words" at 1.10% and "Agent waiting for you" at 1.30% of one core, against a limit of 1.0% at rest. Those readings were taken on a Mac that was not fully idle and were never rerun. This work item first takes a clean baseline on an idle Mac to confirm which agent states are really over the limit, then, if needed, reduces the energy those states use so that every agent state is at or under 0.8%. The look may be simplified or slowed only if needed, and each visible change is listed with before and after frames. The check also does not yet measure the folded waiting dot or the question card, so it is extended to cover them.

## For you, in plain words
- What we ask: Approve a plan to measure the agent animations on a quiet Mac, then trim their energy use to the 1.0% limit without changing how they look.
- Why it matters: Two agent states used slightly more battery than Perch allows itself, and they run whenever an agent is working or waiting on you.
- If you say yes: We build and check what we can now, then wait for you to tell us the Mac is idle and silent, take a before measurement, make the fix, and take an after measurement.
- If you say no: The team revises the spec, for example allowing a simpler or slower animation, or accepting a higher limit for these states.
- Our recommendation: Yes, because it keeps the look as it is and only removes wasted work.

## Problem / goal
Perch is a menu bar and notch app that must stay under 1.0% average CPU at rest in every state the energy check measures. The agent states (an agent working with each wing style, an agent waiting for you, finished but unseen) were over in the last QA run. Earlier work moved the ring spin to Core Animation and made the bird move only on steps. Today's agent question alert added waiting cards that fold into a small waiting dot after one minute, with a clock that ticks every second for the first minute and then every minute. Goal: every agent state is measured cleanly and stays at or under the limit, for the user who keeps Perch running all day.

Relevant code: Sources/Perch/Views/AgentViews.swift (ring spinner, bird and its 3-second timeline, turn timer on a 1-second timeline, step words, step trail, elapsed clock schedule), Sources/Perch/IslandState.swift, scripts/energy-check.sh (states: "Agent working, wing: bird/words/trail/timer/nothing", "Agent waiting for you", "Agent finished, not yet seen").

## Scope
- Take a baseline energy measurement of all agent states on an idle, silent Mac before any change.
- Find what in those states costs the most and reduce it.
- Extend the energy check to also measure the folded waiting dot and the question card (and the approval card if it is a separate state).
- Take an after measurement on an idle, silent Mac and record both in a report.
- Unit or script checks for anything changed (for example the clock schedule).

## Out of scope
- Energy of non-agent states (pages, add-ons, widgets, activity log), except to confirm they did not get worse.
- New agent features or new animations.
- Changing the limit of 1.0%.
- Any visible redesign of the agent cards, wings or waiting dot.

## Requirements
- REQ-1: Before any product change, a baseline energy measurement exists for every agent state (working with each of the five wing styles, waiting for you, finished not yet seen, folded waiting dot, question card), taken on an idle, silent Mac, and recorded in the work item's report.
- REQ-2: The energy check measures the folded waiting dot and the question card as their own named states, in addition to the states it measures today.
- REQ-3: After the change, every agent state named in REQ-1 averages at or under 0.8% of one core at rest in the energy check, on an idle, silent Mac. This is stricter than the general 1.0% limit, which stays for all other states. If the clean baseline already shows every agent state at or under 0.8%, no product code is changed and the work closes with the baseline report and the two new check rows (REQ-2).
- REQ-4: The developer may simplify or slow an agent animation if that is needed to meet REQ-3, but only as much as needed. Every visible change is listed in the QA report with before and after frames. Anything not listed behaves and looks as today, and the agent information shown (counts, steps, clock, cards) is unchanged.
- REQ-5: With macOS Reduce Motion on, the ring does not spin and no agent animation that was previously suppressed runs; this is unchanged from today.
- REQ-6: The change adds no new timers, timelines or repeating animations. The number of repeating timers and timelines used by agent views does not increase.
- REQ-7: The elapsed clock on waiting cards still updates every second during the first minute and once a minute afterwards, unless the user approves a different rate.
- REQ-8: Agent states still behave correctly: the working count, waiting count, finished-unseen state, fold into the waiting dot after one minute, and the question and approval cards show the same information and respond to the same actions as before.
- REQ-9: Energy of the non-agent states in the energy check does not rise above its pre-change reading by more than normal measurement noise, and none that passed before goes over 1.0%.
- REQ-10: The baseline and after measurements are each taken only after the user says the Mac is idle, and each report states the date, the window length, and that nothing was playing and the Mac was not in use.

## Acceptance criteria
- AC-1 (REQ-1, REQ-10): Given the user has said the Mac is idle and nothing is playing, when the energy check is run on the unchanged build, then a baseline table lists every agent state with its CPU percentage and the report notes the idle conditions.
- AC-2 (REQ-2): Given the updated energy script, when it runs, then its output has separate rows for the folded waiting dot and the question card, each with a measured value or an explicit "NOT MEASURED" reason, and the script exits 3 if one cannot be measured.
- AC-3 (REQ-3, REQ-10): Given the fixed build and an idle, silent Mac, when the energy check runs with the limit set to 0.8 for the agent rows, then every agent row prints at or under 0.8%.
- AC-4 (REQ-3): Given the fixed build, when the full energy check is run, then every non-agent row is at or under 1.0%, and any failure is listed as outside the agent states. Given instead that the clean baseline already shows every agent state at or under 0.8%, then the diff contains no product code change, only the new check rows and the report.
- AC-5 (REQ-4): Given an agent working with each wing style, when the fixed build and the previous build are compared on screen (recording or side-by-side frames), then every visible difference is listed in the QA report with before and after frames, and any difference not listed fails the check.
- AC-6 (REQ-4, REQ-8): Given an agent that waits for you for over one minute, when the card is shown, then it folds into the waiting dot and unfolds on click as before.
- AC-7 (REQ-5): Given Reduce Motion is on, when an agent is working, then the ring is still and nothing else in the agent views moves on its own.
- AC-8 (REQ-6): Given the diff of the change, when searched for timers, timelines, repeating animations and display links in agent views, then none are added and none new exist elsewhere for agents.
- AC-9 (REQ-7): Given a waiting card, when its clock is watched, then it advances each second for the first 60 seconds and once a minute after; a unit test of the schedule's gap passes for both ranges.
- AC-10 (REQ-8): Given the existing unit and script tests for agents, when run, then they all pass.
- AC-11 (REQ-9): Given baseline and after full energy runs, when the non-agent rows are compared, then none rose by more than 0.2 percentage points and none that passed before is over 1.0%.
- AC-12 (REQ-1, REQ-10): Given the work is ready for the final measurement, when the user has not yet said the Mac is idle, then no baseline or after number is recorded as final; only build and per-process checks are reported.

## Non-functional
- Performance and energy: 0.8% of one core at rest for agent states, 1.0% for every other state; measured with the optimized probe build, not Debug.
- Accessibility: Reduce Motion honoured; VoiceOver labels for agent counts unchanged.
- Compatibility: same supported macOS versions as today.
- Security: no new permissions, network access or files.
- The measurement must not run while the user is using the Mac; the check restores the user's settings and Perch afterwards, as it does today.

## Open questions
None open. The four questions were answered by the user (see Decisions).

## Decisions
- 2026-12-25: Visible change: the team decides. The developer may simplify or slow the animation if needed; each visible change is listed in the QA report with before and after frames (REQ-4, AC-5).
- 2026-12-25: Target: every agent state at or under 0.8% average CPU at rest (REQ-3, AC-3).
- 2026-12-25: If the clean baseline already shows every agent state passing, close with the report and the two new check rows only, with no code change (REQ-3, AC-4).
- 2026-12-25: Scheduling: baseline first, after-run later; both only when the user says the Mac is idle (REQ-10).

## Changelog
- 2026-12-25: first draft.
- 2026-12-25: Applied the user's answers to the four open questions: REQ-3 (0.8% target, close with no code change if baseline passes), REQ-4 (team may change the look, listed with frames), AC-3, AC-4, AC-5; questions moved to Decisions.
