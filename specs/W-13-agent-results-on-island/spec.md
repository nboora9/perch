# W-13 Agent results on the island

## Summary
Today an AI agent can tell Perch only that it "finished" (or "stopped"). The user wants results worth knowing to show as a Perch notice: ready to commit, tests failed, needs your decision. Perch already has a command (`perch-hook notify`) that shows a card from any script or agent, with a few status flags, and it already receives the agent's last message when a turn ends. This work gives the command a clear, documented set of result types, makes the card say the result in one short line with Open, keeps it from showing twice next to the existing "finished" card, and adds an on/off switch. It does not make Perch guess a result by reading the agent's words (see open question 1).

## For you, in plain words
- What we ask: OK us to let agents and scripts send Perch a short result notice (worked, failed, needs your decision) that shows on the island with an Open button.
- Why it matters: today you only hear "finished"; you do not hear "tests failed" or "waiting for your decision" unless you look.
- If you say yes: we build a documented command with three result types, a switch in Settings, and a ready-to-paste line you can add to your agent's instructions; then we test with pretend agents before asking you to try a real one.
- If you say no: nothing is built; the team revises the plan from your answers.
- Our recommendation: yes, with the explicit command only; Perch reading the agent's words to guess a result is fragile and we would rather not start there.

## Problem / goal
User words (2026-12-25): "we can also add these type of things from the result to the notificaion of perch or the ai agents".
Current behaviour (read from code, 2026-12-25):
- `perch-hook notify [--failed|--needs|--started] [--title T] "message"` sends a card (Sources/Perch/Services/AgentLink.swift `notifyPayload`; AgentModel.swift `parseNotify`). No flag means "finished" (green). `--failed` is red, `--needs` is the yellow "needs you" card, `--started` marks work started. The message is cut to one line.
- When a hooked agent's turn ends, the Stop event carries `last_assistant_message` (live-check.md, case 1; Claude Code CLI 2.1.348). Perch already turns its first sentence into the line on the "finished" card and the Agents list. A StopFailure event gives the red "stopped" card. A subagent's own Stop is ignored; SubagentStop fires right after Stop even on a plain turn and is not proof of a subagent.
- A finished card shows only if "Say when an agent finishes" is on. Result cards (not questions or plans) also show only when AI agents is set to Important, and are hidden when the agent's app is in front, in Focus, on a call, or when another island panel is open.
- Not known yet (to be recorded in the live check, not guessed): what a command run by Claude's Bash tool can learn about its own session (a session id, the folder); whether Stop in VS Code and Codex carries the same fields; how long `last_assistant_message` can be; whether it is empty after a turn that only ran tools.

Goal: an agent (or a script, or the team lead) can tell the user a result that matters, in one short line, without duplicating the "finished" card and without reading anything it was not given.

## Scope
- Documented result types for `perch-hook notify`: success, failed, needs-decision.
- The card for each type: headline, one line of text, Open or close.
- When it shows and when it is held back (same rules as W-9).
- Not duplicating the existing "finished" card.
- A Settings switch, a copyable example and a copyable line to put in an agent's instructions.
- A live check of what Stop and the command can know.

## Out of scope
- Allow or Deny, or answering a decision from the island (Open only, as W-9).
- Perch reading transcript files or guessing a result from the agent's words (open question 1).
- Editing the user's agent instruction files or Claude settings. Perch only offers text to copy.
- Sounds or system notifications.
- Chat apps (Claude app, ChatGPT), which do not use hooks.

## Requirements
- REQ-1: The command `perch-hook notify` accepts a result type: `--result success`, `--result failed` or `--result needs-decision`, with optional `--title` and a message. The existing flags `--failed` and `--needs` mean the same as `failed` and `needs-decision`; no flag still means success; `--started` is unchanged.
- REQ-2: An unknown result type shows nothing, writes one fixed-wording log line, and exits successfully with no output, so an agent running it is never told it failed.
- REQ-3: A result card shows a headline that names the type (for example "Done", "Failed", "Needs your decision"), the title or project, and the message as one line of at most 140 characters (title at most 40), cut with an ellipsis. Control characters are removed.
- REQ-4: A result card has Open when the app the agent runs in is known; when it is not known it says "Check your terminal" with a close button instead. It never has Allow or Deny, and Perch never returns a decision for it.
- REQ-5: A needs-decision card is yellow and says a decision is needed. It stays full size for about 1 minute, then folds into the small waiting indicator the same way as the question cards in W-9, and shows again on hover or click. It is not a wait Perch tracks: it clears when the user presses Open or close, when the session sends a new prompt, or when its session ends.
- REQ-6: A result notice sent from inside an agent's session (same folder and same host app as a session Perch is following) is joined to that session. While that session's current turn is open, its end-of-turn "finished" card is not shown a second time; the notice is the one card. A failed or stopped turn (StopFailure) still shows its own red card unless a failed notice from the same turn already showed.
- REQ-7: If a notice cannot be joined to a session, it shows as its own card (like today). Sending the same type with the same text for the same title twice within 10 seconds shows one card.
- REQ-8: Perch does not infer a result type from an agent's last message. A turn end without a notice behaves exactly as today (finished card with the first sentence, or the red stopped card), including the "Say when an agent finishes" setting.
- REQ-9: A result card is held back when the agent's app is in front, in Focus, on a call, or while other island panels are open, exactly as other agent cards; each time, one fixed-wording log line names the reason and contains none of the message. A held-back needs-decision card is kept and shows when the app leaves the front, as in W-9.
- REQ-10: A switch in Settings > AI agents, "Result notices from agents and scripts", is on by default. When off, the command still exits successfully with no output and no card shows. The "Say when an agent finishes" switch keeps controlling only the plain end-of-turn finished card.
- REQ-11: Settings shows two copyable pieces of text next to the existing example: the command with all three result types, and one sentence a user can paste into a project's agent instructions (for example CLAUDE.md or AGENTS.md) that tells the agent when to send a result. Perch never writes to those files.
- REQ-12: The message and title appear only on the card and in the Agents list. They are kept in memory only, never written to disk, never logged (logs hold fixed wording and the result type only), never sent anywhere. Perch does not open the transcript file named in a hook payload.
- REQ-13: Result notices use no polling and no timers to detect anything: a notice is one command run, handled once. The only timer is the one-time fold in REQ-5.
- REQ-14: The command returns at once (well under 100 ms in the normal case), prints nothing, and exits successfully even when Perch is not running, so it never slows or breaks an agent or a build.
- REQ-15: The old flags (`--failed`, `--needs`, `--started`) and notices with no flag are still accepted and map to the same type, colour and rules as the new types (`--failed` is failed, `--needs` is needs-decision and folds, no flag is success, and the title is shown). `--started` is unchanged.
- REQ-16: Before this is called done, a live check records, from a real Claude Code run in a test HOME: the fields on Stop and SubagentStop for a turn with a message and for a turn that only ran tools; the largest `last_assistant_message` seen; what environment and folder a command run by the Bash tool can see (and whether it can learn its session); and the same for VS Code and Codex where possible. Anything not captured is listed as a known gap to the user.
- REQ-17: A failed or needs-decision notice shows even when AI agents is not set to Important. A success notice shows only when AI agents is set to Important. All three types are still held back by the rules in REQ-9 (app in front, Focus, call, another panel open).
- REQ-18: When the environment setting `PERCH_NOTIFY` is set to `off` where the command runs, the command exits successfully, prints nothing and shows no card. Any other value, an empty value, or no setting behaves as normal.

## Acceptance criteria
- AC-1 (REQ-1): Given the command, when run with `--result success`, `--result failed`, `--result needs-decision`, `--failed`, `--needs`, and with no flag, then a green, red, yellow, red, yellow and green card shows respectively; `--started` shows no result card and marks work started.
- AC-2 (REQ-2): Given `--result banana`, when run, then no card shows, the exit code is 0, nothing is printed, and the log has one fixed line with no message text.
- AC-3 (REQ-3): Given a 300-character message with a line break and a control character, when shown, then the card has one line of 140 characters or fewer ending in an ellipsis, no control character, and the type's headline.
- AC-4 (REQ-4): Given the host app is known, when the card shows, then Open brings that app to the front and the card has no Allow or Deny. Given the host is unknown, then the card says to check the terminal and has a close button and no Open. Given any result card, then the hook returns no decision.
- AC-5 (REQ-5): Given a needs-decision card showing, when about 1 minute passes, then it folds into the waiting indicator, the menu bar beside the notch is free, and hover or click shows the card again. Given it is showing, when Open is pressed, the session sends a new prompt, or the session ends, then it clears; another session's card is untouched.
- AC-6 (REQ-6): Given a followed session in the same folder, when it sends a success notice and then its turn ends, then exactly one card shows (the notice) and no second "finished" card. Given a notice of success followed by a StopFailure, then the red stopped card still shows. Given a failed notice then a StopFailure in the same turn, then one red card.
- AC-7 (REQ-7): Given a notice with no matching session, when sent, then it shows as its own card. Given the same notice twice in 10 seconds, then one card shows; given the same text 30 seconds apart, then two.
- AC-8 (REQ-8): Given a turn that ends with a message mentioning "tests failed" and no notice, when it ends, then the usual finished card shows with the first sentence and no failed or needs-decision card appears.
- AC-9 (REQ-9): Given the agent's app is in front, or Focus is on, or a call is active, when a notice arrives, then no card shows and the log has one fixed line naming the reason without the message. Given a needs-decision notice held back because the app was in front, when the user leaves that app and it is still not cleared, then the card shows.
- AC-10 (REQ-10): Given the switch off, when each result type is sent, then no card shows and the command exits 0 with no output; given "Say when an agent finishes" off and the result switch on, then a success notice still shows and a plain end-of-turn finish does not. Given a fresh install, then the result switch is on.
- AC-11 (REQ-11): Given Settings > AI agents, when opened, then the three-type command and the instruction sentence can each be copied, and no agent instruction file or Claude settings file changes.
- AC-12 (REQ-12): Given a message containing a distinctive test string, when shown and cleared, then the string appears in no log, no file written by Perch, and no network traffic, and Perch opens no transcript file.
- AC-13 (REQ-13): Given a 10-minute run with a needs-decision card showing, when CPU and wakeups are measured, then there are no periodic wakeups attributable to result notices (the single fold step is not periodic).
- AC-14 (REQ-14): Given Perch is not running, when the command runs, then it returns at once with exit code 0 and no output; given Perch is running, then the command's added time is under 100 ms in the normal case.
- AC-15 (REQ-15): Given `--title "Perch team" "message"`, `--failed`, `--needs` and `--started` as used today, when run, then none is rejected; `--failed` shows the same card and follows the same rules as `--result failed`, `--needs` the same as `--result needs-decision` (including the fold), no flag the same as `--result success`, the title is shown, and `--started` still marks work started.
- AC-16 (REQ-16): Given a logging test hook in a test HOME, when a message turn and a tools-only turn run in Claude Code (and VS Code and Codex where possible), then a written table is delivered to the user listing the fields found, what a Bash-run command can see, and each gap.
- AC-17 (REQ-17): Given AI agents is not set to Important, when a failed notice and a needs-decision notice arrive, then both show; when a success notice arrives, then no card shows. Given AI agents is set to Important, then all three show. Given the agent's app is in front, or Focus is on, or a call is active, then none of the three shows, whatever the Important setting.
- AC-18 (REQ-18): Given `PERCH_NOTIFY=off`, when the command runs with each result type, then it exits 0, prints nothing and no card shows. Given `PERCH_NOTIFY` set to `on`, `0`, `OFF`, an empty value, or not set, then the notice shows as normal (subject to REQ-10 and REQ-17).

## Non-functional
- Energy: event-driven only; no polling.
- Performance: card within 2 seconds of the command; command under 100 ms added.
- Accessibility: VoiceOver reads the type, the title, the one line and the app name with Open; colour is not the only sign of the type (each type has its own symbol and headline); works with Reduce Motion.
- Security and privacy: message is untrusted input, cleaned and cut; no new network use; nothing written to disk.
- Compatibility: existing hook installs and existing notify use keep working; no hook reinstall is needed, because the command is not a Claude hook.

## Decisions
2026-12-25, answered by the user (recorded in decisions.md):
1. Explicit notices only; Perch never guesses a result from the agent's words (REQ-8 stands).
2. Failed and needs-decision notices always show; success shows only when AI agents is set to Important. REQ-9 and REQ-10 apply on top of this.
3. Turn off with the Settings switch plus the environment setting `PERCH_NOTIFY=off` (the command exits 0 with no card when it is set to off).
4. A needs-decision card stays full size for about 1 minute, then folds until dismissed (REQ-5 stands).
5. Keep the name `perch-hook notify`; no second name.
6. Notice text stays in the Agents list for up to 2 hours, in memory only (REQ-12 stands).
7. (Later, on the architect's question) The old flags are plain aliases of the new types in every respect: `--needs` behaves like needs-decision and folds, `--failed` like failed, no flag like success, and the title is shown. REQ-15 and AC-15 reworded to say so.

## Open questions
None. All six were answered on 2026-12-25; see Decisions.

## Superseded questions (kept for the record)
1. Should Perch also work out the result by itself from the agent's last message at the end of a turn (for example spotting "tests failed")?
   Options: (a) No: only an explicit notice sets a result type; (b) Yes, with simple word matching on the last message; (c) Later, after the live check shows what the message really looks like
   Recommended: (a). Word matching will be wrong often (a message can say "no tests failed"), and it means Perch reads more of the agent's words than it shows today.
   Why it matters: it decides whether Perch is dependable and how much of the agent's text Perch looks at.
   If (a): results appear only when the agent or a script sends them; you must add the pasted line to your agent's instructions for it to happen.
   If (b): more notices with no setup, but some will be wrong or missing, and the work grows.
   If (c): same as (a) now, and we revisit with real examples.
2. Should result notices show even when AI agents is not set to Important?
   Options: (a) Only when Important, as finished cards do today; (b) Always, like questions and plans; (c) Needs-decision and failed always, success only when Important
   Recommended: (c). Something you must decide or that broke is worth knowing; a success is only nice to know.
   Why it matters: with (a) many people would never see a failure.
   If (a): quietest; failures can be missed.
   If (b): every success also opens the island.
   If (c): failures and decisions show; successes stay quiet unless Important.
3. How should a team turn this on or off for a project?
   Options: (a) Only the one Settings switch on each Mac; (b) Also an environment setting a project can set (for example `PERCH_NOTIFY=off`) so one project or script stays quiet; (c) Also a per-project list in Settings
   Recommended: (b). It costs little, needs no new screen, and lets a noisy script be silenced without turning it all off.
   Why it matters: a build script that sends many notices could make the island noisy.
   If (a): all or nothing.
   If (b): one project or script can opt out; one more thing to explain.
   If (c): most control, most work and a new list to manage.
4. How long should a needs-decision card stay?
   Options: (a) Full size for about 1 minute, then fold into the waiting indicator until dismissed or its session moves on (as questions do); (b) Leave on its own after a few seconds like a finished card
   Recommended: (a). A decision you miss in a few seconds is not a notice.
   Why it matters: a card that disappears can hide a decision someone is waiting on.
   If (a): it stays until you act, and shows as a small indicator after a minute.
   If (b): quieter, but easy to miss.
5. Should the command be called `perch notify` as you wrote, or keep its current name `perch-hook notify`?
   Options: (a) Keep `perch-hook notify` (it exists and Settings shows it); (b) Add `perch notify` as another name for the same thing
   Recommended: (a). Two names to document and test for no gain.
   Why it matters: agent instructions and scripts will hard-code the name.
   If (a): one name, no change to what you use today.
   If (b): a second name to keep working forever.
6. Notice text stays in the Agents list for up to 2 hours today (finished work is kept that long). Is that fine for result notices?
   Options: (a) Yes, same as finished work (memory only, never saved to disk); (b) Remove the text when the card is dismissed
   Recommended: (a). It lets you read a result you missed, and nothing is saved to disk.
   Why it matters: it is the one place the text outlives the card.
   If (a): you can read it later in the list.
   If (b): once dismissed, the text is gone.

## Changelog
- 2026-12-25: first draft.
- 2026-12-25: user answers to all six questions recorded under Decisions; two requirements added (REQ-17, REQ-18) so the Q2 and Q3 decisions are testable.
- 2026-12-25: REQ-15 / AC-15 reworded: old flags and no-flag notices are aliases of the new types in every respect (user decision, see Decisions item 7). Removed stray requirement-number mentions outside the requirement list.
