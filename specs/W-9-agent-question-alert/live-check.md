# W-9 live check (T-123)

Real run of Claude Code CLI 2.1.348 (interactive TUI driven by `expect`, haiku model; plan case ran on sonnet), signed-in test config dir, catch-all logging hook on all 14 events. Terminal CLI only: VS Code was not tested (see "Not captured"). Times are seconds relative to the first event of the step. Paths shortened; no tokens or emails were present in any payload.

## Fields common to every event
`session_id`, `transcript_path`, `cwd` (all three on every event). `prompt_id` on every event from UserPromptSubmit onward. `permission_mode` ("default" / "plan") on tool events, UserPromptSubmit, Stop; NOT on Notification or SessionEnd. Session and folder: use `session_id` + `cwd`. Notification carries no tool_name, no tool_use_id, no permission_mode.

## Case 1. AskUserQuestion (default mode)
| t | Event | Key fields |
|---|---|---|
| 0.0 | PreToolUse | tool_name AskUserQuestion, tool_use_id `toolu_...`, tool_input |
| +0.04 s | PermissionRequest | tool_name AskUserQuestion, same tool_input, **no tool_use_id** |
| +6.0 s | Notification | notification_type `permission_prompt`, message "Claude needs your permission" (generic; no question text, no tool name) |
| on answer | PostToolUse | tool_name AskUserQuestion, tool_use_id (same as Pre), tool_input, tool_response (echoes questions + answers), duration_ms |
| +1 s | Stop | last_assistant_message, background_tasks, session_crons |
| +1 s | SubagentStop | agent_id, agent_type "" (see notes) |

tool_input sample (matches LIVE-2): `{"questions":[{"question":"Which color do you like: red or blue?","header":"Color","options":[{"label":"Red","description":"..."},{"label":"Blue","description":"..."}],"multiSelect":false}]}`

## Case 2. ExitPlanMode (plan mode)
| t | Event | Key fields |
|---|---|---|
| 0.0 | PreToolUse | tool_name ExitPlanMode, permission_mode "plan", tool_use_id, tool_input `{"plan":"...","planFilePath":"...md"}` |
| +0.04 s | PermissionRequest | tool_name ExitPlanMode, same tool_input, no tool_use_id |
| +6.0 s | Notification | `permission_prompt`, message "Claude Code needs your approval for the plan" |

Before it, plan mode fired ordinary PreToolUse/PostToolUse for Write (the plan file) and ToolSearch. The plan text is in tool_input.plan (full plan; Perch should not read it, per spec privacy).

## Case 3. Normal permission prompt (Bash, default mode)
| t | Event | Key fields |
|---|---|---|
| 0.0 | PreToolUse | tool_name Bash, tool_input.command |
| +0.0 | PermissionRequest | tool_name Bash, tool_input, `permission_suggestions` (addDirectories / setMode), no tool_use_id |
| +6.0 s | Notification | `permission_prompt`, message "Claude needs your permission" (identical text to the AskUserQuestion one) |
| on Yes | PostToolUse Bash, then Stop, SubagentStop | |

## Case 4. Idle after a reply
Stop at t, then Notification `idle_prompt`, message "Claude is waiting for your input", at **t + 60.0 s** (60.1 measured). No tool_name/permission_mode. Fires with nothing else in between.

## Case 5. User cancels (Esc) and denial
- Esc on a Bash permission prompt, and Esc on an AskUserQuestion: **no event at all** (no PostToolUse, PostToolUseFailure, PermissionDenied, Stop) in the 8 to 30 s observed, until the session ended. A cancelled wait is silent.
- Choosing "No" on the Bash prompt: my keystrokes did not select it (Bash ran, a harmless `touch` inside the test work dir, since deleted), so explicit denial events were not captured.
- Elicitation, auth, quota: not triggered (no MCP server, no failure). Not captured.

## What this means for the build (design.md)
- **LIVE-1 confirmed (CLI, default and plan mode):** PreToolUse fires for AskUserQuestion and ExitPlanMode the instant the tool is called, before the UI shows, ~0.04 s before PermissionRequest. Batch-with-other-tools not tested.
- **LIVE-2 confirmed:** `questions[].header` / `.question` / `.options[]` / `multiSelect`; ExitPlanMode has `plan` and `planFilePath`.
- **LIVE-3 CORRECTION:** PermissionRequest has **no tool_use_id**. Only PreToolUse and PostToolUse have it. Dedupe PreToolUse vs PermissionRequest must use the session + tool_name (+ prompt_id), as design's rank-merge fallback says; do not key on tool_use_id for PermissionRequest.
- **LIVE-4 partly confirmed:** PermissionRequest is sent for both AskUserQuestion and ExitPlanMode in default and plan mode. Auto mode and VS Code not tested. The "answer with nothing" behavior (leave the dialog to the app) was not exercised here (the logging hook returns nothing and the app dialog stayed in charge, which is consistent).
- **LIVE-5 confirmed, with timing:** `permission_prompt` Notification arrives ~6 s AFTER the PermissionRequest for AskUserQuestion, ExitPlanMode and Bash alike. Its message is generic ("Claude needs your permission"; plan: "Claude Code needs your approval for the plan"), has no tool name or question text. So it cannot tell question from permission on its own; rely on PreToolUse/PermissionRequest tool_name for kind and treat the late Notification as a duplicate of an existing wait for that session (merge by session, not create a second card).
- **LIVE-6 partly:** `idle_prompt` exists, delay 60 s after Stop, message "Claude is waiting for your input". Elicitation notification types not seen.
- **LIVE-7 corrected/extended:** answering a question or approving: PostToolUse (same tool_use_id as Pre) clears it, then Stop. Esc/cancel produces NO event, so a question or plan card can remain stale after the user cancels. The ledger needs a fallback clear (next UserPromptSubmit, or any later event for that session, or SessionEnd), and the spec should accept that a cancelled prompt cannot be detected immediately. Rejecting a plan or denying was not captured.
- **LIVE-8 CORRECTION:** SubagentStop fires right after Stop on a plain main-session turn (agent_id present, agent_type ""). A hook must not treat SubagentStop/agent_id as proof of a real subagent. PostToolUse from the main agent carries no agent_id.
- **LIVE-9, LIVE-10, LIVE-11:** not captured (no elicitation; Perch not run; async delivery not measured, though a plain command hook added no visible delay).
- Also: SessionStart/SessionEnd carry only session_id/cwd/transcript_path (+source/reason); SessionEnd `reason` was "other" on ctrl-C exit.

## Not captured, and why
VS Code extension and auto mode (CLI binary only, no GUI driving; the user-seen VS Code auto-mode case is unverified); elicitation / auth / quota (cannot trigger cheaply); explicit Deny / plan rejection events (key mapping missed); AskUserQuestion batched with other tools; async PreToolUse; re-run with the built feature (AC-14 second half, needs T-124). Raw logs: scratchpad/w9/raw_q2.jsonl, raw_p1.jsonl (local only, not in repo).
