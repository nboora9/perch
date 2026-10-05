// Perch Guide deck — install, features, gestures, help. Real screenshots from the app.
const pptxgen = require("pptxgenjs");
const path = require("path");
const IMG = process.argv[2];
const OUT = process.argv[3];
const dims = require("./dims.json");

const THEME = {
  name: "Perch",
  headFontFace: "Arial",
  bodyFontFace: "Arial",
  colors: {
    dk1: "111214", lt1: "FFFFFF", dk2: "3A3D44", lt2: "F2F3F5",
    accent1: "2F6BFF", accent2: "30B85C", accent3: "FF9F0A", accent4: "A259E6", accent5: "FF375F", accent6: "1FB5D6",
    hlink: "2F6BFF", folHlink: "6B4FD0",
  },
};
const HEX = THEME.colors;

const pres = new pptxgen();
pres.layout = "LAYOUT_WIDE"; // 13.333 x 7.5
pres.title = "Perch Guide";
pres.author = "Perch";
pres.theme = { headFontFace: THEME.headFontFace, bodyFontFace: THEME.bodyFontFace };
const C = pres.SchemeColor;
const W = 13.333, H = 7.5, M = 0.6;

pres.defineSlideMaster({
  title: "PERCH_DARK", background: { color: HEX.dk1 },
  objects: [{ placeholder: { options: { name: "title", type: "title", x: M, y: 0.55, w: W - 2 * M, h: 0.9, fontSize: 40, bold: true, color: C.background1, valign: "top", align: "left", margin: 0 }, text: "" } }],
  slideNumber: { x: W - 1.0, y: H - 0.5, w: 0.5, h: 0.3, fontSize: 10, color: "8A8D94", align: "right" },
});
pres.defineSlideMaster({
  title: "PERCH_CONTENT", background: { color: HEX.lt1 },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: M, y: 0.45, w: W - 2 * M, h: 0.8, fontSize: 34, bold: true, color: C.text1, valign: "top", align: "left", margin: 0 }, text: "" } },
    { text: { text: "Perch Guide · beta 0.9 · build 3", options: { x: M, y: H - 0.5, w: 4, h: 0.3, fontSize: 10, color: "8A8D94", margin: 0 } } },
  ],
  slideNumber: { x: W - 1.0, y: H - 0.5, w: 0.5, h: 0.3, fontSize: 10, color: "8A8D94", align: "right" },
});

// Places an image inside a box, keeping its aspect ratio, centred.
function img(slide, file, x, y, w, h, opts = {}) {
  const [pw, ph] = dims[file];
  const r = Math.min(w / pw, h / ph);
  const iw = pw * r, ih = ph * r;
  slide.addImage({ path: path.join(IMG, file), x: x + (w - iw) / 2, y: y + (h - ih) / 2, w: iw, h: ih, objectName: opts.name || file });
  return { x: x + (w - iw) / 2, y: y + (h - ih) / 2, w: iw, h: ih };
}
function text(slide, t, o) { slide.addText(t, Object.assign({ isTextBox: true, margin: 0, fontFace: "Arial", color: C.text1, valign: "top" }, o)); }
function caption(slide, t, x, y, w) { text(slide, t, { x, y, w, h: 0.4, fontSize: 12, color: C.text2, align: "center" }); }
function card(slide, x, y, w, h, color) {
  slide.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w, h, rectRadius: 0.14, fill: { color: color || HEX.lt2 }, line: { color: color || HEX.lt2 } });
}
function bullets(slide, items, x, y, w, h, size = 16) {
  slide.addText(items.map((t, i) => {
    const runs = Array.isArray(t) ? t : [{ text: t }];
    return runs.map((r, j) => ({ text: r.text, options: Object.assign({ bullet: j === 0 ? true : undefined, breakLine: j === runs.length - 1 && i < items.length - 1, paraSpaceAfter: 8 }, r.options || {}) }));
  }).flat(), { x, y, w, h, fontSize: size, color: C.text1, valign: "top", isTextBox: true, margin: 0 });
}
function num(slide, n, x, y, color) {
  slide.addShape(pres.shapes.OVAL, { x, y, w: 0.5, h: 0.5, fill: { color: color || HEX.accent1 }, line: { color: color || HEX.accent1 } });
  text(slide, String(n), { x, y: y + 0.02, w: 0.5, h: 0.46, fontSize: 18, bold: true, color: C.background1, align: "center", valign: "middle" });
}
const sec = (t) => pres.addSection({ title: t });

// 1 · Title
sec("Welcome");
let s = pres.addSlide({ masterName: "PERCH_DARK", sectionTitle: "Welcome" });
text(s, "Perch", { x: M, y: 1.1, w: 6, h: 1.2, fontSize: 66, bold: true, color: C.background1 });
text(s, "Your notch, doing something useful.", { x: M, y: 2.35, w: 6, h: 0.6, fontSize: 22, color: "C9CBD1" });
text(s, "Getting started guide · beta 0.9 · build 3", { x: M, y: 3.05, w: 6, h: 0.4, fontSize: 14, color: "8A8D94" });
card(s, 6.9, 1.3, 5.85, 3.0, "F2F3F5");
img(s, "glance.png", 7.05, 1.45, 5.55, 2.7);
text(s, "Install in a minute · learn it in five · every screenshot is the real app", { x: M, y: 5.6, w: 12, h: 0.5, fontSize: 16, color: "C9CBD1" });
s.addNotes("Perch turns the MacBook notch into a live island. This guide covers installing it, the main features, the gestures, and where to get help. Every screenshot is from the real app.");

// 2 · What Perch is
sec("Install");
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Welcome" });
s.addText("The notch becomes a live island", { placeholder: "title" });
bullets(s, [
  [{ text: "What's playing, ", options: { bold: true } }, { text: "from every app, with controls" }],
  [{ text: "Quick controls: ", options: { bold: true } }, { text: "brightness, volume, keyboard light" }],
  [{ text: "Live Activities: ", options: { bold: true } }, { text: "timers, downloads, AirDrop" }],
  [{ text: "Alerts: ", options: { bold: true } }, { text: "charging, AirPods, Focus" }],
  [{ text: "Widgets you arrange yourself, ", options: { bold: true } }, { text: "on every screen" }],
  [{ text: "Macs without a notch ", options: { bold: true } }, { text: "get a drawn one" }],
], M, 1.6, 5.4, 4.6, 18);
img(s, "resting.png", 6.6, 1.5, 6.1, 1.0); caption(s, "At rest: artwork and pause beside the camera", 6.6, 2.55, 6.1);
img(s, "nowplaying.png", 6.6, 3.1, 6.1, 3.2); caption(s, "Open: the Now Playing page", 6.6, 6.35, 6.1);
s.addNotes("Perch is a native Mac app. It sits over the notch and grows when there's something to show. Nothing leaves the Mac unless you start it.");

// 3 · Install steps
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Install" });
s.addText("Install in four steps", { placeholder: "title" });
const steps = [
  ["Double-click", "Install Perch.pkg. macOS says it can't check it: click Done. Expected for this early build."],
  ["Open Anyway", "System Settings › Privacy & Security › Open Anyway next to Install Perch. Once only."],
  ["Follow the installer", "Its pages explain each step. Continue › Install › your Mac password."],
  ["Perch opens", "It's on your notch. Then turn on Start Perch at login in Settings › General."],
];
steps.forEach(([t, d], i) => {
  const x = M + i * 3.07;
  card(s, x, 1.55, 2.85, 3.0);
  num(s, i + 1, x + 0.25, 1.8);
  text(s, t, { x: x + 0.25, y: 2.5, w: 2.4, h: 0.5, fontSize: 18, bold: true });
  text(s, d, { x: x + 0.25, y: 3.05, w: 2.4, h: 1.4, fontSize: 14, color: C.text2 });
});
card(s, M, 4.85, W - 2 * M, 1.6, "EAF1FF");
text(s, "Why the extra step?", { x: M + 0.3, y: 5.05, w: 4, h: 0.4, fontSize: 16, bold: true, color: "1F4FCC" });
text(s, "Perch isn't registered with Apple yet, so macOS asks you to approve it once. The installer then tells macOS to trust the installed copy, so it won't ask again. On macOS 14 you can instead right-click the installer › Open.", { x: M + 0.3, y: 5.5, w: W - 2 * M - 0.6, h: 0.9, fontSize: 14, color: C.text1 });
s.addNotes("The only unusual step is Open Anyway. That's because this early build isn't notarized by Apple yet. Approve it once and the installer handles the rest.");

// 4 · What the installer shows
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Install" });
s.addText("The installer explains itself", { placeholder: "title" });
[["installer-welcome.png", "1 · Welcome: what Perch is and what will happen"], ["installer-readme.png", "2 · Before you install: checks and permissions"], ["installer-conclusion.png", "3 · Done: three things to try first"]].forEach(([f, c], i) => {
  const x = M + i * 4.1;
  card(s, x, 1.45, 3.85, 4.7);
  img(s, f, x + 0.15, 1.6, 3.55, 4.4);
  caption(s, c, x, 6.25, 3.85);
});
s.addNotes("These are the installer's own pages. It checks for macOS 14 or later, Apple silicon or Intel, and the system component Now Playing uses. It quits an older Perch, installs into Applications, clears the download quarantine and opens Perch.");

// 5 · Permissions
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Install" });
s.addText("Permissions, only when needed", { placeholder: "title" });
const rows = [["Permission", "Used for", "Without it"],
  ["Accessibility", "Volume and brightness keys, gestures, shortcuts", "System HUDs stay; the island works"],
  ["Calendars", "Calendar widget, what's next", "Calendar pieces hide"],
  ["Bluetooth", "Device alerts and batteries", "No device alerts"],
  ["Microphone, Speech", "Voice commands", "Voice is off"],
  ["System Audio (optional)", "Real-audio visualizer", "Rhythm visualizer instead"]];
s.addTable(rows.map((r, i) => r.map(c => ({ text: c, options: { bold: i === 0, fontSize: 14, color: i === 0 ? HEX.lt1 : HEX.dk1, fill: { color: i === 0 ? HEX.dk1 : (i % 2 ? HEX.lt2 : HEX.lt1) } } }))),
  { x: M, y: 1.5, w: 8.2, colW: [2.2, 3.4, 2.6], rowH: 0.55, border: { type: "solid", pt: 0.5, color: "D6D8DD" }, margin: 0.08 });
card(s, 9.2, 1.5, 3.55, 3.3, "EAF7EE");
text(s, "Private by design", { x: 9.45, y: 1.75, w: 3.1, h: 0.4, fontSize: 18, bold: true, color: "1E7A44" });
text(s, "Nothing you do in Perch leaves your Mac. Usage insights stay on it. A Claude key, if you add one, lives in your Keychain.", { x: 9.45, y: 2.25, w: 3.1, h: 2.4, fontSize: 14 });
s.addNotes("Perch asks for each permission the first time you use the feature that needs it, and keeps working without it. The first time it opens, Settings opens on General to point you at Accessibility.");

// 5b · Updates
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Install" });
s.addText("Perch keeps itself up to date", { placeholder: "title" });
img(s, "update-alert.png", M, 1.45, 5.6, 1.2); caption(s, "When an update arrives, one line on the island", M, 2.7, 5.6);
bullets(s, [
  [{ text: "Install: ", options: { bold: true } }, { text: "menu bar icon › Install Update…, or Settings › General" }],
  [{ text: "Safe: ", options: { bold: true } }, { text: "every update is signed; Perch opens only ones it can verify" }],
  [{ text: "Familiar: ", options: { bold: true } }, { text: "the same installer opens; Perch reopens with your layout intact" }],
  [{ text: "Your choice: ", options: { bold: true } }, { text: "Check Now, or turn automatic checks off" }],
], M, 3.35, 5.6, 3.0, 16);
img(s, "settings-general.jpg", 6.6, 1.35, 6.1, 5.0); caption(s, "Settings › General › Updates", 6.6, 6.4, 6.1);
s.addNotes("About once a day Perch checks a small signed file for a newer version. No approval in System Settings is needed for updates.");

// 6 · First five minutes
sec("Use");
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Use" });
s.addText("Three moves cover almost everything", { placeholder: "title" });
[["Rest the pointer", "on the notch: a Glance with music, date, volume and time", "glance.png"],
 ["Click the notch", "or pull down with two fingers: pages open; swipe to move", "system-network.png"],
 ["Pull down on the right", "or press ⌃⌥C: Controls", "controls.png"]].forEach(([t, d, f], i) => {
  const x = M + i * 4.1;
  num(s, i + 1, x, 1.5, [HEX.accent1, HEX.accent4, HEX.accent2][i]);
  text(s, t, { x: x + 0.65, y: 1.52, w: 3.3, h: 0.45, fontSize: 18, bold: true });
  text(s, d, { x, y: 2.15, w: 3.85, h: 0.8, fontSize: 14, color: C.text2 });
  card(s, x, 3.05, 3.85, 2.6);
  img(s, f, x + 0.2, 3.2, 3.45, 2.3);
});
s.addNotes("Rest, click, pull down on the right. Settings and Edit Island are in the Perch icon in the menu bar near the clock.");

// 7 · Gestures
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Use" });
s.addText("Gestures and shortcuts", { placeholder: "title" });
const g = [["Rest the pointer", "Glance"], ["Click", "Open or close"], ["Press and hold", "Voice command"], ["Pull down, left or middle", "Open the island"], ["Pull down on the right", "Controls"], ["Two-finger swipe left / right", "Next / previous page"], ["Swipe up · pinch closed", "Close"], ["Pinch open", "Controls"], ["⌥ + scroll over the island", "Volume"]];
s.addTable([["On the notch", "Does"], ...g].map((r, i) => r.map(c => ({ text: c, options: { bold: i === 0, fontSize: 14, color: i === 0 ? HEX.lt1 : HEX.dk1, fill: { color: i === 0 ? HEX.dk1 : (i % 2 ? HEX.lt2 : HEX.lt1) } } }))),
  { x: M, y: 1.45, w: 7.4, colW: [4.2, 3.2], rowH: 0.47, border: { type: "solid", pt: 0.5, color: "D6D8DD" }, margin: 0.08 });
card(s, 8.4, 1.45, 4.35, 2.3, HEX.dk1);
text(s, "Keyboard", { x: 8.65, y: 1.65, w: 3.9, h: 0.4, fontSize: 18, bold: true, color: C.background1 });
text(s, [{ text: "⌃⌥C   Controls", options: { breakLine: true } }, { text: "⌃⌥Space   Voice command", options: { breakLine: true } }, { text: "Volume / brightness keys   Perch HUD" }], { x: 8.65, y: 2.15, w: 3.9, h: 1.5, fontSize: 15, color: "E6E7EA", paraSpaceAfter: 6 });
card(s, 8.4, 4.0, 4.35, 1.6);
text(s, "Change any gesture", { x: 8.65, y: 4.2, w: 3.9, h: 0.4, fontSize: 16, bold: true });
text(s, "Settings › Gestures. Restore Defaults puts them back.", { x: 8.65, y: 4.65, w: 3.9, h: 0.8, fontSize: 14, color: C.text2 });
s.addNotes("These are the defaults. Every gesture can be reassigned in Settings, Gestures.");

// 8 · Now Playing
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Use" });
s.addText("Now Playing, from every app", { placeholder: "title" });
img(s, "nowplaying.png", M, 1.4, 6.2, 4.4); caption(s, "Artwork, live progress, visualizer, controls", M, 5.9, 6.2);
bullets(s, ["Music, Spotify, Podcasts, and songs in Safari, Chrome or any browser",
  "Shows music, not videos, unless you choose Everything",
  "Steps aside while the player is full screen",
  "Rhythm visualizer needs no permission; Real audio asks once",
  "Also in the Glance and the Smart Stack"], 7.2, 1.6, 5.5, 4.5, 17);
s.addNotes("Now Playing works across apps through the system's own Now Playing information. Settings, Media and HUDs controls sources and the visualizer.");

// 9 · Controls & HUDs
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Use" });
s.addText("Controls and HUDs", { placeholder: "title" });
img(s, "controls.png", M, 1.4, 5.2, 4.6); caption(s, "Controls: sliders and your own buttons", M, 6.05, 5.2);
img(s, "hud-volume.png", 6.4, 1.6, 6.3, 0.9); caption(s, "Volume key: the level beside the camera", 6.4, 2.55, 6.3);
img(s, "hud-brightness.png", 6.4, 3.15, 6.3, 0.9); caption(s, "Brightness key", 6.4, 4.1, 6.3);
text(s, "Replacing the system pop-ups needs Accessibility. Hold ⌥⇧ with the keys for quarter steps.", { x: 6.4, y: 4.75, w: 6.3, h: 1.0, fontSize: 15, color: C.text2 });
s.addNotes("Controls is Perch's Control Center. The buttons under the sliders can be changed in Edit Island, Controls.");

// 10 · Pages & widgets
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Use" });
s.addText("Pages of widgets", { placeholder: "title" });
[["clock-battery.png", "Clock face and Battery Health"], ["smartstack-rings.png", "Smart Stack and Mac Rings"], ["system-network.png", "System and Network"], ["shelf.png", "The Shelf"]].forEach(([f, c], i) => {
  const x = M + (i % 2) * 6.15, y = 1.35 + Math.floor(i / 2) * 2.85;
  img(s, f, x, y, 5.9, 2.3); caption(s, c, x, y + 2.32, 5.9);
});
s.addNotes("Swipe left and right between pages. Widgets: clock faces, calendar, battery health, Smart Stack, Mac Rings, System, Network, Speed Test, Storage, Activity, Shelf, and your own.");

// 11 · Arrange
sec("Make it yours");
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Make it yours" });
s.addText("Arrange the island your way", { placeholder: "title" });
img(s, "editor.png", M, 1.35, 7.4, 3.4); caption(s, "Edit Island: canvases and the palette of pieces", M, 4.8, 7.4);
bullets(s, [[{ text: "Open: ", options: { bold: true } }, { text: "menu bar icon › Edit Island…" }],
  [{ text: "Drag ", options: { bold: true } }, { text: "pieces from the palette onto the notch" }],
  [{ text: "Resize ", options: { bold: true } }, { text: "a widget from its corner dot, to any shape" }],
  [{ text: "Snap: ", options: { bold: true } }, { text: "edges and centres line up at an even gap" }],
  [{ text: "Tidy ", options: { bold: true } }, { text: "lines everything up in one click" }],
  [{ text: "Arrange ", options: { bold: true } }, { text: "resting, Glance, Controls, lock, unlock and every page" }]], 8.3, 1.45, 4.45, 5.0, 15);
s.addNotes("Everything on the island is a piece you can move. Widgets adapt their content to the size you give them.");

// 12 · Live Activities + Shelf
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Make it yours" });
s.addText("Live Activities and the Shelf", { placeholder: "title" });
card(s, M, 1.4, 5.9, 3.9);
text(s, "Live Activities", { x: M + 0.3, y: 1.6, w: 5.3, h: 0.4, fontSize: 18, bold: true });
img(s, "timer.png", M + 0.3, 2.1, 5.3, 0.9);
bullets(s, ["Timers and Pomodoro: button, right-click, or say \"set a timer for 10 minutes\"", "Downloads from your browser", "AirDrop received", "Screen recordings"], M + 0.3, 3.2, 5.3, 3.0, 15);
card(s, 6.83, 1.4, 5.9, 3.9);
text(s, "The Shelf", { x: 7.13, y: 1.6, w: 5.3, h: 0.4, fontSize: 18, bold: true });
bullets(s, ["Drag a file toward the notch: the island opens to catch it", "Drag a screenshot's floating thumbnail in; Perch keeps its own copy", "Drag items out into any app or folder", "Items stay until you remove them"], 7.13, 2.1, 5.3, 4.0, 15);
s.addNotes("Live Activities show beside the camera while something runs, like the Dynamic Island on iPhone. The Shelf is a parking spot for files and screenshots.");

// 13 · Alerts & devices
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Make it yours" });
s.addText("Quiet alerts", { placeholder: "title" });
[["alert-charging.png", "Charging, with time to full"], ["alert-airpods.png", "AirPods: each bud and the case"], ["alert-focus.png", "A Focus turning on"]].forEach(([f, c], i) => {
  const y = 1.35 + i * 1.5;
  img(s, f, M, y, 7.4, 1.0); caption(s, c, M, y + 1.02, 7.4);
});
card(s, 8.4, 1.4, 4.35, 4.6);
text(s, "iPhone too", { x: 8.65, y: 1.6, w: 3.9, h: 0.4, fontSize: 18, bold: true });
text(s, "A one-time Shortcut shares your iPhone's battery and today's activity. Settings › Live Activities has the steps. Apple Watch battery isn't available to Mac apps.", { x: 8.65, y: 2.1, w: 3.9, h: 3.6, fontSize: 15, color: C.text2 });
s.addNotes("Alerts are short and stay beside the camera. Turn each kind on or off in Settings, Alerts.");

// 14 · Voice
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Make it yours" });
s.addText("Talk to Perch", { placeholder: "title" });
card(s, M, 1.4, 6.0, 4.9, HEX.dk1);
text(s, "Press ⌃⌥Space, or press and hold the notch, then say:", { x: M + 0.3, y: 1.65, w: 5.4, h: 0.5, fontSize: 15, color: "C9CBD1" });
text(s, ["\"Volume 40\"", "\"Next song\"", "\"Set a timer for 10 minutes\"", "\"Show controls\"", "\"Open Safari\"", "\"Keep the Mac awake\"", "\"What's playing\""].map((t, i, a) => ({ text: t, options: { breakLine: i < a.length - 1 } })),
  { x: M + 0.3, y: 2.25, w: 5.4, h: 3.9, fontSize: 20, bold: true, color: C.background1, paraSpaceAfter: 6 });
bullets(s, ["Common commands work offline, on your Mac", "Join them: \"volume 20 and then next song\"", "Anything else can go to Claude with your own API key (Settings › Voice & Claude)", "Scripts and shell commands are off unless you allow them, and each waits for your click"], 7.0, 1.6, 5.7, 4.6, 16);
s.addNotes("Voice needs Microphone and Speech Recognition. Claude is optional and new in this build.");

// 15 · Lock & unlock + settings
s = pres.addSlide({ masterName: "PERCH_CONTENT", sectionTitle: "Make it yours" });
s.addText("Moments and Settings", { placeholder: "title" });
img(s, "unlock.png", M, 1.4, 6.0, 0.8); caption(s, "Unlocking: time, open padlock, date, battery", M, 2.25, 6.0);
img(s, "lock.png", M, 2.85, 6.0, 0.8); caption(s, "Locking from Perch", M, 3.7, 6.0);
text(s, "Six styles and any length, in Settings › Lock & Unlock. Previews never lock your Mac.", { x: M, y: 4.35, w: 6.0, h: 0.9, fontSize: 15, color: C.text2 });
img(s, "settings-appearance.jpg", 7.0, 1.4, 5.7, 4.6); caption(s, "Settings › Appearance: one of 14 panes", 7.0, 6.05, 5.7);
s.addNotes("Settings is in the Perch icon in the menu bar. Fourteen panes: General, Appearance, Island and Widgets, Live Activities, Hover, Lock and Unlock, Shelf and Drops, Gestures, Voice and Claude, Insights, Clock, Media and HUDs, Alerts, Siri and Feedback.");

// 16 · Help
sec("Help");
s = pres.addSlide({ masterName: "PERCH_DARK", sectionTitle: "Help" });
s.addText("Help and feedback", { placeholder: "title" });
[["Perch Help", "15 illustrated articles. Open Help › index.html in this folder."], ["Perch Tour video", "Every feature in a few minutes, narrated."], ["Something off?", "Tell whoever shared Perch with you: what you expected, what happened, a screenshot (⇧⌘5), your Mac and macOS version."], ["If Perch quits", "Click Copy on macOS's report and send it."]].forEach(([t, d], i) => {
  const x = M + (i % 2) * 6.15, y = 1.7 + Math.floor(i / 2) * 2.3;
  s.addShape(pres.shapes.ROUNDED_RECTANGLE, { x, y, w: 5.9, h: 2.0, rectRadius: 0.14, fill: { color: "1E2024" }, line: { color: "2C2F35" } });
  text(s, t, { x: x + 0.3, y: y + 0.25, w: 5.3, h: 0.45, fontSize: 19, bold: true, color: C.background1 });
  text(s, d, { x: x + 0.3, y: y + 0.8, w: 5.3, h: 1.1, fontSize: 15, color: "C9CBD1" });
});
s.addNotes("Known limits in this build: not registered with Apple yet, doesn't update itself, the lock moment can't show when locking from the keyboard.");

(async () => {
  await pres.writeFile({ fileName: OUT });
  try { const { applyTheme } = require(process.env.APPLY_THEME); await applyTheme(OUT, THEME); } catch (e) { console.log("theme:", e.message); }
  console.log("wrote", OUT);
})();
