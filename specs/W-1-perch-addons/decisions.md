# W-1 decisions

## 2026-12-23 (user, spec revision 3 re-approved, version cc2c7379f4c91339)

- Open question 12 (unit tests for the Vitals speed-ups): YES. Add small unit tests for the REQ-35 / REQ-36 behaviour: the process path cache gives a fresh read when the start time changed (reused pid), and the system-process list is reused when younger than 14 seconds and re-read when older.
- Open question 13 (battery health): KEEP reading battery health once when the Today page opens (REQ-38). No periodic refresh.

## 2026-12-24 (user, spec revision 4)

- Volume for each app: SKIP for this release. The user said: "we do not need volume for each app feature right now so skip it". Reason: the installed build's per-app volume code looped at 100% CPU on the main thread and froze the island. The spec withdraws REQ-17 to REQ-22 and REQ-31 and adds REQ-42 (the code is removed or fully disabled: no Core Audio listeners or taps, no button or toggle). The fix task for the loop is stopped. Revision 4 needs the user's approval again.

## 2026-12-24 (spec revision 5, wording change)

- Cut and paste (REQ-11): hands-on testing showed the synthesized Move Item Here (⌘⌥V) is unreliable (extra copy, then "being used by another task"). Decision: ⌘V moves the cut files with a Finder AppleScript move into the front Finder window's folder (Desktop if none), without replacing existing files; failures show "Move didn't work" with the reason; same-folder paste does nothing. The cut list is saved when the copy lands (up to ~2 s wait). First use asks macOS for permission to control Finder. Revision 5 needs the user's approval again.

## 2026-12-24 (spec revision 6, user approved in chat)

- Cut and paste (REQ-11) again: live evidence shows Perch's event tap cannot block the real ⌘V on this macOS, so Finder pastes a copy and the AppleScript move then fails. Decision: after ⌘X on a Finder selection, ⌘V in Finder is turned into ⌥⌘V (Finder's own "Move Item Here") and Finder moves the files itself; Perch no longer runs its own AppleScript move. Kept: same-folder no-op, cut cancelled when the clipboard changes, other apps untouched. Removed: Perch's name-clash notice (Finder shows its own dialog). Supersedes the revision 5 decision. Needs the user's approval of the revised spec.
- Correction before approval (coordinator, matching the shipped design): on ⌘X Perch reads the Finder selection through Finder (AppleScript `selection`) and writes the file URLs to the clipboard itself; it does not wait for Finder to copy. Keys Perch posts do not reach Finder reliably (same reason the ⌘V block fails). The first-use Finder permission prompt is kept and now covers the cut. Removing the "Move didn't work" notice stands.

## 2026-12-24 (user, in chat; spec revision 7)

- Cut and paste (REQ-11, AC-8): DEFERRED to a later release. The user said: "yes commit add-ons first with cut and paste off" (earlier: "we will look into the cut and paste at the last"). It still fails hands-on checks. This release ships Add-ons with cut and paste off and hidden (new REQ-43, AC-41): not in the list, Settings, search, help or tour; never starts even if saved as on; the saved preference is left untouched so it can return later. REQ-11 and AC-8 keep their text for that release. Supersedes nothing else. Revision 7 needs the user's approval again.

## 2026-12-24 (user, in chat; spec revision 8)

- Question: Keep working on Cut and paste files? Answer: DROP it and remove its code (the keyboard watching, its stored setting, its test-channel commands and its tests). Reason: it is the riskiest add-on (a wrong move or double copy can lose or duplicate files; once made 2 copies in the user's test), and Finder already moves files (copy, then Option-Command-V "Move Item Here"). A one-line tip replaces it in Settings > Add-ons: "In Finder, copy a file, then press ⌥⌘V to move it." A stored setting from older builds must be ignored safely. Supersedes the revision 7 "deferred" decision. Revisit only if people ask (see specs/TODO.md).
- Question: Keep working on Switch between windows? Answer: FREEZE it. No new work; stays as today, off until turned on. Known limits (not requirements): sometimes misses windows or apps.

