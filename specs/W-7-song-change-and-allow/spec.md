# W-7 Song change and Allow fixes

## Summary
Two bugs reported by the user. (1) On a song change the cover shows two thumbnails during the animation; the user has seen it only with YouTube Music in the Brave browser, and wants the same single next/previous-song animation that normal music apps already have. (2) In AI Agents, Allow does nothing for Claude Code running inside VS Code. The user's decisions: the existing animation stays as it is for normal apps and the fix makes browser sources (any browser, not only Brave) produce that same single animation; and when Perch cannot actually answer a permission request, the card does not show a dead Allow, it says "Waiting for your OK in <app>" and its button takes you there.

## For you, in plain words
- What we ask: OK us to make the song change look the same in a browser as in Music or Spotify, and to replace the Allow button that does nothing with a clear "Waiting for your OK in VS Code" and a button that takes you there.
- Why it matters: both are things you see and press every day, and right now one looks glitchy and the other seems broken.
- If you say yes: we build the fixes, test them with pretend songs and pretend agents (never your real music or agents), then ask you to try it by hand in Brave with YouTube Music and in Claude Code in VS Code.
- If you say no: nothing is built; the team revises this plan based on your answers.
- Our recommendation: yes, it follows your answers exactly and we never show a button that cannot work.

## Problem / goal
Users playing music in a browser (seen in Brave with YouTube Music) see old and new covers together on a track change. Normal music apps already show one consistent next/previous animation. Users running Claude Code inside VS Code press Allow on the island and the agent keeps waiting. Goal: browser song changes use the same single animation as other apps, and Allow is shown only when it truly works; otherwise the card sends you to the app where you answer.

## Likely cause (notes for the architect; not requirements)
Song change:
- `TrackArtwork` (Sources/Perch/Views/ActivityViews.swift) swaps by changing a view `.id`, so the old cover slides away (SlideAway) while the new one swings in (SwingIn) at the same time. With a spring of damping 0.52 both are visible together; this alone can read as "two thumbnails".
- `MediaController` (Sources/Perch/Services/MediaController.swift) commits a track by `artworkKey`, which is built from app+album+title. A browser reports title, then artist/album, then cover at different moments, so `artworkID` can change twice within the settle window (or a second time after a commit), causing a second swap while the first is still animating (old, middle and new covers at once).
- The late-cover path: if the placeholder is committed after the 3 s browser wait and the real cover arrives afterwards, or the old cover is re-sent (`leftCover` fingerprint match), the covers may swap again.
- Several `TrackArtwork` instances can be on screen at once (compact island, Now Playing tile, expanded view), each running its own animation; `ExpandedView` also draws `media.lastArtwork` separately.
Allow:
- Allow calls `AgentCenter.answer` which replies with a `PermissionRequest` decision (`AgentHookConfig.decision`, Sources/Perch/Services/AgentModel.swift). It only works if that agent's hook is installed and the agent honours that exact reply format. Hooks exist only for Claude Code and Codex (`AgentHookConfig.events`); other agents (chat apps, scripts via `perch notify`) are watched but have no way to receive an answer.
- `AgentCenter.apply` drops and releases (replies nothing) any waiting request when a `.started`, `.resumed`, `.finished`, `.failed` or `.ended` event arrives for the same session. A tool-finished event (PostToolUse) from a parallel tool or a late event can cancel the request just before or after the click, so the agent falls back to its own prompt.
- The hook gives up after 585 s and the connection closing marks the request as withdrawn; a closed connection makes Allow a silent no-op (`answer` returns if the request is gone) with no message to the user.
- The card shows Allow for any approval card whose request still exists, even if the hook is stale (older Perch install, hooks not installed, installed settings pointing to a moved app).

Confirmed by reading the code (Mode C, 2026-12-24) for Claude Code in VS Code:
- Perch can tell the session is in VS Code: the hook sends its process ancestors and `AgentCenter.host(among:)` takes the nearest regular app, so `hostBundle` is VS Code's bundle id. It cannot tell the VS Code extension from Claude Code run in VS Code's terminal (both end at the same app); no spec rule depends on that difference.
- The permission hook is the same for both, but whether the VS Code extension waits for and honours the hook's answer is not provable from the code. Hence the user-approved rule below: Allow is offered only when Perch can really answer; otherwise the card says where to go and its button takes you there.
- `AgentCenter.receive` already skips Allow (shows a "question" card) when the host app is in front or "Allow and Deny from the notch" is off, and `cameToFront` releases any request when the host app is activated. In VS Code the editor is usually in front or comes to front, so the request is handed back; the architect must confirm in a reproduction which of these hits.
The architect confirms with a reproduction before the fix.


## Scope
- Cover art change on track change when the source is a browser (reproduced with Brave + YouTube Music; applies to every browser Perch lists as a media source), in every place the cover is shown.
- Allow and Deny on agent permission cards and the agents panel.
- The "Waiting for your OK in <app>" card with a button that brings that app to the front.
- A fake-feed way for tests to drive now-playing and agent requests.

## Out of scope
- Changing the song-change animation for normal music apps (Music, Spotify, etc.): it stays exactly as it is.
- Redesigning the cover animation style or the Settings choices for it.
- Pressing an agent's own Allow button for the user (needs extra Mac permission; user declined).
- Adding permission hooks to agents that do not offer them.
- Changing which apps count as music or video.
- Any change to the user's real media playback.

## Requirements
- REQ-1: For a browser source, a song change plays the same single next/previous-song animation that normal music apps play, exactly once per change, and after it settles the cover area shows exactly one cover.
- REQ-2: A browser track change reported in several steps (title first, then artist or album, then cover) produces one animation, not one per step.
- REQ-3: When the new song's cover arrives late (after the title) or never arrives, the island animates once; a late cover is shown without a second animation, and a missing cover shows the placeholder once and does not animate again.
- REQ-4: When a browser re-sends the previous song's cover during a change, the island does not animate the old cover back in; there is at most one animation for the change.
- REQ-5: Every place that shows the cover at the same time (compact island, open Now Playing tile, expanded view) shows one cover and one animation for one song change.
- REQ-6: For a source that is not a browser, song-change behaviour and animation are unchanged from today.
- REQ-7: Pressing Allow on a request Perch can really answer (its hook connection is alive) lets that agent continue without its own prompt and the card closes; Deny refuses it and the card closes.
- REQ-8: A waiting request is not cancelled by unrelated activity from the same session (another tool finishing); it stays waiting until answered, answered in the agent, or the session ends.
- REQ-9: When Perch cannot answer a request (no live hook connection, the request was already answered or expired, Allow from the notch is off, the agent has no hook, or it is a Claude Code session in VS Code that Perch cannot answer), the card shows no Allow or Deny; it says "Waiting for your OK in <app>" and its button brings that app (VS Code, the terminal, or the agent's window) to the front and closes the card.
- REQ-10: If Allow was shown and the connection is found closed when it is pressed, nothing is sent and the card changes to the "Waiting for your OK in <app>" form of REQ-9 instead of doing nothing.
- REQ-11: Claude Code or Codex hooks missing or out of date: AI Agents settings says so and offers to reinstall.

## Acceptance criteria
- AC-1 (REQ-1, REQ-5): Given a fake now-playing feed from a browser bundle (Brave, Chrome, Safari in turn) showing song A, When song B arrives with its cover, Then a test counting transitions reports exactly one, the same transition kind a Music-app change reports, and one cover is visible after settling, for the compact island and the expanded view. Manual: Brave + YouTube Music, skip to the next song and back; one animation each time.
- AC-2 (REQ-2): Given the fake browser feed, When it sends new title, 300 ms later new artist and album, 800 ms later the cover, Then exactly one change of `artworkKey` is published and one cover commit is logged.
- AC-3 (REQ-3): Given the fake browser feed, When the cover arrives 2 s after the title, Then one animation runs and the real cover appears with no second one. When the cover never arrives, Then the placeholder appears once and no further animation occurs for 10 s.
- AC-4 (REQ-4): Given the fake browser feed, When the previous cover is re-sent before the new one, Then no animation to the old cover occurs and the final cover is the new one with a single animation.
- AC-5 (REQ-5): Given the compact island and an open Now Playing tile both showing, When one song change is fed, Then each shows one transition with the same key.
- AC-6 (REQ-6): Given a fake feed from Music and from Spotify, When a song changes, Then the published changes and transition kind equal those recorded before this work (a stored expectation).
- AC-7 (REQ-7): Given a fake Claude Code and a fake Codex request with a stub live connection (no real agent), When Allow is chosen, Then the stub receives the allow reply in that tool's format (Deny the deny reply), the request leaves the list and the card closes.
- AC-8 (REQ-8): Given a waiting fake request, When resumed, finished or tool-complete events for another tool in the same session arrive, Then the request stays and Allow still answers it; When the session ends, Then it is released unanswered and the card shows the REQ-9 form.
- AC-9 (REQ-9): Given a fake request injected as Claude Code in VS Code (host bundle com.microsoft.VSCode, no live answerable connection), and separately for a chat app and a script, When the card is shown, Then it has no Allow or Deny, reads "Waiting for your OK in Visual Studio Code" (the app's name for the others), and its button calls the bring-to-front action for that host (a stub records it) and closes the card.
- AC-10 (REQ-10): Given a request whose stub connection reports closed, When Allow is pressed, Then nothing is sent and the card shows the REQ-9 form.
- AC-11 (REQ-11): Given a temporary settings file lacking Perch's permission hook (never the user's real file), When the AI Agents page is shown, Then it says "needs reinstall" with a reinstall button; after reinstall into the test file it says working.

## Non-functional
- Performance and energy: no extra timers or polling; the island redraws no more often than today (re-run scripts/energy-check.sh for idle and song-change states).
- Accessibility: Allow and Deny keep labels and keyboard use (Return allows); the "Waiting for your OK in <app>" text and its button are read by VoiceOver.
- Security: the answer socket stays limited to the same user; the test channel exists only in DEBUG or test builds; tests never write to the real Claude or Codex settings.
- Compatibility: Brave, Chrome, Safari, Arc and the other listed browsers; Music and Spotify unchanged; Claude Code and Codex hook formats as supported.
- Test safety: tests never play, pause, skip or read the user's real media and never contact real agents or the real VS Code.

## Open questions
All earlier questions are answered (see decisions.md). One follow-up:
1. Your earlier answer asked that the old cover fully leaves before the new one comes in, and a later one asked for the same animation normal apps have. If the normal-app animation shows both covers for a moment, which wins?
   Options: (a) Browsers copy the normal-app animation exactly (consistency); (b) Change the animation everywhere so the old cover leaves first
   Recommended: (a). It is your latest, explicit wish and changes nothing for normal apps.
   Why it matters: (b) changes how every song change looks, in every app.
   If (a): browsers match Music and Spotify exactly.
   If (b): all song changes get the old-leaves-first look.

## Changelog
- 2026-12-24: Revised with the user's answers. Song fix limited to browser sources, same animation as normal apps (new REQ-6 keeps normal apps unchanged). Allow: where Perch cannot answer, card says "Waiting for your OK in <app>" and its button goes there; no automatic pressing of the agent's button. Claude Code in VS Code is the reproduced failing case. Requirements renumbered (now REQ-1 to REQ-11, AC-1 to AC-11).
