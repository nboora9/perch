# W-10 Menu bar blocked

## Summary
Perch's island sits at the top of the screen. The user reports that with VS Code in front, they cannot click the Apple menu bar items. Two causes are suspected and neither is confirmed: (A) with open-on-hover set to open almost instantly, moving the pointer into the menu bar beside the notch opens the island, which then takes clicks meant for the menus; (B) a Perch window stays clickable outside the island's visible shape (stuck after a file drag, the transparent window, or a notice card). This work finds and names the real cause first, then fixes it and proves it.

## For you, in plain words
- What we ask: Approve a small plan to find out why Perch blocks the menu bar, then fix it.
- Why it matters: You cannot use VS Code's menus while Perch is running, which makes the app unusable for you.
- If you say yes: The team first reproduces and names the cause with evidence, then fixes it and tests it, with no changes to your settings.
- If you say no: The team revises the spec based on your feedback.
- Our recommendation: Yes, it is a small, urgent fix and the first step is only investigation.

## Problem / goal
Perch must never intercept clicks outside the island's visible shape. The menu bar and other apps' title bars must always work. Hover-to-open must not make the menu bar beside the notch hard to use.

## Scope
- Reproduce and diagnose the blocking on the installed release.
- Ensure click-through outside the island shape in all states.
- Make hover-to-open not interfere with menu bar use.
- Tests for the above.

## Out of scope
- Changing the user's own settings or defaults values.
- Redesigning the island, its animations, or other widgets.
- Lock screen island appearance beyond its click-through behaviour.

## Requirements
- REQ-1: The first task reproduces the blocking and names the cause with evidence (logs, window and click-through state captured while blocked) before any fix is written.
- REQ-2: Outside the island's visible shape, Perch never takes a click: the menu bar and other apps' title bars always receive it. This holds after file drags, notice cards, sleep/wake, screen changes, and with the transparent window present.
- REQ-3: With open-on-hover on, the menu bar beside the notch stays usable: moving the pointer across or into the menu-bar strip does not leave menu items covered or unclickable (exact rule per open question 1).
- REQ-4: A test-channel check and unit tests prove click-through at points inside the menu bar strip in each island state (closed, glance, hover swell, open, notice, during/after file drag, lock screen).
- REQ-5: The user's saved settings (open on hover, reach, delay, style, glance width) are unchanged by the fix and the fix works with those values.

## Acceptance criteria
- AC-1: Given the blocking is reproduced, When the first task is done, Then a written finding names the cause with captured evidence and no fix code precedes it. (REQ-1)
- AC-2: Given any island state, When a click lands at a point outside the island's visible shape (including the menu bar strip), Then it reaches the app underneath. (REQ-2)
- AC-3: Given a file drag, a notice, sleep/wake or a screen change just happened, When the pointer is outside the island shape, Then no Perch window is accepting mouse events. (REQ-2)
- AC-4: Given open-on-hover on with the user's current values, When the pointer moves across the menu bar beside the notch, Then the menu items remain visible and clickable per the chosen rule. (REQ-3)
- AC-5: Given the unit tests and the test channel, When run, Then they pass and cover menu-bar-strip points in each island state. (REQ-4)
- AC-6: Given the user's settings before and after the fix, When compared, Then they are identical. (REQ-5)

## Non-functional
- No added idle CPU or energy cost; click-through updates stay as responsive as now.
- Works on notched and non-notched screens and multiple displays.
- Accessibility: island still reachable by keyboard and VoiceOver as before.
- Security: no new permissions.

## Open questions
1. What should the rule be for hover-to-open near the menu bar?
   Options: (a) The island does not open from hover on the menu-bar strip outside the notch area, only from the notch itself; (b) The island opens only after the pointer rests briefly, and never while it is moving across the strip; (c) Leave opening as is and only fix stuck click-through.
   Recommended: (a). It is simple and guarantees the menu bar is never grabbed beside the notch.
   Why it matters: it decides whether hover opening can ever get in the way of menus.
   If (a): hover opens only at the notch; menus beside it are always free.
   If (b): hover works over a wider area but needs a short pause, which can still catch slow pointer moves.
   If (c): if the cause is a stuck window only, behaviour of hover stays unchanged.
2. If the very short hover delay is part of the cause, may we enforce a minimum delay?
   Options: (a) Yes, a small minimum without changing the saved value; (b) No, never touch the delay behaviour.
   Recommended: (b). Settings stay yours; rule (a) in question 1 handles it.
   Why it matters: it touches a setting you chose.
   If (a): very short delays behave slightly slower than set.
   If (b): the delay works exactly as set.
