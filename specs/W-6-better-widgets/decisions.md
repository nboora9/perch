# Decisions for Better widgets (approved by the user, 2026-12-23)

1. First slice: Focus, Meeting mode, Clipboard tile, Today day timeline.
2. Weather: not now.
3. Focus turns on Do Not Disturb through a Shortcut the user adds once.
4. Pricing: all free for now.
5. Competitor research: do it now, as a separate task. Findings that would change the spec go back through the spec writer and the user.
6. The timeline replaces "+N more today" inside Today.

## 2026-12-23 (after design, T-43)
User: "yes go with your recommendations on both widget decisions"
7. New widgets for people upgrading: Focus, Meeting mode and Clipboard start OFF for existing installs and ON for new installs (one-line migration; the default lives in one place per T-44 part 1).
8. Pinned clipboard items are saved on the Mac (as REQ-11 already says); Settings > Privacy wording must change in the same release so it no longer says copies are "in memory only" for pins (T-63).
9. (2026-12-23) Clipboard is not switched off for people upgrading: its switch is the existing clipboard history, which stays as it was. Only Focus and Meeting mode start off for existing installs. User: "yes keep clipboard as it was"

## 2026-12-24 (clipboard older items)
10. Reach older clipboard items with left and right page buttons (not a scrolling list, not swipes): "5 - 8 of 12" label on medium and large, dots on small, no wrap, greyed at the ends, hidden with one page, pins on top on large, search and filter first, new copy keeps the page, reopening returns to page 1, arrow keys and VoiceOver "Older copies, page 2 of 3", no timers. Added as REQ-20 and AC-15; the spec needs approval again. User: "do the recommended horizontal buttons for the clipboard"

## 2026-12-24 (Shelf page buttons)
11. The Shelf's sideways scroll on the Clipboard and Files tabs is removed; buttons only. User: "Remove it (Recommended)"
12. The page buttons sit in the Shelf's top row beside the Files and Clipboard tabs. User: "Top row, by the tabs (Recommended)"

## 2026-12-24 (Clipboard widget answers)
13. Large size: at most 4 pins stay on top of every page; extra pins go first in the paged list so every item stays reachable; page size on large = 8 minus pins on top. User: "Max 4 pins on top"
14. Small size: one dot per page up to 6 pages, beyond that a short "3 / 9" count. User: "Dots up to 6, then '3 / 9'"
15. Switching clipboard history off clears recent copies only; pins stay until unpinned or Clear Pins...; Settings says so. A "Clear Pins..." control with confirmation lives in Settings > Privacy (pins are saved on this Mac in Application Support/Perch/Pinned). User: "Keep pins"
16. The type filter (Text, Links, Images) is a compact menu at every size. User: "Small menu is fine"
17. VoiceOver on the Clipboard tile page row: "Older copies, page N of M", buttons "Newer copies" / "Older copies" (from review).

## 2026-12-25 (wording and claims, T-63)
18. REQ-14 stays unused for now: no widget outside the first four (Focus, Meeting mode, Clipboard, Today timeline) is picked yet. When one is picked, the spec is revised with its own acceptance criteria first. No rival comparison is verified, so none is published (REQ-17); widget text was checked and none was found.
