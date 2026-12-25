# W-10 Menu bar blocked: design

## Approach
One pure rule decides click-through for every Perch window (main island and lock-screen copy); the controller only
applies it. It is re-run on mouse moves (as now) and also whenever a hit region changes or the lock state changes.
The lock window is never left taking clicks unless the Mac is really locked, checked against CGSession on the
existing wake / screen / session / unlock signals and the existing quiet-watch tick. Hover reach (Near/Wide) is
clipped so it never extends into the menu-bar strip beside the notch (decision 1). Settings are read, never written.
Window resizing to the island shape was considered and rejected: the 420 pt window exists so SwiftUI can animate
without resizing (NotchWindow.reposition); resizing per state change risks jitter and is a redesign. The flag flip
plus recompute-on-region-change closes the gap instead.

## Geometry (window-local, AppKit bottom-left origin; window = screen width x 420, top edge = screen top)
- H = 420 (window height). barHeight = state.notchSize.height (safeAreaInsets.top on a notched screen, 32 on a
  pill screen; already computed in NotchGeometry). Menu-bar strip = { y >= H - barHeight }.
- notchSpan = [midX - notch.width/2, midX + notch.width/2], midX = window width / 2.
- hit = host.interactiveFrame (island shape + 4 pt padding, unchanged).
- Hover zone for margin m (0 / 18 / 40 from prefs.hoverReach.margin, unchanged):
  `zone = hit  ∪  (grown(hit, m) ∩ { y < H - barHeight })`
  i.e. inside the strip only the island's own hit region counts (for a bare island that is notchSpan + padding);
  the extra reach applies only below the strip. Example (1470 screen, notch 179 x 38): pointer at screen (630, 12)
  -> y_local 408 >= 382, x outside 641.5..828.5 -> not in zone, Glance never opens. Pointer at (735, 50) (just under
  the notch) -> in zone with Near.

## Interfaces (new file Sources/Perch/ClickThrough.swift, pure, no AppKit state)
- `struct ClickThroughInput { kind: .island | .lock; hit: CGRect; steppedAside: Bool; dragCatch: Bool;
   lockShown: Bool; reallyLocked: Bool }`
- `static func shouldIgnore(_ p: CGPoint, _ s: ClickThroughInput) -> Bool`
  - island: `dragCatch ? false : (steppedAside || !hit.contains(p))` (dragCatch = fileDragActive && isNear; no
    click can land mid-drag, and it ends on mouse-up).
  - lock: `!(lockShown && reallyLocked)`. While really locked the lock window keeps today's behaviour (only the lock
    screen is beneath it, appearance out of scope); in every other case it is click-through regardless of point.
- `static func hoverZone(hit:notchWidth:barHeight:windowSize:margin:) -> CGRect-set` (return a small
  `[CGRect]` or a `contains` closure) implementing the formula above.
- `enum SessionLock { static func isLocked(_ read: () -> [String: Any]? = { CGSessionCopyCurrentDictionary() as? ... }) -> Bool }`
  locked = `CGSSessionScreenIsLocked == true || kCGSessionOnConsoleKey == false`; nil dictionary -> not locked
  (fail open = click-through). Injectable reader for tests.

## Files to change
- Sources/Perch/ClickThrough.swift (new): the three pure pieces above. REQ-2, REQ-3.
- Sources/Perch/NotchController.swift:
  - updateClickThrough (~1446): build input per island and per island.lock; set both windows' ignoresMouseEvents
    from shouldIgnore (write only on change, as now). REQ-2.
  - makeIsland (~127): onSizeChange -> updateHitRegion then updateClickThrough(); lock's region change likewise;
    line 168 shows the lock only if SessionLock.isLocked(). REQ-2.
  - trackNearHover (~1480), state.pointerInside (~152), Island.nearZone (~2557): use ClickThrough.hoverZone; fix the
    stale comment at ~1477. REQ-3.
  - observeSystem (~841): new `reconcileLock()` = `isScreenLocked = SessionLock.isLocked()`; if not locked, every
    island: screenLocked=false, lock.show(false); then updateClickThrough(). Called on screenIsUnlocked, didWake,
    NSWorkspace.sessionDidBecomeActive/ResignActive, after rebuildForScreenChange, and from applyQuiet (existing
    quiet-watch tick) only when isScreenLocked or any lock is shown (no new timer). REQ-2.
  - installFileDragMonitor (~1385): also a local .leftMouseUp monitor calling fileDragEnded, so a drop on Perch's own
    window cannot leave fileDragActive stuck. REQ-2.
  - DEBUG test channel: `clickprobe` command and snapshot fields `lockShown`, `lockIgnoresMouse`, `lockHitRegion`
    (see Test plan). REQ-4.
- Sources/Perch/Services/LockScreenIsland.swift: `show` no longer sets ignoresMouseEvents itself (controller owns
  it; show(false) still forces true as a safety); expose `isShown`; region-change callback `onRegionChange`. REQ-2.
- Tests/PerchTests/ClickThroughTests.swift (new). REQ-4.
- No change to Preferences, Appearance.HoverReach values, or any defaults key. REQ-5.

## Edge cases and risks
- Missed unlock signal: covered by reconcile on wake/session/screen and the quiet tick (bound: 3 s). CGSession keys
  are documented-ish but stable since 10.x; nil -> unlocked (fail toward click-through, never toward blocking).
- Fast user switch: session resign -> isLocked true via onConsole=false; becomeActive reconciles.
- Pill (non-notched) screens and extra displays: barHeight 32 and notchSpan from the 190 pt pill; per-island values.
- Menu bar auto-hidden / full-screen apps: strip rule still uses barHeight; harmless (only limits hover reach).
- A nearOpened Glance is kept open by hoverZone of the Glance's hit; within the strip that equals its own shape, so
  moving sideways along the menu bar off the Glance folds it after hoverGrace (intended).
- Calling updateClickThrough from onSizeChange during animations: cheap (rect math), but trackNearHover may run
  more often; it is idempotent (nearWork guard).
- Risk: CGSessionCopyCurrentDictionary cost; only called on the listed events, never per mouse move.
- Not proven which path hit the user (finding "Open"); the fix covers both. Manual recheck on the user's Mac.

## Test plan
- AC-1: done (finding.md).
- AC-2, AC-5 unit (ClickThroughTests): fixture screen 1470 x 956, window 1470 x 420, notch 179 x 38. Points in screen
  top-left coords converted to local: menu items (560,12), (600,12), (900,12), (1200,12); traffic light (70,45);
  inside island (735,12). States: collapsed (hit 187x46 centred), peek/Glance (370x46), expanded (640x220), notice
  (alert width 640), lock shown+locked, lock shown+unlocked (stale), lock hidden, during drag (dragCatch true near),
  after drag (dragCatch false), stepped aside. Expect ignore=true for every point outside hit, false only inside hit
  (lock: true unless shown && locked).
- AC-4 unit: hoverZone with margin 18 and 40: (560..640, 12) and (830..920, 12) not in zone; (735,12) in; (735, 50)
  and (630, 50) in zone (below strip within margin); non-notched pill fixture same checks.
- AC-3 unit: SessionLock.isLocked with injected dictionaries (locked, unlocked, off console, nil).
- AC-3/AC-5 test channel (DEBUG): `clickprobe` runs, for each island state the channel can set (collapsed, peek,
  open, `dragnear`, transient alert, `lockpreview:1/0`), updateClickThrough(at:) for the point list and returns
  {point, shouldIgnore, window.ignoresMouseEvents} for main and lock windows in state.json; pass = all outside-shape
  points report true for both windows. Plus: `lockpreview:1`, then post a fake wake/session-active and confirm
  lockIgnoresMouse=true when SessionLock says unlocked.
- AC-6: `defaults export` before/after the build and test run; diff empty.
- Manual: user's prefs (near, 0.044 s, swell, 242): sweep pointer along the menu bar beside the notch in VS Code, menus
  open and island does not; click VS Code traffic lights after lock/unlock and sleep/wake.

## Parallel slices
- Slice A (pure + tests): Sources/Perch/ClickThrough.swift, Tests/PerchTests/ClickThroughTests.swift.
- Slice B (wiring): Sources/Perch/NotchController.swift, Sources/Perch/Services/LockScreenIsland.swift (starts
  against the interface above; merge after A). Single developer is fine; A first is ~1 hour.
