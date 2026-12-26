# W-12 decisions

## 2026-12-25 (user, answers to the open questions; spec approved with these)

- Types: four, Work, Entertainment, Social, Other.
- Browsers: one app, no split by site.
- Unknown apps: default to Other. Not answered directly; the user approved the summary that said so.
- Focus score: none. REQ-18 now says no score is shown.
- Summary widget: shows the top type in one line, full split on the page. Not answered directly; the user approved the summary that said so.

## 2026-12-25 (user, answers after the architect blocked the design)

- Browsers are Other. Order of sources: user choice, built-in browser list, macOS category, rest of built-in list, Other. REQ-5 and AC-5 unchanged.
- Apps under 30 seconds stay hidden from the list but their time counts toward their type, so types sum to the total. Ignored system apps count nowhere. On the Week tab the 30-second rule applies per app across the week.
