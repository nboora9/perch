# W-8 Feedback sender: design

## Approach

Three new pieces, each testable on its own, then one window that ties them together.

1. **Activity log** (`PerchLog`): an in-memory list of `(time, fixed words)` lines. The API takes only
   `StaticString` and numbers, so outside text cannot reach it by construction. It writes to disk
   only when a line arrives at least 30 s after the last write, and once at quit. It never runs a timer.
2. **Bundle and delivery** (`FeedbackBundle`, `FeedbackDelivery`, `IslandPicture`):
   - A pure `plan(...)` decides what goes in, applies the 10 MB cap and lists what was left out.
     The preview and Send both read the same plan.
   - `write(plan)` makes the zip at Send time only, using `NSFileCoordinator(.forUploading)`.
     No shell is used.
   - Delivery tries `NSSharingService(named: .composeEmail)`. If that is missing or fails, it moves
     the zip to Downloads and reveals it in Finder.
   - `IslandPicture` draws Perch's own island view with `cacheDisplay`. It does not capture the screen.
3. **Window** (`SendFeedbackModel` and `SendFeedbackView`):
   - The model holds the choices and snapshots the picture and log when they are ticked.
   - The view is SwiftUI in an `NSWindow`, opened the same way as the existing "Feedback for Claude" window.
   - The menu, Settings and the crash prompt all call `NotchController.showSendFeedback(fromCrash:)`.
   - `ReportService` keeps only crash finding. Its email code is removed.

### Checked on this Mac (2026-12-24)

These were checked with a scratch probe that is not in the repository:
- `NSFileCoordinator.coordinate(readingItemAt: folder, options: .forUploading)` returns a real
  `.zip` of the folder (`Folder/file` inside). It must be copied out inside the accessor block.
- `NSSharingService(named: .composeEmail)` returns "Mail", and `canPerform(["body", zipURL])` is true.
- `NSHostingView.bitmapImageRepForCachingDisplay(in:)` plus `cacheDisplay(in:to:)` drew a 200x32 pt
  SwiftUI view to 400x64 px, with no window and no Screen Recording access
  (`CGPreflightScreenCaptureAccess() == false`). No prompt appeared.

## Files to change

### T-86 Activity log (REQ-14, 15, 16, 17)
| File | Change |
|---|---|
| `Sources/Perch/Services/PerchLog.swift` (new) | `PerchLog` class (API below), `LogLine`, pruning, cap, batched write, settings-key observation, island mode observation. |
| `Tests/PerchTests/PerchLogTests.swift` (new) | AC-14, AC-15, AC-16 (unit). |
| `Sources/Perch/NotchController.swift` | Hunks **only** in: `start()` (`PerchLog.shared.start()`), `stop()` (`PerchLog.shared.flushAtQuit()`), the island-building function near line 125 (`PerchLog.shared.watch(state)`), and `showSettings` (`note("settings opened")`). |
| `Sources/Perch/Services/UpdateService.swift` | Two one-line `PerchLog.shared.error("update check failed")` / `"update install failed"` at the `.failed` assignments (lines ~84, ~126). |

### T-87 Bundle, picture, delivery (REQ-6..12)
| File | Change |
|---|---|
| `Sources/Perch/Services/FeedbackBundle.swift` (new) | `FeedbackKind`, `FeedbackReport` (Codable, `formatVersion`), `SystemInfo` (version, macOS, model; moved logic from `ReportService.systemLines`), `BundlePlan`, `FeedbackBundle.plan(...)`, `FeedbackBundle.write(_:in:)` (zip). REQ-6, 9, 12. |
| `Sources/Perch/Services/FeedbackDelivery.swift` (new) | `EmailComposing` protocol plus `NSSharingService` conformance, `FeedbackDelivery` (injectable services), `SendOutcome`, temporary-folder cleanup. REQ-8, 10, 11. |
| `Sources/Perch/Services/IslandPicture.swift` (new) | `IslandPicture.capture(view:rect:) -> NSImage/PNG Data`. REQ-7. |
| `Tests/PerchTests/FeedbackBundleTests.swift` (new) | AC-6 (report part), AC-9, AC-12. |
| `Tests/PerchTests/FeedbackDeliveryTests.swift` (new) | AC-8 (delivery part), AC-10, AC-11. |
| `Tests/PerchTests/IslandPictureTests.swift` (new) | AC-7. |

T-87 must not import or call `PerchLog`. The log text comes in as a plain `String?` argument.

### T-88 Energy check (REQ-17)
| File | Change |
|---|---|
| `scripts/energy-check.sh` | Add an idle wake-ups per second column to `measure()`. It is the difference of `top -l 1 -pid $PID -stats idlew` (a running total) read before and after each window. Add the states "Resting, activity log off" and "Resting, activity log on, events flowing". Fail if "log on" wake-ups go over "log off" by more than `--wake-tolerance`. The default is 10 % or 0.5/s, whichever is larger; that is the tolerance AC-16 refers to. Print the log's line count and write count from the state report. |
| `Sources/Perch/NotchController.swift` | **Only inside `#if ENERGY_PROBE` `installEnergyProbe()`**: commands `log:off` / `log:on` (`PerchLog.shared.enabled`), `log:burst:<n>` (n `note`s), state keys `logLines`, `logBytes`, `logWrites`. |

### T-89 Window, menu, Settings, crash prompt (REQ-1..5, 13, 18)
| File | Change |
|---|---|
| `Sources/Perch/Services/SendFeedbackModel.swift` (new) | `SendFeedbackModel` (`ObservableObject`): choices, `canSend`, snapshots, `plan`, `send`, `cancel`. REQ-2, 3, 5, 8. |
| `Sources/Perch/Views/SendFeedbackView.swift` (new) | The window's SwiftUI view, the preview sheet, the fallback note with "Copy address", and accessibility labels. REQ-2..5, 11 (UI), 18. |
| `Sources/Perch/Services/ReportService.swift` | Remove `sendFeedback`, `sendReports`, `compose`, `systemLines`, `versionLine`. Add `init(folder:defaults:now:)` for tests. Add `recentCrashFiles(days: 7)`. `scan()` marks the files seen when it offers them (offered once). REQ-1, 13. |
| `Sources/Perch/main.swift` | Menu: one "Send feedback…" item and no "Send Crash Report…". Remove `reportItem`. Extract `static func makeMenu(target:) -> NSMenu` so tests can list it. REQ-1. |
| `Sources/Perch/NotchController.swift` | Hunks **only** in: a new `showSendFeedback(fromCrash:)` next to `showFeedbackComposer` (new `sendFeedbackWindow` property), `offerCrashReport()` (actionable transient), `openTarget` (new case), `makeSettingsView` (pass `onSendFeedback`), the DEBUG diagnostics (`feedback:open`, `feedback:open:crash`, `feedback:ax` dump). Calls `PerchLog.shared.note("feedback window opened")`. |
| `Sources/Perch/IslandState.swift` | `Transient.Target` gains `case sendFeedback`. |
| `Sources/Perch/Views/SettingsView.swift` | About > Feedback section only: new copy, button "Send feedback…" calls a new `var onSendFeedback: () -> Void = {}`. Remove the `reports` observed object if nothing else uses it. |
| `Sources/Perch/Views/SettingsHelp.swift` | Key "Send Feedback…" renamed to "Send feedback…" with the text "Report a bug, glitch or idea; you see everything before it's sent". |
| `Sources/Perch/Views/SettingsKeywords.swift` | `.about` gains `bug glitch idea crash report`. |
| `Sources/Perch/Views/SettingsIndex.swift` | Regenerated with `python3 scripts/settings-index.py`, never edited by hand. |
| `Tests/PerchTests/SendFeedbackTests.swift` (new) | AC-1, AC-2, AC-3, AC-4, AC-5, AC-6 (window part), AC-8 (window part), AC-13, AC-17 (label list). |

## Interfaces, types, data flow

### PerchLog (T-86)
```swift
final class PerchLog {
    static let shared = PerchLog()
    static let defaultFolder: URL          // ~/Library/Application Support/Perch/Logs (0700), file activity.log (0600)
    static let window: TimeInterval = 600  // 10 minutes
    static let cap = 100_000               // bytes
    static let writeGap: TimeInterval = 30
    init(folder: URL = defaultFolder, now: @escaping () -> Date = Date.init)
    var enabled = true                     // energy probe only
    private(set) var writeCount = 0        // tests and probe

    func start()                           // load file, drop lines > 10 min old (delete file if none left), note "started" + version/build, observe settings keys
    func note(_ words: StaticString)
    func note(_ words: StaticString, _ number: Int)
    func error(_ words: StaticString)      // "error: " + words
    func watch(_ state: IslandState)       // $mode/$page sinks: "island opened page N", "controls opened", "island closed"; peek is skipped
    func flushAtQuit()
    func text() -> String                  // last 10 min, cap applied: what the report attaches
}
```
- **Fixed words only (REQ-15).** `note` and `error` accept `StaticString`, so only source literals compile.
  - The version line uses `UpdateService.currentVersion` and `currentBuild`, which come from Perch's own bundle.
  - Island lines use mode names from a `switch` to literals. The page index is an `Int`.
  - No public API takes a `String`.
- **Setting names (REQ-14) without touching `Preferences.swift`:**
  - `start()` reads `Mirror(reflecting: Preferences.shared).children` labels (`_showNowPlaying` becomes `showNowPlaying`).
  - It adds a KVO observer on `UserDefaults.standard` for each of those keys and logs "setting changed: <key>". Values are never read.
  - KVO fires only when that key changes. There is no polling.
  - An exclusion list, kept in `PerchLog`, skips keys the app writes by itself (for example last page or seen dates) if the developer finds any.
  - The key names are Perch's own identifiers.
- **Append path:**
  1. Drop lines older than now minus 10 min, then drop the oldest lines while the total is over 100 KB.
  2. If `now - lastWrite >= 30 s`, write the whole buffer atomically (`Data.write(.atomic)`), then set `lastWrite = now` and `writeCount += 1`.
  3. Otherwise mark the buffer dirty.
  - `flushAtQuit` writes if dirty.
  - Nothing is scheduled: no `Timer` and no `asyncAfter`.
- Line format: `2026-12-24T10:15:03+01:00 island opened page 3` (an ISO 8601 time, a space, the fixed words).
- The work runs on the main thread, where every caller already is. The write is at most 100 KB.

### Bundle (T-87)
```swift
enum FeedbackKind: String, CaseIterable, Codable { case bug, glitch, idea }   // titles "Bug", "Glitch", "Idea"
struct SystemInfo: Equatable { var perch: String; var macOS: String; var mac: String; static var current: SystemInfo }
struct FeedbackReport: Codable, Equatable {
    var formatVersion = 2                                      // v2: 12 always-present keys (see §9 note)
    var type: FeedbackKind; var text: String
    var perch: String; var macOS: String; var mac: String     // three of the 12 always-present keys
    var files: [String]? = nil; var leftOut: [String]? = nil   // present only when non-empty
    var readable: String { get }                               // report.txt and the email body
}
struct BundleInputs { var kind; var text; var system: SystemInfo; var picture: Data?; var log: String?; var crashFiles: [URL] }
struct BundlePlan: Equatable {
    var report: FeedbackReport
    var picture: Data?; var log: String?            // log possibly trimmed (oldest lines dropped)
    var crashFiles: [URL]                            // those kept
    var leftOut: [String]                            // e.g. "crash file crash-1.ips (too big)", "older log lines"
    var readableText: String { report.readable }     // preview shows exactly this
}
enum FeedbackBundle {
    static let limit = 10_000_000
    static func plan(_ inputs: BundleInputs, limit: Int = limit) -> BundlePlan   // pure; reads only crash file sizes
    static func zipName(at: Date) -> String          // "Perch-feedback-2026-12-24-101503.zip", en_US_POSIX
    static func write(_ plan: BundlePlan, in work: URL, at: Date) throws -> URL  // the zip
}
```
- **Zip contents:** `Perch-feedback-<stamp>/report.txt`, `report.json`, and only when ticked
  `island.png`, `activity.log` and the crash files under their own names.
- **Cap (REQ-12):**
  - `plan` budgets the raw bytes as limit minus 64 KB of headroom.
  - It first keeps the tester's text, the report and the picture.
  - Then it adds the log, dropping its oldest lines to fit.
  - Then it adds crash files, newest first, leaving out whole any that don't fit. Trimming an `.ips` would break it.
  - `write` checks the real zip size. If it is still over the limit, it drops crash files and then the log, re-plans, and re-zips. Deflate never grows text by more than a fraction of a percent, so this is only a guard.
- **Zip without a shell:**
  - Build the folder in `work`, then `NSFileCoordinator().coordinate(readingItemAt:options:.forUploading)`.
  - Copy the given URL to `work/<zipName>` inside the block, then remove the folder.
  - Fallback only if the coordinator errors: `Process` running `/usr/bin/ditto` with the fixed arguments `["-c", "-k", "--keepParent", folder, zip]`.

### Delivery (T-87)
```swift
protocol EmailComposing: AnyObject {
    var recipients: [String]? { get set }; var subject: String? { get set }
    var delegate: NSSharingServiceDelegate? { get set }
    func canPerform(withItems: [Any]?) -> Bool; func perform(withItems: [Any])
}
extension NSSharingService: EmailComposing {}
enum SendOutcome: Equatable { case emailOpened; case saved(URL, note: String); case failed(String) }
final class FeedbackDelivery: NSObject, NSSharingServiceDelegate {
    var makeEmail: () -> EmailComposing? = { NSSharingService(named: .composeEmail) }
    var downloads: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    var reveal: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var workRoot: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Perch-feedback")  // 0700
    var now: () -> Date = Date.init
    func send(_ plan: BundlePlan, completion: @escaping (SendOutcome) -> Void)
    static func note(for address: String) -> String   // "Attach this file to an email to \(address)."
    func sweepLeftovers()                               // removes workRoot entries older than 1 day
}
```
**Send flow (REQ-8, 10, 11):**
1. Make a fresh `workRoot/<uuid>` (0700).
2. `FeedbackBundle.write` builds the zip there.
3. If `makeEmail()` gives a service and `canPerform([readableText, zip])` is true:
   - Set `recipients = [Brand.feedbackEmail]`.
   - Set `subject = "Perch feedback: \(kind.title) · \(perch)"`.
   - Set `delegate = self`, then call `perform([readableText, zip])` and complete with `.emailOpened`.
   - The temporary zip is deleted in `didShareItems` or `didFailToShareItems`.
   - If `didFailToShareItems` arrives, run the fallback with that same zip and call the window's
     completion again with `.saved`. The window handles a second outcome.
4. Otherwise (fallback):
   - Move the zip into `downloads`. On a name clash, add " 2", " 3" and so on.
   - Call `reveal([url])`, then complete with `.saved(url, note(for: Brand.feedbackEmail))`.
   - Remove the work folder.

### Island picture (T-87)
`IslandPicture.capture(view: NSView, rect: CGRect) -> NSImage?`:
- It uses `view.bitmapImageRepForCachingDisplay(in: rect)` and `view.cacheDisplay(in: rect, to: rep)`, which gives `NSImage(size: rect.size)` and PNG `Data`.
- It never uses `CGWindowListCreateImage`, `CGDisplayCreateImage` or ScreenCaptureKit, so there is no permission prompt. A test checks this in the source.
- T-89 passes the active island's `host` and `host.interactiveFrame` (from `Island`), so the picture is the island only.

### Window (T-89)
```swift
final class SendFeedbackModel: ObservableObject {
    init(fromCrash: Bool, crashFiles: [URL], system: SystemInfo = .current,
         takePicture: @escaping () -> Data?, readLog: @escaping () -> String,
         delivery: FeedbackDelivery)
    @Published var kind: FeedbackKind          // .bug at start (always, and from crash)
    @Published var text = ""
    @Published var includePicture = false      // turning it on calls takePicture() once (snapshot)
    @Published var includeLog = false          // turning it on snapshots readLog()
    @Published var includeCrash: Bool          // = fromCrash && !crashFiles.isEmpty
    let crashFiles: [URL]                      // empty: the crash box is hidden
    var showsCrashBox: Bool { !crashFiles.isEmpty }
    var canSend: Bool                          // !text.trimmed.isEmpty || (includeCrash && showsCrashBox)
    var plan: BundlePlan                       // FeedbackBundle.plan(current choices + snapshots)
    @Published private(set) var outcome: SendOutcome?
    func send()                                // delivery.send(plan); log "feedback sent"
    func cancel()                              // drops snapshots; nothing written
    static let collectedLine = "Sends your note, the type, and your Perch, macOS and Mac versions. Picture and log only if ticked. Nothing is sent until you press Send."
}
```
- **Preview:** a sheet that shows `plan.readableText`, the `NSImage` from `plan.picture`, `plan.log` in a scrolling monospaced text view, the crash file names, and `plan.leftOut`. It is recomputed from `plan`, so it matches Send and updates when a tick changes (REQ-5).
- **Keyboard and VoiceOver (REQ-18):**
  - The type is a segmented `Picker` labelled "Type", followed by "Describe what happened" (`TextEditor`) and the three `Toggle`s with explicit labels.
  - "See exactly what will be sent", Cancel (`.cancelAction`, Escape) and Send (`.keyboardShortcut(.return, modifiers: .command)`, ⌘Return, because Return makes a new line in the text box).
  - Focus starts in the text box.
- **Window:**
  - `showSendFeedback(fromCrash:)` reuses an open window, or makes one about 480x420 (`.titled, .closable`) and activates the app.
  - Closing the window calls `model.cancel()`.
  - After `.emailOpened` the window closes. After `.saved` it shows the note with a "Copy address" button and a Done button.
- **Crash prompt (REQ-13):**
  - `offerCrashReport` uses `Transient.actionable(... title: "Perch quit unexpectedly", detail: "Click to send a report", target: .sendFeedback ...)`.
  - `openTarget` with `.sendFeedback` calls `showSendFeedback(fromCrash: true)` with `ReportService.shared.pending`.
  - `scan()` stores the seen date when it returns true, so the next scan offers nothing for the same files. The URLs stay in `pending` for this session.
  - The menu and Settings open with `fromCrash: false` and `crashFiles = ReportService.shared.recentCrashFiles(days: 7)` (newest 3), so the box shows unticked when a crash file exists (AC-3).
- **Menu:** `AppDelegate.makeMenu(target:)` builds Open the island, Edit Island…, Send feedback…, (DEBUG) Tell Claude…, the separator, the update item, Settings…, and Quit. `menuNeedsUpdate` no longer touches a report item.

**Data flow:**
1. The menu, Settings or the crash transient calls `NotchController.showSendFeedback`, which creates `SendFeedbackModel`.
2. The view calls `model.plan` for the preview and Send.
3. `FeedbackBundle.write` and then `FeedbackDelivery` either open Mail compose or save to Downloads, reveal the file and show the note.

The log is fed by events Perch already handles: start, quit, island mode changes, setting keys, settings and feedback windows, and update failures. `PerchLog.text()` is read only when the log box is ticked.

## Edge cases and risks

1. **Lines in the last 30 s before a crash are lost.**
   - With no timer, lines written in the 30 s before a crash stay only in memory and are lost. Those are the most useful lines for a crash.
   - The spec accepts this trade-off (REQ-17). If the user wants it, a later change could flush error lines straight away; that would break "at most once every 30 s".
2. **Compose service behaviour.**
   - With Mail installed but no account set up, `canPerform` is true and Mail opens its account setup. Perch can't detect this, so no Downloads fallback happens.
   - A third-party default mail app may not provide the service. In that case `makeEmail()` returns nil and the fallback runs, which is correct.
   - When the delegate callbacks fire for compose email (when the window is shown or when mail is sent) is not documented. The manual check should confirm that the attachment survives deleting the temporary zip in `didShareItems`. If Mail reads the attachment lazily, keep the zip until the next launch's `sweepLeftovers()` (older than 1 day) instead.
3. **Picture accuracy.** `cacheDisplay` may not draw Core Animation-only content: the spinning agent animation that was moved to Core Animation, visual-effect blur, and Metal. The picture can differ slightly from what is on screen. With the window open the island is usually collapsed. This must be checked visually on a real build (frames), per the "verify visually" rule.
4. **Tab reach (AC-17).** macOS reaches pickers, check boxes and buttons with Tab only when System Settings > Keyboard > Keyboard navigation is on. QA must test with it on, and also with VoiceOver.
5. **Settings keys seen through `Mirror`.**
   - A label that doesn't match its UserDefaults key just won't log. That is a gap, not a leak.
   - Keys the app writes by itself at high rates would spam the log. The cap bounds this, but the developer should check them and add them to the exclusion list.
   - Do not observe `customWidgets`, `layout` or `design` value content. Only key names are logged.
6. **Same-file edits across tasks.** `NotchController.swift` is edited by T-86, T-88 and T-89 in separate functions, as listed above. It also has uncommitted Add-ons and Energy changes. Edit hunks with the Edit tool. Do not rewrite the file.
7. **Overlaps with unmerged copies (flag for the merge):**
   - `SettingsView.swift`: Starter packs edits `layoutPane`. Better widgets edits feature rows. W-8 edits only the About > Feedback section and adds one init closure.
   - `SettingsHelp.swift`, `SettingsKeywords.swift`, `SettingsIndex.swift`: all three work items edit them. Merge Help and Keywords by hand. **Regenerate `SettingsIndex.swift` after every merge.**
   - `NotchController.swift`: Starter packs and W-8 T-88 both add to `installEnergyProbe()` and its state report. Better widgets edits `startServices` and terminate, near T-86's `start()` and `stop()` hunks.
   - `scripts/energy-check.sh`: Starter packs adds `--packs`, Better widgets adds states, main has uncommitted Add-ons changes, and T-88 adds the wake-up column and log states. **This is the most likely textual conflict.**
   - W-8 does **not** touch `Preferences.swift`, `ExpandedView.swift`, `Onboarding.swift` or `Sources/Perch/AddOns/*`.
8. **ClipboardStore.** "Copy address" puts the address on the clipboard, and Perch's clipboard history will keep it. That is harmless and user-initiated.
9. **Privacy in `report.json`.** `files` and `leftOut` hold only Perch-made names (`island.png`, `activity.log`, and crash files under neutral names `crash-1.ips`, `crash-2.ips`, newest first, never the real `Perch-…` names, which can carry the Mac's name). They are absent when nothing is ticked, so with everything off the keys are exactly the 12 always present (v2): `formatVersion`, `type`, `text`, `perch`, `macOS`, `mac`, `sent`, `timeZone`, `macName`, `chip`, `memoryGB`, `noticed`. `files` and `leftOut` are the only optional keys.
10. **Downloads.** Perch is not sandboxed, so writing to `~/Downloads` needs no prompt. A test always injects a temporary folder.

## Test plan

Unit tests use Swift Testing in `Tests/PerchTests`, run with `swift test`. No real email is sent. Every service, folder and clock is injected.

| AC | How | Where |
|---|---|---|
| AC-1 | Unit: `AppDelegate.makeMenu(target:)` titles contain exactly one "Send feedback…" with the expected action and none "Send Crash Report…". `SettingsIndex` has an `.about` entry for "Send feedback…". Manual: click both and the same window opens. | `SendFeedbackTests.swift`; manual (T-90) |
| AC-2 | Unit on `SendFeedbackModel`: three kinds, `kind == .bug`, `canSend` false, then true with text, then false after clearing with no crash. | `SendFeedbackTests.swift` |
| AC-3 | Unit: from the menu with a test crash file, all three are off and `showsCrashBox` is true. With no crash files, `showsCrashBox` is false. With `fromCrash: true`, `includeCrash` is true. | `SendFeedbackTests.swift` |
| AC-4 | Unit: `collectedLine` mentions what is collected and "Nothing is sent until you press Send". Manual: the line is visible. | `SendFeedbackTests.swift`; manual |
| AC-5 | Unit: with a fake picture and a fake log ticked, `plan.readableText` equals the `report.txt` inside the zip that `write` makes, and the log is equal. Untick the log and `plan.log == nil`, and the readable text has no log entry. Manual: the preview updates live. | `SendFeedbackTests.swift`; manual |
| AC-6 | Unit: put a marker on the clipboard (a private `NSPasteboard(name:)`, not the general one, plus a general-pasteboard variant that is restored after), and use test window titles and file names with markers. Build with every tick on (log fed marker-carrying events through the public API, which can't accept them, plus the observed keys). Unzip and check that no marker appears in any file, in `plan`, or in `PerchLog.text()`. With every tick off, the `report.json` keys equal the 12 v2 keys {formatVersion, type, text, perch, macOS, mac, sent, timeZone, macName, chip, memoryGB, noticed}. | `FeedbackBundleTests.swift`, `SendFeedbackTests.swift` |
| AC-7 | Unit: an `NSHostingView` of a 200x32 view inside a 600x80 frame, captured with the island rect. The image is 200x32 pt, not the screen size. Source check: `IslandPicture.swift` has no `CGWindowListCreateImage`, `CGDisplayCreateImage`, `SCScreenshotManager` or `SCShareableContent`. `CGPreflightScreenCaptureAccess()` is the same before and after. Manual: no prompt, and the picture shows the island. | `IslandPictureTests.swift`; manual |
| AC-8 | Unit: a fake `EmailComposing` that counts calls, and a temporary empty folder used as both Downloads and the work root. Open the model, type, tick both extras, read `plan`, cancel: the fake saw 0 calls and the folders are empty. Then send: exactly one `perform`. | `SendFeedbackTests.swift`, `FeedbackDeliveryTests.swift` |
| AC-9 | Unit: `write` to a temporary folder, unzip with `/usr/bin/ditto -x -k` (tests only). It contains `report.txt` and `report.json` (with `formatVersion == 2`), plus only the ticked files. The name matches `^Perch-feedback-\d{4}-\d{2}-\d{2}-\d{6}\.zip$`. | `FeedbackBundleTests.swift` |
| AC-10 | Unit: the fake can perform. It was called once, with recipients `[Brand.feedbackEmail]`, a subject containing the kind title and the version, items `[readableText, zipURL]` (one file), and the Downloads folder stays empty. | `FeedbackDeliveryTests.swift` |
| AC-11 | Unit: the fake is nil (and separately says it cannot perform), and a fake reveal. The zip is in the test Downloads, the reveal was called with `[thatURL]`, and the note contains "Attach this file to an email to" plus the address. Also test `didFailToShareItems` leading to the fallback. | `FeedbackDeliveryTests.swift` |
| AC-12 | Unit: an 8 MB random crash file (does not compress) and a 3 MB log. The zip is at most 10 MB, the text is intact, and `plan.leftOut` names what was left out (also in `readableText`). | `FeedbackBundleTests.swift` |
| AC-13 | Unit: `ReportService(folder: temp, defaults: suite, now:)` with a seen date set and a new `Perch-….ips`. `scan()` is true once and false the second time. Opening the model with `fromCrash: true` and `pending` gives `.bug` and the crash ticked. The fake email sees 0 calls before `send()`. Manual or debug: the crash transient is clickable and opens the window (`feedback:open:crash` for frames). | `SendFeedbackTests.swift`; manual |
| AC-14 | Unit: a `PerchLog` on a temporary folder. Send the island mode changes and setting-key changes, and try marker strings: the API refuses non-literals, so the test confirms the key path is the only dynamic input and that values are never logged. Every line matches `^\S+ [a-z0-9 :]+$` and no marker appears. | `PerchLogTests.swift` |
| AC-15 | Unit: a movable clock. Log across 25 min: `text()` holds only lines from the last 10 min. Then 300 KB of lines: at most 100 KB, with the first lines dropped. A temporary folder with a file whose lines are 30 min old: after `start()` the file is gone. | `PerchLogTests.swift` |
| AC-16 | Unit: a fake clock, 1000 notes inside 30 s: `writeCount <= 1`; after `flushAtQuit` it is at most 2. Source check: `PerchLog.swift` has no `Timer`, `asyncAfter`, `DispatchSource` or `RunLoop`. Script: `scripts/energy-check.sh` with the log-on wake-ups within `--wake-tolerance` of log-off. | `PerchLogTests.swift`; T-88 script run |
| AC-17 | Unit: `SendFeedbackView.controlLabels` lists every control with a non-empty label. Debug `feedback:ax` writes the window's accessibility tree (role and label) to perch-diagnostics, and QA checks it. Manual: Keyboard navigation on, Tab reaches every control, Space toggles, ⌘Return sends, Escape cancels, and VoiceOver reads every label. | `SendFeedbackTests.swift`; manual (T-90) |

## Parallel slices and file ownership

| File | T-86 log | T-87 bundle | T-88 energy | T-89 window |
|---|---|---|---|---|
| `Services/PerchLog.swift` (new) | **owns** | - | reads API | calls `note` |
| `Tests/PerchTests/PerchLogTests.swift` (new) | **owns** | - | - | - |
| `Services/UpdateService.swift` | **owns** (2 lines) | - | - | - |
| `Services/FeedbackBundle.swift` (new) | - | **owns** | - | uses |
| `Services/FeedbackDelivery.swift` (new) | - | **owns** | - | uses |
| `Services/IslandPicture.swift` (new) | - | **owns** | - | uses |
| `Tests/PerchTests/FeedbackBundleTests.swift`, `FeedbackDeliveryTests.swift`, `IslandPictureTests.swift` (new) | - | **owns** | - | - |
| `scripts/energy-check.sh` | - | - | **owns** | - |
| `Services/SendFeedbackModel.swift`, `Views/SendFeedbackView.swift` (new) | - | - | - | **owns** |
| `Services/ReportService.swift`, `main.swift`, `IslandState.swift` | - | - | - | **owns** |
| `Views/SettingsView.swift`, `SettingsHelp.swift`, `SettingsKeywords.swift`, `SettingsIndex.swift` (regenerated) | - | - | - | **owns** |
| `Tests/PerchTests/SendFeedbackTests.swift` (new) | - | - | - | **owns** |
| `NotchController.swift` | `start()`, `stop()`, island build, `showSettings` | - | `#if ENERGY_PROBE` block only | `showSendFeedback`, `offerCrashReport`, `openTarget`, `makeSettingsView`, DEBUG diagnostics |

- **Wave 1 (parallel):** T-86 and T-87. They share no files. T-87 does not reference `PerchLog`, and T-86 does not reference the bundle.
- **Wave 2:**
  - T-89 needs T-86 and T-87.
  - T-88 needs T-86.
  - T-88 and T-89 can run together, because they touch disjoint functions of `NotchController.swift` and nothing else in common. If they run in the same checkout at the same time, edit only your own hunks.
- **Never touched:** `Sources/Perch/AddOns/*`, `Preferences.swift`, `ExpandedView.swift`, `Onboarding.swift`, `FeedbackService.swift` ("Feedback for Claude" stays unchanged), and `CHANGELOG.md` (T-92).

## Report format (REQ-19..REQ-25)

Added for T-113 against spec version d6020e03830431e6. The code referred to is the T-101 working copy
(`scratchpad/w8/T-101`), which is not merged yet. Line numbers are from that copy.

### Approach

- Today `FeedbackReport.readable` (`FeedbackBundle.swift:48-61`) builds report.txt from the five
  fields plus "Included" and "Left out". It is replaced by one pure builder, `ReportText`, in a new file.
- The plan carries everything the builder needs: the send time, the time zone, the log entries and
  the crash file times. `BundlePlan.readableText` returns the builder's output. report.txt, the
  email body (`FeedbackDelivery.swift:65`) and the preview all read that one string, as they do today.
- `PerchLog` keeps its private on-disk format (ISO times, short fixed words). That format never
  leaves the Mac. Everything a report shows is rendered through a closed table of plain sentences.
- Two small wording changes are made at the source: a page is logged by its feature key instead of
  its number, and errors are exposed as entries.

### Files to change

| File | Change | REQ |
|---|---|---|
| `Sources/Perch/Services/ReportText.swift` (new) | `LogEntry`, `ReportText.build(...)` (report.txt), `ReportText.clock(...)` (HH:mm:ss), `ReportText.sentLine(...)`, `ReportText.sentence(for:)` (closed event table), `ReportText.settingNames` (closed table), `ReportText.noticed(...)`. Pure: no I/O, no globals. | 19-23 |
| `Sources/Perch/Services/MacNames.swift` (new) | `MacNames.name(for code:) -> String?` (a built-in model-code table), `MacNames.describe(...)`, the "This Mac" line. | 24 |
| `Sources/Perch/Services/FeedbackBundle.swift` | `SystemInfo` gains `macName`, `chip` and `memoryGB` (filled in by `current`). `BundleInputs` gains `entries: [LogEntry]`, `includeLog: Bool`, `sentAt: Date` and `timeZone: TimeZone`, replacing `log: String?`. `plan` renders the timeline, applies the cap to those rendered lines, and adds crash times. `FeedbackReport` gains the new JSON fields and `formatVersion = 2`. `readable` is removed and `readableText` calls `ReportText.build`. `reduced` keeps the noticed list. | 19-24 |
| `Sources/Perch/Services/PerchLog.swift` | Add `entries() -> [LogEntry]` (the last 10 min, cap applied; `text()` stays for the energy probe). `watch`: log `"island opened page: <featureKey>"` / `"island page: <featureKey>"` using `Feature.owning` on `Preferences.shared.shownPages[page]` at log time, else `"island opened"` / `"island page changed"`. The key is `Feature.rawValue`, a Perch identifier, under the same rule as setting keys. | 22 |
| `Sources/Perch/Services/SendFeedbackModel.swift` | `readLog: () -> [LogEntry]`, `now: () -> Date = Date.init`, `timeZone: TimeZone = .current`. Snapshot the entries once at init and again when the log is ticked. The snapshot is always passed (errors for "What Perch noticed"), and `includeLog` decides the timeline and activity.log. The text is passed unchanged (the trim is only in `canSend`). | 20, 21, 23 |
| `Sources/Perch/Views/SendFeedbackView.swift` | Preview: one monospaced, selectable `Text(plan.readableText)` (the timeline and the file list are now inside it), plus the picture. Remove the separate "Activity log" and "Crash files" blocks (`:113-120`). | 19, 23 (REQ-5) |
| `Sources/Perch/NotchController.swift` | One hunk in `showSendFeedback`: `readLog: { PerchLog.shared.entries() }` (`:1687`). | 23 |
| `Tests/PerchTests/ReportTextTests.swift` (new) | AC-18..AC-23 (unit). | |
| `Tests/PerchTests/FeedbackBundleTests.swift`, `SendFeedbackTests.swift`, `FeedbackSafetyTests.swift`, `FeedbackDeliveryTests.swift` | Update fixtures (`SystemInfo`, `BundleInputs`, the `readLog` type). Update the AC-6 key-set check to the new JSON keys. Add the AC-24 test. | |

Not changed: `FeedbackDelivery.swift` (REQ-25 is already met, see below), `ReportService.swift`, `UpdateService.swift`.

### report.txt layout (REQ-19, 20)

```
Perch bug report                                   <- "Perch bug report" | "Perch glitch" | "Perch idea"
Sent Wednesday 1 July 2026, 08:43:14 (British Summer Time, BST)

What you said
<text, byte for byte>

What Perch noticed
08:41:02 · Checking for updates failed             <- one line per error entry (time from the log)
Perch quit unexpectedly (crash-1.ips)              <- one line per crash file in the plan
                                                   <- or the single line "Nothing unusual"
This Mac
MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)

Timeline (last 10 minutes)                         <- only when the log is ticked
08:40:00 · Perch started
...
Attached                                           <- only if any: island.png, activity.log, crash-1.ips
Left out                                           <- only if any (REQ-12)
```
- Sections are separated by one blank line. The builder joins fixed strings and inserts `text` as is:
  no trimming, no normalisation and no wrapping. `kind` maps to the title with a `switch`, and
  `FeedbackKind.title` stays as it is for the picker and the subject.
- The attached `activity.log` holds exactly the timeline lines, rendered the same way. The raw ISO
  format never leaves the Mac.
- A crash line in "What Perch noticed" has no time, because its date can be days old and REQ-21
  allows only one date. A crash line also goes into the timeline, at its file time, only when that
  time is inside the 10-minute window. Error lines come from the log, so they are always inside the window.

### Times (REQ-21)

- `ReportText.clock(date, tz) -> String`: `DateFormatter`, `en_US_POSIX`, `"HH:mm:ss"`, `timeZone = tz`.
- `ReportText.sentLine(date, tz)`: `"Sent " + "EEEE d MMMM yyyy" + ", " + clock + " (" + zoneName + ", " + abbr + ")"`.
  - `zoneName = tz.localizedName(for: tz.isDaylightSavingTime(for: date) ? .daylightSaving : .standard, locale: en_US_POSIX)`.
  - `abbr = tz.abbreviation(for: date)`. If either is nil, it is left out, along with its comma.
- The clock and zone are injected: `SendFeedbackModel(now:timeZone:)` passes `sentAt: now()` and the
  `timeZone` into `BundleInputs`. Tests pass a fixed `Date` and `TimeZone(identifier:)`. No code
  reads `TimeZone.current` or `Date()` below the model.
- report.json `sent` is written with the same zone as `yyyy-MM-dd'T'HH:mm:ssxxx`: a local offset,
  no milliseconds, never `Z`.

### Event wording: a closed table (REQ-22, 15)

`ReportText.sentence(for words: String) -> String` is a `switch` over the exact words `PerchLog`
writes. Only literals are returned, and the input is never echoed.

| Stored words (`PerchLog`) | Sentence |
|---|---|
| `started version … build …` | Perch started |
| `quit` | Perch quit |
| `island closed` | Closed the island |
| `island opened page: <featureKey>` | Opened the island on the `<Feature.title>` page |
| `island opened`, `island opened page <n>` (older builds), unknown key | Opened the island |
| `island page: <featureKey>` | Moved to the `<Feature.title>` page |
| `island page changed`, `island page <n>`, unknown key | Moved to another page |
| `controls opened` / `activity opened` / `agents opened` | Opened the controls / Opened the activity view / Opened the agents view |
| `settings opened` | Opened Settings |
| `feedback window opened` | Opened Send feedback |
| `feedback sent` | You sent feedback |
| `setting changed: <key>` with `<key>` in `settingNames` | Changed the `<name>` setting |
| `setting changed: <key>` otherwise | Changed a setting |
| `error: update check failed` | Checking for updates failed |
| `error: update install failed` | Installing an update failed |
| `error: <anything else>` | Something went wrong inside Perch |
| anything else (including `energy probe event`) | Perch noted something |

- A page name comes only from `Feature(rawValue:)?.title`, which is fixed text in `Features.swift:10-17`.
  A page made only of tiles has no fixed name (custom tile names are typed by the person, so they
  are never used). It gets "Opened the island", never a number. The feature is resolved when the
  line is logged, because page order can change later.
- `settingNames: [String: String]` maps `Preferences` keys to their Settings label, for example
  `"hapticFeedback": "Haptics"`. The developer fills it from the labels in `SettingsView`. Keys it
  does not cover fall back to "Changed a setting". Values are never read (`PerchLog.swift:172-184`).
- An entry is an error when its words start with `"error: "`. `ReportText.noticed` returns one line
  per error entry (`clock · sentence`), then one per crash name (`"Perch quit unexpectedly (<neutral name>)"`).
  If there are none, it returns `["Nothing unusual"]`.
- Neutral crash names stay as they are (`FeedbackBundle.neutralName`). The real file name never appears.

### This Mac (REQ-24)

- `SystemInfo.current` (`FeedbackBundle.swift:23-33`) adds two values. Neither needs a permission:
  - `chip`: `sysctlbyname("machdep.cpu.brand_string")`. It was checked on this Mac and gives "Apple M4".
  - `memoryGB`: `Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())`. 17179869184 gives 16.
  - `mac` keeps the raw code (`hw.model`, "Mac16,12"), which goes into report.json.
- `MacNames.swift` holds `static let names: [String: String]`. It covers the Apple silicon codes for
  machines that run macOS 14 and later, mapped to the family name only ("MacBook Air", "MacBook Pro",
  "Mac mini", "iMac", "Mac Studio", "Mac Pro"), for example `"Mac16,12": "MacBook Air"`. The developer
  checks each entry against Apple's "Identify your … model" support pages. Intel codes keep their
  family prefix: a code starting with `MacBookAir`, `MacBookPro`, `Macmini` or `iMac` maps to that
  family by prefix.
- `MacNames.describe(code:chip:memoryGB:macOS:perch:)` returns
  `"<name>, <chip>, <n> GB · macOS <v> · Perch <p>"`.
  - An unknown code gives the name "Mac".
  - An empty chip and its comma are left out. Memory 0 and its comma are left out.
  - The code itself never appears.

### report.json (REQ-19)

- `formatVersion: 2`.
- Kept: `type`, `text`, `perch`, `macOS`, `mac` (the raw code).
- Added, always present: `sent` (local ISO, see above), `timeZone` (identifier), `macName`, `chip`,
  `memoryGB`, `noticed` (the same lines as report.txt, `["Nothing unusual"]` when empty).
- `files` and `leftOut` stay optional as now. The JSON holds no timeline: activity.log is the timeline file.
- `readableText` and the JSON are built from one `BundlePlan`, so they cannot drift.

### Preview (REQ-5 with REQ-19, 23)

- The sheet shows `plan.readableText`, which holds the summary, "What Perch noticed" (errors are
  included even when the log is unticked), the timeline and the attached and left-out lists, followed by the picture.
- `FeedbackBundle.build` writes the same string to report.txt (`FeedbackBundle.swift:216`).
- The send time in the preview is the moment the preview was built. The real report takes the
  moment Send was pressed. Every other byte is the same (see the risks below).

### REQ-25: already met by `FeedbackDelivery` (no code change)

| Part of REQ-25 | Where |
|---|---|
| Built in a private temporary folder | `workRoot` = `$TMPDIR/Perch-feedback` (`:24`). Root and per-send UUID folder are created 0700 (`:52-56`). The zip is built inside it (`:58`), and its staging folder is removed by `defer` (`FeedbackBundle.swift:214`). |
| Kept after hand-off to Mail until Perch quits | `didShareItems` only drops the entry (`:112-115`). `removeSessionWork` (`:117-122`) is called from `NotchController.stop()` (`:89`). |
| Leftovers older than a day removed at next launch | `sweepLeftovers(maxAge: 86_400)` (`:124-133`), called in `start()` (`NotchController.swift:49`) and on window open (`:1680`). |
| Fallback moves the zip to Downloads, nothing left behind | `moveItem` then `removeItem(work)` (`:91-92`). The work folder is also removed on failure (`:96`) and on a failed build (`:60`). |

One small gap, optional hardening that the review does not need to block on: `createDirectory`
with `attributes` does not change the mode of a root that already exists. `$TMPDIR` is already
per-user and 0700, so this is safe today. If wanted, add
`setAttributes([.posixPermissions: 0o700], ofItemAtPath: workRoot.path)` after `:55`. The AC-24 test
checks the mode either way.

### Edge cases and risks

1. **The send time differs between preview and Send.** "Sent …" is the only line that can change
   between them. Freezing it at window open would state a wrong time. The tests compare preview and
   report.txt under one fixed clock.
2. **"What Perch noticed" reads the log when the box is unticked.** Only lines that start with
   `error: ` are used, and they become fixed sentences (decision 7). The snapshot is taken at window
   open and refreshed on tick, so the preview and Send see the same entries.
3. **Crash events are not log lines.** The log cannot hold file names (REQ-15), and neutral names
   exist only in the plan. The crash line therefore comes from the ticked crash file and its time.
   The AC-21 "log fixture … crash found (crash-1.ips)" is built as log entries plus one ticked test
   crash file inside the window.
4. **AC-6 key set.** The every-tick-off JSON now has more keys than the original five fields: the
   send time, the Mac in words and the noticed lines that REQ-19, 23 and 24 add. The AC-6 test
   compares against the new fixed set and still checks the markers.
5. **The letter "Z" in AC-20.** Zone names can contain it ("New Zealand…"). The test checks for no
   `\d\dZ`, no `T\d\d:` and no `\.\d{3}`, under London and a second zone such as Asia/Kolkata (IST, +05:30).
6. **`abbreviation(for:)`** gives "GMT+5:30"-style text for some zones. That is acceptable.
   London gives "BST" in summer, and the test asserts it.
7. **The model table goes stale** with new Macs. The fallback line keeps it readable. Adding a code
   is a one-line change.
8. **Byte-exact text.** NSTextView may turn typed quotes into smart quotes. That happens before the
   model sees the text, so the bytes are still "as typed". The builder must not call
   `trimmingCharacters` or `components(separatedBy:)` on it.

### Test plan (AC-18..AC-24)

All tests are unit tests in Swift Testing, with a fixed `Date`, `TimeZone(identifier:)`, `SystemInfo` and temporary folders.

| AC | How | Where |
|---|---|---|
| AC-18 | Build a bug plan with log entries and a test crash file ticked, and write the zip. In report.txt, the header lines appear in order: "Perch bug report", `Sent …`, "What you said", "What Perch noticed", "This Mac". "Timeline" and `crash-1.ips` come after "This Mac". report.json has the same `type`, `text`, `perch`, `macOS` and `noticed`. Glitch gives "Perch glitch" and Idea gives "Perch idea". | `ReportTextTests.swift` |
| AC-19 | Text with `"  lead\n\n\ttab  \r\n✓ € «x»  \n"`. report.txt has the prefix `title\nSent…\n\nWhat you said\n` + text + `\n\nWhat Perch noticed`, compared as `Data`. The JSON `text` is equal. | `ReportTextTests.swift` |
| AC-20 | `Date` = 2026-07-01 07:43:14 UTC with Europe/London gives `Sent Wednesday 1 July 2026, 08:43:14 (British Summer Time, BST)` and timeline lines like `08:4x:xx · …`. There is no ISO, `Z` suffix, milliseconds or second date (regex). Under Asia/Kolkata the same moment gives `13:13:14` and `IST`. | `ReportTextTests.swift` |
| AC-21 | Entries: started, quit, `island opened page: today`, `island opened page 3` (old), `setting changed: hapticFeedback` (value set in a test defaults suite to "MARKER-VALUE"), `error: update check failed`, plus unknown words carrying `MARKER-title https://marker.example /Users/x/marker.txt`, and a ticked crash file in the window. Every line matches `^\d{2}:\d{2}:\d{2} · [^·]+$`. The output has "Today", has no page number, has "Changed the Haptics setting" and "Perch quit unexpectedly (crash-1.ips)", and no marker. A table test runs every row of the event table, plus `sentence(for:)` on 50 random strings: the output is always one of the table's literal set. | `ReportTextTests.swift`, `PerchLogTests.swift` (the `watch` feature-key line) |
| AC-22 | (a) A ticked crash, 2 error entries and the log ticked: noticed has exactly 3 lines. (b) The same entries, log unticked, no crash: both error lines are present, the zip has no `activity.log`, and `model.plan.readableText` == unzipped report.txt. (c) `error: MARKER …` gives "Something went wrong inside Perch". (d) No crash and no errors: the section reads `Nothing unusual`. | `ReportTextTests.swift`, `SendFeedbackTests.swift` (b, through the model) |
| AC-23 | `MacNames.describe("Mac16,12", "Apple M4", 16, "27.0.1", "0.9.0 (build 3)")` == `"MacBook Air, Apple M4, 16 GB · macOS 27.0.1 · Perch 0.9.0 (build 3)"`. `"Mac99,9"` gives `"Mac, Apple M4, 16 GB · …"`, with no `Mac99`, no `, ,` and no empty part. An empty chip and 0 GB still give a complete line. The preview's `readableText` contains the same line. | `ReportTextTests.swift` |
| AC-24 | A temporary `workRoot` and a fake service that accepts: after `send`, the zip exists under `workRoot`; after `removeSessionWork()` it is gone. Sweep with entries set to 2 days and 1 hour old (`setAttributes(.modificationDate)`): only the 2-day one is removed. A fake that cannot perform: the zip is in the test Downloads and `workRoot` has no files. The `workRoot` mode is `0o700`. This extends `sweepRemovesOldEntriesOnly` and `S3_…`. | `FeedbackDeliveryTests.swift` |

Manual (T-90): open the preview with the log unticked after forcing an update-check error. The
noticed line is shown and the email body matches.

### Slices

This is one developer slice, because every file above is on the same data path (`ReportText` to
`BundlePlan` to the model and preview). It could be split only as:
- **A**: `ReportText.swift`, `MacNames.swift` and `ReportTextTests.swift`. These are pure and have no dependencies.
- **B**: `FeedbackBundle.swift`, `PerchLog.swift`, `SendFeedbackModel.swift`, `SendFeedbackView.swift`,
  the `NotchController.swift` hunk and the fixture updates. B starts after A's types are fixed.

They touch disjoint files, but B needs A, so running them in parallel gains little. One developer is recommended.
