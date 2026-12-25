# W-9 decisions

## 2026-12-25 (user answers)

- Question 1, should an idle agent alert? Answer (b): FULL ALERT, same as a question. It clears when the user types a new prompt or the session ends. Recorded as REQ-7 / AC-7.
- Question 2, answer questions and approve plans from the island? Answer (a): not now. Show the question and an Open button only.
- Question 3, how to run the live check? Answer (a): a test HOME. The user approved the spec on that basis.
- Question 4, if some mode gives no signal before the answer? Answer (a): ship what works and list the gap plainly.

## 2026-12-25 (new evidence, coordinator)

- While the user answered a multiple-choice question in Claude Code in VS Code (auto mode), the island did show an alert; earlier a question was not shown. So some event reaches Perch for AskUserQuestion at least sometimes, most likely a PermissionRequest naming AskUserQuestion or ExitPlanMode. Decision: such events are shown as question or plan alerts with Open only, never Allow or Deny, and Perch returns no decision, because an "allow" without the user's answers could submit an empty answer or skip the choice (REQ-15 / AC-15). The live check records which event arrived in each case and why one showed and another did not (REQ-14 / AC-14).

## 2026-12-25 (user answers to design questions)

- Question, how do existing users get the new hook? Answer: ask once with a button. Settings > AI agents shows "Update needed" with a Reinstall button; Claude's settings change only when the user clicks it; Notification-based alerts work right away without it. Recorded in REQ-13 / AC-13.
- Question, which hiding rules apply to questions, plans and other waits? Answer: they SHOW EVEN WHEN AI agents is not set to Important. They stay hidden (as today) when the agent's own app (VS Code or Terminal) is in front, and during Focus or a call. A fixed-wording log line says why a card was hidden. Recorded in REQ-16 / AC-16.

## 2026-12-25 (user decisions on code review items S-1 and S-3)

- Long waits (S-1). Answer: "Shrink after 1 min". A question, plan, input or idle card stays full size for about 1 minute. After that it folds into a small "waiting" indicator on the closed island, so the menu bar beside the notch stays free and the island takes gestures again. Hovering or clicking the island shows the card again. The wait itself stays until cleared as today. The card is also cleared when the session's host app (Terminal, VS Code, etc.) quits; that is an app-quit event, not a timer. Recorded in REQ-17 / AC-17.
- No app to open (S-3). Answer: "Say 'Answer in your terminal'". When the host app is unknown (tmux, ssh, script), the card says "Answer in your terminal" and shows a close button instead of Open. REQ-3 now reads "Open when the app is known". Recorded in REQ-3 / AC-3.
