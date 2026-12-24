# W-5 Welcome starter packs: 4-5 ready pages each

## Summary
Perch's welcome tour already offers five "welcome packs" (Standard, Creator, Developer, Focus, Your Own). This work makes every ready-made pack start the user with at least 4 useful pages (5 where the pack's purpose supports it), settles which packs Perch offers (keeping the existing ones, with optional additions), lets the user pick a different pack later from Settings, and guarantees that picking a pack never removes anything from the user's own layout without asking first. Each pack must also rest under the energy check limit.

## Inventory (what exists today, from Onboarding.swift)
Pages that exist and can go in a pack (9): Music, Shelf, Today, Screen Time, Smart Stack, Calendar (with clock), Your Mac, Vitals, AI Agents.

| Pack | Pages today, in order | Count | Also sets |
|---|---|---|---|
| Standard (preselected) | Music, Shelf, Today, Screen Time, Your Mac, Vitals, AI Agents | 7 | Screen Time summary; agents shown as the bird beside the camera |
| Creator (music and making) | Music, Shelf, Today, Screen Time, Calendar | 5 | Song and controls beside the camera; Screen Time as rings |
| Developer | AI Agents, Vitals, Your Mac, Today, Shelf, Music | 6 | Agents shown as words beside the camera |
| Focus (students, deep work) | Today, Screen Time, Music | 3 (below the goal) | Screen Time detailed |
| Your Own | none (one empty page; Edit Island opens after the tour) | 0 by design | Nothing beside the camera, nothing on hover |

Notes: no pack uses Smart Stack today. Only Focus misses the 4-page goal. The tour only runs once; today there is no way to choose a pack later. Settings > Layout only offers "Put Back the Layout from Before the Tour". Applying a pack replaces the whole island design (the previous one is saved for one undo).

## Problem / goal
Someone picking a pack on day one should get a full, useful island, not a thin one. Focus gives only 3 pages. Users who skip or regret the tour cannot try another pack without redoing the tour. And applying a pack overwrites everything, which breaks the rule that nothing is removed from a user's layouts without asking.

## Scope
- Every ready-made pack has at least 4 pages and at most 7, each page a real, existing page.
- Final pack list and each pack's page order (see Proposed packs).
- Choosing a pack on the welcome tour (keeps the current behaviour: Standard preselected, pages can be toggled before confirming).
- Choosing or changing a pack later in Settings > Layout.
- Asking before replacing a user's existing or customized layout.
- Energy of each pack's resting state.
- Automated tests.

## Out of scope
- New pages or widgets (belongs to W-6; see open questions).
- Redesigning the look of any page.
- Changing the other tour steps (hover, open, pages, controls, permissions).
- Add-ons.

## Proposed packs (pages use only the nine that exist)
- Standard: unchanged, 7 pages.
- Creator (the music pack): unchanged, 5 pages. Open question 1 asks whether it should be named "Music".
- Developer: unchanged, 6 pages.
- Focus: grow from 3 to 5: Today, Calendar, Screen Time, Smart Stack, Music.
- Minimal (new, optional): Today, Music, Calendar, Screen Time (4 pages), nothing else, and a quiet resting state.
- Your Own: unchanged, deliberately empty (exempt from the 4-page minimum).

## Requirements
- REQ-1: Every ready-made pack (all except Your Own) starts the user with at least 4 pages.
- REQ-2: No ready-made pack has more than 7 pages, and no pack lists a page twice.
- REQ-3: Every page in every pack is one of the nine pages that exist today (Music, Shelf, Today, Screen Time, Smart Stack, Calendar, Your Mac, Vitals, AI Agents).
- REQ-4: Focus has 5 pages: Today, Calendar, Screen Time, Smart Stack, Music, in that order, with Screen Time detailed.
- REQ-5: Standard, Creator and Developer keep their current pages, order and beside-the-camera behaviour, unless the user approves a change (open question 1).
- REQ-6: Your Own still starts empty (one empty page, nothing beside the camera or on hover) and opens Edit Island when the tour ends.
- REQ-7: On the welcome tour, the pack step shows every offered pack by name and icon, with Standard preselected, a one-line description, and its pages; the user can add or remove pages before confirming; nothing changes until confirmed.
- REQ-8: Each pack's description matches its real pages (what the description says is on the island is on the island).
- REQ-9: If the user chose Minimal (when approved, open question 2), the pack has the pages listed above and rests with only the song or clock beside the camera, nothing extra.
- REQ-10: Settings > Layout offers "Choose a Welcome Pack", listing the same packs with the same descriptions and page lists as the tour.
- REQ-11: Choosing a pack in Settings shows a confirmation naming the pack and stating that the current island layout will be replaced. Nothing changes until the user confirms; cancel leaves everything as it was.
- REQ-12: Before any pack replaces a layout the user has changed since a pack was last applied (or has custom widgets or pages of their own), Perch asks first and offers: replace everything, keep my pages and add the pack's missing pages, or cancel. Without an answer nothing is removed.
- REQ-13: Custom widgets the user made are never deleted when a pack is applied; they stay available to use.
- REQ-14: After applying a pack, the layout from before is saved and "Put Back the Layout from Before" restores it exactly, from the tour or from Settings.
- REQ-15: On the first-run tour, where the layout is Perch's untouched default, applying the pack needs no extra confirmation beyond the tour's Continue.
- REQ-16: Applying a pack turns on what its pages need (Vitals, Your Mac, Today, AI Agents) and applies the pack's Screen Time style and agents style, as the tour does today.
- REQ-17: With any pack applied and the island closed, Perch's CPU is at or under the energy check limit (currently 1.0% of one core) at rest; and each open page of each pack is also within the limit.
- REQ-18: The energy check covers every pack: running scripts/energy-check.sh for each offered pack reports every state (resting and each page) with no state over the limit or not measured.
- REQ-19: Pack definitions are covered by automated tests (see acceptance criteria).

## Acceptance criteria
- AC-1 (REQ-1, REQ-2, REQ-3): Given every offered pack, when its page list is read, then each ready-made pack has 4 to 7 pages, none repeated, each one of the nine existing pages.
- AC-2 (REQ-4): Given the Focus pack, when it is applied, then the island has exactly Today, Calendar, Screen Time, Smart Stack, Music in that order, and Screen Time is detailed.
- AC-3 (REQ-5): Given Standard, Creator and Developer, when applied, then pages, order, Screen Time style and agents style equal the inventory table above.
- AC-4 (REQ-6): Given Your Own, when applied, then there is one empty page, empty resting and hover areas, and Edit Island opens after the tour.
- AC-5 (REQ-7, REQ-8): Given the tour's pack step, when it shows, then all offered packs appear with icons, Standard is selected, picking another shows its description and page chips, toggling a page changes only the pending choice, and the island is unchanged until Continue.
- AC-6 (REQ-9): Given Minimal is approved, when it is applied, then it has Today, Music, Calendar, Screen Time and a quiet resting state.
- AC-7 (REQ-10, REQ-11): Given the Settings Layout page, when the user picks a pack, then a confirmation names it and says the current layout will be replaced; choosing Cancel leaves the layout identical; confirming applies it.
- AC-8 (REQ-12, REQ-13): Given a user who has moved, added or removed widgets or pages, when they pick a pack in Settings, then Perch asks (replace everything / keep my pages and add the pack's missing ones / cancel), nothing is removed before they answer, and any custom widgets still exist afterwards.
- AC-9 (REQ-14): Given a pack was just applied, when the user chooses "Put Back the Layout from Before", then the earlier layout returns exactly.
- AC-10 (REQ-15): Given a first launch with the untouched default layout, when the user presses Continue on the pack step, then the pack applies with no extra question.
- AC-11 (REQ-16): Given a pack with Vitals, Your Mac, Today or AI Agents pages, when applied, then those features are on and the Screen Time and agents styles match the pack.
- AC-12 (REQ-17, REQ-18): Given each offered pack applied, when scripts/energy-check.sh runs, then resting and every page state are at or under the limit with none NOT MEASURED, and the results are recorded in the QA report.
- AC-13 (REQ-19): Given the unit tests, when run, then they check AC-1 to AC-4, AC-6, AC-8 (nothing removed before an answer; custom widgets kept) and AC-9, and all pass.

## Non-functional
- Energy: the limit is the energy check's (1.0% of one core by default). A pack must not add timers or always-on work for its pages beyond what that page already costs. Packs with Vitals, Your Mac or AI Agents pages must be measured, since those are the costly ones.
- Accessibility: pack buttons and the confirmation are reachable by keyboard and have spoken labels; the selected pack is announced.
- Compatibility: saved layouts from earlier versions keep loading; the key for the saved "before" layout keeps working.
- Privacy and security: no new permission is requested by choosing a pack.
- Settings search: the new Settings item is findable in Settings search.

## Open questions
1. Should the music pack be called "Music" instead of "Creator", or should there be both?
   Options: (a) Rename Creator to Music, same pages; (b) Keep Creator and add a separate Music pack; (c) Keep the name Creator
   Recommended: (a). Its first page, resting state and description are all about music, and "Music" is what users look for; there is one fewer pack to maintain.
2. Add a Minimal pack (4 pages, quiet resting state)?
   Options: (a) Yes; (b) No, Your Own covers it
   Recommended: (a). Many people want something small but not empty; Your Own needs building by hand.
3. Focus grows to 5 pages with Calendar and Smart Stack. Is that right for students?
   Options: (a) Yes, as proposed; (b) Use Today, Screen Time, Music, Calendar only (4 pages); (c) Wait for new study pages from W-6
   Recommended: (a). It meets the goal with pages that exist; W-6 pages can be added later.
4. When the user already has their own layout, what should "pick a pack" in Settings do by default?
   Options: (a) Ask with three choices: replace, keep mine and add the pack's missing pages, cancel; (b) Only replace or cancel
   Recommended: (a). It follows the rule to ask before removing and avoids losing hand-built pages.
5. Does a pack need pages that do not exist yet (for example a study timer or notes page for Focus, or a Pomodoro or reminders page)? Those would come from the new widgets project (W-6), so they are not in this spec.
   Options: (a) No, ship with the nine existing pages now; (b) Hold the Focus pack until W-6 delivers
   Recommended: (a). Packs can be extended when W-6 lands.
6. Should the Standard pack stay at 7 pages, or be trimmed (for example drop Vitals or AI Agents) for people who do not use them?
   Options: (a) Keep 7; (b) Trim to 5
   Recommended: (a). Standard is Perch as its makers use it, and pages can be removed in the tour.
7. Where in Settings should the pack choice live?
   Options: (a) Settings > Layout, next to Edit Island; (b) A new top-level "Welcome packs" section
   Recommended: (a). It is where layout settings already are, including the undo.

## Changelog
- 2026-12-23: First draft.
