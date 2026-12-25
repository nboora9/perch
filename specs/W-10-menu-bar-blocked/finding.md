# W-10 finding (T-130, REQ-1): why Perch blocks the menu bar and title bars

Tested 2026-12-25 on build ae89214 (DEBUG copy, same code as the installed release) with the user's real prefs
(hoverReach=near, hoverDelay=0.044, hoverStyle=swell, glanceWidth=242, expandOnHover=1). No fix written.
Prefs backed up before, re-imported after; installed /Applications/Perch.app reopened and running.

## Short answer
Three separate things, in order of how well they are proven:

1. PROVEN, matches "menu items beside the notch": near-reach hover opens a 370 pt Glance (about 92 pt wider than the
   notch on each side) 11 pt from the notch, in about 44 ms. Items under it are covered and take no clicks.
2. PROVEN as a mechanism, NOT yet proven as what hit the user: any NotchWindow with ignoresMouseEvents=false swallows
   every click in its whole 1470 x 420 area, including transparent parts and the left-hand traffic lights. The
   LockScreenIsland window is such a window while "shown", and nothing resets it except a screenIsUnlocked signal.
3. NOT the cause (the lead's suspicion is disproved on this macOS): the click-through monitors do not go blind once the
   window stops ignoring the mouse. Worst case is a stale flag for at most 3 s (the quiet-watch timer re-runs it).

I could not reproduce a persistent, whole-strip block from normal pointer use of the main island. The only way I
produced one is path 2. Do not tell the user the traffic lights cause is closed until path 2's trigger is confirmed
(see "Open" at the end).

## 1. Near-hover Glance covers the menu bar beside the notch (cause A)
Code: NotchController.trackNearHover (~1484-1515) opens the Glance when the pointer enters nearZone(margin) with
margin 18 (hoverReach .near, Appearance.swift:56), after prefs.hoverDelay (44 ms). Glance size then feeds
updateHitRegion (NotchController ~2563), and updateClickThrough (~1448) sets ignoresMouseEvents=false whenever the
pointer is inside interactiveFrame.

Evidence (probe = test-channel "snapshot", fields from $TMPDIR/perch-diagnostics/state.json):
- 01:22:00 pointer parked at x=630 y=12 (notch island spans x 641.5-828.5): mode=peek, hit=(549.86, 384, 370.28 x 40).
  So the pointer was never on the island; the Glance grew to x 550-920.
- 01:22:30 pointer at x=600 y=12 (inside the grown Glance): ignoresMouse=False. Same at x=560.
- Collapsed baseline: hit=(641.5,384,187x40), ignoresMouse=True.
- Leaving to (300,300): back to collapsed, ignoresMouse=True after 1.2 s.
Effect: a person reaching for a menu item at x 550-640 (VS Code: Terminal / Help area) triggers the Glance on the way
and then clicks Perch. Comment at ~1480 ("the window doesn't take the mouse there, so the menu bar keeps every click")
is only true until the Glance opens; after that the pointer is "inside". Also the flag lags: at 01:22:00 the pointer was
inside the grown hit region but ignoresMouse was still True until the next mouse move or timer tick.
This does not explain the traffic lights at the far left (x < 100).

## 2. A full-width window with ignoresMouseEvents=false blocks everything (mechanism)
Test: TextEdit window at y=60, Safari frontmost, synthetic click on TextEdit's title bar (500,75):
- Control (main island window ignores=true): click reaches TextEdit, it becomes frontmost (front=TextEdit).
- Force main window ignores=false (debug cmd) and click the same point: front stays Safari; Perch local monitor logged
  "LOCAL click win=<NotchWindow>" at 777.247. TextEdit got nothing. HitTestHostingView.hitTest returning nil does NOT
  pass the click on; the window server still gives it to the window. (Transparent pixels do not help.)
- Lock window: `lockpreview:1` (calls LockIsland.show(true), LockScreenIsland.swift:77-82) -> window #2 alpha=1,
  ignores=false, frame (0,536,1470,420), level 27. Same click: front stays Safari, "LOCAL click win=18579". Window
  dump 5 s later: still ignores=false (nothing resets it). Only `lockpreview:0` (show(false)) restored it.
Why nothing resets it: updateClickThrough loops `islands` and touches island.window only; island.lock.window is never
in the loop, and its hit region (updateHitRegion in LockScreenIsland.swift:85) is only consulted by hitTest, which as
shown does not give clicks back.
When it can happen in real use: show(true) runs on com.apple.screenIsLocked (NotchController ~852) and at island
build if state.screenLocked || isScreenLocked (~168); show(false) only on com.apple.screenIsUnlocked (~857). If that
unlock signal is missed (lock/unlock while Perch is busy, fast user switch, sleep/wake race, or a screen-change
rebuild during lock leaving a new lock window shown), the transparent 1470x420 lock window stays up, at level 27
above everything, and blocks the whole top 420 pt "anytime". I did not reproduce a missed unlock on this Mac.
Note the user's installed build log (~/Library/Application Support/Perch/Logs/activity.log) has no lock events, so
the past state cannot be recovered; I quit the installed app before capturing its live state.

## 3. Monitors are not blind (hypothesis disproved)
With a live trace in the debug copy (LOCAL/GLOBAL log lines, trace file kept in the scratchpad w10 folder):
- While ignores=false and the pointer inside the window (even outside the island), GLOBAL and LOCAL mouseMoved both
  fired, e.g. 837.369/837.377/837.384 (GLOBAL, ignores(before)=false) then the flip to true at 837.392. The user's real
  pointer was moving during the test, so these are real hardware events as well as synthetic ones.
- The flag is correct after any move event; the 3 s quiet-watch timer (NotchController ~195-211) calls
  updateClickThrough() regardless, which bounds any stale state to 3 s.
- Other checks, nothing found: HitTestHostingView.interactiveFrame never gets full width (sizes bounded by
  IslandState.baseSize; widest is 640 stacked alert / 460 voice); the Send feedback window and IslandPicture are
  ordinary windows / an offscreen render and add no click-capturing window; buildIslands orders old windows out;
  the file-drag path (~1415) sets ignores=false only near the island and fileDragEnded re-runs updateClickThrough.
  A drop whose mouse-up lands on Perch's own window is not seen by the global leftMouseUp monitor, so fileDragActive can
  stay true (code reading only, not reproduced); that only keeps the island region open, it does not widen it.

## Proposed fix direction (for the design step; not implemented)
- A (REQ-3): the hover Glance must not grow into the menu bar. Either keep hover opening only from the notch/island
  itself (spec open question 1 option a), or make the Glance not take mouse outside the notch-width. Also stop the
  flag lagging: after any size change (updateHitRegion) re-run updateClickThrough.
- B (REQ-2): make the lock window impossible to block. Never leave it with ignoresMouseEvents=false when not
  locked: manage it in the same click-through function (ignore unless locked AND inside its shape), and on every
  wake/screen-change/unlock-poll force show(false) when the real lock state (CGSession/screen-lock check) says
  unlocked. Drive click-through from a single place for all NotchWindows.
- C (belt and braces): since hitTest cannot return a click, shrink the window instead of relying on it: the 420 pt window
  could be sized to the island's shape (resize with the animation) or the click-through switch evaluated on every
  local and global mouse event plus mouseDown (leftMouseDown local: if outside shape, flip and re-post is not possible,
  so prefer resizing). No polling needed; the 3 s timer already exists.
- Tests (REQ-4): unit-test the pure function "point -> should ignore" for each state; test-channel assertion that
  ignoresMouse is True for points in the strip outside the shape in each island state, including lock shown/hidden.

## Open (needs the user or a quick check on their Mac)
- Which exact symptom: only menu items near the notch (matches 1), or also traffic lights far left (only 2 explains
  it)? If the latter, ask whether it began after waking/locking; the next time it happens run the test-channel
  snapshot and a window dump to see if a second Perch window has ignoresMouse=false.
- Debug-only instrumentation used (not in the repo): W10Log, w10m/w10s/w10c/w10force/w10mon/w10w channel commands,
  built only in the scratch copy /private/tmp/claude-501/s/694256421171/scratchpad/w10/repro.
