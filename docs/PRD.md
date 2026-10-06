# Perch — Phase 1 PRD: Ship-ready

Status: decisions made 3 October 2026 · Owner: Nishant · Estimate: 6–7 weeks

## 1. Why this phase

Perch works: about 14,300 lines of Swift run daily on the development Mac, at about 0.3% CPU
at rest. It cannot be sold. On any other Mac, macOS rejects it (`spctl` reports *rejected,
origin = Perch Local Signing*), there is no installer, no update path, no licence, no first-run
experience, and the build carries test hooks that any local process can use to drive the Mac
with Perch's Accessibility permission.

Phase 1 turns the working app into a product a stranger can download, trust, try for 14 days
and buy. It adds almost no new user-facing features on purpose.

## 2. Goals and non-goals

**Goals**
1. Perch opens on any supported Mac with no Gatekeeper warning.
2. A new user is productive within 60 seconds of first launch.
3. Perch updates itself, and a bad release can be replaced within a day.
4. Perch can be bought once. After a 14-day full trial it settles into a permanent free tier; a licence unlocks everything, activated offline and movable between the user's Macs.
5. Perch never gets in the way: quiet in full screen and while sharing a screen.
6. No test or debug capability ships in a release build.

**Non-goals (later phases)**: clipboard history, meeting mode, Join button, sign-in and sync,
iPhone app, AI/MCP, new gestures, scrolling fixes, on-device models.

## 3. Users

- **Notch-curious Mac owner.** Bought a MacBook with a notch, wants it to be useful, expects it to
  feel like Apple made it. Judges in the first minute.
- **Power user and developer.** Uses BetterTouchTool-class utilities, cares about energy and
  shortcuts, will pay a one-time price for quality.
- **Switcher from NotchNook.** Its licence server went offline in September 2026; wants an app
  that keeps working without a server.

## 4. Requirements

IDs match the task board in the Phase 1 deck. Priority: P0 must ship, P1 should ship, P2 nice.

### 4.1 Foundations

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-01 | Project under git with `.gitignore`; every change on a branch; releases tagged | P0 | `git log` shows history; `Perch.app`, `.build`, media files ignored |
| P1-02 | Test commands (`click`, `dragpath`, `swipe`, `hotkey`, `say`, `pref`, `place`…) exist only in Debug builds | P0 | Release binary contains no handler for `app.perch.diagnostics`; verified with `strings` |
| P1-03 | Debug logging (hover log, state dumps) compiled out of Release | P1 | No `state.log` calls reachable in Release |
| P1-04 | README describes the real app, permissions and build | P1 | Reviewed by a second person |

### 4.2 Distribution

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-05 | Apple Developer Program membership and a Developer ID Application certificate | P0 | Certificate in keychain; team ID known |
| P1-06 | Hardened runtime and reviewed entitlements; Now Playing helper still loads | P0 | `codesign -dv` shows `runtime`; Now Playing works on a clean Mac |
| P1-07 | Notarized and stapled builds | P0 | `spctl -a -vv` reports *accepted, source = Notarized Developer ID* |
| P1-08 | Signed DMG with an Applications shortcut | P0 | Drag-install works on a clean user account |
| P1-09 | Automatic updates with Sparkle 2: EdDSA-signed appcast, Beta and Stable channels | P0 | A beta build updates itself to a newer beta |
| P1-10 | One command builds, signs, notarizes, packages and writes the appcast | P1 | `./release.sh 1.0.0` produces a shippable DMG |

### 4.3 Licensing and feature tiers

Model (decided): **trial → free → licensed**. Days 0–14 everything is unlocked with no card,
account or email. From day 15 unpaid, Perch becomes **Perch Free**, a complete notch app with
paid capabilities locked. A one-time licence unlocks everything with free 1.x updates.

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-11 | Store chosen (merchant of record, e.g. Paddle) | P0 | Decision recorded by week 3 |
| P1-12 | Three licence states: trial (14 days, all unlocked), free, licensed. Licence verified offline from a signed licence file | P0 | All three states reachable; activation survives Wi-Fi off and a reboot |
| P1-13 | Licence pane in Settings: buy, activate, deactivate to move Macs, state shown plainly | P1 | Licence moves between two Macs |
| P1-29 | Feature gating: every capability declares a tier (free or paid), checked at runtime; the trial is a time-boxed override that returns true for all | P0 | Toggling the state in Debug locks and unlocks exactly the paid set |
| P1-30 | Free/paid map agreed and written down; a locked capability shows one inline line and a Buy button | P0 | Map in this PRD; every paid capability has its inline line |
| P1-31 | Downgrade keeps data: layouts, Shelf items, clipboard history and paused automations stay; paid features stop running, nothing is deleted | P0 | Licensed → free → licensed restores everything exactly |

**Rules for monetisation** (also in RULES.md): no launch modals, no countdown badges, no nag
screens; nothing shipped free ever becomes paid later; direct sale only.

### 4.4 First run

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-14 | Onboarding on the island: try hover, pull down and pinch | P0 | New user completes it in under 60 s |
| P1-15 | Permissions asked one at a time, each with why and live status (Accessibility, Calendar, Bluetooth, Automation; microphone only when voice is used) | P0 | Each permission screen updates the moment it is granted |
| P1-16 | Three starting layouts: Minimal, Music, Productive | P1 | Choosing one applies it immediately |

### 4.5 Quiet modes

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-17 | Whole island hides while the front app is full screen (opt-out per app) | P0 | Full-screen Safari video: nothing over it |
| P1-18 | While a screen is shared or recorded, personal widgets hide and alerts are held | P0 | Zoom share shows no Now Playing, no alerts |
| P1-19 | Held alerts summarised when quiet mode ends | P2 | "3 alerts while you were sharing" |

### 4.5b Platform

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-32 | Minimum macOS 26 Tahoe: `Package.swift` declares it (tools 6.2+, Swift 5 language mode); remove pre-26 fallbacks (old materials, availability branches) | P0 | Builds with macOS 26 minimum; no `#available` checks below 26 remain |

### 4.6 Settings and accessibility

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-20 | 15 Settings panes become 6, with search | P1 | Every current setting reachable in two clicks or by search |
| P1-21 | VoiceOver labels on every island control; respects Reduce Transparency and Reduce Motion; island controls reachable by keyboard | P0 | VoiceOver walkthrough of Controls and Now Playing |
| P1-22 | Light mode and external display pass the layout audit | P1 | Audit captures attached to the release |

### 4.7 Reliability

| ID | Requirement | Priority | Acceptance |
|---|---|---|---|
| P1-23 | Opt-in crash and hang reports (MetricKit; no third party unless needed) | P1 | A forced crash in Beta is received |
| P1-24 | Every private API checked at launch; its feature hides when missing; a Feature Health list in Settings | P1 | Simulated failure hides the feature without a crash |
| P1-25 | Remaining polling replaced by events where macOS offers them (Focus file watcher, media tick) | P2 | Resting energy stays at or below 0.5% CPU |
| P1-26 | Quality-gate script in the repo: energy sample plus layout capture of every pane and island state | P1 | `Scripts/gate.sh` outputs a pass/fail report |
| P1-27 | Real-device test day: AirPods, iPhone shortcuts, external display, lock cycle, screen recording, long idle | P0 | Checklist completed, issues filed |
| P1-28 | Unit tests for pure logic: Magnet layout, canvas geometry, voice command parser, media classifier, activity parsing | P1 | `swift test` green in the release script |

## 5. Release criteria for 1.0

All P0 items done; the five quality gates pass (energy at rest ≤ 1% CPU; visualizer only while
visible; layout audit; real-device checklist; one week of Beta with no crash); notarized DMG
downloadable from the website; licence purchase works end to end.

## 6. Decisions (3 October 2026)

| # | Decision | Outcome | Effect on the plan |
|---|---|---|---|
| 1 | Apple Developer Program | **Enrol later** | Signing, notarization, DMG and Sparkle (P1-05…10) move after the certificate. Weeks 1–3 do work that needs no certificate. |
| 2 | Store | **Decide in week 3**; merchant of record (Paddle or similar) for VAT/GST | P1-11 due week 3. Mac App Store ruled out: DisplayServices, the CGEventTap and the MediaRemote helper are not allowed there. |
| 3 | Minimum macOS | **macOS 26 Tahoe** | Liquid Glass everywhere, fewer code paths; P1-32 added. Smaller launch audience accepted. |
| 4 | Pricing | **One-time purchase; 14-day full trial that settles into a permanent free tier** | P1-29…31 added: feature tiers, free/paid map, data-safe downgrade. |
| 5 | Price | **Open.** Benchmarks: Hazel $42, Keyboard Maestro $36, BetterTouchTool $25 | Needed before the store is set up (week 3). |
| 6 | Beta group | Open | Needed by week 5. |

**Decided 6 October 2026**

| # | Decision | Outcome | Effect |
|---|---|---|---|
| 12 | What's paid | **The island is free; the paid tier is the AI layer**, named **Perch Intelligence** for now (the app and tier names will change, so both live in one place in code) | The five week 2 gates become free; gating stays for Intelligence features. Resolves 7–10 |
| 13 | AI compute | **Open, direction set:** a local model shipped with Intelligence, plus a subscription for our own bundle of AI models; the user's own API key considered later | Pricing model for Intelligence waits on this |
| 2 | Store | **None yet.** Perch ships through our own installer | P1-11 stays open; Buy stays disabled |
| 5 | Price | **Later** | — |
| 1 | Apple Developer Program | **Not yet** | P1-05…10 stay blocked; the unsigned installer with "Open Anyway" continues |
| 14 | Minimum macOS | **Free app on macOS 14+; Intelligence's on-device AI on macOS 26** | Replaces P1-32's flat macOS 26 minimum |
| 16 | Crash reports | **One-click "Send Report" email** after a crash; nothing sent without a click | P1-23 |
| 17 | Feedback | **"Send Feedback…" opens an email** to the developer with version, macOS and Mac filled in | Replaces the dev-only Claude inbox in shared builds |
| 18 | Settings | **Keep 14 panes, add search**; a regroup may come later | P1-20 rescoped |
| — | Claude assistant test | Skipped for now; must pass before Phase 2 builds on it | |

**Open decisions raised in week 2** (7–10 resolved by 12 above) (gating is built but switched off until these are made):

| # | Decision | Options | Blocks |
|---|---|---|---|
| 7 | Do features that **already ship free** become paid? The proposal marks layout editing, every-app Now Playing, timers and Pomodoro, and per-AirPod battery as paid, but all four ship free in the beta. RULES §8: nothing free ever becomes paid | (a) Accept: the beta is pre-release, 1.0 sets the line. (b) Move some to free | P1-30, switching gating on |
| 8 | Every-app Now Playing | Paid as proposed; free for browsers only; or free | P1-30 |
| 9 | Free Shelf | Built as: 5 items, kept across restarts, never evicted on downgrade. The proposal said "not kept on quit", which would delete items and break P1-31 | P1-30 |
| 10 | Shipped features the map doesn't list (premium widgets, Smart Stack, clock faces, voice, Claude, insights, lock/unlock animations, Live Activities for downloads/AirDrop/recording) | Free (current default) or paid | P1-30 |
| 11 | Licence signing key: keep the development key made on 3 Oct, or make a new one when the store is set up | Keep (back it up now) or rotate (free until the first sale) | P1-11, first sale |

## 7. Risks

| Risk | Likelihood | Plan |
|---|---|---|
| Hardened runtime blocks the perl-hosted Now Playing helper | Medium | Test first (week 1); fallback to Music and Spotify scripting already works |
| Notarization rejects private framework use | Low | Private symbols are loaded at runtime, not linked; Apple notarizes for malware, not API use |
| macOS update breaks a private API | Medium | P1-24 feature checks; test on every macOS beta |
| Onboarding takes longer than planned | Medium | Ship permissions flow first, practice steps second |

## 8. Timeline (estimate, re-planned for enrolment later)

| Week | Focus |
|---|---|
| 1 | Foundations P1-01…04; macOS 26 minimum P1-32; unit tests P1-28 |
| 2 | Feature tiers and licence states P1-29, P1-31, P1-12 (offline verification with a test key) |
| 3 | Free/paid map P1-30, licence pane P1-13, store decision P1-11; onboarding starts P1-14 |
| 4 | Onboarding and permissions P1-14…16; quiet modes P1-17…19 |
| 5 | Settings and accessibility P1-20…22; reliability P1-23…26 |
| 6 | Enrol and sign: Developer ID, hardened runtime, notarization, DMG, Sparkle P1-05…10 |
| 7 | Real-device day P1-27, Beta |

Enrolment should be started by the end of week 4 so the certificate is ready for week 6.
