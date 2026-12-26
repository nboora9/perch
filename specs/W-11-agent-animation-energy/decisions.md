# W-11 decisions

## 2026-12-25 (user, answers to the open questions; spec approved with these)

- Visible change: "Team decides". The developer may simplify or slow the animation if that is needed to meet the target. Any visible change must be listed in the qa-report, with before and after frames.
- Target: every agent state must be at or under 0.8% average CPU at rest, stricter than the general 1.0% limit.
- If the clean baseline already shows every agent state passing, close with the report and the two new check rows only, with no code change.
- Scheduling: take the baseline first and the after-run later. Both happen only when the user says the Mac is idle.
