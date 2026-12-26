# W-13 decisions

## 2026-12-25 (user answers to the open questions)

- Question 1, should Perch guess a result from the agent's last message? Answer (a): no. Only an explicit notice sets a result type; Perch never guesses.
- Question 2, show when AI agents is not Important? Answer (c): failed and needs-decision always show; success shows only when AI agents is set to Important.
- Question 3, how to turn it off for a project? Answer (b): the Settings switch plus the environment setting PERCH_NOTIFY=off.
- Question 4, how long does a needs-decision card stay? Answer (a): about 1 minute full size, then folds until dismissed.
- Question 5, command name? Answer (a): keep `perch-hook notify`.
- Question 6, notice text in the Agents list for up to 2 hours? Answer (a): yes, in memory only.
- The user approved the summary that stated questions 4 to 6. Approval of the spec itself is recorded by the lead through the team tool, not here.

## 2026-12-25 (user decision on the architect's OPEN-1)

- Old flags: `--needs`, `--failed` and the no-flag form become plain aliases of the new result types in every respect. `--needs` behaves like needs-decision and folds, `--failed` like failed, no flag like success, and the title is shown. REQ-15 / AC-15 reworded to "still accepted and map to the same type, colour and rules as the new types". `--started` is unchanged.
