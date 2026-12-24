# Decisions for Feedback sender (user answers, 2026-12-24)

1. Send is Command-Return, and Return adds a new line in the text box. Asked: "Should Send in the feedback window be ⌘Return, with Return adding a new line in your text?" User: "yes go with your recommendation"

2. The optional island picture stays off by default, and the feedback window shows one plain line next to it saying the picture may show what the island shows at that moment, such as the current song or a meeting. Source: review item S8; the user approved this in chat.

3. The "send a report?" prompt appears after a crash or a hang/freeze report is found. Only crash reports (.ips/.crash) are ever attached, because hang, spin and diag files contain the computer name and app lists. REQ-13 and AC-13 adjusted. The user approved this in chat.

4. Simpler report format: APPROVED. Asked: should the readable report (report.txt) become a plain summary instead of a technical dump? User: approved, from the slides. The report opens with a title that says the type ("Perch bug report", idea or glitch), then "Sent <weekday day month year>, <time> (<time zone name, abbreviation>)", then "What you said" (the tester's words exactly as typed), then "What Perch noticed", then "This Mac" in words (for example "MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)", not a model code like Mac16,12). Times use the Mac's own clock to the second (for example 08:43:14), with no milliseconds and no world time or "Z"; the date and time zone are written once at the top. Each log or timeline line becomes a short plain sentence (for example "08:43:14 · You sent feedback", "09:39:15 · Perch quit unexpectedly (crash-1.ips)", "Opened the island on the Today page", "Changed the Haptics setting": pages and settings by name, never a setting's value). "What Perch noticed" turns crash files and errors into one plain sentence each. The detailed timeline and the crash file stay attached below the summary, and report.json stays as the machine copy. Unchanged: what is collected, the privacy rules (the log holds fixed wording only, never titles, URLs, file names or values), attaching only .ips/.crash crash files, and the email route.

5. "What Perch noticed" always shows. When there is nothing to report it says "Nothing unusual". Asked in chat; the user answered yes.

6. Temporary zip wording (review item R3): APPROVED. The privacy note now says: the zip is built in a private temporary folder; after hand-off to Mail it is kept until Perch quits; leftovers older than a day are removed at the next launch; a fallback save moves it to Downloads.

7. "What Perch noticed" and the activity log box. Asked: when the activity log box is not ticked, should "What Perch noticed" still mention errors Perch recorded? User: (b) Yes, always. The errors appear as plain fixed-wording sentences even when the log is not ticked, but the activity log file itself is not sent unless ticked. The preview shows the full readable report including these sentences, so nothing is sent unseen.

8. Test-only timing change outside W-8 (review item N1): `Tests/PerchTests/FinderNewFileTests.swift` now polls up to 5 s instead of waiting a fixed 0.3 s, and still checks "exactly once" by waiting another 100 ms. It is kept. The old fixed wait failed under load; QA reproduced the failure on plain main too. No product behaviour changes.
