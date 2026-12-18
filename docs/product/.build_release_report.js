const pptxgen = require("pptxgenjs");
const React = require("react");
const RDS = require("react-dom/server");
const sharp = require("sharp");
const IO = require("react-icons/io5");
const { applyTheme } = require("/Users/nishantboora/.claude/skills/synced/f00e5275-f7b6-4f22-92ad-2cfe8bf312de_b1354658-78b4-4681-9d53-da6d08f3fbad/pptx/scripts/apply_theme.js");

const HEX = { ink: "0D0E12", white: "FFFFFF", surface: "1A1D25", muted: "A3A9B6", amber: "FF9F0A", green: "30D158", red: "FF453A", purple: "BF5AF2", blue: "0A84FF", teal: "64D2FF" };
const THEME = { name: "Perch Report", headFontFace: "Calibri", bodyFontFace: "Calibri",
  colors: { dk1: HEX.ink, lt1: HEX.white, dk2: HEX.surface, lt2: HEX.muted, accent1: HEX.amber, accent2: HEX.green, accent3: HEX.red, accent4: HEX.purple, accent5: HEX.blue, accent6: HEX.teal, hlink: HEX.blue, folHlink: HEX.purple } };
const CARD = "1A1D25", CARD2 = "232733", GREY = "8E8E93", LINE = "2C3140";
const IMG = "/private/tmp/claude-501/s/694256421171/scratchpad/rr/";
const OUT = "/Users/nishantboora/Documents/My Projects/Perch/docs/product/Perch Release Readiness Report.pptx";

const cache = {};
async function icon(name, color) {
  const k = name + color;
  if (!cache[k]) {
    const svg = RDS.renderToStaticMarkup(React.createElement(IO[name], { size: 256, color: "#" + color }));
    cache[k] = "image/png;base64," + (await sharp(Buffer.from(svg)).png().toBuffer()).toString("base64");
  }
  return cache[k];
}

(async () => {
const pres = new pptxgen();
pres.layout = "LAYOUT_WIDE";
pres.title = "Perch: release readiness report";
pres.author = "Perch";
pres.theme = { headFontFace: "Calibri", bodyFontFace: "Calibri" };
const C = pres.SchemeColor;

pres.defineSlideMaster({ title: "Title", background: { color: C.text1 }, objects: [] });
pres.defineSlideMaster({ title: "Content", background: { color: C.text1 },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: 0.6, y: 0.38, w: 12.1, h: 0.75, fontSize: 30, bold: true, color: C.background1, valign: "top", align: "left", margin: 0 }, text: "" } },
    { text: { text: "Perch · release readiness · 18 December 2026", options: { x: 0.6, y: 7.08, w: 5, h: 0.25, fontSize: 10, color: C.background2, margin: 0 } } },
  ],
  slideNumber: { x: 12.3, y: 7.08, w: 0.5, h: 0.25, fontSize: 10, color: C.background2, align: "right" } });

const T = (s, text, o) => s.addText(text, Object.assign({ isTextBox: true, margin: 0, fontSize: 16, color: C.background1, valign: "top" }, o));
const box = (s, x, y, w, h, fill, r, line) => s.addShape(r ? pres.shapes.ROUNDED_RECTANGLE : pres.shapes.RECTANGLE,
  { x, y, w, h, fill: { color: fill }, line: line ? { color: line, width: 1 } : { type: "none" }, rectRadius: r || 0 });
async function badge(s, name, fill, x, y, d) { box(s, x, y, d, d, fill, d / 2); s.addImage({ data: await icon(name, "FFFFFF"), x: x + d * 0.22, y: y + d * 0.22, w: d * 0.56, h: d * 0.56 }); }
const title = (s, t) => s.addText(t, { placeholder: "title" });
const sub = (s, t) => T(s, t, { x: 0.6, y: 0.98, w: 12.1, h: 0.35, fontSize: 15, color: C.background2 });
const content = (sec) => pres.addSlide({ masterName: "Content", sectionTitle: sec });
const bullets = (items, o) => items.map((t, k) => ({ text: t, options: Object.assign({ bullet: { indent: 14 }, breakLine: k < items.length - 1, paraSpaceAfter: 6 }, o || {}) }));
function chip(s, x, y, w, text, fill, color) { box(s, x, y, w, 0.28, fill, 0.14); T(s, text, { x, y, w, h: 0.28, fontSize: 11, bold: true, color: color || "FFFFFF", align: "center", valign: "middle" }); }
const caption = (s, text, x, y, w) => T(s, text, { x, y, w, h: 0.3, fontSize: 12, italic: true, color: GREY });
function pic(s, name, x, y, w, pw, ph) { const h = w * ph / pw; s.addImage({ path: IMG + name, x, y, w, h }); return h; }
const head = (t) => ({ text: t, options: { bold: true, color: "FFFFFF", fill: { color: LINE } } });
const cell = (t, o) => ({ text: t, options: Object.assign({ color: "D8DCE4" }, o || {}) });

// ───────────────────────── 1. Title
pres.addSection({ title: "Summary" });
{
  const s = pres.addSlide({ masterName: "Title", sectionTitle: "Summary" });
  T(s, "PERCH · REPORT", { x: 0.7, y: 0.8, w: 6, h: 0.3, fontSize: 13, bold: true, color: HEX.amber, charSpacing: 2 });
  T(s, "Ready to show, not yet ready to ship", { x: 0.7, y: 1.25, w: 6.2, h: 1.6, fontSize: 40, bold: true });
  T(s, "Where the build stands, an honest score, what must happen before the first outside users, Live Meetings, and the other features worth building next.",
    { x: 0.7, y: 3.05, w: 5.6, h: 1.4, fontSize: 17, color: C.background2 });
  const facts = [["29,010", "lines of Swift"], ["197", "automated tests"], ["7", "pages in Standard"]];
  for (let i = 0; i < 3; i++) {
    const x = 0.7 + i * 1.95;
    T(s, facts[i][0], { x, y: 4.75, w: 1.85, h: 0.6, fontSize: 30, bold: true, color: HEX.amber });
    T(s, facts[i][1], { x, y: 5.35, w: 1.85, h: 0.3, fontSize: 12.5, color: C.background2 });
  }
  T(s, "18 December 2026 · figures measured on the development Mac today unless noted", { x: 0.7, y: 6.6, w: 7, h: 0.3, fontSize: 11, color: GREY });
  pic(s, "st-detailed.png", 6.9, 1.3, 5.8, 1040, 520);
  caption(s, "Screen Time page, Detailed style: a real capture from today's build", 6.9, 4.35, 5.8);
  s.addNotes("Report for the owner. Every number in this deck was measured or counted on 18 December 2026 unless a slide says otherwise. Screenshots are unretouched captures from Perch's own window capture.");
}

// ───────────────────────── 2. The answer
{
  const s = content("Summary");
  title(s, "The answer: a friends beta soon, a real beta after signing");
  sub(s, "Perch does more than most notch apps already. What's missing is the finishing that lets a stranger install and trust it");
  const stats = [
    ["7 / 10", "as a product", "Rich, native-feeling, private. Held back by focus and energy.", HEX.green],
    ["4 / 10", "as a release", "macOS rejects it on any other Mac; no public update feed; no store.", HEX.red],
    ["7–11%", "CPU while an agent works", "Was 0.3% at rest in October; the release gate is ≤ 1%.", HEX.amber],
  ];
  for (let i = 0; i < 3; i++) {
    const [big, lab, d, col] = stats[i], x = 0.6 + i * 4.1;
    box(s, x, 1.65, 3.9, 2.55, CARD, 0.14);
    T(s, big, { x: x + 0.3, y: 1.85, w: 3.3, h: 0.9, fontSize: 48, bold: true, color: col });
    T(s, lab, { x: x + 0.3, y: 2.78, w: 3.3, h: 0.35, fontSize: 16, bold: true });
    T(s, d, { x: x + 0.3, y: 3.2, w: 3.3, h: 0.9, fontSize: 13, color: C.background2 });
  }
  box(s, 0.6, 4.5, 12.1, 2.2, CARD2, 0.14);
  T(s, "Recommendation", { x: 0.9, y: 4.7, w: 4, h: 0.35, fontSize: 16, bold: true, color: HEX.amber });
  T(s, bullets([
    "Freeze features. Fix the energy regression, commit the work, and run the real-device test day.",
    "Friends beta (5–10 people you know) on the current installer, free, for two weeks.",
    "Enrol in the Apple Developer Program, notarize, publish the update feed; then a closed beta of 25–50 with Live Meetings as its new feature.",
  ]), { x: 0.9, y: 5.1, w: 11.5, h: 1.5, fontSize: 15 });
  s.addNotes("Scores are my judgement, explained on the scorecard slide. CPU: ps sampled six times over 30 seconds with one Claude Code session working (6.8% to 11.5%). October's 0.3% was measured at rest, so the comparison is not like for like; an idle re-measure is part of the fix.");
}

// ───────────────────────── 3. What's built
pres.addSection({ title: "The build" });
{
  const s = content("The build");
  title(s, "What exists today");
  sub(s, "29,010 lines of Swift · 197 automated tests in 40 suites · 7 pages in the Standard pack · 14 Settings panes with search");
  const cols = [
    ["IoMusicalNotesOutline", HEX.pink || "FF375F", "Everyday island", "Now Playing from any app, Controls, Shelf, Today, Live Activities, lock and unlock moments, skins, voice commands"],
    ["IoPulseOutline", HEX.green, "Your Mac", "Vitals (which apps cost memory, battery and CPU, and for how long), Your Mac page, Screen Time in three styles"],
    ["IoSparklesOutline", HEX.purple, "AI Agents", "Claude Code and Codex hooks, Allow and Deny from the notch, done cards, the Agents page, five styles beside the camera"],
    ["IoGridOutline", HEX.blue, "Make it yours", "Free-form editor with snapping, welcome packs (Standard, Creator, Developer, Focus, Your Own), remembered choices"],
  ];
  const w = 2.9, gap = 0.17;
  for (let i = 0; i < cols.length; i++) {
    const [ic, col, h, d] = cols[i], x = 0.6 + i * (w + gap);
    box(s, x, 1.6, w, 2.55, CARD, 0.14);
    await badge(s, ic, col, x + 0.25, 1.82, 0.55);
    T(s, h, { x: x + 0.25, y: 2.5, w: w - 0.5, h: 0.4, fontSize: 17, bold: true });
    T(s, d, { x: x + 0.25, y: 2.92, w: w - 0.45, h: 1.2, fontSize: 12.5, color: C.background2 });
  }
  pic(s, "st-summary.png", 0.6, 4.4, 3.95, 780, 405);
  pic(s, "vitals-cpu.png", 4.75, 4.4, 4.15, 1120, 240);
  pic(s, "welcome.png", 9.1, 4.4, 2.6, 800, 680);
  caption(s, "Screen Time, Summary", 0.6, 6.5, 3.9);
  caption(s, "Vitals, remembering its CPU tab", 4.75, 5.35, 4.1);
  caption(s, "The welcome packs", 9.1, 6.65, 3.5);
  T(s, "Added this week", { x: 4.75, y: 5.75, w: 4, h: 0.3, fontSize: 13, bold: true, color: HEX.amber });
  T(s, "Screen Time page · agent step styles · welcome packs · remembered tabs · empty pages kept last", { x: 4.75, y: 6.07, w: 4.1, h: 0.65, fontSize: 12, color: C.background2 });
  s.addNotes("Line count: wc -l over Sources/*.swift. Tests: swift test, 197 tests in 40 suites, all passing on 18 December.");
}

// ───────────────────────── 4. Scorecard
{
  const s = content("The build");
  title(s, "Scorecard: 6.8 out of 10 on average");
  sub(s, "My scores, out of 10. Strong where it's about the idea and the craft; weak where it's about shipping");
  const rows = [
    ["Privacy and trust", 9, "Nothing leaves the Mac; no account; licences check offline"],
    ["Feature depth", 9, "More built than any notch app we compared, including agents"],
    ["Idea and edge", 8.5, "One notch app for music, Mac health and AI agents"],
    ["Look and feel", 8, "Native and dense; a few older widgets lag the Page Kit"],
    ["Reliability and tests", 6.5, "197 tests on logic; views and system APIs only by hand"],
    ["Ease and focus", 6, "Many options and 14 panes; packs help newcomers"],
    ["Code health", 6, "A 2,376-line controller; 4,000 changed lines not committed"],
    ["Energy", 5, "7–11% CPU while an agent works; gate is ≤ 1%"],
    ["Release readiness", 3, "Rejected by Gatekeeper; no public feed, no store"],
  ];
  const y0 = 1.6, rh = 0.55, bx = 3.3, bw = 4.6;
  for (let i = 0; i < rows.length; i++) {
    const [name, v, why] = rows[i], y = y0 + i * rh;
    const col = v >= 8 ? HEX.green : v >= 6 ? HEX.amber : HEX.red;
    T(s, name, { x: 0.6, y: y + 0.08, w: 2.6, h: 0.35, fontSize: 15, bold: true });
    box(s, bx, y + 0.14, bw, 0.24, CARD2, 0.12);
    box(s, bx, y + 0.14, bw * v / 10, 0.24, col, 0.12);
    T(s, String(v), { x: bx + bw + 0.15, y: y + 0.06, w: 0.6, h: 0.35, fontSize: 16, bold: true, color: col });
    T(s, why, { x: 8.75, y: y + 0.09, w: 4.0, h: 0.4, fontSize: 12.5, color: C.background2 });
  }
  s.addNotes("Average of the nine scores is 6.8. Green 8 and over, amber 6 to 7.9, red under 6. These are judgements, not measurements, except energy (measured) and release readiness (spctl reports rejected, origin Perch Local Signing; TeamIdentifier not set).");
}

// ───────────────────────── 5. Good
{
  const s = content("The build");
  title(s, "What's good");
  sub(s, "Worth protecting as we head to release");
  const items = [
    ["IoShieldCheckmarkOutline", HEX.green, "Private by design", "No account, no server. Licences verify offline, so Perch can't be stranded the way NotchNook's buyers were."],
    ["IoSparklesOutline", HEX.purple, "A real edge in AI agents", "Approve a command from the notch, see what an agent is doing, and still keep music and batteries in the same island."],
    ["IoColorPaletteOutline", HEX.blue, "Feels like Apple made it", "Pages share one kit (Vitals, Mac, Agents, Screen Time), with dense, useful layouts rather than decoration."],
    ["IoLayersOutline", HEX.teal, "Safe with people's data", "Every layout change is migrated once, keeps a backup, and never deletes; downgrades keep everything."],
    ["IoCheckmarkDoneOutline", HEX.amber, "Checked on screen", "Most changes were verified with real frames from the app, plus 197 tests that run before every beta build."],
    ["IoPersonOutline", "FF375F", "Starts right for each person", "Five welcome packs, from your own island to an empty one for building by drag and drop."],
  ];
  const w = 3.95, h = 2.4;
  for (let i = 0; i < items.length; i++) {
    const [ic, col, t, d] = items[i], x = 0.6 + (i % 3) * (w + 0.13), y = 1.6 + Math.floor(i / 3) * (h + 0.2);
    box(s, x, y, w, h, CARD, 0.14);
    await badge(s, ic, col, x + 0.25, y + 0.25, 0.55);
    T(s, t, { x: x + 0.95, y: y + 0.32, w: w - 1.15, h: 0.45, fontSize: 17, bold: true });
    T(s, d, { x: x + 0.25, y: y + 1.0, w: w - 0.5, h: 1.3, fontSize: 13.5, color: C.background2 });
  }
}

// ───────────────────────── 6. Bad
{
  const s = content("The build");
  title(s, "What's not good");
  sub(s, "Ordered by how much each one blocks the first outside users");
  const rows = [
    [head("Problem"), head("Evidence"), head("What it costs")],
    [cell("Won't open on other Macs", { bold: true, color: "FFFFFF" }), cell("spctl: rejected, origin “Perch Local Signing”; no Team ID"), cell("Every tester must click Open Anyway; strangers won't")],
    [cell("Energy regression", { bold: true, color: "FFFFFF" }), cell("6.8–11.5% CPU, 87 MB, with one agent working. Causes: a repeating spinner animation and polling the Claude app every second"), cell("Battery drain is exactly what Vitals warns people about")],
    [cell("Work not saved anywhere else", { bold: true, color: "FFFFFF" }), cell("Last commit 15 Dec; 67 changed or new files (+4,031 / −1,203 lines in tracked files)"), cell("One disk problem loses weeks of work")],
    [cell("Built but never tried for real", { bold: true, color: "FFFFFF" }), cell("Chat-app Stop button, Codex connection, Focus and call quiet path, AirPods, real lock cycle, external display"), cell("Surprises land on testers instead of us")],
    [cell("Too much at once", { bold: true, color: "FFFFFF" }), cell("Skins, voice, Jarvis, Smart Stack, 14 Settings panes beside the core"), cell("A blurry first impression and more to maintain")],
    [cell("Docs out of date", { bold: true, color: "FFFFFF" }), cell("Phase 1 status page last updated 3 October"), cell("Decisions get re-asked; the plan drifts")],
  ];
  s.addTable(rows, { x: 0.6, y: 1.6, w: 12.1, colW: [2.8, 5.6, 3.7], fontSize: 13, fill: { color: CARD }, border: { type: "solid", pt: 0.75, color: LINE }, rowH: [0.42, 0.62, 0.78, 0.62, 0.78, 0.62, 0.5], valign: "middle", margin: 0.08 });
  s.addNotes("Energy sample: ps -o %cpu,rss every 5 s for 30 s. sample(1) over 4 s showed the main thread about 12% busy, mostly Core Animation commits driven by a repeating SwiftUI animation, plus ChatAppWatch polling the Accessibility tree every second.");
}

// ───────────────────────── 7. My own work
{
  const s = content("The build");
  title(s, "Rating my own work this cycle: 7 out of 10");
  sub(s, "You asked how I'd score myself, so here it is plainly");
  box(s, 0.6, 1.6, 5.95, 3.55, CARD, 0.14);
  await badge(s, "IoThumbsUpOutline", HEX.green, 0.85, 1.85, 0.55);
  T(s, "Done well", { x: 1.55, y: 1.92, w: 4, h: 0.4, fontSize: 18, bold: true, color: HEX.green });
  T(s, bullets([
    "Checked most changes on screen with real frames, not just by building",
    "Tests went from 178 to 197 as features landed",
    "Your preferences were backed up and restored around every test",
    "Found the energy regression myself and traced its cause",
    "Never touched your music, and asked before removing anything",
  ]), { x: 0.9, y: 2.55, w: 5.4, h: 2.5, fontSize: 14.5 });
  box(s, 6.75, 1.6, 5.95, 3.55, CARD, 0.14);
  await badge(s, "IoThumbsDownOutline", HEX.red, 7.0, 1.85, 0.55);
  T(s, "Should have done better", { x: 7.7, y: 1.92, w: 4.8, h: 0.4, fontSize: 18, bold: true, color: HEX.red });
  T(s, bullets([
    "Added animations and polling without measuring CPU: the regression is mine",
    "You had to correct the album-art spacing and the timer idea before they were right",
    "Some features are proven only by tests: Codex, the chat-app watch",
    "Let a large amount of work pile up uncommitted (waiting on your go-ahead, but I should have flagged it sooner)",
  ]), { x: 7.05, y: 2.55, w: 5.4, h: 2.5, fontSize: 14.5 });
  box(s, 0.6, 5.4, 12.1, 1.25, CARD2, 0.14);
  await badge(s, "IoSpeedometerOutline", HEX.amber, 0.85, 5.72, 0.6);
  T(s, "What changes from now", { x: 1.7, y: 5.6, w: 10, h: 0.35, fontSize: 16, bold: true, color: HEX.amber });
  T(s, "Every change that animates or polls gets a CPU measurement before I call it done, and the figure goes in my report next to the screenshot.", { x: 1.7, y: 5.98, w: 10.8, h: 0.6, fontSize: 14 });
  s.addNotes("The fix for the process gap: run the energy gate after every feature that animates or polls, and report the CPU figure alongside the screenshot.");
}

// ───────────────────────── 8. Plan status
pres.addSection({ title: "Release" });
{
  const s = content("Release");
  title(s, "What we planned before release, and where it stands");
  sub(s, "The Phase 1 “ship-ready” plan from October, checked against the code and commit history today");
  const done = [
    "Version control, Debug-only test hooks, README (P1-01…04)",
    "Licence states, gating, data-safe downgrade (P1-12, 29–31)",
    "Welcome tour, permissions, starting layouts, now packs (P1-14…16)",
    "Quiet modes for full screen and sharing (P1-17…19)",
    "Settings search, accessibility, Feature Health (P1-20, 21, 24)",
    "Crash and feedback by email; one-click installer; built-in updater (P1-23)",
  ];
  const open = [
    ["Apple Developer ID, hardened runtime, notarization, signed DMG (P1-05…08)", HEX.red],
    ["Public update feed: the updater works, the feed repo doesn't exist (P1-09, 10)", HEX.red],
    ["Store and Buy (P1-11): decided “none yet”, the island stays free", HEX.amber],
    ["Light mode and external display audit (P1-22)", HEX.amber],
    ["Polling to events, energy gate script (P1-25, 26)", HEX.red],
    ["Real-device test day (P1-27)", HEX.red],
  ];
  box(s, 0.6, 1.6, 5.95, 5.05, CARD, 0.14);
  T(s, "Done", { x: 0.9, y: 1.8, w: 3, h: 0.4, fontSize: 18, bold: true, color: HEX.green });
  for (let i = 0; i < done.length; i++) {
    const y = 2.35 + i * 0.7;
    s.addImage({ data: await icon("IoCheckmarkCircle", HEX.green), x: 0.9, y: y + 0.02, w: 0.3, h: 0.3 });
    T(s, done[i], { x: 1.35, y, w: 5.0, h: 0.62, fontSize: 13.5 });
  }
  box(s, 6.75, 1.6, 5.95, 5.05, CARD, 0.14);
  T(s, "Still open", { x: 7.05, y: 1.8, w: 3, h: 0.4, fontSize: 18, bold: true, color: HEX.red });
  for (let i = 0; i < open.length; i++) {
    const y = 2.35 + i * 0.7;
    s.addImage({ data: await icon("IoEllipseOutline", open[i][1]), x: 7.05, y: y + 0.02, w: 0.3, h: 0.3 });
    T(s, open[i][0], { x: 7.5, y, w: 5.0, h: 0.62, fontSize: 13.5 });
  }
  s.addNotes("Done items come from merge commits on 3–7 October (P1 numbers in their messages). The licence pane (P1-13) isn't named in any commit, so it isn't counted either way. Red: blocks outside users. Amber: should be done before 1.0.");
}

// ───────────────────────── 9. Must-fix checklist
{
  const s = content("Release");
  title(s, "Before anyone else uses it: seven must-dos");
  sub(s, "About three working days for 1–5; 6 and 7 depend on Apple's enrolment, usually a few days");
  const items = [
    ["1", "Commit and push today's work", "Your call: 67 files exist only on this Mac", HEX.red],
    ["2", "Fix the energy regression", "Cheaper spinner; poll chat apps only while open; target ≤ 1% at rest, ≤ 2% while an agent works", HEX.red],
    ["3", "Real-device test day", "AirPods, iPhone, external display, real lock, screen recording, long idle, Codex, a Zoom call", HEX.red],
    ["4", "Feature freeze and a Labs switch", "Hide skins, Jarvis and other experiments by default for testers", HEX.amber],
    ["5", "Refresh the share kit", "Installer readme, what's new, how to send feedback, a privacy note", HEX.amber],
    ["6", "Developer ID and notarization", "$99 a year; opens with no warning on any Mac", HEX.red],
    ["7", "Publish the update feed", "So every tester gets fixes the same day", HEX.red],
  ];
  for (let i = 0; i < items.length; i++) {
    const [n, t, d, col] = items[i], col2 = i < 4 ? 0 : 1, row = i < 4 ? i : i - 4;
    const x = 0.6 + col2 * 6.15, y = 1.6 + row * 1.25;
    box(s, x, y, 5.95, 1.1, CARD, 0.14);
    box(s, x + 0.22, y + 0.25, 0.6, 0.6, col, 0.3);
    T(s, n, { x: x + 0.22, y: y + 0.25, w: 0.6, h: 0.6, fontSize: 20, bold: true, align: "center", valign: "middle" });
    T(s, t, { x: x + 1.05, y: y + 0.15, w: 4.7, h: 0.4, fontSize: 16, bold: true });
    T(s, d, { x: x + 1.05, y: y + 0.55, w: 4.7, h: 0.5, fontSize: 12.5, color: C.background2 });
  }
  box(s, 6.75, 5.35, 5.95, 1.1, CARD2, 0.14);
  T(s, "Red blocks testers. Amber makes the beta worth running.", { x: 7.0, y: 5.6, w: 5.5, h: 0.6, fontSize: 14, italic: true, color: C.background2 });
}

// ───────────────────────── 10. Release path
{
  const s = content("Release");
  title(s, "The path: three small rings of people, then 1.0");
  sub(s, "Each step widens the circle only when the one before has run cleanly");
  const steps = [
    ["Stabilise", "This week", "Must-dos 1–5. No new features.", HEX.amber, "Exit: ≤ 1% CPU at rest, test day passed"],
    ["Friends beta", "2 weeks", "5–10 people you know. Current installer with Open Anyway; free; feedback by email.", HEX.green, "Exit: no crash for a week, top 5 issues fixed"],
    ["Closed beta", "3–4 weeks", "25–50 people. Signed and notarized, auto-updates, Live Meetings as the new feature.", HEX.blue, "Exit: the five 1.0 quality gates pass"],
    ["1.0", "After that", "Public download. The island free; Perch Intelligence (the AI layer) priced later.", HEX.purple, "Exit: store live when Intelligence is ready"],
  ];
  const w = 2.9;
  for (let i = 0; i < steps.length; i++) {
    const [t, when, d, col, exit] = steps[i], x = 0.6 + i * (w + 0.17);
    s.addShape(pres.shapes.CHEVRON, { x, y: 1.65, w, h: 0.7, fill: { color: col }, line: { type: "none" } });
    T(s, t, { x: x + 0.35, y: 1.65, w: w - 0.7, h: 0.7, fontSize: 17, bold: true, valign: "middle" });
    box(s, x, 2.55, w, 3.0, CARD, 0.14);
    T(s, when.toUpperCase(), { x: x + 0.22, y: 2.75, w: w - 0.4, h: 0.3, fontSize: 12, bold: true, color: col, charSpacing: 1 });
    T(s, d, { x: x + 0.22, y: 3.1, w: w - 0.44, h: 1.4, fontSize: 14 });
    T(s, exit, { x: x + 0.22, y: 4.6, w: w - 0.44, h: 0.8, fontSize: 12.5, italic: true, color: C.background2 });
  }
  box(s, 0.6, 5.8, 12.1, 0.9, CARD2, 0.14);
  T(s, "Why not straight to strangers? Gatekeeper blocks the app today, and a first impression of a warning dialog plus a warm laptop is hard to undo.",
    { x: 0.9, y: 5.98, w: 11.5, h: 0.6, fontSize: 14 });
  s.addNotes("The five 1.0 quality gates are from the PRD: energy at rest ≤ 1% CPU; visualizer only while visible; layout audit; real-device checklist; one week of beta with no crash.");
}

// ───────────────────────── 11. Beta plan
{
  const s = content("Release");
  title(s, "Who tests, for how long, and what we watch");
  sub(s, "Recruit one group per welcome pack, so each pack gets real use");
  const groups = [
    ["IoCodeSlashOutline", HEX.purple, "Developers", "4", "Use Claude Code or Codex daily. Test Agents, Vitals, the Developer pack"],
    ["IoMusicalNotesOutline", "FF375F", "Creators", "3", "Music on all day, lots of files. Test Now Playing, Shelf, the Creator pack"],
    ["IoSchoolOutline", HEX.teal, "Students", "3", "Long sessions and calls. Test Screen Time, Today, the Focus pack"],
  ];
  for (let i = 0; i < groups.length; i++) {
    const [ic, col, t, n, d] = groups[i], y = 1.6 + i * 1.3;
    box(s, 0.6, y, 6.2, 1.15, CARD, 0.14);
    await badge(s, ic, col, 0.85, y + 0.28, 0.6);
    T(s, t, { x: 1.65, y: y + 0.18, w: 3.5, h: 0.4, fontSize: 17, bold: true });
    T(s, d, { x: 1.65, y: y + 0.58, w: 4.3, h: 0.5, fontSize: 12.5, color: C.background2 });
    T(s, n, { x: 5.9, y: y + 0.2, w: 0.7, h: 0.7, fontSize: 32, bold: true, color: col, align: "right" });
  }
  box(s, 7.0, 1.6, 5.7, 3.75, CARD, 0.14);
  T(s, "What we measure", { x: 7.3, y: 1.8, w: 5, h: 0.4, fontSize: 17, bold: true, color: HEX.amber });
  T(s, bullets([
    "Crashes and hangs (Send Report emails)",
    "CPU at rest on each tester's Mac (one-line check in the readme)",
    "Which pages and pack they keep after a week",
    "Every Allow from the notch that went wrong",
    "One question at day 7: would you pay for the AI layer?",
  ]), { x: 7.3, y: 2.3, w: 5.2, h: 3.0, fontSize: 14 });
  box(s, 0.6, 5.6, 12.1, 0.8, CARD2, 0.14);
  T(s, "Free for everyone in the beta. Two weeks each ring. A shared list of issues, fixed in order of how many people hit them.",
    { x: 0.9, y: 5.78, w: 11.5, h: 0.45, fontSize: 14.5 });
}

// ───────────────────────── 12. Live Meetings spec
pres.addSection({ title: "Next features" });
{
  const s = content("Next features");
  title(s, "Live Meetings: the island becomes your call controls");
  sub(s, "Your idea, and the strongest next feature: everyone has calls, and today Perch only offers a Join button before one");
  const feats = [
    ["IoRadioOutline", HEX.green, "Knows you're on a call", "macOS 14.2+ reports which app is using the microphone: Zoom, Meet in a browser, Teams, FaceTime, Slack huddles"],
    ["IoMicOffOutline", HEX.red, "One mute for every app", "Mutes the microphone itself, shown big and true on the island. ⌃⌥M from anywhere"],
    ["IoVolumeHighOutline", HEX.amber, "“You're talking while muted”", "Optional and off by default: needs microphone permission to read the input level"],
    ["IoTimeOutline", HEX.blue, "Timer and what's next", "Call length, the next meeting in 4 minutes, Join for it; alerts held until you hang up"],
    ["IoExitOutline", HEX.purple, "Leave and camera", "Camera on or off (public CoreMediaIO), Leave through each app's own shortcut where it has one"],
    ["IoDocumentTextOutline", HEX.teal, "After the call", "How long it ran, and the meeting's links dropped on the Shelf"],
  ];
  for (let i = 0; i < feats.length; i++) {
    const [ic, col, t, d] = feats[i], x = 0.6 + (i % 2) * 6.15, y = 1.6 + Math.floor(i / 2) * 1.6;
    box(s, x, y, 5.95, 1.45, CARD, 0.14);
    await badge(s, ic, col, x + 0.25, y + 0.3, 0.55);
    T(s, t, { x: x + 1.0, y: y + 0.2, w: 4.75, h: 0.4, fontSize: 16, bold: true });
    T(s, d, { x: x + 1.0, y: y + 0.62, w: 4.75, h: 0.75, fontSize: 12.5, color: C.background2 });
  }
  T(s, "Not proposed: recording or transcribing other people. That needs everyone's consent and is a different product.", { x: 0.6, y: 6.5, w: 12.1, h: 0.3, fontSize: 12.5, italic: true, color: GREY });
  s.addNotes("Feasibility from the October Next Bets brief: CoreAudio names the process using audio input since macOS 14.2; the system microphone mute is a public CoreAudio property; camera in use is a public CoreMediaIO property. Leave and hand-raise depend on each app's keyboard shortcuts; where an app has none, Perch brings the call window forward instead.");
}

// ───────────────────────── 13. Live Meetings mockup
{
  const s = content("Next features");
  title(s, "How it could look");
  sub(s, "Mockup, not built. Three moments in one call");
  const island = (y, w, h) => box(s, 6.65 - w / 2, y, w, h, "000000", 0.32, "3A3F4C");
  const moments = [
    ["On a call", "Beside the camera: the app and the time; the mic state opposite"],
    ["Talking while muted", "The mic side turns red and says so, for a few seconds"],
    ["Hover", "The controls drop down: mute, camera, leave, and what's next"],
  ];
  // 1 resting in call
  island(1.65, 6.2, 0.62);
  box(s, 5.55, 1.65, 2.2, 0.45, "0D0E12", 0.12);
  s.addImage({ data: await icon("IoVideocam", HEX.green), x: 3.85, y: 1.8, w: 0.3, h: 0.3 });
  T(s, "Zoom  24:16", { x: 4.25, y: 1.78, w: 1.6, h: 0.35, fontSize: 14, bold: true });
  s.addImage({ data: await icon("IoMic", "FFFFFF"), x: 8.2, y: 1.8, w: 0.3, h: 0.3 });
  T(s, "Live", { x: 8.55, y: 1.78, w: 1, h: 0.35, fontSize: 14, bold: true, color: HEX.green });
  // 2 talking while muted
  island(2.75, 6.2, 0.62);
  box(s, 5.55, 2.75, 2.2, 0.45, "0D0E12", 0.12);
  s.addImage({ data: await icon("IoVideocam", HEX.green), x: 3.85, y: 2.9, w: 0.3, h: 0.3 });
  T(s, "Zoom  24:31", { x: 4.25, y: 2.88, w: 1.6, h: 0.35, fontSize: 14, bold: true });
  box(s, 8.05, 2.85, 1.65, 0.42, HEX.red, 0.21);
  s.addImage({ data: await icon("IoMicOff", "FFFFFF"), x: 8.15, y: 2.91, w: 0.3, h: 0.3 });
  T(s, "You're muted", { x: 8.5, y: 2.86, w: 1.2, h: 0.4, fontSize: 12, bold: true, valign: "middle" });
  // 3 hover
  island(3.85, 6.2, 2.4);
  box(s, 5.55, 3.85, 2.2, 0.45, "0D0E12", 0.12);
  s.addImage({ data: await icon("IoVideocam", HEX.green), x: 3.85, y: 4.0, w: 0.3, h: 0.3 });
  T(s, "Zoom  24:40", { x: 4.25, y: 3.98, w: 1.6, h: 0.35, fontSize: 14, bold: true });
  T(s, "Design review", { x: 8.2, y: 3.98, w: 1.6, h: 0.35, fontSize: 13, color: C.background2 });
  const btns = [["IoMicOff", "Muted", HEX.red], ["IoVideocam", "Camera", "3A3F4C"], ["IoHandRight", "Hand", "3A3F4C"], ["IoExit", "Leave", HEX.red]];
  for (let i = 0; i < btns.length; i++) {
    const [ic, t, col] = btns[i], x = 4.05 + i * 1.25;
    box(s, x, 4.6, 0.62, 0.62, col, 0.31);
    s.addImage({ data: await icon(ic, "FFFFFF"), x: x + 0.16, y: 4.76, w: 0.3, h: 0.3 });
    T(s, t, { x: x - 0.25, y: 5.28, w: 1.12, h: 0.3, fontSize: 11, align: "center", color: C.background2 });
  }
  T(s, "Next: 1:1 with Priya in 4 min  ·  Join", { x: 4.05, y: 5.72, w: 5.2, h: 0.35, fontSize: 12.5, color: HEX.amber });
  // labels left
  for (let i = 0; i < moments.length; i++) {
    const y = [1.65, 2.75, 3.85][i];
    T(s, moments[i][0], { x: 0.6, y: y + 0.05, w: 2.8, h: 0.35, fontSize: 15, bold: true, color: HEX.amber });
    T(s, moments[i][1], { x: 0.6, y: y + 0.42, w: 2.85, h: 0.8, fontSize: 12, color: C.background2 });
  }
  box(s, 10.0, 1.65, 2.7, 2.75, CARD, 0.14);
  T(s, "Size of the job", { x: 10.2, y: 1.85, w: 2.3, h: 0.35, fontSize: 15, bold: true });
  T(s, bullets(["About 1–2 weeks", "Reuses quiet modes, Meetings' Join and the Shelf", "One new permission, only for “talking while muted”"]), { x: 10.2, y: 2.3, w: 2.35, h: 2.0, fontSize: 13 });
  s.addNotes("Names, times and meeting titles are examples. The black shapes stand for the island; the dark rounded block in the middle is the camera housing.");
}

// ───────────────────────── 14. Other features
{
  const s = content("Next features");
  title(s, "Other features worth building, ranked");
  sub(s, "Value to the people in the beta against the size of the job. None of these before the friends beta");
  const rows = [
    [head("#"), head("Feature"), head("Why people would care"), head("Size"), head("When")],
    [cell("1"), cell("Live Meetings", { bold: true, color: "FFFFFF" }), cell("Every tester has calls; one mute for every app"), cell("1–2 wk"), cell("Closed beta", { color: HEX.green })],
    [cell("2"), cell("Clipboard history in the Shelf", { bold: true, color: "FFFFFF" }), cell("Used dozens of times a day; most rivals have it"), cell("1 wk"), cell("Closed beta", { color: HEX.green })],
    [cell("3"), cell("Agents, phase 2", { bold: true, color: "FFFFFF" }), cell("Open the exact terminal tab; Cursor and Gemini; an away summary"), cell("1–2 wk"), cell("1.0")],
    [cell("4"), cell("Shortcuts and Siri actions", { bold: true, color: "FFFFFF" }), cell("“Mute my mic”, “start a focus”: Apple-native, cheap"), cell("3–4 days"), cell("1.0")],
    [cell("5"), cell("Perch as an MCP server", { bold: true, color: "FFFFFF" }), cell("Any AI tool can show progress and ask approval in the notch"), cell("2 wk"), cell("1.x")],
    [cell("6"), cell("Focus sessions", { bold: true, color: "FFFFFF" }), cell("Timer, Screen Time goal and a quiet island in one switch"), cell("1 wk"), cell("1.x")],
    [cell("7"), cell("iCloud sync of layouts", { bold: true, color: "FFFFFF" }), cell("Same island on every Mac; no server of ours"), cell("2 wk"), cell("Later")],
  ];
  s.addTable(rows, { x: 0.6, y: 1.6, w: 12.1, colW: [0.5, 3.1, 5.2, 1.4, 1.9], fontSize: 13.5, fill: { color: CARD }, border: { type: "solid", pt: 0.75, color: LINE }, rowH: 0.56, valign: "middle", margin: 0.08 });
  T(s, "Parked: Markets (on hold), more skins, the iPhone app, trackpad and scrolling tools.", { x: 0.6, y: 6.25, w: 12.1, h: 0.3, fontSize: 12.5, italic: true, color: GREY });
  s.addNotes("Sizes are rough estimates for one developer working with me. Sources for 4 to 7: the October Next Bets brief.");
}

// ───────────────────────── 15. Change / better
{
  const s = content("Next features");
  title(s, "What to change, and what to make better");
  sub(s, "Product and process, not just code");
  const cols = [
    ["Change", HEX.red, [
      "Tell one story: music, your Mac's health, and your AI agents. Everything else goes under Labs",
      "Commit after each feature you approve, so nothing big waits on one Mac",
      "Bring the status page up to date every Friday",
    ]],
    ["Make better", HEX.green, [
      "An energy gate after every change that animates or polls, with the CPU figure in my report",
      "Split the 2,376-line NotchController into diagnostics, gestures and pages",
      "Bring older widgets up to the Page Kit, as Screen Time was",
      "A test matrix: notch and no notch, light and dark, external display",
    ]],
  ];
  for (let i = 0; i < 2; i++) {
    const [t, col, items] = cols[i], x = 0.6 + i * 6.15;
    box(s, x, 1.6, 5.95, 3.4, CARD, 0.14);
    T(s, t, { x: x + 0.3, y: 1.82, w: 5, h: 0.4, fontSize: 19, bold: true, color: col });
    T(s, bullets(items), { x: x + 0.3, y: 2.4, w: 5.35, h: 2.5, fontSize: 15 });
  }
  box(s, 0.6, 5.25, 12.1, 1.4, CARD2, 0.14);
  T(s, "THE STORY", { x: 0.9, y: 5.45, w: 3, h: 0.3, fontSize: 12, bold: true, color: HEX.amber, charSpacing: 1 });
  const pillars = [["Music", "FF375F"], ["Your Mac's health", HEX.green], ["Your AI agents", HEX.purple]];
  for (let i = 0; i < 3; i++) chip(s, 0.9 + i * 2.35, 5.88, 2.2, pillars[i][0], pillars[i][1]);
  T(s, "Labs, off by default: skins, voice and Jarvis, Smart Stack, clock faces", { x: 8.1, y: 5.8, w: 4.4, h: 0.5, fontSize: 13, color: C.background2 });
}

// ───────────────────────── 16. Decisions
pres.addSection({ title: "Decisions" });
{
  const s = pres.addSlide({ masterName: "Title", sectionTitle: "Decisions" });
  T(s, "DECISIONS NEEDED FROM YOU", { x: 0.7, y: 0.7, w: 8, h: 0.3, fontSize: 13, bold: true, color: HEX.amber, charSpacing: 2 });
  T(s, "Five calls unlock the beta", { x: 0.7, y: 1.1, w: 11, h: 0.8, fontSize: 36, bold: true });
  const ds = [
    ["Commit and push the current work?", "Recommended: yes, today"],
    ["Enrol in the Apple Developer Program ($99 a year)?", "Recommended: yes, now; it gates everything after friends"],
    ["Who are the 10 friends-beta testers?", "Recommended: 4 developers, 3 creators, 3 students"],
    ["Free for everyone during the beta?", "Recommended: yes; the island stays free anyway"],
    ["Live Meetings before the closed beta?", "Recommended: yes, as its headline feature"],
  ];
  for (let i = 0; i < ds.length; i++) {
    const y = 2.25 + i * 0.88;
    box(s, 0.7, y, 11.9, 0.75, CARD, 0.14);
    box(s, 0.9, y + 0.15, 0.45, 0.45, HEX.amber, 0.22);
    T(s, String(i + 1), { x: 0.9, y: y + 0.15, w: 0.45, h: 0.45, fontSize: 16, bold: true, align: "center", valign: "middle", color: HEX.ink });
    T(s, ds[i][0], { x: 1.6, y: y + 0.2, w: 6.2, h: 0.4, fontSize: 16, bold: true });
    T(s, ds[i][1], { x: 7.8, y: y + 0.21, w: 4.7, h: 0.4, fontSize: 13.5, color: C.background2 });
  }
  s.addNotes("Once these are answered, the stabilise week can start the same day.");
}

await pres.writeFile({ fileName: OUT });
await applyTheme(OUT, THEME);
console.log("ok");
})();
