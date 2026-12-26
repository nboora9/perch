# W-12 Screen Time app types

## Summary
The Screen Time widget and its page today list apps by time used, with no sense of what kind of apps they are. This work groups each day's and week's screen time by type (for example Work, Entertainment, Social), so the user can see at a glance how much of the time went to what. The type of each app comes first from the category macOS already records inside the app (the Info.plist key LSApplicationCategoryType), then from a small built-in list for apps with none, and the user can always change an app's type. Everything is worked out on the Mac from data Perch already collects; no new permission, no network, no new polling.

## For you, in plain words
- What we ask: Approve adding a "what kind of apps" view to Screen Time, with the choices you made (four types, browsers as one app, no score).
- Why it matters: Total hours say little; knowing how much was work and how much was entertainment is what makes the number useful.
- If you say yes: The team plans and builds it, QA checks it, and you get it in your daily build.
- If you say no: Nothing is built and the team revises the spec to match what you want instead.
- Our recommendation: Yes, with browsers counted as one app for now; it uses only what Perch already knows and costs no extra energy.

## Problem / goal
Screen Time shows how long, not what on. Users want to see productive versus entertainment time. Goal: a clear, private, low-cost split by app type in the widget and page, correct by default for most apps and fixable by the user for the rest.

Current behaviour (read from code): UsageStore keeps per-app, per-hour seconds by bundle id for 14 days (appUsage), ScreenTimeStats.make turns it into today, hourly, apps, week and previous week, and the ScreenTimePage shows three styles (rings, summary, detailed with Today and Week tabs). Only the app that was in front is known; websites are not known.

## Scope
- A type for every app in Screen Time, from four fixed types: Work, Entertainment, Social, Other.
- Category source: the app's own macOS App Store category, then a built-in list, then a default.
- A way to change an app's type, remembered across restarts.
- Type breakdown on the page (Today and Week) and a compact form in the widget.
- Browsers counted as one app.
- Settings search entries and help text.

## Out of scope
- Website or tab level tracking (would need its own spec and permission review).
- A focus score.
- App limits, blocking or nudges by type.
- Any network lookup or upload of app data.
- Syncing types between Macs.
- Changing how time is measured or the 14-day history.

## Requirements
- REQ-1: Each app with Screen Time use has exactly one type from Work, Entertainment, Social, Other.
- REQ-2: An app's type is taken first from the user's own choice, then from the built-in browser list shipped with Perch (browsers are Other), then from the category macOS records in the app (LSApplicationCategoryType), then from the rest of the built-in list, then the default type, Other. The browser list comes before the macOS category because some browsers (for example Safari and Tor) declare a productivity category and would otherwise come out as Work.
- REQ-3: The category key is read from the app on the Mac only; the app's category text is mapped to Perch's types by a fixed table. A category that is missing, unreadable or not in the table counts as no category and falls through to the next source.
- REQ-4: The built-in list covers the most common apps without a usable category (at least the common terminals, code editors, chat apps, video and music apps, and Perch's own supported browsers), identified by bundle id.
- REQ-5: Browsers are counted under one type as a whole app, shown as one type of its own choosing in the set (Other unless the user changes it), and the page does not claim to know which sites were visited.
- REQ-6: The user can change any app's type from the Screen Time page and from Settings; the change applies at once to today and to the whole recorded history, and survives quitting and restarting Perch.
- REQ-7: The user can reset an app to automatic, which removes their choice and restores the source order in REQ-2.
- REQ-8: The detailed page shows, on Today and on Week, time per type (a bar or list, largest first, with minutes and share), and the total of all types equals the total Screen Time shown.
- REQ-9: Each app row on the page shows its type, and tapping or choosing it opens the way to change it (REQ-6).
- REQ-10: The summary style of the widget shows the largest type (its name and time) in one short line without growing the widget; the rings style is unchanged.
- REQ-11: When there is no use today, or "Learn from usage" is off, the type views show the same empty or off message as the rest of Screen Time, with no stale data.
- REQ-12: Ignored system apps are not counted anywhere, as now. An app used under 30 seconds stays hidden from the app list, but its time still counts toward its type, so the types add up exactly to the Screen Time total. On the Week tab the 30-second rule applies per app across the whole week.
- REQ-13: Types, user choices and the built-in list are stored only on the Mac; Perch makes no network request to find or share app types, and no app list leaves the Mac.
- REQ-14: Working out types adds no new timer, polling or wakeup; the category of each app is read once and remembered, and the page still refreshes only on its existing once-a-minute update.
- REQ-15: Settings search finds the new entries (for example "app types", "productivity", "entertainment", "reset app type"), and jumping to a result lights the right setting.
- REQ-16: The Settings help for Screen Time explains where types come from, that browsers count as one app, how to change an app's type, and that nothing leaves the Mac.
- REQ-17: Type names and colours do not rely on colour alone; every type has a text label, and the views work with VoiceOver reading each type's name, time and share.
- REQ-18: No focus score, percent or good/bad judgement of the time is shown anywhere.

## Acceptance criteria
- AC-1 (REQ-1, REQ-12): Given a day with five apps used over 30 seconds and one ignored app, When the page is built, Then each of the five has exactly one type, and the ignored app appears in no type and no total. Given also an app used for 20 seconds, Then it is not in the app list, but its 20 seconds are in its type and the types add up to the total.
- AC-2 (REQ-2, REQ-3): Given an app whose Info.plist category is productivity-type and no user choice, When its type is looked up, Then it gets the matching Perch type; Given the category is absent or unknown, Then the rest of the built-in list is used, and if not listed, Other. Given Safari or Tor (which declare a productivity category), Then the browser list wins and the type is Other, not Work.
- AC-3 (REQ-2, REQ-6): Given an app with a macOS category, When the user sets a different type, Then the user's type is used instead everywhere, for today and past days.
- AC-4 (REQ-4): Given the built-in list, When checked against a set of common apps without a category (terminal, code editor, chat app, video app), Then each gets a sensible type.
- AC-5 (REQ-5): Given Safari or Chrome used for an hour, When the page is shown, Then the hour is counted once under the browser type and no site names appear.
- AC-6 (REQ-6, REQ-7): Given a user-set type, When Perch is quit and reopened, Then the choice remains; When the user resets the app to automatic, Then the type returns to the macOS category or built-in value.
- AC-7 (REQ-8): Given a day with mixed apps, When the Today and Week tabs are shown, Then types are listed largest first with minutes and share, and the sum of the types equals the Screen Time total, including time from apps hidden by the 30-second rule. On Week, the 30-second rule is applied per app across the week.
- AC-8 (REQ-9): Given the detailed page, When an app row is shown, Then it shows its type and offers to change it.
- AC-9 (REQ-10): Given the summary style, When the widget is shown, Then the top type line appears, the widget size is unchanged, and the rings style looks as before.
- AC-10 (REQ-11): Given no use today, or Learn from usage off, When the page is shown, Then the existing empty or off message appears and no type data shows.
- AC-11 (REQ-13): Given the app running with network traffic monitored, When types are looked up and changed, Then no network request is made and stored data sits only in Perch's own settings on the Mac.
- AC-12 (REQ-14): Given Perch at rest with Screen Time showing, When measured against the existing energy check (at or below 1% CPU, no new repeating timer), Then results match the check without this feature within its normal margin, and the code adds no new timer.
- AC-13 (REQ-15): Given Settings search, When the user types "app types", "entertainment" or "reset app type", Then a matching result appears and selecting it opens and lights the right setting.
- AC-14 (REQ-16): Given the Screen Time help text, When read, Then it covers sources, browsers, how to change a type and privacy.
- AC-15 (REQ-17): Given VoiceOver on, When the type breakdown is focused, Then each type reads as name, time and share, and each has a text label.
- AC-16 (REQ-18): Given the widget and the page in every style, When they are shown, Then no score, percent of work or good/bad wording appears.

## Non-functional
- Performance: type lookup uses a cache; building the page for 14 days of data stays as fast as today.
- Energy: no new timers, observers or polling; resting CPU stays at or below 1% (project rule), and the energy check is run on the finished work.
- Accessibility: text labels for every type, readable contrast, VoiceOver names and values, works with larger text as the page does today.
- Security and privacy: only local reads of app bundles Perch already finds; no new permission; no network; no data export.
- Compatibility: same macOS versions as Perch; apps without a category behave gracefully.

## Decisions
Dated 2026-12-25, from the user.
1. Types: four, Work, Entertainment, Social, Other.
2. Browsers: a browser counts as one app, with no split by site.
3. Unknown apps default to Other (the user approved the summary that said so; not answered directly).
4. No focus score.
5. The summary widget shows the top type in one line, with the full split on the page (the user approved the summary that said so; not answered directly).
6. Browsers are Other. The built-in browser list is checked before the macOS category, so Safari and Tor (which declare productivity) do not come out as Work. REQ-5 and AC-5 stay as they are.
7. Apps used under 30 seconds stay hidden from the list, but their time counts toward their type so the types add up to the total. Ignored system apps count nowhere. On Week the 30-second rule applies per app across the whole week.

## Changelog
- 2026-12-25: First draft.
- 2026-12-25: Recorded the user's decisions, removed open questions, REQ-18 now "no score shown", AC-16 updated.
- 2026-12-25: Revision after architect block: REQ-2 order puts the browser list first; REQ-12, AC-1, AC-2 and AC-7 updated for the 30-second rule.
