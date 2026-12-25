# W-10 Menu bar blocked: review (T-134)

Reviewed: scratchpad/w10/fix against main ae89214 (`diff -ru`, excluding .build, Perch.app). Read spec, decisions,
finding, design, qa-report.
Checks run on the fix copy: `swift build` ok; full `swift test` twice, 546 tests in 78 suites passed both runs;
`--filter ClickThroughTests` 8 of 8 XCTests passed.

Verdict: **no blockers**. 3 should-fix, 4 nits.

## Traceability

| REQ | Files / hunks |
|---|---|
| REQ-1 | finding.md (T-130, written before the fix). No code. |
| REQ-2 | ClickThrough.swift `shouldIgnore`, `SessionLock`; NotchController: `updateClickThrough` covers main and lock windows, `clickThroughInput`, `reconcileLock` (+ calls from didWake, session become/resign active, `rebuildForScreenChange`, `applyQuiet`), lock/unlock observers call `updateClickThrough`, `onSizeChange` re-runs click-through, lock built shown only if `SessionLock.isLocked()`, local `.leftMouseUp` drag monitor; LockScreenIsland: `show` no longer sets ignores=false, `isShown`, `onRegionChange`. |
| REQ-3 | ClickThrough.swift `hoverZone`; Island.nearZone returns `HoverZone` (used by trackNearHover and pointerInside); comment fix above trackNearHover. |
| REQ-4 | Tests/PerchTests/ClickThroughTests.swift (8 tests); DEBUG-only `clickprobe`, `fakewake`, `lockpreview` re-run, snapshot fields `lockShown`/`lockIgnoresMouse`/`lockHitRegion`/`clickprobe` (all inside the `#if DEBUG` block, lines 1847-2550). |
| REQ-5 | No writes to Preferences or defaults anywhere in the diff (checked). Prefs only read (`hoverReach.margin`, `expandOnHover`, `hoverDelay`, `showOnLockScreen`). |

Every hunk maps to a REQ; no scope creep. Every REQ has code or evidence.

## Checks asked for
- shouldIgnore: island ignores unless (dragCatch) or (not stepped aside and point in hit). Lock ignores unless shown AND sessionLocked. Correct.
- SessionLock fail-safe: nil dictionary, missing keys -> not locked -> click-through. Correct direction.
- All windows: main NotchWindow and lock window both written in updateClickThrough on every pass; show(false) forces ignore=true. No other Perch window sits over the menu bar.
- No path leaves a window taking clicks outside the island while unlocked, except the drag case (should-fix 2, self-healing).
- reconcileLock triggers: wake, session active/resign, screen-change rebuild, quiet tick (only when locked or a copy shown). See should-fix 1 for the tick.
- No new timers or polling in release; the only new asyncAfter is in the DEBUG clickprobe. CGSession read only on events.
- Really-locked: screenIsLocked sets sessionLocked=true and runs updateClickThrough, so the lock window takes clicks everywhere (as before), its controls stay clickable.

## Findings

### Should-fix
1. NotchController.swift:197 (applyQuiet) and Services/QuietWatch.swift:27-30. The "quiet-watch tick" backstop only fires when `prefs.quietWhileSharing` is on (the timer returns early otherwise). With that setting off, a missed unlock signal is caught only by app switch / Space change / wake / session / screen change, not within 3 s as design and QA state. Scenario: user turned off "quiet while sharing", unlock signal missed, lock copy stays shown with sessionLocked still true -> top 420 pt blocked until the user Cmd-Tabs (a click on another app's title bar is itself swallowed, so it does not trigger app activation). Fix: in QuietWatch's existing timer, call a separate `onTick` (or reconcile) before the `quietWhileSharing` guard; no new timer. Default is on, so most users are covered.
2. NotchController.swift:1515 (`clickThroughInput`, dragCatch). dragCatch = `fileDragActive && fileDragNear` ignores the point, so while it is true the main window takes clicks across its whole 1470 x 420 area, and unlike before, the mouse-move path now keeps it that way instead of resetting it to the island shape. If a drag's mouse-up is missed by both monitors (a drop handled by the drag server may not deliver leftMouseUp to Perch's local monitor; verified by reading only) and the drop did not land on the island (which clears fileDragNear), the first next click anywhere in the top 420 pt is swallowed. Self-heals on that click. Fix: dragCatch also requires the current point be near (`isNear(screenPoint, island)`), so the full-width window only takes the drop near the island.
3. Lock-state key names unverified on a real lock (ClickThrough.swift:63-64). On this Mac unlocked, CGSession has `kCGSSessionOnConsoleKey` and no `CGSSessionScreenIsLocked`. If this macOS no longer sets `CGSSessionScreenIsLocked` while locked, the quiet tick during a real lock would hide the lock-screen island within ~3 s. Direction is safe (click-through, not blocking) but it would break the lock-screen feature. Fix: user does one real lock/unlock with the DEBUG build and snapshots `lockShown` before ship.

### Nits
4. ClickThrough.swift:46 `hoverZone(notchWidth:)` is unused (`_ = notchWidth`). Remove the parameter (and the call-site argument at NotchController ~2679, tests) or use it to clip the strip part of the zone to notchSpan. Harmless.
5. The hit region's 4 pt padding puts 4 pt of the menu bar either side of the notch inside the island (and the hover zone). macOS keeps menu items clear of the notch by more than that, so no item is reachable there. Acceptable; no change needed.
6. Open Glance still covers menu items while open (developer open point). Decision 1 covers only what opens it. With the user's 44 ms delay, sweeping the pointer across the notch can open the Glance (370 pt, x 550-920), and continuing sideways along the strip stays inside the Glance's hit region, so items under it are covered until the pointer leaves and hoverGrace runs. This is the accepted consequence of decision 1, but AC-4 says "across the menu bar"; worth one line to the user. Optional fix: for a nearOpened/hover-opened Glance, count only notchSpan inside the strip when deciding to keep it open.
7. NotchController.swift reconcileLock clears `screenLocked` but not `state.moment` as the unlock observer does; a lock moment left over from a missed unlock could linger. Cosmetic.

## Not verified here (same as QA)
Real lock/unlock, real sleep/wake, real file drag, live hover below the strip.

---

# Re-review T-139 (fixes from T-135 and T-137)

Reviewed scratchpad/w10/fix again against main: ClickThrough.swift, Services/QuietWatch.swift, NotchController.swift,
Views/NotchRootView.swift, Tests/PerchTests/ClickThroughTests.swift. `swift build` worked. Full `swift test` ran twice:
546 tests in 78 suites passed and 37 XCTests passed both times. Read the T-138 section of qa-report.md.

Verdict: **no blockers**. 1 should-fix (new), 3 nits.

## Earlier items
| Item | Fix | Status |
|---|---|---|
| S1 safety net needs quietWhileSharing | `QuietWatch.onTick` runs before the sharing guard and calls reconcileLock when `needsLockReconcile` | Fixed. Same timer, no new one. |
| S2 drag catch takes the whole window | `pointerNearIsland` (isNear at the current point) is required alongside dragCatch | Fixed. A nil mouse defaults to true, but the only caller passes the point. |
| S3 lock key unverified on a real lock | none | Still open. Needs one real lock/unlock. The per-tick reconcile now runs whatever the sharing setting, so a wrong key would hide the lock-screen island within about 3 s for every user. |
| N4 unused notchWidth | Parameter removed | Fixed. |
| N6 open Glance covers menus | stripKeepsGlance, pointerCountsInside, hoverOpened and stripArmed, onHover guard | Fixed for the bare island. See R1. |
| N7 moment not cleared | `state.moment = nil` in reconcileLock | Fixed. |

Traceability: every new hunk traces to REQ-2 (onTick, pointerNearIsland, moment) or REQ-3 (strip rule, hoverOpened/stripArmed, onHover guard), or to REQ-4 (tests). No scope creep.

## Checks asked for
- **Energy:** onTick runs on the existing 3 s timer, which already fired with the sharing setting off and just returned early. The check is two bool reads per tick. CGSession is read only while a lock is believed or shown. No new wakeups.
- **onHover change for a peek not opened by hover** (NotchRootView.swift:157): for such a peek, pointerInside equals interactiveFrame or the near zone, so cancelCollapse still runs. If the hit region lags during an animation, the scheduled collapse re-checks pointerInside when it fires and reschedules. No regression for click-opened, keyboard-opened or expanded islands; `mode != .peek` always cancels as before.
- **Click-opened peek:** hoverOpened stays false, so the strip rule does not apply (QA case e).
- **Expanded and pinned:** trackNearHover clears hoverOpened and stripArmed when mode != .peek. Expanded is unaffected.

## Findings

### Should-fix
R1. A hover-opened Glance from a wide collapsed island folds while the pointer rests on the island's own wing (NotchController.swift trackNearHover ~1575-1582, ClickThrough.stripKeepsGlance:55-58).
- **Problem:** stripKeepsGlance keeps the Glance in the strip only within `notch.width / 2` of the centre. When music or a live activity is showing, the collapsed island's wings are wider than the notch, sit in the strip, and open the Glance through onHover.
- **Scenario:** music is playing and the user rests the pointer on the album-art wing (about 40 pt beside the notch, y 12). The Glance opens and hoverOpened is set. On the next mouse move, `leaving` is true, so a collapse is scheduled. pointerInside returns false because of the strip rule, and the Glance folds after hoverGrace (0.2 s) while the pointer hasn't left the island. That is a visible open-then-shut flicker on the most common non-bare state.
- **Rule conflict:** decision 1 lets the island itself open by hover, and the wing is the island. QA T-138 tested only the bare island.
- **Fix:** when hover opens a Glance, record the collapsed island's hit span, and have stripKeepsGlance keep the Glance within that span (notch width at least). Add a unit test with a 300 pt collapsed hit.

### Nits
R2. hoverOpened can stay true across an open that is not a hover (NotchController.swift:1148-1150, 1550). The flag is only ever set to true in gesture(). It is cleared only by trackNearHover, which runs on mouse moves or ticks and only when mode != .peek. If a hover Glance folds and a shortcut or other trigger reopens a peek before the pointer moves, the stale flag applies the strip rule to that peek. The only effect is an earlier fold when the pointer is beside the notch. Fix: in gesture(), set `hoverOpened = (kind == .hover && wasCollapsed && mode == .peek)` for every gesture, or clear it when mode becomes collapsed.

R3. The strip collapse uses hoverGrace even on pages that normally linger (Shelf, Controls). scheduleCollapse replaces any longer linger time. That is probably intended for the menu-bar rule; noted only.

R4. Tests: pointerCountsInside, stripKeepsGlance, the drag check and needsLockReconcile are unit-tested. Nothing covers the hoverOpened flag lifecycle, which lives in the controller. That is acceptable given QA's live run.

## Still not verified
A real lock/unlock (S3), real sleep/wake, a real file drag, a real click-opened Glance, and hover on a wide (music) island (R1).

---

# Re-review T-142 (T-140 fixes for R1 and R2)

`swift build` worked. Full `swift test` ran twice: 546 tests in 78 suites and 39 XCTests passed both times.
Read the T-141 section of qa-report.md.

Verdict: **no blockers**, nothing to fix before ship. 1 nit.

- **R1 resolved.** gesture() records `hoverSpan` from the collapsed island's interactiveFrame just before perform(). It is in window-local coordinates, the same as the pointer. stripKeepsGlance keeps the Glance over the notch or over that span, so the wings keep a hover-opened Glance and moving past the wing's outer edge still folds it. QA T-141 (1) and (2) confirm this live with fake music wings. A bare island's span is the notch plus 4 pt, which matches the earlier behaviour.
- **R2 resolved for the gesture path.** gesture() now clears the flags on any gesture that starts from collapsed or ends outside peek. `glanceOpenedByHover` is the single rule and has a unit test. Mode changes outside peek also clear the flags on the next pointer move (trackNearHover). Peek to peek keeps them, which is correct.
- **Traceability:** every change traces to REQ-3 (hoverSpan, span parameter, glanceOpenedByHover, clearHoverOpen) or REQ-4 (tests). Nothing untraced. No settings writes, no new timers.

## Nit
T1. A small stale window remains (NotchController.swift:1558). If a hover Glance folds by timer and a shortcut that doesn't go through gesture() reopens a peek before the pointer moves, the old flags and span still apply. The only effect is an earlier fold if the pointer is in the menu bar beside the span. Optional fix: call `clearHoverOpen()` where the collapse lands (IslandState mode set to collapsed), or in perform() for non-hover sources.

## Still not verified (QA)
The right wing, real music, a real shortcut-opened peek, a real pointer, and S3 (real lock/unlock).
