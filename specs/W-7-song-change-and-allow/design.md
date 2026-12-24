# W-7 Song change and Allow fixes: design

Spec: `spec.md` (REQ-1..11, AC-1..11), `decisions.md`. Architect task T-79. Developer tasks: T-80 (song change, REQ-1..6), T-81 (Allow, REQ-7..11).

## Approach

### Song change: root cause found in the user's own diagnostics log

`$TMPDIR/perch-diagnostics/media-log.txt` (written by DEBUG builds, last written 2026-12-24) holds the real Brave case. The source is **not** `com.brave.Browser`. It is `com.brave.Browser.app.<id>`, the YouTube Music **web app installed from Brave** (a PWA has its own bundle id: the browser's id + `.app.` + an id). `MediaKind.browsers` matches exact ids only, so Perch treats it as a normal music app:

- Its `artworkID` is `bundle|album|title` (the normal-app form). YouTube Music reports title, then artist with an empty album, then the album, each about 0.3-0.5 s apart. So `artworkID` changes three times per song.
- Each change settles with the normal-app delay (0.1 s), so the log shows **3 `KEY` commits and 3 `ANIM` per song, within about 1.1 s**. Each starts a new `TrackArtwork` swap while the last one is still springing (response 0.62 s, damping 0.52). That is the "two thumbnails" (old, middle and new covers at once).
- The re-sent old cover right after the title change (seen in the log) is accepted as the new song's cover, because the "old cover again" check (`leftCover` fingerprint) runs only for browsers.
- In the same log, plain Safari changes give exactly 1 `KEY` and 1 `ANIM` per song. The browser path already works; the web app just doesn't take it.

Fix (smallest): one predicate, `MediaKind.isWebPlayer(_:)`, true for a listed browser **or** a web app installed from one (`<browser id>.app.*`, and Safari web apps `com.apple.Safari.WebApp.*`). Use it at the four places where MediaController picks the browser track-change behaviour. Everything that decides **whether** media shows (music/video classification, "music apps only" filter, tab lookup, full-screen rule, `openPlayer`) keeps the exact `browsers` set, so which apps count as music or video doesn't change (out of scope). Also one small hardening for REQ-4: after a commit, don't accept the previous song's cover if it is sent again. `TrackArtwork` and the views are not changed. Every `TrackArtwork` instance already animates once per `artworkKey` change, so one key change per song gives one animation in every place (REQ-5). Normal apps (REQ-6) take none of the changed branches.

Decision on the spec's open follow-up: REQ-1 and REQ-6 already say browsers copy the normal-app animation exactly, which is option (a), the recommended one. This design does (a). Option (b) would be a spec change through the pm.

### Allow: make "can Perch really answer?" explicit, and never show a dead button

I could not do a live reproduction: the rules forbid touching the real VS Code or real agents. Reading the code shows **three** ways Allow dies in the Claude Code in VS Code case:

1. `AgentCenter.apply` releases the waiting request on any `.resumed` event for the session. Claude Code sends `PostToolUse` (async) for every tool, including tools running alongside the one waiting. So a parallel or late tool finishing hands the request back to Claude Code's own prompt, and the card's Allow is gone or silently does nothing. Fixed by REQ-8.
2. When the hook connection closes, the request is dropped. If a click happens in that race, `answer` returns silently. Fixed by REQ-10.
3. Whether the VS Code extension honours a PermissionRequest hook answer is unknown from the code. Fixed by REQ-9's host rule (below), with a one-line switch.

Design:
- An `AgentReplyChannel` protocol over `AgentConnection` (open or closed, reply, onClose), so tests use a stub and never a socket.
- One pure rule, `AgentAnswerPolicy.canAnswer(...)`, used when a request arrives (if Perch cannot answer, release it at once so the agent's own prompt shows without delay) and again when Allow is pressed (the connection must still be open).
- The ledger keeps a session `waiting` while its request is live. Only the session ending (or a new prompt) releases the request.
- Every card Perch cannot answer (`.question`, or an approval whose request is gone or closed) renders one form: headline "Waiting for your OK in <app>", the command or question below, and one **Open** button that brings that app forward and closes the card. Allow and Deny show only while `canAnswer` holds.
- AI Agents settings gains a "needs reinstall" status (Perch hooks present but incomplete or outdated) with a Reinstall button.

The VS Code host rule: `AgentAnswerPolicy.unanswerableHosts[.claudeCode]` = the VS Code family. It **starts filled**, so the user never sees a dead button (decision 3). This also covers Claude Code run in VS Code's terminal, because the two can't be told apart (as the spec allows). If the user's manual check (test plan, M-3) shows the extension does honour the answer once causes 1 and 2 are fixed, emptying that set is a one-line change. A DEBUG-only `AgentLog` records which path each request took, so that check can be read afterwards.

## Files to change

### T-80, song change (REQ-1..6)

| Path | What | REQ |
|---|---|---|
| `Sources/Perch/Services/MediaController.swift` | (1) `MediaKind.isWebPlayer(_ bundleID:) -> Bool` (next to `browsers`). (2) Use it instead of `MediaKind.browsers.contains` in `settle()` (delay choice), `receive(_:)` (old-cover check), `apply(_:)` (pause linger), `republish()` (`artworkID` form only, line ~508). Leave `classify`, the `nowPlayingSources` filter, the `BrowserTabTitles` lookup and `openPlayer` on `browsers`. (3) `receive`: also ignore a re-sent left cover **after** commit while the song already has its own cover (see data flow). (4) Test seam: `init(live: Bool = true, clock: MediaClock = .system)`, with every `Date()` and `DispatchQueue.main.async/asyncAfter` in the track-change path going through `clock`. (5) DEBUG `feedTrack(_:)` / `feedArtwork(_:)` that do what `bridge.onTrack/onArtwork` do. (6) When `live == false`: no bridge, no poll timer, no NSWorkspace observers, no `BrowserTabTitles`, no `isFullScreen`, no Preferences gating (kind = `.music`, as `replaying` does today), no UserDefaults reads or writes (`recent`, `lastPlayed` start empty), `command`/`seek`/`play`/`resumeLast`/`openPlayer` do nothing, and `AudioLevels` isn't touched. | 1-6, test safety |
| `Sources/Perch/Services/MediaLog.swift` | DEBUG `static var tap: ((String) -> Void)?`. When set, lines go to the tap and **not** to the file, so tests never overwrite the real diagnostics log. | AC-2, test safety |
| `Tests/PerchTests/SongChangeTests.swift` (new) | AC-1..6 tests, `ManualClock`, fake covers (`NSImage` filled with a colour; never real art). | AC-1..6 |

### T-81, Allow (REQ-7..11)

| Path | What | REQ |
|---|---|---|
| `Sources/Perch/Services/AgentLink.swift` | `protocol AgentReplyChannel: AnyObject { var isOpen: Bool { get }; var onClose: () -> Void { get set }; func reply(_ text: String?) }`. `AgentConnection` conforms. `isOpen` = `queue.sync { !finished && peerStillThere() }`, where `peerStillThere` is a non-blocking `recv(MSG_PEEK|MSG_DONTWAIT)` that is 0 when the peer has closed. Called only when a button is pressed, never per frame. | 7, 10 |
| `Sources/Perch/Services/AgentModel.swift` | `AgentLedger.apply(..., holdWaiting: Bool = false)`: in `.resumed`, record the step but keep `.waiting` when `holdWaiting`. `AgentHookConfig.installState(_ root:, tool:) -> InstallState { none, current, stale }`. `AgentAnswerPolicy` (new enum here): `unanswerableHosts`, `canAnswer(...)`. `AgentHost.name(bundle:fallback:)`: a fixed table (VS Code "Visual Studio Code", Insiders, VSCodium, Cursor, Windsurf, Terminal, iTerm, Ghostty, Warp, Claude, ChatGPT), then the NSWorkspace display name, then the fallback. | 8, 9, 11 |
| `Sources/Perch/Services/AgentCenter.swift` | `Approval.connection` becomes `channel: any AgentReplyChannel`. `receive` is split into `handle(tool:payload:host:channel:)` (shared with the DEBUG injector). Release rule in `apply`: only `.started` and `.ended` release; `.resumed` passes `holdWaiting: true` when a request is live; `.finished`/`.failed` keep the request and don't announce a done/failed card while one is live. `answer(_:allow:) -> AnswerOutcome { sent, couldNotAnswer, gone }`. `canAnswer(approvalID:) -> Bool`. `cardForm(_ card:) -> CardForm`. `goThere(_ session: AgentSession)` (works after the ledger dropped the session). Injectable `var isFront`, `var activateHost`, `var approveFromNotch` (closures with today's defaults). `drop(_:closeCard:)`: closeCard false for `.ended`, closed-on-press and policy releases. DEBUG `injectRequest(tool:payload:host:channel:)`. `AgentLog.note` at receive, release, withdraw and answer. | 7-10 |
| `Sources/Perch/Services/AgentLog.swift` (new) | DEBUG-only, like MediaLog: `$TMPDIR/perch-diagnostics/agent-log.txt`. Logs the event name, tool, host bundle, the reason it is or isn't answerable, and the outcome. **Never the command or question text.** It has a `tap` for tests. Release: an empty inline function. | M-3 evidence |
| `Sources/Perch/Services/AgentIntegrations.swift` | `Status` gains `.needsReinstall`. `status(...)` maps `installState`: current → `.on`, stale → `.needsReinstall`, none → `.off`. | 11 |
| `Sources/Perch/Views/AgentViews.swift` | `AgentCardView`: Allow/Deny only when `agents.canAnswer(approvalID:)`. Otherwise the "go there" form (headline `AgentCardView.waitingText(app)`, one Open pill labelled for VoiceOver "Open <app>"). It is hidden if no host app is known. `answer()` closes the card only on `.sent`. `.question` cards use the same form. `AgentRow`: Allow/Deny only when `canAnswer`, otherwise the line reads the waiting text. `AgentsTile.words`: `.needsReinstall` → "Needs reinstall". | 7, 9, 10, 11 |
| `Sources/Perch/Views/AgentsSettings.swift` | `.needsReinstall`: a Reinstall button (same `change(tool, connect: true)`), and the status line "Needs reinstall · Allow from the notch won't work until it's reinstalled". `.on` line starts "Working". Status line and button title become `static` pure functions for the test. No new `.setting(...)` rows, so the settings index is unchanged. | 11 |
| `Tests/PerchTests/AgentAllowTests.swift` (new) | AC-7..11 tests, `StubChannel`, temp settings files only. | AC-7..11 |

**Not changed by either task:** `Sources/Perch/AddOns/*`, `NotchController.swift`, `IslandState.swift`, `Views/ActivityViews.swift` (`TrackArtwork`), `ExpandedView.swift`, `Preferences.swift`, `Settings*.swift`, `Onboarding.swift`, `scripts/energy-check.sh`, `scripts/settings-index.py`, `CHANGELOG.md` (the release step writes it, to avoid a three-way conflict).

## Interfaces, types, data flow

### Song change

```swift
extension MediaKind {
    /// A listed browser, or a web app installed from one (its own bundle id, e.g. com.brave.Browser.app.<id>).
    static func isWebPlayer(_ bundleID: String) -> Bool   // browsers.contains(id) || browsers.contains { id.hasPrefix($0 + ".app.") } || id.hasPrefix("com.apple.Safari.WebApp.")
}
struct MediaClock {                       // in MediaController.swift
    var now: () -> Date
    var after: (TimeInterval, DispatchWorkItem) -> Void   // 0 = the next main-queue turn
    static let system: MediaClock          // Date(), DispatchQueue.main.asyncAfter / async
}
#if DEBUG
extension MediaController { func feedTrack(_ t: BridgeTrack?); func feedArtwork(_ image: NSImage?) }
#endif
```

Flow (unchanged shape):
`feedTrack`/bridge → `raw` → `republish()` → `apply(next)` (id change: `leftCover`, `changeStarted`, `settle()`) → `receive(cover)` → `settle()` (re-armed on each detail or cover) → `commitTrack()` → `trackGoesBack`, then `artworkKey` on the next turn → every `TrackArtwork` `.onChange(of: artworkKey)` → one swap per instance.

For a web player, `artworkID = bundle|title`, so artist and album arriving later only re-arm `settle()`. One commit.

New `receive` rule (REQ-4): if `isWebPlayer`, `leftCover` matches, it's less than 6 s since `changeStarted`, and `artworkOwner == now.artworkID && artwork != nil` (this song already has its own cover), then ignore the image (log `art  old-again ignored`). Before a commit, the existing `sameCover` path stays as it is. After a commit with the placeholder, a matching cover is still accepted quietly (a same-album song shares its cover).

### Allow

```swift
protocol AgentReplyChannel: AnyObject { var isOpen: Bool { get }; var onClose: () -> Void { get set }; func reply(_ text: String?) }

enum AgentAnswerPolicy {
    static let unanswerableHosts: [AgentTool: Set<String>] = [.claudeCode: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
        "com.vscodium", "com.todesktop.230313mzl4w4u92" /* Cursor */, "com.exafunction.windsurf"]]
    enum Reason: Equatable { case ok, notHooked, approveOff, hostInFront, hostCannotAnswer, connectionClosed }
    static func check(tool: AgentTool, hostBundle: String?, channelOpen: Bool, approveFromNotch: Bool, hostInFront: Bool) -> Reason
}

extension AgentCenter {
    enum AnswerOutcome { case sent, couldNotAnswer, gone }
    enum CardForm: Equatable { case answer, goThere(app: String, canOpen: Bool) }
    func answer(_ id: UUID, allow: Bool) -> AnswerOutcome   // @discardableResult
    func canAnswer(approvalID: UUID?) -> Bool               // approval exists && channel.isOpen (cached flag, no syscall)
    func cardForm(_ card: AgentCard) -> CardForm
    func goThere(_ session: AgentSession)                    // activateHost(session.hostBundle ?? tool.bundleID, session.hostPID)
}
extension AgentCardView { static func waitingText(_ app: String) -> String }   // "Waiting for your OK in \(app)"
enum AgentHookConfig.InstallState { case none, current, stale }
```

Arrival: `handle` → parse → `apply(event, host)` → `.needsApproval`: `check(...)`. If not `.ok`: `reply(nil)` now, `AgentLog` the reason, then announce a `.question` card (go-there form). If `.ok`: store `Approval`, `onClose` → `withdraw` (answered in the agent: drop and close the card), then announce the `.approval` card.

Events while waiting: `.resumed` → the ledger keeps `.waiting`, and the request stays. `.finished`/`.failed` → the ledger records them, the request stays, and no done card is shown while it is live. `.started` → release and close the card. `.ended` → release (`reply(nil)`), keep the card (its form becomes go-there).

Press: `answer` checks `channel.isOpen` (with the syscall). If closed: no reply, drop with `closeCard: false`, return `.couldNotAnswer`, and the card re-renders as go-there. If open: reply `decision(allow:tool:)`, drop, `ledger.resume`, return `.sent`, and the view closes the card.

Coming to front: `cameToFront` stays as it is (release and close).

Stale check (`installState`): `none` = no handler with the `perch-hook` marker. `current` = `isInstalled` (every event has one) **and** each Perch handler's `timeout`/`async` match `events(for:)`. Otherwise `stale`. Commands are not compared (the launcher path is fixed and rewritten on every start), so the existing `connectingAFile...` test stays green.

## Edge cases and risks

1. **The VS Code host rule is an assumption.** The real cause in VS Code isn't proven without a live run (rules forbid one by the team). The rule errs toward "no dead button". It removes notch-Allow for Claude Code in VS Code (and in VS Code's terminal) until M-3 proves the extension honours the answer. This needs the user's manual check. Flipping it is one constant.
2. **Tests must never drive real media.** `previous()`/`next()`/`playPause()` reach `command()`, which runs AppleScript to Music or Spotify when the bridge is off. `live: false` must make `command`/`seek`/`play`/`resumeLast`/`openPlayer` do nothing, and `republish` must skip `BrowserTabTitles` (AppleScript to the browser). Note that today's DEBUG replay still calls it. Reviewer: check every side-effect path is behind `live`.
3. **Tests must not overwrite the user's diagnostics log** (MediaLog writes to `$TMPDIR`): the `tap` takes precedence. AgentLog has the same rule.
4. **The web-app prefix could catch an id that isn't a web app.** Only `<listed browser>.app.` and `com.apple.Safari.WebApp.` are matched, so the risk is low. The Safari web-app prefix is from Apple's naming and was not checked on this Mac. A web app not matched keeps today's behaviour.
5. **Web apps now get the browser linger (3.5 s)** instead of 1.4 s between songs. That's intended (no fold-away mid-change) but is visible. Only the 4 call sites change; classification does not.
6. **Old cover after a placeholder commit:** still accepted quietly (same-album songs). With a different album, a wrong cover can show quietly until the right one arrives. It doesn't animate, so REQ-4 holds.
7. **A request kept through `.finished`** (AC-8 is literal) could outlive its turn if an agent keeps the hook open after Stop. The connection closing or the 585 s hook limit still ends it. No done card is shown while it is live.
8. **The ledger drops a session on `.ended`**, so the go-there button must use the card's own session copy (`goThere(card.session)`), not a ledger lookup.
9. **No host known** (a script run outside any app): the text names the tool and the Open button is hidden, so no button ever does nothing.
10. **`isOpen` syscall race:** the peer can close just after the check. Then the reply goes nowhere, exactly as today. That's acceptable and very short.
11. **Energy:** no new timers or polling. `isOpen` runs only on press. Web apps go from 3 to 1 swap animation per song, so fewer redraws. The card adds no new `TimelineView`.
12. **Swift 6 / main thread:** `MediaClock.after` with delay 0 must stay on the main queue in the app (`system`). Tests run the virtual clock synchronously.

## Overlap with unmerged work (Better widgets W-6, Starter packs W-5, Add-ons W-1)

- No file in this design is in W-5's or W-6's file lists, or W-1's. W-6 edits `Views/ActivityViews.swift` (`ActivityDetailView`) and `ExpandedView.swift`. This design deliberately leaves `TrackArtwork` and `ExpandedView` alone.
- Shared files we **don't** touch but which every branch wants: `NotchController.swift`, `Preferences.swift`, `Settings*.swift`, `Onboarding.swift`, `scripts/energy-check.sh`, `scripts/settings-index.py`, `CHANGELOG.md`. The spec's energy re-run uses `energy-check.sh` unchanged. A "song change" state in that script is left for after the merges.
- `AgentsTile` (in `AgentViews.swift`) appears on pages that W-5 packs place. W-5 only references `AgentWingStyle`, so there's no textual overlap.

## Test plan

Unit tests run with `swift test`. None of them plays, reads or controls real media, opens a socket, contacts an agent or VS Code, or writes outside a temp folder.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: `MediaController(live: false, clock: manual)`. For bundles `com.brave.Browser`, `com.google.Chrome`, `com.apple.Safari`, `com.brave.Browser.app.testapp`, `com.google.Chrome.app.testapp`: feed song A + cover A and settle, then song B + cover B, and advance 5 s. Expect exactly 1 `$artworkKey` change and `trackGoesBack == false`. Then a `previous()` back-change gives 1 change and `true`. Both are equal to the same run with `com.apple.Music`. After settling, `artwork === coverB` and `artworkOwner == artworkKey` (one cover). Views: both `TrackArtwork` instances key on that one change (structural; see M-1). Manual M-2. | SongChangeTests |
| AC-2 | Unit, web player: title at t, artist and album at +0.3 s, cover at +0.8 s. Exactly one `$artworkKey` change, and exactly one `KEY` line via `MediaLog.tap`. | SongChangeTests |
| AC-3 | Unit: cover at +2 s gives 1 key change, the final artwork is the cover, and no further `$artworkKey` change by +12 s. With no cover: 1 key change at about 3 s with `artwork == nil`. Advancing 10 s more gives no `$artworkKey` and no `$artwork` publication. | SongChangeTests |
| AC-4 | Unit: the Brave pattern from `replayBrowserChange`: old cover at +0.15 s, new at +0.66 s. 1 key change, final cover new, and `artwork` never equals the old cover after the change starts. Variant: old cover re-sent 1 s after the commit leaves `artwork` new. | SongChangeTests |
| AC-5 | Unit: two independent `$artworkKey` subscribers (each stands for a `TrackArtwork`) each record exactly one change, with the same key. Manual/visual M-1: DEBUG replay, where `ANIM` lines show one per size (20 compact, 64/72 tile) per change. | SongChangeTests, M-1 |
| AC-6 | Golden: Music and Spotify feeds (details and cover together; then back; then a same-album song, as in `replayBrowserChange(musicApp:)`) record `[(artworkKey, trackGoesBack, coverLabel)]`. The expectation is **recorded with the test seam in place, before the `isWebPlayer` change** (a separate first commit in T-80) and stored as a literal in the test. | SongChangeTests |
| AC-7 | Unit: `AgentCenter()` (never `start()`), `approveFromNotch = { true }`, `isFront = { _,_ in false }`, open `StubChannel`. `injectRequest` Claude Code PermissionRequest, `answer(allow: true)` returns `.sent`, stub replies == `[decision(true, .claudeCode)]`, `approvals` is empty, `onApprovalGone` fired (card closes). The same for Codex and for Deny. | AgentAllowTests |
| AC-8 | Unit: live request, then inject `PostToolUse` (another tool), `Stop`, and a second `PostToolUse`. The request is still in `approvals`, the ledger state is `.waiting`, and `answer` returns `.sent`. A new request followed by `SessionEnd`: stub got `reply(nil)`, `approvals` is empty, `onApprovalGone` **not** fired, and `cardForm == .goThere(...)`. | AgentAllowTests |
| AC-9 | Unit: inject as Claude Code with host `com.microsoft.VSCode`. The stub got `reply(nil)` at once, the card is `.question`, `cardForm == .goThere(app: "Visual Studio Code", canOpen: true)`, and `waitingText` == "Waiting for your OK in Visual Studio Code". `goThere(card.session)` calls the `activateHost` stub with that bundle. The same for a chat app (`.claudeApp` needsInput, host `com.anthropic.claudefordesktop` → "Claude") and a script (notify `--needs`, host `com.apple.Terminal` → "Terminal"). Card closes on Open: it calls `onClose` (code review + M-4). | AgentAllowTests |
| AC-10 | Unit: open stub at arrival, then `stub.isOpen = false`. `answer(allow: true)` returns `.couldNotAnswer`, stub replies is empty, `approvals` is empty, `onApprovalGone` is not fired, and `cardForm == .goThere`. | AgentAllowTests |
| AC-11 | Unit: temp dir `settings.json` = `install(...)` minus the PermissionRequest group. `status(.claudeCode, file:) == .needsReinstall`, `statusLine` contains "needs reinstall" (any case), and `buttonTitle == "Reinstall"`. `connect(file:command:)` gives `.on` and `statusLine` starts "Working". Manual M-5. | AgentAllowTests |

Manual / visual (DEBUG build, never installed over the user's app):
- **M-1:** `media:replay` and `media:replay:music` (made-up songs; real playback is held). Read `media-log.txt` for one `KEY` and one `ANIM` per instance size per change, and record frames to check that one cover shows after settling.
- **M-2 (user, by hand):** Brave + YouTube Music (web app and tab). Next, then Previous: one animation each time. Then Music and Spotify look the same as before.
- **M-3 (user, by hand):** Claude Code in VS Code asks for a permission. The card reads "Waiting for your OK in Visual Studio Code", and Open brings VS Code forward. `agent-log.txt` records the path. To decide risk 1, the user also runs a request with the VS Code entry removed: if Allow works, the set is emptied (pm informed).
- **M-4:** VoiceOver reads the waiting text and "Open Visual Studio Code", and Return still allows on an answerable card.
- **M-5:** Launch the DEBUG build with `CLAUDE_CONFIG_DIR` pointing at a temp folder holding a stale file. Settings › AI Agents shows "Needs reinstall"; Reinstall changes it to "Working". The real `~/.claude` is never used.
- **Energy:** `scripts/energy-check.sh` unchanged, before and after (idle and agent states all within limit). The song-change cost is compared with `ANIM` counts per change (3 → 1 for web apps, unchanged for others).

## Parallel slices (disjoint file ownership)

| Task | Owns (only these files) |
|---|---|
| **T-80 song change** | `Sources/Perch/Services/MediaController.swift`, `Sources/Perch/Services/MediaLog.swift`, `Tests/PerchTests/SongChangeTests.swift` (new) |
| **T-81 Allow** | `Sources/Perch/Services/AgentCenter.swift`, `Sources/Perch/Services/AgentLink.swift`, `Sources/Perch/Services/AgentModel.swift`, `Sources/Perch/Services/AgentIntegrations.swift`, `Sources/Perch/Services/AgentLog.swift` (new), `Sources/Perch/Views/AgentViews.swift`, `Sources/Perch/Views/AgentsSettings.swift`, `Tests/PerchTests/AgentAllowTests.swift` (new), `Tests/PerchTests/AgentTests.swift` (only if an existing assertion must follow REQ-8; none is expected) |

Neither task touches `NotchController.swift`, `CHANGELOG.md`, or anything in Add-ons, Settings, Onboarding, Preferences, ExpandedView, ActivityViews or scripts. T-80 order: seam commit + AC-6 golden first, then the fix.
