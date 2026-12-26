// The words behind Settings' tooltips and ⓘ buttons, keyed by each row's `.setting(...)` name.
// A tooltip is one short line. An ⓘ is only for the few settings whose name can't say what they do.

enum SettingsHelp {
    /// Under Insights › App types.
    static let appTypesFootnote = "Each app's type comes from your choice first. Browsers count as one app and are Other: \(Brand.name) never sees which sites you visit. Otherwise it comes from the category the app's maker gave it, then \(Brand.name)'s own list of common apps, and anything else is Other. Change a type here or from the app's row on the Screen Time page; it applies to every day recorded. Types are worked out on this Mac and nothing is sent. Clearing history keeps your choices."

    /// Shown when the pointer rests on a row. Rows without an entry get no tooltip.
    static let tips: [String: String] = [
        // Layout
        "Put Back the Layout from Before": "Undo the last welcome pack and restore your pages",
        "Choose a Welcome Pack": "Start again from a ready-made island; asks before replacing your pages",
        // Insights
        "Change an app's type": "Work, Entertainment, Social or Other, for every day recorded",
        "Reset All App Types to Automatic…": "Forget your choices; time is kept",
        // AI Agents
        "Claude Code": "Adds Perch's hooks to Claude Code's settings; Disconnect takes them out",
        "Codex": "Adds Perch's hooks to Codex; trust them once with /hooks in Codex",
        "Watch the Claude and ChatGPT apps": "Notices a reply finishing while you're in another app",
        "Allow and Deny from the notch": "Answer an agent's request from the notch, with the command shown",
        "Result notices from agents and scripts": "Show done, failed or needs-your-decision notices sent by an agent or script",
        "Send a result": "Copy the three result commands: success, failed, needs-decision",
        "Agent instruction": "Copy one sentence to paste into an agent's instructions",
        "Say when an agent finishes": "A card with what it did, and Open to go to it",
        "Notify from a script": "Run this at the end of any script to hear it's done",
        "Agents": "The tools Perch follows",
        "In the notch": "What the notch does when an agent finishes or needs you",
        "Other tools": "Anything else can tell Perch it's done",
        // Features
        "Special tools": "Switch each tool on or off; ★ lets it open the notch to alert you",
        "Focus tool": "A timed block with a countdown on the island",
        "Meeting mode tool": "Mute, go back to your call or join the next one; it never hears audio",
        "Clipboard tool": "Search, pin and copy back what you copied; pins are saved on this Mac",
        "Turn on Do Not Disturb during a block": "Runs two Shortcuts you make, only when a block starts and ends",
        "Apps left out": "Copies made in these apps are never recorded",
        "Today tool": "Today's events on one strip, with the time now and the free gaps",
        "Coming soon": "Tools on their way, not ready to switch on yet",
        "Pages on the island": "Hide, reorder and arrange pages in the island editor",
        // General
        "Open Accessibility Settings": "Lets the volume and brightness keys show on the island",
        "Start \(Brand.name) at login": "Open \(Brand.name) automatically when you log in",
        "Show an island on screens without a notch": "Draw an island at the top of external displays too",
        "Haptic feedback": "A light trackpad tap when the island snaps or turns a page",
        "⌃⌥Space starts listening": "Start a voice command from any app",
        "⌃⌥C opens Controls, ⌃⌥I opens the island": "Open the island or Controls from the keyboard",
        "Check Now": "Look for a newer version of \(Brand.name) now",
        "Check for updates automatically": "Look for updates in the background and say when one is ready",
        "Preview the Island": "Play the island's opening animation so you can see your changes",
        "Show the Welcome Tour": "Walk through \(Brand.name)'s main features again",

        // Appearance
        "Tint strength": "How much colour shows through the glass",
        "Appearance": "Dark, light, or follow macOS",
        "Corner radius": "How rounded the open island's corners are",
        "Edge highlight": "A thin bright line around the island's edge",
        "Shadow when open": "A soft shadow under the open island",
        "Show seconds": "Show seconds on the island's clock",

        // Motion
        "Reduce motion": "Replace every animation with a short fade",
        "Feel": "The character of every animation: Smooth, Snappy or Bouncy",
        "Skin animations": "Let the skin play its own small animations",
        "Play a Preview": "Open and close the island to show the current motion",
        "Hover speed": "How quickly the island swells when the pointer arrives",
        "Play the Hover": "Show the hover animation on the island",
        "Unlock and lock speed": "How fast the unlock and lock moments play",
        "Page change": "The animation between pages",
        "Restore Recommended Settings for Motion…": "Put every animation back to its recommended style and speed",

        // Layout
        "Edit Island": "Choose and arrange what's on each page",
        "Controls panel": "Arrange what the Controls panel shows",
        "Controls style": "Modules that follow what you're doing, or the classic sliders",
        "Hover glance": "Arrange what the Glance shows",
        "Unlock moment": "Arrange what shows when you unlock the Mac",
        "Lock moment": "Arrange what shows when you lock the Mac",
        "Glance width": "How wide the Glance opens",
        "When the island opens": "Reopen on the page you left, or start on page 1",
        "Stay open after the pointer leaves": "How long pages you work in stay open after the pointer leaves",
        "Build Your Own": "Make a widget from a shortcut, script or web page",

        // Pointer & Gestures
        "Open when the pointer rests on the island": "Resting the pointer on the notch opens the island",
        "Resting the pointer shows": "What appears when the pointer rests on the notch",
        "Hover area": "How far around the notch counts as resting on it",
        "Rest before opening": "How long the pointer must rest before the island opens",
        "Stay after leaving": "How long the island waits before closing once the pointer leaves",
        "Restore Recommended Settings for Pointer & Gestures…": "Put hover, gestures and swipes back to their recommended values",
        "Swipes can change page": "Swipe sideways on the trackpad to turn pages",
        "Next page": "Which direction moves to the next page",
        "Continuous swipe": "One long swipe runs through several pages",
        "Swipe sensitivity": "How far you must swipe before a page turns",
        "Swipe up and down over the island": "Two-finger swipe down opens the island, up closes it",
        "⌥ + two-finger scroll adjusts": "Hold ⌥ and scroll over the island to change this",

        // Alerts & Quiet
        "Charging and battery warnings": "Show when you plug in, unplug, or the battery runs low",
        "Charging animation": "Play an animation when you plug in",
        "AirPods and accessories connecting, with their batteries": "Show AirPods, Beats and Magic accessories as they connect",
        "Other Bluetooth devices connecting": "Show any other Bluetooth device as it connects",
        "Focus mode changes": "Show when a Focus turns on or off",
        "Step aside while an app is full screen": "Hide the island while you watch or work full screen",
        "Step aside while the screen is shared or recorded": "Hide the island while others can see your screen",
        "Hide Now Playing while the player is full screen": "Don't repeat what's playing while you're watching it",
        "Keep the Island in an App's Full Screen…": "Choose apps where the island stays in full screen",
        "Show on the Lock Screen": "Keep media, charging and timers on the notch while the Mac is locked",

        // Live Activities
        "Take over the resting island while something runs": "Timers and downloads show beside the camera while they run",
        "Focus": "Length of each Pomodoro focus session",
        "Break": "Length of each Pomodoro break",
        "Play a sound when a timer ends": "A short chime when a timer or Pomodoro phase ends",
        "5-minute Timer": "Start a 5-minute timer now",
        "Start Pomodoro": "Start a Pomodoro now",

        // Media
        "Show what's playing from": "Which apps can appear in Now Playing",
        "Keep music controls while paused": "Keep the player on the island after you pause",
        "Right now": "What macOS says is playing at the moment",
        "Audio visualizer": "Animated bars beside the artwork while music plays",
        "Visualizer source": "Draw the bars from a rhythm pattern or the real sound",
        "Replace the volume HUD": "Show volume changes on the island instead of the macOS overlay",
        "Replace the brightness HUD": "Show brightness changes on the island instead of the macOS overlay",
        "Move files in Finder": "Copy a file in Finder, then press ⌥⌘V to move it",
        "Add-ons": "Tools for things that are easy on Windows; each is off until you switch it on",

        // Shelf
        "Drop files anywhere on the island": "The island opens to catch a file dragged toward the notch",
        "Opens when the file is within": "How close a dragged file must come before the island opens",
        "Show the Shelf after dropping": "Switch to the Shelf after you drop something on the island",
        "Remove items after dragging them out": "Items leave the Shelf once you drop them somewhere else",
        "Shelf holds up to": "The oldest item leaves when the Shelf is full",
        "Show the Drop Target": "Open the island's drop target so you can try it",
        "Keep recent copies in the Shelf": "Keep what you copy so you can paste it again later",
        "Remember": "How many recent copies to keep",

        // Vitals
        "Show the Vitals page": "Add a page about memory, battery and CPU to the island",
        "Opens on": "Which Vitals view shows first; Last used keeps your pick",
        "Alert when one app costs more than": "Warn when one app uses this much battery time in an hour",
        "Warn about apps keeping the Mac awake": "Warn when an app you aren't using stops the Mac from sleeping",
        "Suggest Low Power Mode below": "Offer Low Power Mode when the battery drops below this",
        "Background checks": "How often Vitals measures apps; less often uses less battery",
        "Alert when one app uses more than": "Warn when one app's memory passes this size",
        "When I unplug: what will cost me": "On unplugging, name the apps that will drain the battery",
        "When I plug in: tell me if the charger can't keep up": "Warn if the charger is slower than the Mac is draining",
        "Low battery: the biggest drain, and Low Power Mode": "At low battery, name the biggest drain and offer Low Power Mode",
        "Morning report on overnight drain": "After a night on battery, say what was lost and why the Mac woke",
        "Warn before memory runs out": "Warn early, before macOS's out-of-memory message",
        "Say when the Mac is hot": "Name the app heating the Mac when macOS reports it hot",
        "Repeat an alert after": "Wait this long before warning about the same app again",
        "Add App": "Set a rule for one app",
        "Offer Restart before Quit": "Suggest restarting a heavy app before quitting it",
        "Allow Force Quit": "Offer Force Quit when an app doesn't respond",
        "Never offer to quit macOS processes": "System processes are never offered for quitting",
        "Restore Recommended Settings for Vitals…": "Put Vitals' alerts and checks back to their recommended values",

        // Voice & Claude
        "Speak replies aloud": "Read answers out loud as well as showing them",
        "Add “Ask Perch” to Siri": "Ask \(Brand.name) through Siri",
        "Use Claude for anything \(Brand.name) doesn't understand": "Send requests \(Brand.name) can't handle to Claude",
        "Claude API key": "Your Anthropic API key, kept in the macOS keychain",
        "Model": "Which Claude model answers",
        "Effort": "How much Claude thinks before answering",
        "Let Claude run AppleScript and shell commands": "Claude can run scripts, each only after you click Allow",

        // iPhone & Health
        "iPhone": "The last iPhone battery reading \(Brand.name) received",
        "Add the \(Brand.name) Battery Shortcut": "Install the shortcut that sends the iPhone's battery",
        "Today's activity": "The last Health totals \(Brand.name) received",
        "Copy the File Format": "Copy the health.txt format for your own shortcut",

        // Insights
        "Daily screen-time goal (Mac Rings)": "The hours that fill the screen-time ring",
        "While agents work": "A bird, what it's doing, its last steps, a timer, or nothing",
        "Screen Time widget": "Rings, a summary, or every detail; also from the widget's corner",

        // Privacy & Data
        "Usage patterns": "How long to keep the record of which apps you use",
        "Vitals history": "How long to keep Vitals' readings",
        "Clipboard copies": "Recent copies go when Perch quits; pins are saved on this Mac",
        "Pinned copies": "Remove every copy you pinned from this Mac",
        "Focus blocks": "When each Focus block finished, kept for 14 days",
        "Shelf": "Items on the Shelf",
        "Learn from how I use this Mac": "Notice habits and suggest things to do for you",
        "Clear History": "Delete what's been recorded",
        "Clear the Shelf": "Remove every item from the Shelf",

        // About
        "Send feedback…": "Report a bug, glitch or idea; you see everything before it's sent",
        "Time zone": "The time zone macOS is using",
        "Server": "The time server the clock checks against",
        "Mac clock vs Apple": "How far the Mac's clock is from Apple's time",
        "Last synced": "When the clock was last checked",
        "Sync Now": "Check the clock against Apple's time now",
        "Show Inbox": "Open the folder of feedback waiting to send",
        "Quit \(Brand.name)": "Quit \(Brand.name) until you open it again",
    ]

    /// What the ⓘ beside a setting opens: what it does, its default and what we recommend.
    static let info: [String: (text: String, byDefault: String, recommended: String)] = [
        "Change an app's type": ("Each app's type comes from your choice first. Browsers count as one app and are Other: Perch never sees which sites you visit. Otherwise it comes from the category the app's maker gave it, then Perch's own list of common apps, and anything else is Other. Types are worked out on this Mac and nothing is sent.",
                                 "Automatic", "Automatic"),
        "Feel": ("How every animation moves. Smooth eases in and out, Snappy arrives quickly and settles at once, Bouncy overshoots a little.",
                 "Smooth", "Smooth"),
        "Hover speed": ("How quickly the island swells when the pointer arrives. Calm takes longer and is easier on the eye; Snappy feels instant. Off while the hover style is Instant.",
                        "Balanced", "Balanced"),
        "Glance width": ("The Glance is the small view that opens when you rest the pointer on the notch. Wider fits more, but covers more of the menu bar.",
                         "260 pt", "260 pt"),
        "When the island opens": ("Show the last page reopens where you left off. Always start on page 1 makes the first page your home page.",
                                  "Show the last page", "Show the last page"),
        "Stay open after the pointer leaves": ("Pages you work in, like the Shelf or the Controls sliders, wait this long before folding away, so a slip of the pointer doesn't close them.",
                                               "2.0 s", "2.0 s"),
        "Resting the pointer shows": ("What appears when the pointer rests on the notch. Swell (peek) shows the Glance; the other choices open the full island or Controls.",
                                      "Swell (peek)", "Swell (peek)"),
        "Hover area": ("Island only counts the island itself. Near and Wide also count resting just beside or below the notch. Clicks there still reach the menu bar.",
                       "Near", "Near"),
        "Rest before opening": ("How long the pointer must rest before the island opens. Longer stops it opening as you pass by on the way to the menu bar.",
                                "0.08 s", "0.08 s"),
        "Stay after leaving": ("How long the island waits after the pointer leaves before it closes, so a small overshoot doesn't shut it.",
                               "0.30 s", "0.30 s"),
        "Continuous swipe": ("Normally one swipe turns one page, however long it is. With this on, keep swiping across the open island to run through every page.",
                             "Off", "Off"),
        "Swipe sensitivity": ("How far your fingers must travel before a page turns. Light turns pages with a short swipe but can turn them by accident; Deliberate needs a long one.",
                              "Balanced, about 80 pt", "Balanced"),
        "⌥ + two-finger scroll adjusts": ("Hold ⌥ and scroll with two fingers over the island to change this without opening anything.",
                                          "Volume", "Volume"),
        "Take over the resting island while something runs": ("While a timer, Pomodoro or download runs, the closed island shows its progress on the left of the camera and its time on the right. Off: place the Live Activity piece yourself in Edit Island.",
                                                              "On", "On"),
        "Visualizer source": ("Rhythm draws a beat-locked pattern and needs no permission. Real audio asks once for System Audio Recording Only — sound, never the screen — and turns it into bar heights on this Mac. Nothing is stored or sent.",
                              "Rhythm", "Rhythm"),
        "Opens when the file is within": ("How close to the notch a dragged file must come before the island opens to catch it. Larger is easier to hit; smaller avoids opening as you drag past.",
                                          "120 pt", "120 pt"),
        "Alert when one app costs more than": ("An estimate of how much of each hour's battery one app uses, from its CPU time and wakeups against what the whole Mac draws. macOS doesn't give apps exact figures.",
                                               "15 min an hour", "15 min an hour"),
        "Alert when one app uses more than": ("Automatic only speaks up when a big app is actually squeezing memory. Plenty of apps are big without slowing anything down. A size warns whenever one app passes it.",
                                              "Automatic", "Automatic"),
        "Background checks": ("How often Vitals measures apps: Lighter every 2 minutes, Balanced every minute, Detailed every 30 seconds. More often catches problems sooner and uses more battery.",
                              "Lighter on battery, Balanced on power", "Lighter on battery, Balanced on power"),
    ]
}
