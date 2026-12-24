# Better widgets: competitor research

Written for the Better widgets work (competitor research task), 2026-12-23. All pages were read on **2026-12-23**. Wherever a source is listed, it was read that day.

How to read this:
- Every claim has a source. "Not mentioned" means the official page I read does not mention the feature. It does **not** prove the app lacks it.
- "Unverified" means I could not confirm it from an official page.
- Store listings and READMEs are the developers' own claims. I did not install or test any app.
- Release pages on GitHub and the App Store show day and month, but not always the year. Where the year is missing, I say so.

## Summary table

| App | Price / model | Focus timer / Pomodoro | Do Not Disturb | Meeting / call / mic | Clipboard history | Calendar / day view | Energy claims |
|---|---|---|---|---|---|---|---|
| NotchNook (lo.cafe) | Pro $15 lifetime (Christmas price, normally $19) or $3/month; Classic $10 lifetime or $2/month; 48-hour trial | Timers; "Pomodoro and to-dos" (Pro only) | Not mentioned | Join buttons on next meeting; no call controls or mic mentioned | Yes ("Clipboard History") | Next meeting only, with Join | None |
| boring.notch | Free, open source (GPL-3.0) | Not mentioned | Not mentioned | Opens meeting links from calendar events | Not mentioned | Calendar; optional week view (pre-release) | A pre-release fixed "high CPU utilization for some users" |
| Alcove | $12.99, one-time, 3 Macs; 72-hour trial | Not mentioned | Not mentioned | Not mentioned | Not mentioned | Not mentioned | "Blazing fast native app" (no figures) |
| Atoll | Free, open source (GPL-3.0) | Timers with presets; Pomodoro not mentioned | Shows Focus indicator; no DND control mentioned | Mic and camera privacy indicators; no call controls mentioned | Yes, skips password-manager clips, optional saving across restarts | 3-day, week and month views | Release notes: less idle work, polling replaced by events |
| DynamicLake | Paid through Gumroad, 3 devices; price not on official page (unverified) | Timers ("slide to a time") | Not mentioned | DynaCall: Live Activity for FaceTime / Meet / Zoom / Teams calls; no mute or mic mentioned | Not mentioned | Month, today's events and Reminders | None |
| NotchNest | Free plus in-app purchases ($14.99 lifetime, $2.99/month, $14.99/year) | Pomodoro with daily progress | Not mentioned | Camera mirror "before calls" only | Yes, with search, pins and AI rewrite | Apple Calendar with "AI briefings"; reminders | "Zero performance impact"; "lower idle CPU" (no figures) |
| NotchBuddy | Free plus in-app purchases ($9.99 / $14.99 lifetime, $1.99/month) | Pomodoro, routines, task tracking; Live Activity in closed notch | Not mentioned | Not mentioned | Yes, search, filters, pause, app exclusions | Upcoming events | None |

## Each app in detail

### NotchNook (lo.cafe)
Source: https://lo.cafe/notchnook (accessed 2026-12-23)
- Price: Pro $15 lifetime (listed as $19, Christmas price until December 31) or $3.00/month; Classic $10 lifetime or $2.00/month (also runs on Intel Macs). Pro + Magic Dock bundle $21 lifetime. "One license covers 2 Macs." "Every feature is free for 48 hours, and no card is required." Full refund within 7 days. Needs macOS 14.6 or later. Pro needs Apple silicon.
- (1) Focus: "timers"; "Pomodoro and to-dos" are Pro only. Do Not Disturb: not mentioned.
- (2) Meetings: calendar shows "Your next meeting, with join buttons for Meet, Zoom, Teams and Webex." Call controls and mic indicator: not mentioned.
- (3) Clipboard: "Clipboard History" is listed under Files. The page does not say which tier has it.
- (4) Calendar: next meeting only. A day timeline is not mentioned.
- Other: Tray (files and AirDrop), Pocket, file converter (Pro), media with artwork and synced lyrics (lyrics are Pro only), camera mirror, notes, to-dos, Shortcuts, Liquid Glass and Live Activities (Pro), "Approve Claude Code and Codex from the notch" (Pro). There is also a Windows version.
- Energy: no claims on the page.
- **This conflicts with our docs:** `docs/PRD.md` says NotchNook's "licence server went offline in September 2026". The official page is selling NotchNook today with a Christmas offer. I found no public outage notice either way, so the licence-server claim is **unverified**.

### boring.notch (TheBoredTeam)
Sources: https://github.com/TheBoredTeam/boring.notch and https://github.com/TheBoredTeam/boring.notch/releases (accessed 2026-12-23). The README names https://theboring.name as its website. That site loads its content with scripts, so I could not read it; anything on it is unverified.
- Price: free. GPL-3.0, with donations through Ko-fi and sponsorship.
- (1) Focus timer / Do Not Disturb: not mentioned. The README roadmap and release notes have no timer. A pre-release (v2.8-rc.0, 23 Sep) mentions "focus handling" only for mirrored notifications.
- (2) Meetings: v2.8-rc.0 says "Calendar events can detect supported meeting links and open them directly from the notch." Mic indicator and call controls: not mentioned.
- (3) Clipboard: not mentioned in the README, roadmap or releases. Some look-alike projects with similar names add clipboard features, but they are not the official app.
- (4) Calendar: "calendar integration"; v2.8-rc.0 adds "an optional week-based calendar view". A day timeline is not mentioned.
- Other: media controls with a visualizer, file shelf with AirDrop ("Shelf 2.0" in v2.7), full HUD replacement (renamed OSD), battery discharge estimate and charging wattage (v2.8-rc.0). Roadmap: Reminders, mirror, weather, lock-screen widgets, extension system.
- Energy: v2.8-rc.1 fixes "performance issues causing high CPU utilization for some users"; v2.8-rc.0 cuts "unnecessary background work". No figures. The latest stable version is v2.7.3 (24 Nov, year not shown). The v2.8 builds are pre-releases.

### Alcove
Sources: https://www.tryalcove.com/ and https://www.tryalcove.com/faqs (accessed 2026-12-23)
- Price: $12.99. "Alcove is a one-time purchase, and all future updates are included." Up to 3 devices. "Limited 72h trial." Full refund within 14 days. Version 1.7. Needs macOS 15 or later.
- Features listed: fluid transitions, instant notifications, Live Activities, swipe gestures, customizable HUDs, Lock Screen widgets, "Packed with surprises", "Blazing fast native app".
- (1) to (4): none of them is mentioned on the site or in the FAQ. Which Live Activities it supports is not listed, so this is **unverified**.
- Energy: only "Blazing fast native app", with no figures.

### Atoll (Ebullioscopic)
Sources: https://github.com/Ebullioscopic/Atoll, https://github.com/Ebullioscopic/Atoll/releases, https://github.com/Ebullioscopic/Atoll/releases/tag/v3.0.0 (accessed 2026-12-23)
- Price: free, GPL-3.0, with optional sponsorship. About 5.5k stars. Needs macOS 14.6 or later. Built from boring.notch (its credits name boring.notch for "AirDrop, shelf, and calendar foundations").
- (1) Timers: "Timers and presets, one hover away". v3.0.0 can rename timers, set how long they ring, and mirror timers from the Clock app. Pomodoro: not mentioned. Do Not Disturb control: not mentioned. v3.0.0 shows a **Focus indicator** ("Camera, microphone, screen recording and Focus indicators no longer show false positives…").
- (2) Mic: "Privacy indicators now follow the apps that are actually using your microphone or camera" (v3.0.0). Call controls (mute, leave, call timer): not mentioned.
- (3) Clipboard: v3.0.0 has a redesigned clipboard panel, "Clipboard history skips content that password managers mark as private", optional saving across restarts, and Maccy integration. v3.1.0 says it "works entirely from the keyboard".
- (4) Calendar: 3-day, week and month views (v3.0.0). No single-day timeline is described.
- Other: lyrics, lock-screen widgets, per-app volume mixer, Keep Awake, system stats (CPU temperature, per-core), LLM usage tracking, terminal, weather (Open-Meteo), shelf with file conversion, extension SDKs (AtollRPC, atoll-js).
- Energy: v3.0.0 says "Atoll does far less work while idle" and "Hover, OSD, clipboard, Bluetooth, brightness and Focus monitoring are event-driven or run only when needed". An earlier beta (v2.3.3-beta.3) "Reduced idle CPU from always-on notch hover polling". No figures. The latest release is v3.1.0 (30 Nov). The v3.0.0 page footer shows 2026.
- **Atoll is the closest rival to Perch's plan.** It is free and open source, and its clipboard and privacy features are close to what we plan.

### DynamicLake (Aviorrok)
Sources: https://dynamiclake.com and https://dynamiclake.com/dynacall (accessed 2026-12-23)
- Price: sold through Gumroad, one licence for up to 3 devices; "DynamicLake 2 is a free update for existing users"; a free "Playground" build. The official page does not show a price. Third-party reviews give $13.99 to $16.90, so the price is **unverified**.
- (1) Timers: "Slide to a time and start it from the notch, then keep it in sight while you work." Pomodoro and Do Not Disturb: not mentioned.
- (2) Calls: DynaCall shows a "Live Activity" for calls ("Call in progress"). Its FAQ says it supports "web-based calls from FaceTime, Google Meet, Zoom, and Microsoft Teams". The page does not mention mute, a mic indicator or a call timer.
- (3) Clipboard history: not mentioned. DynaClip keeps files close by. DynaDrop converts files and sends them by AirDrop.
- (4) Calendar: "Your month, today's events and Apple Reminders, one click from the notch."
- Other: media controls, replying to notifications (iMessage, WhatsApp, Telegram, Slack, email), battery alerts, iPhone Live Activities, plugins, external displays. "All data processing happens locally on your device."
- Energy: no claims.

### NotchNest (Satnam Singh)
Source: https://apps.apple.com/us/app/id6747612321 (accessed 2026-12-23)
- Price: free with in-app purchases: Premium Forever $14.99, Premium Monthly $2.99, Yearly $14.99. Needs macOS 14.0 or later. Version 1.2.7 (Dec 10).
- (1) "Pomodoro Timer … Track sessions, breaks, and daily progress without screen clutter." Do Not Disturb: not mentioned.
- (2) Only "Instant Camera Mirror … One-click webcam preview before calls." No mic or call controls are mentioned.
- (3) "Full clipboard history in your notch" with search, pinning and AI rephrase and summarise.
- (4) "Native Apple Calendar with smart AI briefings for upcoming events and deadlines"; version 1.2.7 adds reminders.
- Energy: "Zero performance impact — optimized for Apple Silicon". Release notes say "lower idle CPU" (1.2.5, 1.2.6). No figures.

### NotchBuddy (Ruyther Parente da Costa)
Source: https://apps.apple.com/app/id6768144549 (accessed 2026-12-23)
- Price: free with in-app purchases: Pro Lifetime $9.99 and $14.99 (two lifetime prices, not explained), Pro Monthly $1.99. Needs macOS 14.0 or later.
- (1) Focus tab: "a built-in Pomodoro timer, customizable routines, and task tracking", with the remaining time shown in a Live Activity on the closed notch. Do Not Disturb: not mentioned.
- (2) Not mentioned.
- (3) Clipboard: "Keep copied text, links, colors, code, and images within reach". Search, filtering by type, pausing, excluding apps, optional cleanup.
- (4) "See upcoming events in your notch".
- Other: file shelf, colour picker with history, AI usage tracking (Codex, Claude, Antigravity), developer dashboard (Xcode, Git, simulators).

### Other apps I checked
- **MediaMate**: replaces the volume and brightness HUDs, with a notch style and Now Playing. Its official Gumroad page (https://wouter01.gumroad.com/l/mediamate) loads its content with scripts, so its price and features are **unverified**. Not a widget rival.
- **TopNotch** (https://topnotch.app, accessed 2026-12-23): free, by the team behind CleanShot. It hides the notch and has no widgets. Not a rival.
- **FocusNotch** (https://apps.apple.com/app/focusnotch/id6741244268): a focus timer in the notch that blocks websites. Free with in-app purchases ($5.99, $29.99). Pomodoro and Do Not Disturb are not mentioned.
- **Pomotto** (https://apps.apple.com/us/app/pomotto/id6504365928, menu bar, not a notch app): $2.99 one-time. It turns on Do Not Disturb when a session starts: "add the included Shortcut, and Pomotto handles Do Not Disturb from then on." This is the same Shortcut approach we chose in decision 3, so the approach is proven in a shipping app.
- **On Air Mode** (turns on Do Not Disturb when the mic is in use, through a Shortcut): this comes only from a search summary, and the App Store link returned 404. **Unverified.**
- **Name clash:** an App Store app called **"Dynamic Notch Island - Perch"** by Serkan Adiguzel (https://apps.apple.com/app/perch/id6742724228, accessed 2026-12-23) is a notch app with media, calendar, weather, timer, a clipboard history called "Snippets" and a file tray. It is free with in-app purchases ($3.99/month, $14.99/year, $24.99 and $49.99 lifetime), version 1.5.4. The repository has no App Store link for our Perch, so this looks like a different developer using the same name.

## What this means for the four planned widgets

### Where Perch would clearly be better (if built as the spec says)
- **Focus with Do Not Disturb, in the notch.** None of the notch apps I checked says its timer turns Do Not Disturb on or off. NotchNook, NotchNest and NotchBuddy have Pomodoro. Atoll only *shows* a Focus indicator. The pairing exists only in Pomotto, a menu-bar app. Perch's plan (start a block from the island, turn Do Not Disturb on and off through a Shortcut, turn it off only if Perch turned it on, count completed blocks) has no verified match among notch apps. Reporting focus time against Screen Time (from the spec's N1) would also be unique.
- **Meeting mode with in-call controls.** No rival's page describes a call timer, mic state, a Leave button or "talking while muted". NotchNook and boring.notch stop at Join. DynamicLake's DynaCall shows a call Live Activity, but its page does not list any controls. Atoll shows *which app* uses the mic, but has no call controls. The planned feature goes further than any of them, **as far as their pages say**.
- **Today day timeline.** No rival describes a single-day strip with free gaps and a "now" marker. NotchNook shows the next meeting. boring.notch has a week view. Atoll has 3-day, week and month views. DynamicLake has the month and today's events. A dense day strip with Join would be different from all of them.

### Where Perch would only match
- **Clipboard tile.** This is now standard. NotchNook, NotchNest, NotchBuddy, Atoll and the other "Perch" app all have clipboard history. Atoll already skips password-manager clips and lets you choose whether history survives a restart, so our REQ-11 privacy rules **match** Atoll's but do not beat it. NotchNest has search, pinning and AI rewrite. NotchBuddy has type filters and app exclusions. Ours would be on par, not ahead.
- **Mic-in-use detection by itself.** Atoll already has mic and camera privacy indicators. Detecting a call is not new. The controls on top of it are.
- **Energy.** Atoll, NotchNest and boring.notch all advertise lower idle CPU, but none publishes a figure or a test. Perch's measured limit (1.0% of one core, checked by a script) is a stronger *kind* of claim. Under REQ-17 we cannot say "lower than X" until we measure X ourselves.

### Findings that may need a spec change (for the pm and the user to decide; I did not change the spec)
1. **Our NotchNook fact may be wrong.** The PRD says NotchNook's licence server went offline in September 2026. Today NotchNook is on sale with a Christmas price, and I found no outage notice. The spec's Problem section repeats this claim. Recommend marking it unverified in the spec and PRD, or removing it, before it is used anywhere.
2. **The clipboard tile is the weakest of the four for standing out.** If it stays, consider adding one feature no rival lists. For example, REQ-11 could allow excluding apps chosen by the user (NotchBuddy has this) or filtering by type (text, image, file, link). Or the pm could rank it below a less common candidate (Devices N8, Colour and text tools N6). The user decides.
3. **Atoll is a missing reference rival.** It is free, open source, actively updated (v3.1.0 in late November) and close to Perch's plan: per-app volume, Keep Awake, system stats, clipboard, privacy indicators, LLM usage, weather. The spec and Capability Map name boring.notch as the main free rival. Atoll is a fork of it and now offers more.
4. **The Do Not Disturb Shortcut approach is proven.** Pomotto ships the same one-time "add the included Shortcut" setup. No change is needed. It just confirms decision 3.
5. **App name clash.** Another developer's notch app called "Dynamic Notch Island - Perch" is on the Mac App Store. This matters for store naming, search and marketing. It is outside this work, but the user should know.
6. **"Talking while muted" and a Leave button are where Meeting mode stands out**, because Join, mic indicators and a call Live Activity already exist in rivals. Keep REQ-9 and REQ-10 at full strength. If they are cut back, Meeting mode only matches DynamicLake and Atoll.
