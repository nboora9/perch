# W-13 Agent results on the island: design

Spec: `spec.md` (approved cc7a94df6cf53bdb), `decisions.md`. Base: main at 6a37e1f (read from an export of that commit).
Builds on W-9 (`specs/W-9-agent-question-alert/design.md`, `live-check.md`): typed waits in the ledger, `AgentCard.halts`, the one-shot fold (`IslandState.foldDelay`, `foldedWait`, `unfoldWait`), `hiddenWhileWatched` / `reshowHiddenWaits`, `hostQuit`, the close button when the host is unknown, fixed-word `AgentLog` lines.
Points marked **[LIVE-n]** depend on the REQ-16 live check (T-174) and are listed at the end.
One point is **[OPEN-1]**: REQ-15 conflicts with REQ-1, REQ-3, REQ-5 and REQ-17 for the legacy flags; it is sent to the pm (task blocked) and the design below follows the recommended answer.

## Approach

A result notice is a new event kind, `AgentEvent.Kind.notice(AgentNotice)`, produced only by `perch-hook notify` (tool `.script`). The command side stays a one-shot write on the existing socket: the client parses the flags, adds its working folder, honours `PERCH_NOTIFY=off` before it connects, and never waits for a reply.

Inside Perch, one function (`AgentCenter.receiveNotice`) handles every notice, both from the socket and from the debug injector. In order it: checks the Settings switch, drops a repeat seen within 10 s, tries to join the notice to a followed Claude Code or Codex session (same folder, same host app), stores it on that session (or on the script session keyed by title, as today), and announces one card of a new kind `AgentCard.Kind.result(AgentNotice.Kind)`. When the joined session's turn then ends, the plain "finished" card is skipped (and a StopFailure's red card is skipped only after a failed notice).

A needs-decision notice is not a wait: it lives in `AgentSession.notice` with `pending = true`, is untouched by tool events and Stop, and clears on Open, close, a new prompt, session end or host quit. Its card is a `halts` card, so W-9's fold, unfold, reshow-after-watched and close-when-unknown-host all apply unchanged.

Show rules move out of the private `NotchController.showAgentCard` into a pure `AgentCardGate.decide`, so the type rules of REQ-17 and the hiding rules of REQ-9 are unit-tested. Result cards draw no ticking clock, so the only timer is the existing one-shot fold.

Perch never reads `last_assistant_message` for a result type (REQ-8): the turn-end path is unchanged apart from the one "skip the finished card" check.

## Files to change

| File | What | REQ | Task |
|---|---|---|---|
| `Sources/Perch/Services/AgentLink.swift` | `AgentHookClient.notifyPayload(_:env:cwd:) -> [String: Any]?` new flags, aliases, `PERCH_NOTIFY`, `cwd`, unknown type; `run` exits 0 at once on nil | 1, 2, 14, 15, 18 | T-169 |
| `Sources/Perch/Services/AgentModel.swift` | `AgentNotice`; `AgentEvent.Kind.notice`; `AgentHookParser.parseNotify` maps statuses; `oneLine(_:limit:)`; `AgentSession.cwd`, `.notice`, `.isHalted`; ledger: notice apply, clears on `.started` / `.ended`, `endWaiting` covers pending decisions, `waiting` and `ordered` count pending decisions; `AgentLedger.joinTarget(cwd:host:normalize:)` | 1, 3, 5, 6, 7, 8, 12 | T-171 |
| `Sources/Perch/Services/AgentCenter.swift` | `AgentCard.Kind.result`, `halts` for a pending decision; `receiveNotice` (switch, repeat, join, apply, announce); finished/failed skip after a notice; `putAwayNotice(_:)`; `onDecisionCleared`; `card(for:)` used by `oldestWaitingCard` and `reshowHiddenWaits`; `hostQuit` covers decisions; seam `resultNoticesOn`; `inject` routes `.script` through `receiveNotice`; pure `AgentCardGate` | 2, 5, 6, 7, 9, 10, 12, 13, 17 | T-171 |
| `Sources/Perch/Preferences.swift` | `agentsResultNotices: Bool`, key `agentsResultNotices`, default true | 10 | T-172 |
| `Sources/Perch/Views/AgentsSettings.swift` | switch "Result notices from agents and scripts"; copyable three-type command; copyable instruction sentence; footer mentions `PERCH_NOTIFY=off`; static text functions | 10, 11 | T-172 |
| `Sources/Perch/Views/SettingsHelp.swift`, `Sources/Perch/Views/SettingsIndex.swift` | tooltip and search entries for the three new rows (run `scripts/settings-index.py` if it checks the index) | 10, 11 | T-172 |
| `Sources/Perch/Views/AgentViews.swift` | `AgentCardView` for `.result`: symbol, tint, headline, one line, Open / "Check your terminal", close, VoiceOver label, no clock; static `resultWords`; `AgentStyle.cardSize(.result)`; `AgentRow` line and symbol for a notice / pending decision | 3, 4, 5, 12, 13 | T-170 |
| `Sources/Perch/IslandState.swift` | `showAgentCard` stay times for `.result`; `dismissDecisionCard(session:)` | 4, 5 | T-170 |
| `Sources/Perch/NotchController.swift` | `showAgentCard` uses `AgentCardGate`, logs every hide (adds `panel-open`); transient words for results (no notice text); wire `onDecisionCleared`; `unfoldWait` closure uses `isHalted`; debug command `notice:` | 5, 9, 12, 17 | T-170 |
| `NotchController.swift` (ENERGY_PROBE block only), `scripts/energy-check.sh` | probe command `notice:<type>` and a 10-minute needs-decision measurement step | 13 | T-173 (after T-170) |
| `scripts/agent-live-check/` (new: `log-hook.sh`, `env-probe.sh`, `README.md`, `claude-settings.json`, `codex-hooks.json`) | logging test hook and test config, writing only to a scratch folder | 16 | T-177 |
| `specs/W-13-agent-results-on-island/live-check.md` (new) | the REQ-16 table | 16 | T-174 |
| Tests (new files, one per task) | see Test plan | all | T-169..T-173 |
| `Tests/PerchTests/AgentTests.swift` | update the existing notify test (`notifyPayload` now optional, has `cwd`) | 1 | T-169 |

`AgentIntegrations.swift`, `AgentLog.swift`, the Claude and Codex hook tables: no change. No hook reinstall (the command is not a hook).

## Interfaces / types / data flow

### Command (AgentLink.swift, T-169)

```swift
/// nil: send nothing and exit 0 (PERCH_NOTIFY=off). Never prints.
static func notifyPayload(_ args: [String],
                          env: [String: String] = ProcessInfo.processInfo.environment,
                          cwd: String = FileManager.default.currentDirectoryPath) -> [String: Any]?
```

- `env["PERCH_NOTIFY"] == "off"` exactly (case-sensitive; `OFF`, `0`, `on`, empty, unset are normal; AC-18) -> nil. Checked first, before any parsing or socket work.
- Flags, read left to right, the last type flag wins:
  - `--result <v>` and `--result=<v>`; `<v>` trimmed and lowercased: `success`, `failed`, `needs-decision`. Missing or any other value -> unknown.
  - `--failed`, `--error` -> failed; `--needs`, `--waiting` -> needs-decision; `--started`, `--working` -> started (aliases kept exactly as today).
  - `--title <t>`; every other argument is message words, joined with spaces.
  - No type flag -> success.
- Output: `["status": "success" | "failed" | "needs-decision" | "started", "message": words, "title": t?, "cwd": cwd]`.
- Unknown type: `["status": "unknown"]` only (no message, title or folder leaves the process). Perch logs it (REQ-2).
- `run`: `if tool == .script { guard let p = notifyPayload(...) else { exit(0) } }`; the rest is unchanged: connect fails -> exit 0; write; `shouldWait` is false for notify, so close and exit 0. Nothing is ever printed (REQ-14).

Perch's parser also accepts the old status words (`done`, `needs`, `input`, `waiting`, `error`, `working`), so a notice from an older client still works.

### Model (AgentModel.swift, T-171)

```swift
struct AgentNotice: Equatable {
    enum Kind: String, Equatable { case success, failed, needsDecision = "needs-decision" }
    var kind: Kind
    var title: String?        // oneLine(limit: 40)
    var text: String?         // oneLine(limit: 140)
    var pending: Bool         // needs-decision not yet put away; false for the others
    var duringTurn = false    // joined while the session's turn was open (set by the ledger)
}
// AgentEvent.Kind gains:  case notice(AgentNotice)
// AgentSession gains:     var cwd: String?            // full folder from hook events, memory only
//                         var notice: AgentNotice?     // the latest notice, this turn
//                         var isHalted: Bool { wait != nil || notice?.pending == true }
// AgentHookParser gains:  static func oneLine(_ s: String, limit: Int) -> String?
//                         static func noticeStatus(_ json: [String: Any]) -> NoticeStatus   // .notice(kind) / .started / .unknown / .empty
// AgentLedger gains:      func joinTarget(cwd: String?, host: (bundle: String?, pid: Int32?),
//                                         normalize: (String) -> String = AgentLedger.normalizePath) -> String?
```

- `oneLine`: `clean()` (control and bidi characters removed, line breaks and runs of whitespace become one space), then if longer than `limit`, `prefix(limit - 1)` trimmed + "…". Empty -> nil. So a line is at most 140 characters including the ellipsis (AC-3).
- `parseNotify`: `started` -> `.started` as today. A notice kind -> `.notice(AgentNotice(kind, title, text, pending: kind == .needsDecision))` on session `title ?? "notify"` (the existing script key), `cwd` from the payload. Empty message and empty title -> nil, as today. Unknown -> nil (the center logs it before parsing).
- Ledger, `case .notice(n)`:
  - On a hooked session (joined): `n.duringTurn = (state == .working || state == .waiting)`; `s.notice = n`; `s.seen = false`; state unchanged (the agent is still working).
  - On a script session: `success` -> `.done`, `failed` -> `.failed`, `needs-decision` -> `.waiting` with `wait = nil`; `line = n.text`; `turnStarted` as today.
  - `.started`: `notice = nil` (a pending decision clears).
  - `.finished(text)`: `line = notice?.duringTurn == true ? (notice.text ?? summary(text)) : summary(text)`; `notice` kept (the list shows its text, and a pending decision survives Stop).
  - `.resumed`, `.waits`, `.failed`: never touch `notice`.
  - `.ended`: sessions that stay listed get `notice?.pending = false`.
  - `endWaiting(id)` (host quit): a session with `wait != nil` goes as today; a session with only a pending decision gets `pending = false` and stays listed if done/failed.
  - Hook events store `s.cwd = e.cwd` (full path, memory only).
  - `waiting` counts `state == .waiting || notice?.pending == true`; `ordered` ranks `isHalted` first. So the folded indicator (the hand and count on the resting island) shows a pending decision.

### Join rule (`AgentLedger.joinTarget`)

Candidates: sessions with `tool` in `AgentTool.hooked`, `cwd != nil`, `normalize(cwd) == normalize(noticeCwd)`, and the same host:
- the notice's host must be known (bundle or pid); unknown host -> no join;
- both pids known -> pids equal; otherwise both bundles known and equal.

Choice:
1. Candidates whose turn is open (`.working` or `.waiting`): exactly one -> join it. More than one -> no join, log `notice join ambiguous` (it then shows as its own card; the cost is a possible second "finished" card, never a lost one).
2. None open: the candidate with the newest `since` (its turn is over, so nothing is skipped; it only gives the notice the session's project, host and list row).
3. None -> no join; the notice goes on the script session keyed by its title, exactly as today.

`normalizePath`: `URL(fileURLWithPath:).standardizedFileURL.resolvingSymlinksInPath().path`, so `/tmp` and `/private/tmp` match. Exact folder only (spec: "same folder"); a notice from a subfolder is not joined, see risk 2 and [LIVE-3].

### Center (AgentCenter.swift, T-171)

```swift
// AgentCard.Kind gains: case result(AgentNotice.Kind)
// AgentCard.halts:      also true when kind == .result(.needsDecision) && session.notice?.pending == true
var onDecisionCleared: (_ sessionKey: String) -> Void = { _ in }
var resultNoticesOn: () -> Bool = { Preferences.shared.agentsResultNotices }   // seam
private var recentNotices: [Int: Date] = [:]     // hash of (kind, title, text) -> when shown; no text kept
static let repeatWindow: TimeInterval = 10
func putAwayNotice(_ sessionKey: String)          // Open or close on a result card
func card(for s: AgentSession) -> AgentCard?      // a halting wait -> .question; else a pending decision -> .result(.needsDecision)
```

`handle(tool: .script, ...)` and `inject(tool: .script, ...)` both go to `receiveNotice(payload, host)`, after `channel.reply(nil)` (a notice never gets a decision, REQ-4):

1. `noticeStatus == .unknown` -> log `notice ignored reason=unknown-type`, stop (REQ-2).
2. `.started` or a legacy event -> today's `apply` path, unchanged.
3. `!resultNoticesOn()` -> log `notice ignored reason=switch-off`, stop (REQ-10). Nothing is stored, so the turn end behaves as if no notice came.
4. Repeat: drop entries older than 10 s from `recentNotices` (on this call only, no timer); if the key is there -> log `notice ignored reason=repeat`, stop; else record `now()`. The key is `Hasher` over kind, title and text (per-process seed; an `Int`, not the text) (REQ-7).
5. Join: `ledger.joinTarget(cwd:host:)`. Joined -> the event is re-keyed to the session (`AgentEvent(tool: target.tool, session: target.session, cwd: nil, kind: .notice(n))`); log `notice <kind> joined=yes|no host=<bundle or ->`.
6. `apply(event, host:)`; announce `AgentCard(kind: .result(n.kind), session:)`.

In `apply`, for hook events of a session that has a notice (read from `before`):
- `.finished`: skip the done card when `before?.notice?.duringTurn == true`, log `card skipped reason=notice-this-turn` (REQ-6, AC-6).
- `.failed`: skip the red card only when `before?.notice?.kind == .failed && duringTurn` (REQ-6: a success or needs-decision notice followed by StopFailure still shows red).
- After every `apply`: `before?.notice?.pending == true && after?.notice?.pending != true` -> `decisionCleared(key)`: `hiddenWhileWatched.remove(key)` unless the session still has a wait, then `onDecisionCleared(key)`.

`putAwayNotice` sets `pending = false` (ledger helper `putAway(_:)`), marks seen, and calls `decisionCleared`. The card's Open and close call it (REQ-5). A click on the card body (opens the Agents page) does not clear it, as W-9 treats wait cards; it is remembered in `closedWaits` so a hover does not bring it back, and the list still shows it.

`reshowHiddenWaits` checks `s.isHalted` and announces `card(for: s)`; `oldestWaitingCard` filters `isHalted` and maps `card(for:)`. `hostQuit` loops over `isHalted` sessions.

### Show rules (`AgentCardGate`, pure, in AgentCenter.swift, T-171; used by NotchController, T-170)

```swift
enum AgentCardGate {
    struct Context: Equatable {
        var agentsOn, showDone, resultsOn, important, watched, editing, focus, call, quiet, panelOpen: Bool
    }
    enum Decision: Equatable { case show, line, hide(String) }   // .line = the transient line over an open panel
    static func decide(_ card: AgentCard, _ c: Context) -> Decision
}
```

In order (today's order, with the result rules added):
1. `!agentsOn` -> `hide("off")` (not logged, as today).
2. `.done` and `!showDone` -> `hide("finish-off")`. Only the plain finished card: `.result(.success)` is not affected (REQ-10, AC-10).
3. `.result` and `!resultsOn` -> `hide("results-off")` (second guard; the center already dropped it).
4. Not `.approval` and `watched` -> `hide("app-in-front")`; the controller marks it seen and, if `halts`, calls `holdWhileWatched` (a needs-decision card comes back when the app leaves the front, REQ-9).
5. `alwaysShows = halts || card.kind == .result(.failed) || card.kind == .result(.needsDecision)`; `!alwaysShows && !important` -> `hide("not-important")`. So success needs Important; failed and needs-decision do not (REQ-17).
6. `editing` -> `hide("editing")`; `focus` -> `hide("focus")`; `call` -> `hide("call")`; `quiet` -> `hide("quiet")`.
7. `panelOpen` -> `.line` (today's transient line, logged now as `card hidden reason=panel-open`).
8. `.show`.

Every hide writes one `card hidden reason=<r> kind=<k>` line, where `k` is a fixed word (`done`, `failed`, `question`, `approval`, `result.success`, `result.failed`, `result.needs-decision`). No title, text or folder (REQ-9, REQ-12).

The transient line for a result over an open panel: title "Done" / "Failed" / "Needs your decision", detail the session's project for a joined notice, else "Script". Never the notice's title or text (REQ-12: they appear only on the card and in the list).

### Island and card (IslandState.swift, AgentViews.swift, T-170)

- `showAgentCard`: `halts` -> fold after `foldDelay` (unchanged path, so a needs-decision card folds after about a minute, and W-9's pointer-inside retry applies). Otherwise `.result(.success)` stays 9 s, `.result(.failed)` 14 s (today's done/failed times).
- `dismissDecisionCard(session:)`: clears `foldedWait` if it is that session's decision card, and closes `agentCard` if it is `.result(.needsDecision)` for that session. `dismissAgentCard(session:)` (W-9 waits) keeps closing only `.question` cards, so a wait clearing never takes a decision card away.
- NotchController: `center.onDecisionCleared = { key in islands.forEach { $0.state.dismissDecisionCard(session: key) } }`; the `unfoldWait` `stillWaiting` closure becomes `{ id in sessions.contains { $0.id == id && $0.isHalted } }`.
- `AgentStyle.cardSize(.result)`: 80 (headline, line, place line), same as a question card; checked visually.

Card wording, static and testable:

```swift
static func resultWords(_ n: AgentNotice, project: String, tool: String, app: String, canOpen: Bool)
    -> (headline: String, line: String?, place: String?, spoken: String)
```

| Type | Symbol | Tint | Headline | Line | Place |
|---|---|---|---|---|---|
| success | `checkmark.circle.fill` | `AgentStyle.done` (green) | "Done · <title ?? project ?? tool>" | text | - when Open is shown |
| failed | `xmark.octagon.fill` | `AgentStyle.failed` (red) | "Failed · <...>" | text | same |
| needs-decision | `arrow.triangle.branch` | `AgentStyle.waiting` (yellow) | "Needs your decision · <...>" | text, else "A decision is needed" | same |

- `canOpen` true: an "Open" pill (VoiceOver "Open <app>") and a close pill (xmark, "Close"). Open calls `agents.goThere(session)`, `agents.putAwayNotice(session.id)`, `onClose()`.
- `canOpen` false: place line "Check your terminal" and the close pill only, no Open (REQ-4, AC-4). Close calls `putAwayNotice` and `onClose()`.
- Never Allow or Deny: `cardForm` returns `.answer` only for `.approval`.
- The camera row shows the tool label (Claude Code, Codex or Script) and nothing on the right: no `TimelineView`, so a result card adds no wakeups (REQ-13, AC-13).
- Text is read live from `agents.ledger` (the session's `notice`), falling back to the card's snapshot only for the headline type, as W-9 does.
- VoiceOver: "<headline>. <line>. Open in <app>." or "... Check your terminal." Colour is never the only sign (own symbol and headline per type). Transitions use the existing `.islandMorph` / `.island` animations, which already respect Reduce Motion.
- `AgentRow`: a session with a pending decision shows the waiting symbol and colour and "Needs your decision: <text>"; otherwise `line` (which holds the notice text for a joined turn, decision 6).

### Settings (AgentsSettings.swift, Preferences.swift, T-172)

- `Preferences.agentsResultNotices` (`@Published`, `d.object(forKey:) == nil ? true : d.bool(...)`), so a fresh install is on (AC-10).
- In "Other tools", above the existing example:
  - Toggle "Result notices from agents and scripts", subtitle "Done, failed or needs your decision, sent with the command below. Failed and decisions show even when AI Agents isn't Important."
  - "Send a result" with Copy: `static func resultCommand(launcher: String) -> String`, three lines:
    `"$HOME/Library/Application Support/Perch/bin/perch-hook" notify --result success "Ready to commit"` / `--result failed "Tests failed"` / `--result needs-decision "Pick a database"`.
  - "Agent instruction" with Copy: `static func agentInstruction(launcher: String) -> String`, one sentence:
    `When you finish a task, run "<launcher>" notify --result success "<one short line>"; use --result failed if the build or tests failed, or --result needs-decision if you need me to decide before you can go on.`
  - Each Copy has its own "Copied" state. Only `NSPasteboard` is written; no file is (AC-11).
  - Footer: "... Set PERCH_NOTIFY=off in a project or script to keep it quiet."
- The launcher path uses `$HOME` exactly as `notifyExample` does today.

### Debug and test hooks

- Debug command (DEBUG builds, existing `agent:` family in NotchController): `notice:<type>:<title>:<text>[:<cwd>]` -> `AgentCenter.shared.inject(tool: .script, payload:, host:)` with host Terminal, so QA can drive every card without an agent.
- ENERGY_PROBE: `notice:<type>` with fixed text, for the AC-13 measurement in `scripts/energy-check.sh`.
- Live-check kit (T-177), `scripts/agent-live-check/`:
  - `log-hook.sh`: reads the hook's stdin JSON with `/usr/bin/python3 -I`, appends one line per event to `$PERCH_LIVE_LOG` (a scratch folder, never the repo): event name, every key with its type and string length, values only for a fixed list (`hook_event_name`, `permission_mode`, `notification_type`, `agent_type`, `tool_name`, `reason`, `source`), `cwd == $PERCH_LIVE_DIR` as true/false, and a SHA-256 of `session_id`. `last_assistant_message`: length and empty or not, never the text. Prints nothing, exits 0.
  - `env-probe.sh`: the command the test agent is asked to run with its Bash tool. Records `pwd == $PERCH_LIVE_DIR`, the names (not values) of environment variables, values only for `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT`, `TERM_PROGRAM`, names of variables whose SHA-256 equals a logged `session_id` hash (so "can it learn its session" is answered without copying ids), the ancestor process names, and whether `connect()` to Perch's socket is allowed (a sandbox can block it) by running `perch-hook notify --result success "live-check"` against a debug Perch and checking Perch's debug log.
  - `claude-settings.json`: every hook event pointing at `log-hook.sh`, for a test `CLAUDE_CONFIG_DIR`; `codex-hooks.json` for a test `CODEX_HOME`. `README.md`: exact steps. Never touches `~/.claude/settings.json` or `~/.codex`.
  - T-174 runs: a turn with a message, a tools-only turn, the env probe, terminal CLI; VS Code and Codex where they can be pointed at the test config; and writes `live-check.md` with a gaps list for the user.

## Edge cases and risks

1. **[OPEN-1] Legacy flags vs REQ-15.** REQ-1 makes `--needs` mean needs-decision and no flag mean success. REQ-3, REQ-5 and REQ-17 then change today's cards: the headline wording ("Script finished" becomes "Done · Perch team"; today the title is not shown at all), `--needs` folds after a minute and stays until put away (today it leaves after 14 s), and `--failed` shows even when AI Agents is not Important (today it needs Important). REQ-15 and AC-15 say these cards stay exactly as today. Recommended (and designed): the legacy flags are aliases in every respect, and REQ-15 / AC-15 are read as "still accepted, same colour and type, same Settings defaults". Alternative: legacy flags keep today's card and rules, and only `--result` gets the new behaviour (adds a `legacy` flag to `AgentNotice` and two branches in the gate and the view). Sent to the pm; the task is blocked until answered.
2. **Notice from a subfolder.** Claude's Bash tool may run in a subfolder after `cd` [LIVE-3]. The spec says same folder, so that notice is not joined: it shows on its own and the finished card also shows (two cards). If the live check shows this is common, "folder or a folder inside it" is a one-line change in `joinTarget` but needs a spec change through the pm.
3. **Two sessions in the same folder and app** (two Terminal tabs): no join (ambiguous), so possibly two cards. Never a wrong suppression. A stronger match (the agent's process among the notice's ancestors, or a session id from the environment [LIVE-4]) is a follow-up.
4. **Sandboxed Bash tool.** If Claude Code's sandbox blocks the socket under `~/Library/Application Support/Perch`, `connect` fails and the command exits 0 with no card. Silent by design (REQ-14); the live check records it [LIVE-5] and it goes on the user's gap list.
5. **Notice after Stop.** Joined to the done session (tier 2), `duringTurn = false`, nothing skipped; it shows as its own card. The next prompt clears it.
6. **Stop without a new prompt** (background task turns, if any): `duringTurn` is per notice and the `.started` clear resets it, so a stale notice never hides a later turn's finished card unless that turn also had no UserPromptSubmit [LIVE-6].
7. **"Already showed"** in REQ-6 for failed: implemented as "a failed notice was accepted this turn". If that notice was hidden (app in front) the StopFailure card would be hidden by the same rule in the normal case; the difference is only visible if the user changes app between the two events. Accepted as the smallest rule.
8. **Repeat window** is from the last accepted notice: a script sending the same line every 5 s shows at 0, 10, 20 s. Different type or text always shows.
9. **Old Perch, new client** (app updated while the old one runs): an old Perch reads `success` and `needs-decision` as its default `finished`; `failed` works. Harmless and gone after relaunch.
10. **Privacy.** Notice text and title live only in `AgentSession.notice` / `line` (memory, pruned after 2 h by the existing rule) and the card's live read. Logs carry fixed words and the type only; the repeat table holds hashes; the unknown-type payload carries no text; `AgentSession.cwd` is a folder path in memory only and is never logged. No file is opened from a payload, no network is used.
11. **Energy.** No new timers: the repeat table is pruned on arrival, the fold is W-9's one-shot, result cards have no clock. The 300 s prune timer is existing and not detection.
12. **Speed.** The client does the env check, a few string operations and one `getcwd` before the existing connect/write; Perch not running costs one failed `connect`. The process start of the Perch binary dominates (measured in W-9 under 100 ms); AC-14 measures it again.
13. **AgentLog is debug-only.** In release builds the "log line" of REQ-2 and REQ-9 is compiled out, as all agent logs are today. Tests read it through `AgentLog.tap`.

## Test plan

Unit and integration tests use `AgentCenter()` with seams (`now`, `isFront`, `resultNoticesOn`, `activateHost`), `StubChannel`, `AgentLog.tap` and `IslandState` with a short `foldDelay`, as in `AgentQuestionTests`. No socket, no real agent, no real settings.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: `notifyPayload` for `--result success/failed/needs-decision`, `--result=failed`, `--failed`, `--needs`, no flag, `--started`, last-flag-wins. Center: each gives one card of kind `.result(.success/.failed/.needsDecision/.failed/.needsDecision/.success)`; `resultWords` tint/symbol per type; `--started` gives no card and a working session. Manual: each command against a debug build, screenshot of the three cards. | `AgentResultCommandTests` (T-169), `AgentResultTests` (T-171), `AgentResultCardTests` (T-170); manual (T-175) |
| AC-2 | Unit: `--result banana`, `--result` with no value -> payload `["status": "unknown"]` with no message; center logs exactly one line `notice ignored reason=unknown-type` (no message text), no card, `replies == [nil]`. Shell: `perch-hook notify --result banana "x"; echo $?` prints `0` and nothing else. | T-169, T-171; shell (T-175) |
| AC-3 | Unit: 300-character message with `\n` and `\u{0007}` -> `oneLine` result `count <= 140`, ends with "…", no control or bidi character, no line break; 60-character title -> `<= 40`; `resultWords` headline starts with "Done"/"Failed"/"Needs your decision". Visual: card at standard and largest text size. | T-171, T-170; visual |
| AC-4 | Unit: host Terminal -> `cardForm == .goThere(canOpen: true)`, Open calls the `activateHost` seam; host unknown -> `resultWords.place == "Check your terminal"`, `canOpen == false`; `cardForm != .answer` for every `.result`; `StubChannel.replies == [nil]`. Manual: Open brings Terminal and VS Code forward; the unknown-host card shows only close. | T-171, T-170; manual |
| AC-5 | Unit (IslandState, `foldDelay = 0.15`): a needs-decision card folds into `foldedWait`, `agentCard == nil`, `unfoldWait(stillWaiting:)` brings it back; `ledger.waiting` counts it after Stop. Center: Open (`putAwayNotice`), UserPromptSubmit, SessionEnd, `hostQuit` each fire `onDecisionCleared` for that key only; a second session's decision is untouched; PostToolUse, Stop, a W-9 wait clearing do not clear it. Visual: menu bar beside the notch free after the fold (W-9 check). | T-171, T-170; visual |
| AC-6 | Unit: hooked session S (cwd `/p`, host Terminal pid 100) working; notice success from cwd `/p`, host pid 100 -> joined, one `.result(.success)` card; Stop -> no `.done` card, log `card skipped reason=notice-this-turn`. Success then StopFailure -> red `.failed` card. Failed notice then StopFailure -> one red card in total. Path normalizing: `/tmp/x` vs `/private/tmp/x` joins. | T-171 |
| AC-7 | Unit: notice with no matching session (other folder, other host, unknown host, two open candidates) -> its own card on `notify:<title>`. Same notice twice with `now` +5 s -> one card and one `reason=repeat` line; +30 s -> two cards; same text, other type -> two. | T-171 |
| AC-8 | Unit: Stop with `last_assistant_message` "Tests failed: 3 of 10." and no notice -> one `.done` card, `line` is the first sentence, no `.result` card, `notice == nil`. Existing `AgentTests` turn-end tests stay green. | T-171 |
| AC-9 | Unit (`AgentCardGate`): watched / focus / call -> `hide("app-in-front"/"focus"/"call")` for all three types, any Important value; the controller-level log line contains no title or text (`AgentLog.tap` with a marker string). Center: a needs-decision notice with `isFront` true -> `holdWhileWatched`; `isFront` false then `reshowHiddenWaits()` -> the card is announced again; after `putAwayNotice` it is not. Manual: in Terminal, run the command from a Terminal tab; switch away; the card shows. | T-171, T-170; manual |
| AC-10 | Unit: `resultNoticesOn = false` -> no card for any type, log `reason=switch-off`, and a later Stop of a joined session shows the usual done card. Gate: `showDone = false`, `resultsOn = true` -> `.result(.success)` shows, `.done` hides with `finish-off`. Preferences: fresh `UserDefaults` suite -> `agentsResultNotices == true`. Shell: switch off, command exits 0, prints nothing. | T-171, T-172; shell |
| AC-11 | Unit: `resultCommand` contains all three `--result` values and the `$HOME` launcher path; `agentInstruction` is one sentence and contains the three types. Manual: both Copy buttons put the text on the pasteboard; checksum of a test project's `CLAUDE.md`, `AGENTS.md` and the test `settings.json` unchanged before and after using the pane. | `AgentResultSettingsTests` (T-172); manual |
| AC-12 | Unit: message "ZQX-RESULT-913" and title "ZQX-TITLE-913" -> after show and put away, absent from every `AgentLog` line, from `recentNotices` (`String(describing:)`), and from `String(describing: card)` logs; the debug `notice:` path the same. Scripted (debug build): run the command with the marker, then grep `$TMPDIR/perch-diagnostics`, `~/Library/Application Support/Perch`, Perch's preferences plist -> no match. Code review: no `FileHandle`/`URLSession` on the notice path, `transcript_path` never read. Manual `nettop` during the run shows no traffic. | `AgentResultPrivacyTests` (T-173); scripted (T-175) |
| AC-13 | Measured: ENERGY_PROBE build, `notice:needs-decision`, leave it 10 minutes (it folds at 1 min), `top -stats pid,idlew` and `powermetrics --samplers tasks`; expect no periodic wakeups beyond the idle baseline of the same build without the notice. Unit: `AgentCardView` for `.result` has no `TimelineView` (view test on `resultWords` usage; code review). | `scripts/energy-check.sh` step (T-173); manual |
| AC-14 | Shell (release build): Perch quit -> `time perch-hook notify --result success x` exits 0, no output, wall time recorded; Perch running -> 20 runs, median and max wall time, expect under 100 ms added versus `perch-hook notify` with `PERCH_NOTIFY=off` (which does no socket work). | T-175 |
| AC-15 | Unit: `--title "Perch team" "msg"`, `--failed`, `--needs`, `--started` produce the same status words and the same card types and colours as listed in [OPEN-1]'s answer; with default Settings they show where they showed before. Manual: the lead's usual notices on a debug build, screenshots compared with the current build. | T-169, T-171; manual |
| AC-16 | Delivered by T-174 with T-177's kit: `live-check.md` table (fields on Stop and SubagentStop for a message turn and a tools-only turn, largest `last_assistant_message` length, empty after tools-only or not, Bash-run command's folder, env names, session discoverability, socket reachable, VS Code and Codex where possible) and a gaps list for the user. | T-177, T-174 |
| AC-17 | Unit (`AgentCardGate`), table-driven over type x Important x {none, watched, focus, call}: not Important -> failed and needs-decision `.show`, success `hide("not-important")`; Important -> all three `.show`; any of watched/focus/call -> all three hidden. | T-171 |
| AC-18 | Unit: `notifyPayload(env: ["PERCH_NOTIFY": "off"])` -> nil for every type; `"on"`, `"0"`, `"OFF"`, `""`, absent -> a payload. Shell: `PERCH_NOTIFY=off perch-hook notify --result failed x` -> exit 0, no output, no card, no Perch log line. | T-169; shell |

## Parallel slices and file ownership

T-169..T-173 overlap on the agent files, so they are split by file, not by requirement, and run in three waves. The interfaces above are the contract.

- **Wave 1 (in parallel):**
  - **T-169 command** -> `Sources/Perch/Services/AgentLink.swift`, `Tests/PerchTests/AgentResultCommandTests.swift`, the notify test in `Tests/PerchTests/AgentTests.swift`. AC-1 (payload), 2 (payload), 14 (code), 18.
  - **T-171 model, join, center, gate** -> `Sources/Perch/Services/AgentModel.swift`, `Sources/Perch/Services/AgentCenter.swift`, `Tests/PerchTests/AgentResultTests.swift`. Also owns the REQ-12/13 behaviour in these files (fixed log words, hashed repeat key, no timers). AC-1..10, 15, 17 at model/center level. Uses `Preferences.shared.agentsResultNotices` as the seam default (lands with T-172; merge T-172 first or together).
  - **T-172 settings** -> `Sources/Perch/Preferences.swift`, `Sources/Perch/Views/AgentsSettings.swift`, `Sources/Perch/Views/SettingsHelp.swift`, `Sources/Perch/Views/SettingsIndex.swift`, `Tests/PerchTests/AgentResultSettingsTests.swift`. AC-10 (default), 11.
  - **T-177 live-check kit** -> `scripts/agent-live-check/` only. Then T-174 runs it (no product code needed).
- **Wave 2 (after T-171 and T-172 merge):**
  - **T-170 card and island** -> `Sources/Perch/Views/AgentViews.swift`, `Sources/Perch/IslandState.swift`, `Sources/Perch/NotchController.swift` (outside the ENERGY_PROBE block), `Tests/PerchTests/AgentResultCardTests.swift`. AC-3, 4, 5, 9 at view/island level; visual checks.
- **Wave 3 (after T-170 merges):**
  - **T-173 privacy and energy** -> `Tests/PerchTests/AgentResultPrivacyTests.swift`, the ENERGY_PROBE block of `Sources/Perch/NotchController.swift`, `scripts/energy-check.sh`. A review pass over the new code for text in logs, file writes and timers; fixes found go back to the owning task's files through the lead. AC-12, 13.

Then T-175 (QA, manual and shell checks above, on a test config only), T-176 (review).

If the lead prefers fewer merges: run T-171 -> T-170 -> T-173 strictly in order, with T-169, T-172 and T-177 alongside T-171.

## Points that depend on the live check (T-174)

- **LIVE-1** Stop and SubagentStop fields on a turn with a message and on a tools-only turn; whether `last_assistant_message` is empty or missing after tools only; its largest length seen. (Only REQ-16's record; nothing in this design reads it beyond today's first sentence.)
- **LIVE-2** The Bash-run command's ancestors reach the same host app as the session's hooks (Terminal; VS Code's main app), so the host match works.
- **LIVE-3** The Bash-run command's folder equals the hook payload's `cwd`, including after the agent ran `cd` (risk 2).
- **LIVE-4** Whether the Bash environment holds anything that equals the session id (would allow an exact join later, risk 3).
- **LIVE-5** Whether the Bash tool (sandboxed or not) can connect to Perch's socket (risk 4).
- **LIVE-6** Whether a Stop can arrive without a UserPromptSubmit before it (background tasks) (risk 6).
- **LIVE-7** VS Code extension and Codex: same fields and same Bash view, where they can be pointed at a test config.

## For the pm / lead

**[OPEN-1]** (task blocked on this): should `--needs`, `--failed` and the no-flag form (the lead's own notices) take the new result-card behaviour (new headline with the title, needs-decision folds and stays until put away, failed shows without Important), as REQ-1 says, or stay exactly as today, as REQ-15 / AC-15 say? Recommended: the new behaviour, with REQ-15 / AC-15 reworded to "still accepted, same colour and type". The design above follows the recommendation; the alternative is a small addition (a legacy marker on the notice and two branches), noted in risk 1.
