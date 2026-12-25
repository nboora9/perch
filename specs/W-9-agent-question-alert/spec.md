# W-9 Agent question alert

## Summary
Sometimes Claude Code stops and waits for the user (a multiple-choice question, a plan to approve, a form) and Perch shows nothing, because those waits do not reach Perch through the hooks it listens to today. Perch only learns of them after the user has already answered. This work makes the island show a "needs you" alert for every state where an agent's work is halted until the user acts, shows the question text on the island, says which app to answer in, and offers an Open button. The alert clears when work resumes, the question is answered or the session ends. Perch does not answer questions itself in this version.

## For you, in plain words
- What we ask: OK us to make the island tell you whenever Claude Code (or Codex) is stuck waiting for you, including questions and plans it currently hides.
- Why it matters: today an agent can sit waiting for your answer for a long time and you never find out.
- If you say yes: we build it, test it with pretend agents in a test copy of the settings (never your real ones), then ask you to try a real question in Claude Code.
- If you say no: nothing is built; the team revises the plan from your answers.
- Our recommendation: yes, it fixes the exact problem you described, and it never changes your real settings by hand.

## Problem / goal
User words: "when the claude code is waiting for me to answer but it was not shown to me" and "we want notifications for all type of questions/decisions/anything that is halting the work".
Today (Sources/Perch/Services/AgentModel.swift) Perch listens for UserPromptSubmit, PermissionRequest, PostToolUse, Notification, Stop, StopFailure, SessionEnd. Notification is acted on only for elicitation_dialog and agent_needs_input; permission_prompt and idle_prompt are ignored. Claude's AskUserQuestion (multiple choice) and ExitPlanMode (plan approval) do not go through PermissionRequest in auto mode and no documented Notification type covers them, so Perch sees only the PostToolUse after the answer. Goal: no halt goes unnoticed.

Background (from Claude Code hook docs, to be verified live): PreToolUse can match tool_name AskUserQuestion and ExitPlanMode; AskUserQuestion's tool_input has questions[] with question, header, options, multiSelect. Notification types that mean "waiting": permission_prompt, idle_prompt, elicitation_dialog, elicitation_url_dialog, agent_needs_input. Others (sign-in, quota, agent_completed, elicitation_complete/response, plugin notices) are not waits. Behaviour per permission mode and in VS Code is unverified.

## Scope
- Island alert for: a multiple-choice question; a plan waiting for approval; a permission prompt (existing Allow flow unchanged); MCP form or link requests; an agent idle waiting for its next instruction (idle agent alerts fully).
- Showing the question's header and text, the app to answer in, and an Open button.
- Clearing and de-duplicating alerts.
- Installing the new hook entry safely for existing users and removing it on uninstall.
- A live check with a logging test hook in a test HOME.

## Out of scope
- Answering questions or approving plans from the island (decided: not in this version).
- Editing ~/.claude/settings.json by hand; any live check uses a test HOME or a test copy, with the user's OK.
- Changing Codex beyond the events Codex documents (see REQ-9).
- Sounds or alerts outside the island (e.g. system notifications) unless the user asks.

## Requirements
- REQ-1: When Claude asks a multiple-choice question, the island shows a "needs you" alert for that agent within 2 seconds, before the user has answered.
- REQ-2: The question alert shows the question's header and text (first question if several; the count if more than one), in plain wording, and says "Answer in <app>" using the app the session runs in.
- REQ-3: When the app the session runs in is known, the alert has an Open button that brings that app to the front. When the app is unknown (for example tmux, ssh or a script), the alert says "Answer in your terminal" and shows a close button instead of Open.
- REQ-4: When Claude presents a plan for approval, the island shows a "needs you" alert saying a plan is waiting, with the same app wording and Open button.
- REQ-5: Permission prompts keep working as today: Allow and Deny still appear and answer exactly as before, and a permission wait never shows a second, duplicate alert.
- REQ-6: MCP form requests and link requests (elicitation_dialog, elicitation_url_dialog) and agent_needs_input show a "needs you" alert with the message Claude gives.
- REQ-7: When an agent is idle and waiting for the next instruction (idle_prompt), the island shows a full alert, the same as for a question, saying the agent is waiting for the user's next instruction, with the app name and Open. It clears when the user sends a new prompt or the session ends.
- REQ-8: A wait alert clears when the same session resumes work, when the question is answered, when the turn finishes or fails, or when the session ends. A clear for one session never clears another session's alert.
- REQ-9: Repeated or overlapping events for the same wait (for example a question plus a Notification about it, or a retry) show one alert, not several. If a hook the agent does not support is missing (Codex), no error appears and the supported waits still alert.
- REQ-10: Alert text is never written to logs beyond fixed wording, never stored after the alert clears, and never sent anywhere; it appears only on the island.
- REQ-11: Perch uses no polling and no timers to detect waits; it reacts only to hook events. (The one-time fold in REQ-17 only changes how a wait is shown; it does not detect anything.)
- REQ-12: New hook entries have short timeouts (5 seconds or less, and run without holding Claude back) so Claude is never slowed; a Perch crash or absence never blocks or changes Claude's behaviour.
- REQ-13: For people who already have Perch hooks installed, Settings > AI agents shows "Update needed" with a Reinstall button when the new hook entry is missing. Claude's settings change only when the user clicks Reinstall; nothing is edited silently. Reinstall adds the new event without touching the user's own hooks or other settings; removing Perch's hooks removes the new entry too; installing twice leaves one entry. Alerts that come from Notification events work right away without the update.
- REQ-15: When a permission request (or any other event) names AskUserQuestion or ExitPlanMode, the island shows it as a question alert or a plan alert with Open only. It never shows Allow or Deny for these, and Perch returns no decision, so the app keeps the choice and nothing is skipped or submitted empty.
- REQ-16: Alerts for questions, plans, MCP forms and idle waits show even when AI agents is not set to Important. They stay hidden, as today, when the agent's own app (for example VS Code or Terminal) is in front, and during Focus or a call. Each time a card is hidden for one of these reasons, Perch writes one log line in fixed wording naming the reason (app in front, Focus, call) and nothing from the question.
- REQ-17: A question, plan, input or idle card stays full size for about 1 minute. After that it folds into a small "waiting" indicator on the closed island, so the menu bar beside the notch is free and the island takes gestures again. Hovering over or clicking the island shows the card again. Folding does not clear the wait: it stays until cleared as in REQ-8. The wait is also cleared when the session's host app (Terminal, VS Code, etc.) quits; this is an app-quit event, not a timer or polling.
- REQ-14: Before this is called done, a live check using a logging test hook in a test HOME (or a test copy of the settings, with the user's OK) records which events fire, with what fields, in each of: default mode, auto mode, plan mode, Claude Code in a terminal, and Claude Code in VS Code. Any case where no event fires before the answer is reported to the user and listed as a known gap, not hidden.

## Acceptance criteria
- AC-1 (REQ-1): Given an agent with Perch hooks, when it sends a question event for a multiple-choice question, then within 2 seconds the island shows a "needs you" alert for that session while no answer has been given.
- AC-2 (REQ-2): Given a question event with header "Database" and text "Which one?", when the alert shows, then it displays both and "Answer in <app name>"; given two questions it shows the first and "+1 more".
- AC-3 (REQ-3): Given the alert is showing and the session's app is known, when Open is pressed, then the app comes to the front. Given the app is unknown (tmux, ssh or a script), then the card says "Answer in your terminal", shows a close button and no Open button, and the close button dismisses the card.
- AC-4 (REQ-4): Given a plan-approval event, when it arrives, then the island shows "A plan is waiting for your OK" with the app name and Open.
- AC-5 (REQ-5): Given a permission request with Perch able to answer, when it arrives, then Allow and Deny show and work as before, and no second alert appears for the matching permission Notification.
- AC-6 (REQ-6): Given elicitation_dialog, elicitation_url_dialog or agent_needs_input events, when each arrives, then an alert shows with the event's message; given sign-in, quota or completion notices, then no alert shows.
- AC-7 (REQ-7): Given an idle_prompt event, when it arrives, then the island shows a full "waiting for your next instruction" alert with the app name and Open; when the user sends a new prompt, or the session ends, it clears.
- AC-8 (REQ-8): Given an alert, when the session sends resume, finish, failure, end, or the answer event, then the alert disappears; and given two sessions with alerts, clearing one leaves the other.
- AC-9 (REQ-9): Given the same wait reported twice (question then Notification, or a repeated event), when both arrive, then one alert shows; given Codex without the question hook, then no error shows and its permission alert still works.
- AC-10 (REQ-10): Given a question containing a distinctive test string, when it is shown and cleared, then the string appears in no log, file or network traffic, and not on the island after clearing.
- AC-11 (REQ-11): Given a 10-minute idle session with an alert showing, when CPU and wakeups are measured, then Perch shows no periodic wakeups attributable to wait detection (the single fold step at about 1 minute is not a periodic wakeup).
- AC-12 (REQ-12): Given the installed settings, when read, then every new Perch entry has a timeout of 5 s or less and is non-blocking; given Perch is not running, then the hook returns at once and Claude continues unaffected.
- AC-13 (REQ-13): Given a settings file with Perch's old hooks plus the user's own hooks, when Settings > AI agents opens, then it shows "Update needed" and Reinstall, and the file is unchanged until Reinstall is clicked. When Reinstall runs, the new entry is added, the user's hooks are unchanged, and a second run leaves one Perch entry per event. When remove runs, no Perch entry remains and the user's hooks are unchanged. Given the old hooks and no Reinstall, a Notification-based alert (for example an MCP form) still shows.
- AC-17 (REQ-17): Given a question, plan, input or idle card showing, when about 1 minute passes with no clear, then it folds into a small "waiting" indicator, the menu bar beside the notch is not covered, and island gestures work again. When the island is hovered or clicked, then the card shows again with its text and buttons. Given the card is folded, then the wait is still counted until a clear from REQ-8. Given the session's host app quits, then the card or indicator for that session is cleared and another session's is not. Given the host app is unknown, then quitting no app clears it and the fold still applies.
- AC-14 (REQ-14): Given the logging test hook in a test HOME, when a question, a plan, a permission prompt and an idle wait are each triggered in each listed mode and place, then a written table is delivered to the user. It records which event arrived in each case (event name, tool name, notification type), explains why one question showed on the island and another did not (including the VS Code, auto mode case where one did show), and flags any gaps.
- AC-15 (REQ-15): Given a PermissionRequest with tool_name AskUserQuestion, or one with ExitPlanMode, when it arrives, then the island shows a question or plan alert with Open and no Allow or Deny, and the hook replies with no decision (the app's own prompt stays in charge). Given the same names arriving in a PreToolUse or Notification event, the result is one alert (REQ-9).
- AC-16 (REQ-16): Given AI agents is not set to Important, when a question, plan, MCP form or idle alert arrives, then it shows. Given the agent's app is in front, or Focus is on, or a call is active, then it does not show and the log has one fixed-wording line naming that reason, containing no question text. Given the app then leaves the front, the still-waiting alert is not lost.

## Non-functional
- Energy: event-driven only; no polling (REQ-11).
- Performance: alert within 2 s of the event; hook adds under 100 ms in the normal case.
- Accessibility: the alert is readable by VoiceOver with question text, app name and Open; not conveyed by colour alone; works with Reduce Motion.
- Security and privacy: question text stays local and in memory only (REQ-10); no new network use; hook input is treated as untrusted and truncated for display.
- Compatibility: existing hook installs, Claude Code CLI and VS Code, and Codex keep working; unknown event fields are ignored.
- Safety: nobody edits ~/.claude/settings.json by hand; all live checks use a test HOME or a test copy.

## Open questions
None. All four were answered by the user on 2026-12-25; see decisions.md.

## Changelog
- 2026-12-25: first draft.
- 2026-12-25 (later): hook update for existing users is Update needed + Reinstall button, nothing changed until clicked (REQ-13, AC-13). Added REQ-16 / AC-16: these alerts show even when AI agents is not Important, hidden only when the agent's app is in front, in Focus or on a call, with a fixed-wording log line for why.
- 2026-12-25: user answers recorded. Idle agent gets a full alert (REQ-7, AC-7). No answering from the island. Live check in a test HOME. Ship what works and list gaps. Added REQ-15 / AC-15 (AskUserQuestion or ExitPlanMode never get Allow/Deny; Perch returns no decision) after a question did show in VS Code auto mode today; REQ-14 / AC-14 now require recording which event arrived and why one question showed and another did not. Open questions closed.
- 2026-12-25 (user decisions on S-1 and S-3): REQ-3 now reads "Open when the app is known", with "Answer in your terminal" and a close button when it is unknown (AC-3). Added REQ-17 / AC-17: cards fold into a small waiting indicator after about 1 minute, show again on hover or click, and clear when the host app quits. REQ-11 / AC-11 note that the one-time fold is not wait detection.
