#!/usr/bin/env python3
"""Builds the Perch Help wiki: one HTML page per article, a main page, shared CSS and a
search index. Pages work offline from the share folder and as a published link."""
import html, json, os, re, sys

OUT = sys.argv[1]
VERSION = "0.9 beta 3"

CATEGORIES = [
    ("Getting started", ["install", "first-minutes", "gestures"]),
    ("Using Perch", ["now-playing", "controls-huds", "pages-widgets", "shelf", "live-activities", "alerts-devices", "voice", "lock-unlock"]),
    ("Make it yours", ["arrange", "settings"]),
    ("Help", ["privacy", "troubleshooting"]),
]

A = {}  # slug -> dict(title, summary, image, caption, facts, body, see)

def art(slug, title, summary, image, caption, facts, body, see, keywords=""):
    A[slug] = dict(title=title, summary=summary, image=image, caption=caption, facts=facts, body=body, see=see, keywords=keywords)

def fig(src, cap, cls=""):
    return f'<figure class="thumb {cls}"><img src="images/{src}" alt="{html.escape(cap)}"><figcaption>{cap}</figcaption></figure>'

def link(slug, text=None):
    return f'<a href="{slug}.html">{text or A_TITLES[slug]}</a>'

A_TITLES = {
    "install": "Installing Perch", "first-minutes": "Your first five minutes", "gestures": "Gestures and shortcuts",
    "now-playing": "Now Playing", "controls-huds": "Controls and HUDs", "pages-widgets": "Pages and widgets",
    "shelf": "The Shelf", "live-activities": "Live Activities", "alerts-devices": "Alerts and devices",
    "voice": "Voice commands and Claude", "lock-unlock": "Lock and unlock moments", "arrange": "Arranging the island",
    "settings": "Settings", "privacy": "Permissions and privacy", "troubleshooting": "Troubleshooting and FAQ",
}
L = lambda s, t=None: link(s, t)

art("install", A_TITLES["install"],
    "Perch installs with one installer that checks your Mac, puts Perch in Applications and opens it. Because this early build isn't registered with Apple yet, macOS asks you to approve it once.",
    "installer-welcome.png", "The installer's first page",
    [("Takes", "About a minute"), ("Needs", "macOS 14 Sonoma or later"), ("Runs on", "Apple silicon and Intel"), ("Downloads", "None"), ("Version", VERSION)],
    f"""
<h2 id="steps">Install in five steps</h2>
<ol class="steps">
<li><b>Double-click <code>Install Perch.pkg</code>.</b> macOS says it can't check the installer for malicious software. That's expected for this early build. Click <b>Done</b> (or <b>OK</b>).</li>
<li><b>Open System Settings › Privacy &amp; Security.</b> Scroll down to the message about <i>Install Perch</i> and click <b>Open Anyway</b>. Enter your password if asked, then <b>Open</b>.</li>
<li><b>Follow the installer.</b> Its pages explain each step: what Perch is, what your Mac needs, and what happens next. Click <b>Continue</b>, then <b>Install</b>, and enter your Mac password.</li>
<li><b>Perch opens by itself</b> and sits on your notch, with Settings open on General so you can turn on Accessibility. The installer has already told macOS to trust this copy, so you won't be asked again.</li>
<li><b>Turn on "Start Perch at login"</b> in {L('settings','Settings')} › General, so it's there every time.</li>
</ol>
<div class="note">On macOS 14 Sonoma you can instead right-click the installer, choose <b>Open</b>, then <b>Open</b> again.</div>
<h2 id="checks">What the installer checks</h2>
<table class="wikitable"><tr><th>Check</th><th>If it fails</th></tr>
<tr><td>macOS 14 or later</td><td>The installer explains and stops; nothing is changed</td></tr>
<tr><td>Apple silicon or Intel</td><td>Both are supported natively</td></tr>
<tr><td>The system component Now Playing uses</td><td>A warning: Perch still installs and shows Music and Spotify</td></tr>
<tr><td>Disk space (about 20 MB)</td><td>macOS tells you before installing</td></tr></table>
<h2 id="pages">What you'll see</h2>
<div class="gallery">{fig('installer-welcome.png','Welcome: what Perch is and what the installer will do')}{fig('installer-readme.png','Before you install: requirements and permissions')}{fig('installer-conclusion.png','Done: three things to try first')}</div>
<h2 id="update">Updates</h2>
<p>Perch updates itself. About once a day it checks for a new version; when there is one, a line appears on the island and the menu bar icon shows <b>Install Update…</b>.</p>
{fig('update-alert.png','An update has arrived')}
<p>Click <b>Install Update…</b> (or Settings › General › <b>Install Update</b>). Perch downloads the update, checks it's genuinely from us, and opens the same installer you used. Click through it; Perch reopens with your layout and settings unchanged. You won't be asked to approve it in System Settings again.</p>
<p>Check any time with Settings › General › <b>Check Now</b>, or turn automatic checks off there.</p>
{fig('settings-general.jpg','Settings › General › Updates')}
<h2 id="remove">Removing Perch</h2>
<p>Click the Perch icon in the menu bar › <b>Quit Perch</b>, then drag <b>Perch</b> from Applications to the Bin. To also remove its settings and Shelf, delete <code>~/Library/Application Support/Perch</code>.</p>
""", ["first-minutes", "privacy", "troubleshooting"], "setup gatekeeper open anyway pkg requirements uninstall update")

art("first-minutes", A_TITLES["first-minutes"],
    "Three moves cover almost everything: rest the pointer on the notch, click it, and pull down on its right side.",
    "glance.png", "The Glance: rest the pointer on the notch",
    [("Glance", "Rest the pointer"), ("Open", "Click, or pull down"), ("Controls", "Pull down on the right, or ⌃⌥C"), ("Settings", "Menu bar icon › Settings")],
    f"""
<div class="note">The first time Perch opens, Settings opens with it, on General. If it says the volume and brightness keys need Accessibility, click <b>Open Accessibility Settings</b> and switch Perch on.</div>
<h2 id="rest">1 · Rest the pointer on the notch</h2>
<p>The island swells into a <b>Glance</b>: what's playing with its controls, the date, a volume slider and the time. Move away and it folds back.</p>
<div class="gallery">{fig('resting.png','At rest while music plays: artwork and pause beside the camera')}{fig('glance.png','The Glance')}</div>
<h2 id="open">2 · Click the notch</h2>
<p>The island opens into <b>pages</b>. Swipe left and right with two fingers to move between them; the dots at the bottom show where you are. Click again, swipe up, or move away to close. See {L('pages-widgets')}.</p>
{fig('nowplaying.png','An open page: Now Playing','wide')}
<h2 id="controls">3 · Pull down on the right side</h2>
<p>Like Control Center on iPhone: brightness, volume and keyboard light, plus quick buttons. Or press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> anywhere. See {L('controls-huds')}.</p>
<h2 id="menu">The menu bar icon</h2>
<p>A small Perch icon sits near the clock. It has <b>Open the island</b>, <b>Edit Island…</b>, <b>Settings…</b> and <b>Quit Perch</b>.</p>
<h2 id="next">Next</h2>
<ul><li>Make it yours: {L('arrange')}</li><li>All the moves: {L('gestures')}</li><li>Start at login: {L('settings')} › General</li></ul>
""", ["gestures", "pages-widgets", "arrange"], "quick start basics glance open")

art("gestures", A_TITLES["gestures"],
    "Every gesture on the notch can be changed in Settings › Gestures. These are the defaults.",
    "settings-gestures.jpg", "Settings › Gestures",
    [("Trackpad", "Two fingers on the notch"), ("Keyboard", "⌃⌥C, ⌃⌥Space"), ("Change them", "Settings › Gestures")],
    f"""
<h2 id="pointer">Pointer</h2>
<table class="wikitable"><tr><th>Do this on the notch</th><th>What happens</th></tr>
<tr><td>Rest the pointer</td><td>Glance (swell)</td></tr><tr><td>Click</td><td>Open or close the island</td></tr>
<tr><td>Double-click</td><td>Nothing (assign one)</td></tr><tr><td>Press and hold</td><td>Voice command</td></tr></table>
<h2 id="trackpad">Trackpad (two fingers)</h2>
<table class="wikitable"><tr><th>Do this on the notch</th><th>What happens</th></tr>
<tr><td>Pull down, left or middle</td><td>Open the island</td></tr><tr><td>Pull down on the right side</td><td>Controls</td></tr>
<tr><td>Swipe left</td><td>Next page</td></tr><tr><td>Swipe right</td><td>Previous page</td></tr>
<tr><td>Swipe up</td><td>Close the island</td></tr><tr><td>Pinch open</td><td>Controls</td></tr><tr><td>Pinch closed</td><td>Close the island</td></tr>
<tr><td>⌥ + scroll over the island</td><td>Volume (or brightness: Settings › Gestures)</td></tr></table>
<h2 id="keys">Keyboard</h2>
<table class="wikitable"><tr><th>Keys</th><th>What happens</th></tr>
<tr><td><kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd></td><td>Controls, on the screen you're using</td></tr>
<tr><td><kbd>⌃</kbd><kbd>⌥</kbd><kbd>Space</kbd></td><td>Start or stop a voice command</td></tr>
<tr><td>Volume and brightness keys</td><td>Perch's HUD instead of the system one (needs Accessibility)</td></tr></table>
<h2 id="change">Changing a gesture</h2>
<p>{L('settings','Settings')} › Gestures lists every gesture with a menu of actions: open, close, next page, Controls, play/pause, volume, brightness, keep awake, Dark Mode, lock screen, voice, Edit Island and more. <b>Restore Defaults</b> puts them back.</p>
""", ["first-minutes", "controls-huds", "voice"], "swipe pinch click hotkey keyboard shortcut trackpad mouse")

art("now-playing", A_TITLES["now-playing"],
    "Perch shows what's playing from every app — Music, Spotify, Podcasts, and songs in Safari, Chrome or any browser — with artwork, progress and controls.",
    "nowplaying.png", "The Now Playing page",
    [("Sources", "Every app"), ("Shows", "Music by default; videos optional"), ("Full screen", "Stays out of the way"), ("Settings", "Media & HUDs")],
    f"""
<h2 id="where">Where it appears</h2>
<ul><li><b>At rest</b>: artwork and play/pause beside the camera.</li><li><b>Glance</b>: title, artist and transport when you rest the pointer.</li><li><b>Now Playing page</b>: progress bar, visualizer, previous / play / next.</li><li><b>Smart Stack</b>: a compact card. See {L('pages-widgets')}.</li></ul>
<div class="gallery">{fig('resting.png','At rest')}{fig('glance.png','Glance')}</div>
<h2 id="music-video">Music, not videos</h2>
<p>By default Perch shows music and podcasts and ignores videos, so a YouTube clip doesn't take over the island. In a browser it tells them apart by whether the site reports an album. To show everything, set Settings › Media &amp; HUDs › <b>Show what's playing from</b> to Everything.</p>
<h2 id="fullscreen">Full screen</h2>
<p>When the player is full screen, Now Playing steps aside ("Stay quiet while the player is full screen").</p>
<h2 id="visualizer">Visualizer</h2>
<p><b>Rhythm</b> (default) draws beat-locked bars and needs no permission. <b>Real audio</b> follows the actual sound; macOS asks once for "System Audio Recording Only". The sound is turned into bar heights on your Mac and never stored or sent. It only runs while the bars are on screen.</p>
""", ["pages-widgets", "controls-huds", "privacy"], "music spotify youtube safari chrome artwork visualizer song")

art("controls-huds", A_TITLES["controls-huds"],
    "Controls is Perch's Control Center: sliders for brightness, volume and keyboard light, and buttons you choose. Perch can also replace the grey volume and brightness pop-ups.",
    "controls.png", "Controls",
    [("Open", "Pull down on the right, ⌃⌥C, or pinch"), ("Sliders", "Brightness, volume, keyboard light"), ("HUDs", "Volume and brightness"), ("Needs", "Accessibility for HUDs")],
    f"""
<h2 id="controls">Controls</h2>
<p>Drag a slider to set brightness, volume or keyboard light. The buttons underneath are yours to choose in {L('arrange','Edit Island')} › Controls; by default: mute, Dark Mode, lock, Edit Island and Settings.</p>
<h2 id="huds">Volume and brightness HUDs</h2>
<p>Press the volume or brightness keys and the island shows the level beside the camera instead of the system box. Hold <kbd>⌥</kbd><kbd>⇧</kbd> with the keys for quarter steps.</p>
<div class="gallery">{fig('hud-volume.png','Volume HUD')}{fig('hud-brightness.png','Brightness HUD')}</div>
<p>This needs the <b>Accessibility</b> permission. Without it the system HUDs stay and everything else works. Turn either HUD off in Settings › Media &amp; HUDs.</p>
<div class="note">Keyboard light needs a Mac with a backlit keyboard; on others the slider hides itself.</div>
""", ["gestures", "privacy", "settings"], "volume brightness keyboard backlight hud slider dark mode lock")

art("pages-widgets", A_TITLES["pages-widgets"],
    "Open the island and swipe through pages of widgets. Each widget adapts to the size you give it.",
    "system-network.png", "System and Network widgets",
    [("Pages", "As many as you add"), ("Move", "Two-finger swipe"), ("Widgets", "13 kinds, plus your own"), ("Change", "Edit Island")],
    f"""
<h2 id="widgets">The widgets</h2>
<table class="wikitable"><tr><th>Widget</th><th>Shows</th></tr>
<tr><td>Now Playing</td><td>Artwork, progress, controls ({L('now-playing')})</td></tr>
<tr><td>Clock</td><td>StandBy-style faces, from big digital to analog; pick one in Settings › Clock</td></tr>
<tr><td>Calendar</td><td>The month with busy days, and what's next</td></tr>
<tr><td>Battery Health</td><td>Maximum capacity, cycles, temperature, power draw</td></tr>
<tr><td>Smart Stack</td><td>Several widgets in one; scroll through them. It remembers where you left it</td></tr>
<tr><td>Mac Rings</td><td>Screen time against your goal, the day, and battery</td></tr>
<tr><td>System</td><td>CPU, memory, pressure, temperature, uptime</td></tr>
<tr><td>Network</td><td>Live download and upload, Wi-Fi band and signal</td></tr>
<tr><td>Speed Test</td><td>Apple's own network test, on demand</td></tr>
<tr><td>Storage</td><td>Disk space used and free</td></tr>
<tr><td>Activity</td><td>Steps, move and exercise from your iPhone (needs a Shortcut)</td></tr>
<tr><td>Shelf</td><td>Files and screenshots you parked ({L('shelf')})</td></tr>
<tr><td>Your own</td><td>Notes, world clocks, countdowns, app and link launchers</td></tr></table>
<div class="gallery">{fig('clock-battery.png','Clock face, Battery Health, and Timer, Keep awake and Lock buttons')}{fig('smartstack-rings.png','Smart Stack and Mac Rings')}</div>
<h2 id="sizes">Sizes</h2>
<p>Drag a widget's corner in {L('arrange','Edit Island')} to make it any size. Small shows the one number that matters; wider and taller show history and detail.</p>
<h2 id="last-page">Which page opens</h2>
<p>Settings › Island &amp; Widgets › <b>When the island opens</b>: the page you were last on, or always the first.</p>
""", ["arrange", "now-playing", "shelf"], "widget clock calendar battery smart stack rings system network speed test storage activity health pages")

art("shelf", A_TITLES["shelf"],
    "Drop files or screenshot thumbnails onto the notch to park them. Drag them out again when you need them.",
    "shelf.png", "The Shelf, empty",
    [("Add", "Drag onto the notch"), ("Screenshots", "Drag the thumbnail in"), ("Remove", "Drag out, or the ⊖"), ("Settings", "Shelf & Drops")],
    f"""
<h2 id="add">Parking something</h2>
<p>Drag a file toward the notch. The island opens to catch it from up to the distance set in Settings › Shelf &amp; Drops, whatever it's showing. Drop it anywhere on the island.</p>
<h2 id="screenshots">Screenshots</h2>
<p>Take a screenshot (<kbd>⇧</kbd><kbd>⌘</kbd><kbd>4</kbd>) and drag the floating thumbnail onto the notch. Perch keeps its own copy until you remove it from the Shelf, so it doesn't clutter your Desktop.</p>
<h2 id="out">Getting it back</h2>
<p>Drag an item from the Shelf into any app or folder. Files from Finder stay where they were; the Shelf only remembers them.</p>
<h2 id="limits">How many</h2>
<p>Up to the number in Settings › Shelf &amp; Drops (3 to 40). Items stay across restarts until you remove them.</p>
""", ["pages-widgets", "settings"], "drag drop file screenshot thumbnail park")

art("live-activities", A_TITLES["live-activities"],
    "Like the Dynamic Island on iPhone: while something runs, it shows beside the camera with its progress and time.",
    "timer.png", "A 10-minute timer running beside the camera",
    [("Perch runs", "Timers, Pomodoro"), ("Perch notices", "Downloads, AirDrop, screen recording"), ("Settings", "Live Activities")],
    f"""
{fig('timer.png','A timer: its ring on the left, time left on the right','wide')}
<h2 id="kinds">What shows up</h2>
<table class="wikitable"><tr><th>Activity</th><th>How it starts</th><th>Shows</th></tr>
<tr><td>Timer</td><td>Timer button, right-click the island, or say "set a timer for 10 minutes"</td><td>Time left; pause, +1 minute, stop</td></tr>
<tr><td>Pomodoro</td><td>"Start a pomodoro", or Settings</td><td>Focus and break rounds</td></tr>
<tr><td>Downloads</td><td>Downloading in Safari, Chrome or another browser</td><td>Percent or size</td></tr>
<tr><td>AirDrop</td><td>Receiving a file</td><td>"Received"</td></tr>
<tr><td>Screen recording</td><td>A <kbd>⇧</kbd><kbd>⌘</kbd><kbd>5</kbd> or QuickTime recording</td><td>Time recording</td></tr></table>
<h2 id="control">Controlling one</h2>
<p>Click or rest on the activity for its controls. If you'd rather place it yourself, turn off "Take over the resting island" and add the Live Activity piece in {L('arrange','Edit Island')}.</p>
<p>Turn each kind on or off in Settings › Live Activities; set Pomodoro lengths and the end-of-timer sound there.</p>
""", ["voice", "arrange"], "timer pomodoro download airdrop screen recording countdown")

art("alerts-devices", A_TITLES["alerts-devices"],
    "Short, quiet alerts on the island: charging, AirPods and other devices with their batteries, and Focus changes.",
    "alert-airpods.png", "AirPods connecting, with each bud and the case",
    [("Charging", "Level and time to full"), ("Devices", "AirPods, Beats, Magic accessories"), ("iPhone", "Via a Shortcut"), ("Settings", "Alerts, Live Activities")],
    f"""
<div class="gallery">{fig('alert-charging.png','Charging, with time to full')}{fig('alert-airpods.png','AirPods: left, right and case')}{fig('alert-focus.png','A Focus turning on')}</div>
<h2 id="iphone">iPhone battery</h2>
<p>Apple doesn't share an iPhone's battery with Mac apps, so a small Shortcut does it. In Settings › Live Activities › iPhone battery, click <b>Add the Perch Battery Shortcut</b>. On the iPhone: Shortcuts › Automation › New › Battery Level › Run "Perch Battery" › Run Immediately.</p>
<h2 id="health">Activity from your iPhone</h2>
<p>The Activity widget reads steps, move and exercise from a file a Shortcut on your iPhone writes to iCloud. Settings › Live Activities › Health from iPhone has the steps. Nothing else is read.</p>
<div class="note">Apple Watch battery isn't available to Mac apps.</div>
""", ["live-activities", "privacy"], "airpods bluetooth charging battery iphone focus do not disturb health")

art("voice", A_TITLES["voice"],
    "Talk to Perch: press ⌃⌥Space (or press and hold the notch) and say what you want. Common commands work offline; anything else can go to Claude with your own key.",
    "settings-voice.jpg", "Settings › Voice & Claude",
    [("Start", "⌃⌥Space or press and hold"), ("Offline", "Yes, for common commands"), ("Claude", "Optional, your own key"), ("Needs", "Microphone, Speech Recognition")],
    f"""
<h2 id="say">Things you can say</h2>
<table class="wikitable"><tr><th>Say</th><th>Does</th></tr>
<tr><td>"Volume 40" · "brightness max" · "keyboard light 0"</td><td>Sets a level</td></tr>
<tr><td>"Play" · "next song" · "previous"</td><td>Controls what's playing</td></tr>
<tr><td>"Set a timer for 10 minutes" · "start a pomodoro" · "cancel the timer"</td><td>{L('live-activities','Live Activities')}</td></tr>
<tr><td>"Open the island" · "show controls" · "go to page 2"</td><td>The island</td></tr>
<tr><td>"Open Safari" · "quit Music"</td><td>Apps</td></tr>
<tr><td>"Keep the Mac awake" · "dark mode on" · "lock the screen"</td><td>Your Mac</td></tr>
<tr><td>"What time is it" · "battery" · "what's playing"</td><td>Answers on the island</td></tr>
<tr><td>"Turn off haptics" · "glass" · "snappy"</td><td>Perch's own settings</td></tr></table>
<p>Join requests with "and" or "then": "volume 20 and then next song".</p>
<h2 id="claude">Claude</h2>
<p>Anything Perch's own grammar doesn't understand can go to Claude. Add your Claude API key in Settings › Voice &amp; Claude; it's kept in your Mac's Keychain. Claude acts through Perch's own tools. Running AppleScript or shell commands is off unless you switch it on, and even then each one waits for your click on the island.</p>
<div class="note">The Claude assistant is new in this build and hasn't been widely tested. Tell us how it goes.</div>
""", ["gestures", "privacy", "live-activities"], "speech siri dictation claude ai assistant commands")

art("lock-unlock", A_TITLES["lock-unlock"],
    "A short designed moment as your Mac unlocks, and as you lock it from Perch.",
    "unlock.png", "The unlock moment: time, open padlock, date and battery",
    [("Styles", "Swell, Drop, Bounce, Cascade, Fade, Instant"), ("Length", "0.6 to 6 seconds"), ("Settings", "Lock & Unlock")],
    f"""
<div class="gallery">{fig('unlock.png','Unlocking')}{fig('lock.png','Locking from Perch')}</div>
{fig('settings-moments.jpg','Settings › Lock & Unlock')}
<h2 id="unlock">Unlock</h2><p>By default the padlock springs open, then the time and battery cascade in beside the camera.</p>
<h2 id="lock">Lock</h2><p>Plays when you lock from Perch (the Lock button, a gesture, or "lock the Mac"), then the Mac locks. Locking from the keyboard or the Apple menu can't show it: the lock screen covers the island first.</p>
<h2 id="design">Designing them</h2><p>Pick a style and length in Settings › Lock &amp; Unlock, press <b>Play</b> to preview (previews never lock your Mac), or <b>Arrange the layout</b> to choose what appears. See {L('arrange')}.</p>
""", ["arrange", "settings"], "lock unlock animation moment")

art("arrange", A_TITLES["arrange"],
    "Edit Island lets you put anything anywhere: drag pieces and widgets onto the notch, resize them to any shape, and they snap into line.",
    "editor.png", "Edit Island",
    [("Open", "Menu bar › Edit Island…"), ("Move", "Drag"), ("Resize", "Drag the corner dot"), ("Remove", "⊖"), ("Tidy", "One click")],
    f"""
<h2 id="open">Opening the editor</h2><p>Menu bar icon › <b>Edit Island…</b>, right-click the island › Edit Island, or the slider button on an open page. The island grows into a canvas over your notch.</p>
{fig('editor.png','The editor: canvases along the bottom, the palette of pieces below them','wide')}
<h2 id="canvases">What you can arrange</h2>
<table class="wikitable"><tr><th>Canvas</th><th>Is</th></tr>
<tr><td>Resting</td><td>The closed island beside the camera</td></tr><tr><td>Hover · Hover ♪</td><td>The Glance, without and with music</td></tr>
<tr><td>Controls</td><td>The Controls panel</td></tr><tr><td>Unlock · Lock</td><td>{L('lock-unlock','The moments')}</td></tr>
<tr><td>Pages 1, 2, 3…</td><td>The open island's pages; + adds one</td></tr></table>
<h2 id="how">Moving and sizing</h2>
<ul><li><b>Add</b>: drag from the palette. It's sorted into Smart, Music, Time, System and more.</li><li><b>Move</b>: drag. Guides appear and pieces snap to each other's edges and centres at an even gap.</li><li><b>Resize</b>: drag a widget's corner dot to any width and height; its content re-arranges for the size.</li><li><b>Remove</b>: the ⊖ on a piece.</li><li><b>Tidy</b>: lines everything up in neat, centred rows.</li><li><b>Done</b>: saves. Your layout appears on every screen.</li></ul>
""", ["pages-widgets", "settings", "lock-unlock"], "edit layout customize drag resize snap tidy design")

art("settings", A_TITLES["settings"],
    "Fourteen panes, opened from the Perch icon in the menu bar › Settings.",
    "settings-general.jpg", "Settings › General",
    [("Open", "Menu bar icon › Settings…"), ("Panes", "14")],
    f"""
<table class="wikitable"><tr><th>Pane</th><th>What's there</th></tr>
<tr><td>General</td><td>Accessibility status, <b>Updates</b>, start at login, island on screens without a notch, haptics, Quit</td></tr>
<tr><td>Appearance</td><td>Material (glass, solid, clear, tinted), light/dark, corner radius, edge, shadow, animation style</td></tr>
<tr><td>Island &amp; Widgets</td><td>Edit Island, Controls layout, which page opens, your own widgets</td></tr>
<tr><td>Live Activities</td><td>Timers, Pomodoro, downloads, AirDrop, recording; charging and devices; iPhone battery and Health</td></tr>
<tr><td>Hover</td><td>What resting the pointer does, Glance width, timing and animation</td></tr>
<tr><td>Lock &amp; Unlock</td><td>The two moments</td></tr>
<tr><td>Shelf &amp; Drops</td><td>Drop anywhere, catch distance, size; which pages stay open longer</td></tr>
<tr><td>Gestures</td><td>Every gesture, ⌥-scroll, swipe sensitivity, ⌃⌥C</td></tr>
<tr><td>Voice &amp; Claude</td><td>⌃⌥Space, spoken replies, Claude key and model</td></tr>
<tr><td>Insights</td><td>Screen time, most-used apps and actions, all kept on your Mac</td></tr>
<tr><td>Clock</td><td>Time zone, Apple time sync, clock faces, seconds</td></tr>
<tr><td>Media &amp; HUDs</td><td>Volume and brightness HUDs, Now Playing sources, visualizer</td></tr>
<tr><td>Alerts</td><td>Charging, Bluetooth, Focus</td></tr>
<tr><td>Siri &amp; Feedback</td><td>A Siri phrase for sending feedback</td></tr></table>
<div class="gallery">{fig('settings-appearance.jpg','Appearance')}{fig('settings-media.jpg','Media & HUDs')}{fig('settings-shelf.jpg','Shelf & Drops')}</div>
""", ["arrange", "gestures", "privacy"], "preferences options panes appearance login")

art("privacy", A_TITLES["privacy"],
    "Perch asks for each permission only when you first use the feature that needs it, and works without all of them. Nothing you do in Perch leaves your Mac unless you start it.",
    "installer-readme.png", "What the installer says about permissions",
    [("Data sent", "None by default"), ("Usage stats", "On your Mac only"), ("Claude key", "In your Keychain")],
    f"""
<table class="wikitable"><tr><th>Permission</th><th>Used for</th><th>Without it</th></tr>
<tr><td>Accessibility</td><td>Volume and brightness keys, shortcuts, gestures</td><td>System HUDs stay; the island works</td></tr>
<tr><td>Calendars</td><td>Calendar widget, what's next</td><td>Calendar pieces hide</td></tr>
<tr><td>Bluetooth</td><td>Device alerts and batteries</td><td>No device alerts</td></tr>
<tr><td>Automation</td><td>Backup control of Music and Spotify</td><td>Now Playing still works</td></tr>
<tr><td>Microphone, Speech Recognition</td><td>{L('voice','Voice commands')}</td><td>Voice is off</td></tr>
<tr><td>System Audio Recording (optional)</td><td>Real-audio visualizer</td><td>Rhythm visualizer</td></tr></table>
<p>Grant or remove any of them in System Settings › Privacy &amp; Security.</p>
<h2 id="network">What uses the network</h2>
<ul><li><b>The update check</b>, about once a day: it only downloads a small file saying which version is newest. Turn it off in Settings › General.</li><li>Apple time sync, for the clock.</li><li>Only when you start them: Claude with your key, and the Speed Test.</li></ul>
""", ["install", "troubleshooting"], "permission accessibility microphone calendar bluetooth data privacy security")

art("troubleshooting", A_TITLES["troubleshooting"],
    "Fixes for the common snags, and how to send feedback.",
    "settings-general.jpg", "Settings › General",
    [("Feedback", "To whoever shared Perch with you"), ("Crash reports", "Sent by hand for now")],
    f"""
<h2 id="cant-open">"Install Perch can't be opened"</h2><p>Expected for this early build. System Settings › Privacy &amp; Security › <b>Open Anyway</b>. See {L('install')}.</p>
<h2 id="no-island">I don't see the island</h2><ul><li>Is Perch running? Look for its icon near the clock; if it's missing, open Perch from Applications.</li><li>On a Mac or display without a notch, check that Settings › General › <b>Show an island on screens without a notch</b> is on.</li><li>In a full-screen app Perch may step aside.</li></ul>
<h2 id="hud">The grey volume box still shows</h2><p>Perch needs Accessibility: System Settings › Privacy &amp; Security › Accessibility › turn on Perch. If it's already on, turn it off and on again.</p>
<h2 id="nowplaying">Nothing in Now Playing</h2><p>Videos are hidden by default ({L('now-playing')}). Check Settings › Media &amp; HUDs › Right now: it says why something isn't shown.</p>
<h2 id="login">Perch isn't there after a restart</h2><p>Turn on Settings › General › Start Perch at login.</p>
<h2 id="feedback">Sending feedback</h2><p>Tell the person who shared Perch with you. Most useful: what you expected, what happened, a screenshot or recording (<kbd>⇧</kbd><kbd>⌘</kbd><kbd>5</kbd>), and your Mac model and macOS version.</p>
<h2 id="crash">If Perch quits unexpectedly</h2><p>macOS shows a report: click <b>Copy</b> and send it. Older reports: Finder › Go to Folder (<kbd>⇧</kbd><kbd>⌘</kbd><kbd>G</kbd>) › <code>~/Library/Logs/DiagnosticReports</code>, files starting with "Perch".</p>
<h2 id="updates-fail">"Couldn't check for updates"</h2><p>Perch couldn't reach the update server: check your internet connection and press Check Now later. If a download doesn't match the signed release, Perch refuses to open it; try again.</p>
<h2 id="known">Known limits in this build</h2><ul><li>Not registered with Apple yet, so the first install needs Open Anyway.</li><li>The lock moment can't show when locking from the keyboard.</li><li>Apple Watch battery isn't available.</li><li>Menu item "Send Feedback to Claude…" is for development; use the steps above instead.</li></ul>
""", ["install", "privacy", "first-minutes"], "help problem fix crash feedback bug not working")

# ---------- page shell ----------
CSS = r"""
:root { --bg:#fff; --side:#f6f7f9; --ink:#202122; --ink2:#54595d; --rule:#c8ccd1; --link:#3366cc; --box:#f8f9fa; --note:#eaf3ff; --notebd:#a3c2f0; color-scheme: light }
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) { --bg:#101418; --side:#161b21; --ink:#eaecf0; --ink2:#a2a9b1; --rule:#3a4049; --link:#88a3e8; --box:#1b2128; --note:#16233a; --notebd:#2f4f80; color-scheme: dark } }
:root[data-theme="dark"] { --bg:#101418; --side:#161b21; --ink:#eaecf0; --ink2:#a2a9b1; --rule:#3a4049; --link:#88a3e8; --box:#1b2128; --note:#16233a; --notebd:#2f4f80; color-scheme: dark }
* { box-sizing: border-box }
body { margin:0; background:var(--bg); color:var(--ink); font:15px/1.6 -apple-system, "Helvetica Neue", Arial, sans-serif }
a { color:var(--link); text-decoration:none } a:hover { text-decoration:underline }
.layout { display:grid; grid-template-columns: 230px minmax(0,1fr); min-height:100vh }
aside { background:var(--side); border-right:1px solid var(--rule); padding:20px 18px; position:sticky; top:0; height:100vh; overflow:auto }
.brand { display:flex; gap:10px; align-items:center; font:600 18px ui-serif, Georgia, serif; color:var(--ink); margin-bottom:14px }
.brand img { width:34px; height:34px }
aside h4 { font-size:12px; text-transform:uppercase; letter-spacing:.06em; color:var(--ink2); margin:18px 0 6px }
aside ul { list-style:none; margin:0; padding:0 } aside li { margin:3px 0; font-size:14px }
aside li.on a { color:var(--ink); font-weight:600 }
#q { width:100%; padding:7px 9px; border:1px solid var(--rule); border-radius:6px; background:var(--bg); color:var(--ink); font-size:14px }
#results { list-style:none; padding:0; margin:6px 0 0; font-size:14px }
main { padding:24px clamp(16px,4vw,48px) 64px; max-width:1060px; min-width:0 }
.crumbs { font-size:13px; color:var(--ink2) }
h1 { font:400 32px/1.25 ui-serif, "New York", Georgia, serif; border-bottom:1px solid var(--rule); padding-bottom:6px; margin:6px 0 4px }
.from { font-size:13px; color:var(--ink2); margin-bottom:16px }
h2 { font:400 22px/1.3 ui-serif, "New York", Georgia, serif; border-bottom:1px solid var(--rule); padding-bottom:4px; margin:28px 0 10px }
.lead { font-size:16px }
.infobox { float:right; width:290px; margin:0 0 16px 22px; border:1px solid var(--rule); background:var(--box); font-size:13.5px; padding:8px }
.infobox .ttl { text-align:center; font-weight:700; font-size:15px; padding:4px 0 8px }
.infobox img { width:100%; display:block; border-radius:4px; background:#fff }
.infobox .cap { text-align:center; color:var(--ink2); font-size:12.5px; padding:4px 0 8px }
.infobox table { width:100%; border-collapse:collapse } .infobox th { text-align:left; vertical-align:top; padding:4px 8px 4px 0; width:38%; font-weight:600 } .infobox td { padding:4px 0 }
.toc { display:inline-block; border:1px solid var(--rule); background:var(--box); padding:8px 16px 10px; font-size:14px; margin:6px 0 10px }
.toc b { display:block; text-align:center; margin-bottom:4px } .toc ol { margin:0; padding-left:18px }
table.wikitable { border-collapse:collapse; margin:10px 0 16px; font-size:14px; background:var(--box); max-width:100% }
.wikitable th, .wikitable td { border:1px solid var(--rule); padding:6px 10px; text-align:left; vertical-align:top }
.wikitable th { background:var(--side) }
.tablewrap { overflow-x:auto }
kbd { font:12.5px -apple-system, sans-serif; border:1px solid var(--rule); border-bottom-width:2px; border-radius:4px; padding:0 5px; background:var(--bg) }
code { font:13px ui-monospace, Menlo, monospace; background:var(--box); padding:1px 4px; border-radius:3px }
.gallery { display:grid; grid-template-columns:repeat(auto-fit, minmax(240px,1fr)); gap:14px; margin:10px 0 }
figure.thumb { margin:10px 0; border:1px solid var(--rule); background:var(--box); padding:6px; display:grid; gap:4px; align-content:start }
figure.thumb img { width:100%; display:block; background:#fff; border-radius:3px }
figure.thumb figcaption { font-size:13px; color:var(--ink2) }
figure.wide { max-width:720px }
.note { background:var(--note); border:1px solid var(--notebd); padding:9px 12px; border-radius:4px; margin:12px 0; font-size:14px }
ol.steps li { margin-bottom:8px }
.seealso { clear:both }
.cats { clear:both; margin-top:30px; border:1px solid var(--rule); background:var(--box); padding:6px 10px; font-size:13px; color:var(--ink2) }
.portal { display:grid; grid-template-columns:repeat(auto-fit,minmax(250px,1fr)); gap:14px; margin-top:14px }
.portal section { border:1px solid var(--rule); background:var(--box); padding:12px 14px } .portal h3 { margin:0 0 6px; font:600 15px -apple-system,sans-serif }
.portal ul { margin:0; padding-left:18px; font-size:14.5px }
.hero { display:grid; grid-template-columns:minmax(0,1.2fr) minmax(0,1fr); gap:20px; align-items:center; border:1px solid var(--rule); background:var(--box); padding:16px }
.hero img { width:100%; background:#fff; border-radius:4px }
footer { margin-top:40px; font-size:12.5px; color:var(--ink2); border-top:1px solid var(--rule); padding-top:10px }
@media (max-width: 860px) { .layout { grid-template-columns:1fr } aside { position:static; height:auto; border-right:0; border-bottom:1px solid var(--rule) } .infobox { float:none; width:100%; margin:0 0 16px } .hero { grid-template-columns:1fr } }
"""

SEARCH_JS = r"""
(function(){
  var q=document.getElementById('q'), out=document.getElementById('results');
  if(!q) return;
  q.addEventListener('input', function(){
    var t=q.value.trim().toLowerCase(); out.innerHTML='';
    if(!t) return;
    window.PERCH_INDEX.filter(function(a){ return (a.t+' '+a.k+' '+a.s).toLowerCase().indexOf(t)>=0 }).slice(0,8)
      .forEach(function(a){ var li=document.createElement('li'); li.innerHTML='<a href="'+a.u+'">'+a.t+'</a>'; out.appendChild(li) });
    if(!out.children.length) out.innerHTML='<li style="color:var(--ink2)">No article matches</li>';
  });
})();
"""

def sidebar(current):
    s = ['<aside><a class="brand" href="index.html"><img src="images/icon.png" alt="">Perch Help</a>',
         '<label for="q" class="crumbs">Search</label><input id="q" type="search" placeholder="Search Perch Help" autocomplete="off"><ul id="results"></ul>',
         f'<h4>Main</h4><ul><li class="{"on" if current=="index" else ""}"><a href="index.html">Main page</a></li></ul>']
    for cat, slugs in CATEGORIES:
        s.append(f'<h4>{cat}</h4><ul>' + "".join(f'<li class="{"on" if x==current else ""}"><a href="{x}.html">{A_TITLES[x]}</a></li>' for x in slugs) + '</ul>')
    s.append('</aside>')
    return "".join(s)

def page(slug, title, inner):
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)} · Perch Help</title><link rel="stylesheet" href="help.css"></head><body><div class="layout">{sidebar(slug)}
<main>{inner}<footer>Perch Help · for Perch {VERSION} · October 2026</footer></main></div>
<script src="search-index.js"></script><script src="search.js"></script></body></html>"""

def category_of(slug):
    return next(c for c, s in CATEGORIES if slug in s)

os.makedirs(OUT, exist_ok=True)
index = []
for slug, a in A.items():
    heads = re.findall(r'<h2 id="([^"]+)">(.*?)</h2>', a["body"])
    toc = ""
    if len(heads) >= 3:
        toc = '<div class="toc"><b>Contents</b><ol>' + "".join(f'<li><a href="#{i}">{t}</a></li>' for i, t in heads) + '</ol></div>'
    facts = "".join(f"<tr><th>{k}</th><td>{v}</td></tr>" for k, v in a["facts"])
    body = re.sub(r'(<table class="wikitable">.*?</table>)', r'<div class="tablewrap">\1</div>', a["body"], flags=re.S)
    inner = f"""<div class="crumbs"><a href="index.html">Perch Help</a> › {category_of(slug)}</div>
<h1>{a['title']}</h1><div class="from">From Perch Help, the guide to Perch</div>
<div class="infobox"><div class="ttl">{a['title']}</div><img src="images/{a['image']}" alt="{html.escape(a['caption'])}"><div class="cap">{a['caption']}</div><table>{facts}</table></div>
<p class="lead">{a['summary']}</p>{toc}{body}
<div class="seealso"><h2 id="see-also">See also</h2><ul>{''.join(f'<li>{L(x)}</li>' for x in a['see'])}</ul></div>
<div class="cats">Category: <a href="index.html#{category_of(slug).lower().replace(' ','-')}">{category_of(slug)}</a></div>"""
    open(os.path.join(OUT, f"{slug}.html"), "w").write(page(slug, a["title"], inner))
    index.append({"u": f"{slug}.html", "t": a["title"], "s": re.sub("<[^>]+>", "", a["summary"]), "k": a["keywords"]})

portal = "".join(f'<section id="{c.lower().replace(" ","-")}"><h3>{c}</h3><ul>' + "".join(f'<li>{L(x)}</li>' for x in s) + '</ul></section>' for c, s in CATEGORIES)
home = f"""<div class="crumbs">Main page</div><h1>Welcome to Perch Help</h1><div class="from">The guide to Perch {VERSION}, with screenshots from the real app</div>
<div class="hero"><img src="images/glance.png" alt="The Perch island showing a song, controls, date, volume and time"><div>
<p class="lead"><b>Perch</b> turns the notch on your Mac into a live island: what's playing, timers, quick controls, alerts and widgets you arrange yourself. Macs without a notch get a drawn one.</p>
<p>New here? Start with {L('install')}, then {L('first-minutes')}.</p></div></div>
<h2 id="all">All articles</h2><div class="portal">{portal}</div>
<h2 id="tour">The island at a glance</h2><div class="gallery">{fig('resting.png','At rest')}{fig('controls.png','Controls')}{fig('nowplaying.png','Now Playing')}{fig('system-network.png','System and Network')}</div>"""
open(os.path.join(OUT, "index.html"), "w").write(page("index", "Main page", home))
open(os.path.join(OUT, "help.css"), "w").write(CSS)
open(os.path.join(OUT, "search.js"), "w").write(SEARCH_JS)
open(os.path.join(OUT, "search-index.js"), "w").write("window.PERCH_INDEX=" + json.dumps(index) + ";")
print(len(A), "articles written to", OUT)
