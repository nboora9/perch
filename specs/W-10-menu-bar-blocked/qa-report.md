# W-10 QA report (T-133)

Tested copy: scratchpad/w10/fix (main ae89214 + T-132 change; main repo untouched). Hands-on in the DEBUG build at scratchpad/handson/app with the user's real prefs (backup: handson/prefs-backup20.plist).

| AC | REQs | Result | Evidence |
|---|---|---|---|
| AC-1 | REQ-1 | pass | finding.md names three causes with captured evidence (near-hover Glance covers x550-920 at 11 pt; lock window left taking clicks). Written before the fix (T-130 done before T-132). Cause 2 as "what hit the user" stays unproven, as the finding itself says. |
| AC-2 | REQ-2 | pass (lock-screen path NOT RUN) | `clickprobe` in the DEBUG build, 36 probes (6 states x 6 points: menu items left/right of the notch, far-right menu, traffic lights, notch): 36/36 pass. Every point outside the hit region gives main window ignore=true and lock window ignore=true. Real clicks via the test channel on a TextEdit title bar (opened by me): collapsed 6/6 points reach TextEdit (x 350-880, y 48-55); lock-screen copy shown while not really locked 2/2 reach TextEdit (the third point was on the notch, correctly taken by the island). Unit tests in ClickThroughTests cover each state. |
| AC-3 | REQ-2 | pass (real file drag NOT RUN) | Lock copy shown without a real lock: lockIgnoresMouse=true, and the quiet tick re-checks CGSession and hid the preview within about 4 s (observed lockShown True then False). After forced drag-near then `dragend`, the title-bar clicks reach TextEdit. dragCatch needs fileDragActive AND fileDragNear, so a stuck fileDragNear alone does not open the window (seen: I left fileDragNear on by mistake; the island showed the drop tile, which is its shape, not a leak). A real Finder file drag and drop was not run (no safe drop target; a drop on Perch would add to the user's real shelf, a drop on the desktop would move my test folder). The new local leftMouseUp monitor was verified by reading only. Sleep/wake and screen change: reconcileLock is called from didWake, session active/resign and rebuildForScreenChange (read in code, `fakewake` command exists but I did not use it to simulate a real wake). |
| AC-4 | REQ-3 | pass (partly by unit test) | With the user's prefs (hoverReach near, delay 0.044, expandOnHover on), pointer rested 0.9 s at y=12 via `hovertest`: dx -110, +110, -125, -160, +160, -300, +300, -600 all stay collapsed (8 of 8; 12+ runs of the near-notch offsets). Control run on the unfixed build: dx -110 opened the Glance (the bug). On the notch: dx -60 and -30 opened the Glance (3 of 3 runs). dx 0, +30, -80 did not open in the fixed build; the unfixed control was also inconsistent on the notch (dx 0 opened, -60/-30/-80 did not), so I judge synthetic hover on the notch unreliable, not a regression, but it is not proven. Reach below the strip: a click path at y 48 left the island collapsed, so I could not see Glance-from-below live; it is covered by the unit tests only. Not live-verified with a real hand. |
| AC-5 | REQ-4 | pass | `swift test` x3 on the fix copy: 546 tests in 78 suites passed each run (9.7 s, 10.1 s, and a first run with 0 failures). ClickThroughTests has 8 tests (AC2/AC5 every state, inside shape, drag, lock, hover zone x3, SessionLock). Test channel: `clickprobe` writes 36 results to state.json. check-ax-timeouts.sh: ok. |
| AC-6 | REQ-5 | pass | The diff against main has no write to Preferences or any defaults key (read in full). Prefs exported before (prefs-backup20.plist), restored with `defaults import`, re-exported and `plutil` XML diff is identical. Note this compare is after restore, so it proves the restore; the "never written" claim rests on the code diff (and the same result in the previous run, prefs-before19 vs prefs-after19). |

## Code review notes (ClickThrough.swift, NotchController, LockScreenIsland)
- Every Perch window goes through shouldIgnore: main window (island kind) and lock window (lock kind). LockScreenIsland.show no longer sets ignores=false itself; show(false) forces true. NotchWindow starts ignoring (NotchWindow.swift:46). No other Perch window can take clicks there (settings windows are normal windows).
- No path leaves a window taking clicks outside its shape while not really locked: island = !hit.contains unless dragCatch; lock = ignore unless lockShown && sessionLocked.
- reconcileLock runs on wake, session become/resign active, screen-change rebuild, and the existing quiet-watch tick (only when locked or a lock copy is shown). No new timer or poll in release (one added asyncAfter, inside the DEBUG-only clickprobe). CGSession is read only on those events, never per mouse move.
- SessionLock keys: ran CGSessionCopyCurrentDictionary on this Mac (unlocked): it contains `kCGSSessionOnConsoleKey` = 1 and no `CGSSessionScreenIsLocked` key. The code reads exactly those two key names, a missing dictionary counts as not locked, and `as? Bool` on the NSNumber works. Correct for the unlocked case.
- Real lock: NOT RUN (cannot lock this Mac here). By logic: com.apple.screenIsLocked sets sessionLocked=true, shows the copy, calls updateClickThrough, so the lock window takes clicks (shouldIgnore false everywhere), as before the fix, so its own controls work. Residual risk: on the quiet tick during a real lock, reconcileLock trusts CGSessionCopyCurrentDictionary; if it ever reported unlocked while the screen is locked, the copy would be hidden (fail toward click-through). I could not test this and it needs a real lock/unlock by the user.
- Menu bar strip height uses safeAreaInsets.top = 32 on this screen; the macOS menu bar is 33 pt, so a 1 pt row at the bottom of the bar is outside the strip rule. Harmless (the near zone only starts below the island's own hit region).
- By design, an opened Glance (362 wide here, x 550-920) or open island still covers menu items while it is open; it now opens only from the notch, or from alerts and other triggers.
- Settings writes: none.

## Failures
None found. Not verified: real lock/unlock, real sleep/wake, real file drag, hover-below-the-strip live (see rows).

## Test run summary
- swift test x3 (fix copy): 546 tests, 78 suites, all passed each time.
- scripts/check-ax-timeouts.sh: ok.
- Release build: complete; the binary contains none of clickprobe, fakewake, lockpreview, lockIgnoresMouse, bare:1, lockexpand, and no "perch-diagnostics" (test channel absent).
- Debug live: installed app quit, DEBUG copy run, prefs restored and identical, /Applications/Perch.app reopened (running). My TextEdit window closed without saving; the user's TextEdit windows untouched. No media touched.

## Re-check of review fixes S1, S2, N4, N6, N7 (T-136)

Code: work copy `scratchpad/w10/fix` (not a git repo). `swift test`: 546 tests in 78 suites passed. DEBUG build run live with the installed Perch quit; prefs exported before (`handson/prefs-backup22.plist`) and restored after. For the S1 run I wrote `quietWhileSharing=false` (key absent originally), then deleted it again.

| Item | result | evidence |
|---|---|---|
| S1 reconcileLock on every 3 s tick | pass | quietWhileSharing OFF. `lockpreview:1` showed the stale lock copy (lockShown True); next snapshot 2.5 s later: lockShown False, and it stayed False for 7 more samples. Main and lock windows ignoresMouse = True throughout. |
| Full clickprobe sweep (quietWhileSharing OFF) | pass | 36/36 (6 states x 6 points), no failures. |
| Click on another app's title bar beside the notch reaches it | pass | Own throwaway window (qa136win, title bar at y 36-58, x 380-1080). Finder frontmost, real click via the test channel: x 480, 560, 900, 1000, 735 at y 48 all made qa136win frontmost with the island collapsed. Same two points (480, 1000) with the lock copy shown, and with `dragnear` only: reached the window. Window closed after. The user's TextEdit document was not touched (count still 1). |
| S2 drag click-catch only when pointer near island | pass in the probe, real drag NOT RUN | clickprobe state `dragnear` sets fileDragActive + fileDragNear with the pointer far away: all 6 points ignore the click. A pointer near the island while dragging (catch should be on) was covered by unit tests only. No real Finder drag was made. |
| N4 hoverZone notchWidth removed | pass | unit tests compile and pass; hover on the notch still opens the Glance live (see N6 runs). |
| N7 reconcileLock clears moment | pass (by S1 run + unit tests) | lock copy cleared by reconcileLock in the S1 run; the cleared `moment` was not inspected live. |
| N6 hover-opened Glance closes when the pointer slides along the menu bar beside the notch | FAIL | See below. |

### Failure: N6 has no effect live
Reproduction (DEBUG build with hoverReach near, expandOnHover on, hoverDelay 0.044, hoverGrace 0.2; pointer driven inside the app by a QA-only copy of the build that adds a `slidetest` command, since posting hover events from outside the app does not trigger Perch):
1. Rest the pointer at 44 pt below the top, 30 pt left of the notch centre. Glance opens (mode peek, nearOpened true).
2. Move up into the menu-bar strip at the same x, then slide along y=12 to 120 pt left, 150 pt left, 120 pt right of centre (all beyond the notch half width, inside the 362 pt wide Glance).
3. Observed: mode stays `peek` for the whole 1.5 s watched (4 runs: -30 to -120, -100 to -150, 0 to +120, -30 to -30). Expected: it closes after hoverGrace once the pointer is in the strip beside the notch.
Cause (read from code, consistent with the observation): `trackNearHover` calls `state.scheduleCollapse`, but the collapse work item in IslandState.scheduleCollapse (IslandState.swift:545) checks `pointerInside()` and, if true, only reschedules itself. `pointerInside` (NotchController.swift:157) is true whenever the pointer is over the Glance body (`host.interactiveFrame`) or, for a near-opened Glance, in the near zone. In the strip beside the notch the pointer is, by definition, over the Glance body or outside the near zone, so the new collapse never fires. The Glance's `.onHover` (NotchRootView.swift:153) also calls `cancelCollapse()` on re-entry, but the main blocker is `pointerInside`.
Also seen: a Glance opened by resting directly on the notch has nearOpened=false, so N6's rule does not apply to it at all (it stayed open at -150, closed only at -300 where the pointer left the body). On the notch the Glance stays open, as wanted.
The Glance still covers menu items under its 362 pt body while the pointer is over it (the original complaint's area); it closes only when the pointer leaves the body.

### Not run
Real file drag (S2 near-pointer case), real lock/unlock and sleep/wake, N7 `moment` state live, a control run of S1 on the pre-fix build.

### Cleanup
DEBUG copies quit, installed `/Applications/Perch.app` reopened, prefs restored (only difference left in a plist diff: the Shelf item JSON blob re-serialised by the app with the same id/path/owned, key order only). No media touched.

## N6 re-check after T-137 (T-138)

Work copy `scratchpad/w10/fix` unchanged. `swift test`: 546 tests in 78 suites passed. Live run in a QA copy (`scratchpad/w10/fixqa2`, work copy plus a DEBUG-only `slidetest` driver; installed Perch quit during the run and reopened after; prefs backed up to `handson/prefs-backup23.plist`, quietWhileSharing written for the run and deleted again; the only plist difference after restore is the Shelf item blob re-serialised, as before). hoverReach near, hoverGrace 0.2 s. Pointer moves are made inside the app (outside events do not trigger hover).

| Case | result | evidence |
|---|---|---|
| (a) near-opened Glance, slide in the strip to -120, -150, +120 | pass | Glance peek (nearOpened) before; closed (collapsed) by 0.4 s after the pointer reached the strip beside the notch in all three; -150 was already closed at 0.0 s. |
| (b) notch-opened Glance, slide beside the notch | pass (1 clean run) | Synthetic hover on the notch opens the Glance only about 1 time in 5 (known flaky). The one run where it opened (peek, nearOpened false), slide to -150: collapsed at 0.0 s and stayed. Earlier build kept it open. |
| (c) pointer kept over the notch in the strip | pass | Near-opened, moved up to the strip over the notch (dx -30), held 1.5 s: still peek. Notch-opened at dx -40, y 12: peek held through 1.5 s. |
| (d) below the strip over the Glance body | pass | Rested at 44 pt down, dx -100: peek at 0.9 s and at +1 s more. It closed only once I then moved up into the strip beside the notch (expected). A longer rest below the strip was not run. |
| (e) click-opened Glance (mode set directly, hoverOpened false), pointer in the strip at -120 then -150 | pass | Stayed peek at 0.0, 0.4, 0.8 and 1.5 s. Simulated by setting the mode, not a real click. |
| clickprobe sweep | pass | 36/36. |
| S1 stale-lock clear (quietWhileSharing OFF) | pass | lockpreview:1 shown, next sample 2.5 s later: lockShown False, stayed False; windows ignore clicks throughout. |

Not run: real hand pointer, a real click to open the Glance, the throwaway-window title-bar click (click-through logic unchanged since the last run), real drag/lock/wake.

## R1 / R2 re-check (T-141)

Work copy `scratchpad/w10/fix` unchanged. `swift test`: 546 tests in 78 suites passed. Live run in a QA copy (`scratchpad/w10/fixqa3`: work copy plus DEBUG-only `slidetest` and `fakemusic:1/0`, which only set the made-up now-playing state in the model; nothing sent to any player, no real media touched). Prefs backed up to `handson/prefs-backup24.plist`, restored after (quietWhileSharing written for the run, deleted again; remaining plist diff is the Shelf blob re-serialised); installed Perch reopened. Wide island: hit region 290 pt (x 590-880) with fake music wings.

| Check | result | evidence |
|---|---|---|
| (1) wide island, hover a wing, slide along the strip staying on the wing | pass | Glance opened by hover on the left wing (dx -100, peek), slide to -140: still peek at 0.0, 0.15, 0.4, 0.8 and 1.5 s. Two more runs opened during the slide and also stayed peek 1.5 s. |
| (2) slide past the wing's outer edge | pass | Opened at dx -120 (peek), slide to -200: collapsed at the first sample after the slide and stayed collapsed to 1.5 s. Left wing only; right wing not run. |
| (3) bare island, cases a and c from T-138 | pass | near-opened, slide to -120 and +120: peek until 0.0 s, collapsed at 0.4 s. Over the notch: peek held 1.5 s. |
| (4) no stale flag: direct peek after a hover-opened peek has closed | pass | After the hover-opened Glance closed, mode set to peek directly with the pointer at -120 then -150 (and +120 then +150) in the strip: stayed peek at 0.0, 0.4 and 1.5 s. Set by the test driver, not by a real shortcut. |
| (5) clickprobe | pass | 36/36 |
| (5) swift test | pass | 546 tests in 78 suites |

Notes: synthetic hover opens the Glance only some of the time (several tries needed). Not run: right wing, real hand pointer, a real shortcut-opened peek, real music playing on the wings.
