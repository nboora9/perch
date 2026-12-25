#if DEBUG || ENERGY_PROBE
import AppKit
import Foundation

/// Test and energy-probe commands for the Better widgets. Compiled only into Debug and
/// ENERGY_PROBE builds, never a release. No clicks, no keystrokes, no real audio, no real Shortcuts.
enum WidgetTestHooks {
    enum Command: Equatable {
        case feature(Feature, Bool)
        case focus(String)          // start | stop | complete
        case callFake(Bool)
        case pin(String)
        case fill(Int)              // clip:fill:N, N throwaway in-memory copies so the tile has pages
        case widgetsPage
        case todayPage
    }

    /// Pure: "feature:meetingMode:off" -> .feature(.meetingMode, false). Nil for anything else.
    static func parse(_ command: String) -> Command? {
        let p = command.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        switch p.first {
        case "feature":
            guard p.count == 3, let f = Feature(rawValue: p[1]), p[2] == "on" || p[2] == "off" else { return nil }
            return .feature(f, p[2] == "on")
        case "focus":
            guard p.count >= 2, ["start", "stop", "complete"].contains(p[1]) else { return nil }
            return .focus(p[1])
        case "call":
            guard p.count == 3, p[1] == "fake", p[2] == "on" || p[2] == "off" else { return nil }
            return .callFake(p[2] == "on")
        case "clip":
            guard p.count == 3, !p[2].isEmpty else { return nil }
            if p[1] == "pin" { return .pin(p[2]) }
            if p[1] == "fill", let n = Int(p[2]), n > 0 { return .fill(min(n, 40)) }
            return nil
        case "widgets":
            guard p.count == 2 else { return nil }
            return p[1] == "page" ? .widgetsPage : p[1] == "today" ? .todayPage : nil
        default: return nil
        }
    }

    /// The fake caller: a bundle id no real app has.
    static let fakeCall = CallApp(bundleID: "app.perch.test.call", name: "Test Call")

    /// Diagnostics handler: true when the command was one of ours.
    @discardableResult
    static func handle(_ command: String) -> Bool {
        guard let c = parse(command) else { return false }
        run(c)
        return true
    }

    /// Energy-probe handler: the probe splits on ":" into at most four parts; put them back.
    static func probe(_ parts: [String]) {
        _ = handle(parts.joined(separator: ":"))
    }

    private static func run(_ c: Command) {
        switch c {
        case .feature(let f, let on):
            Preferences.shared.setOn(f, on)
        case .focus(let what):
            let focus = FocusController.shared
            switch what {
            case "start":
                // Never run the user's real Do Not Disturb Shortcuts in a probe (the check restores your settings after).
                WidgetOptions.shared.focusUsesDoNotDisturb = false
                focus.start()
            case "stop": focus.stop()
            default: focus.stop()   // "complete" ends the block now; the controller logs only real completions
            }
        case .callFake(let on):
            CallWatch.shared.apply(detect: on ? fakeCall : nil, muted: false, now: Date())
        case .pin(let text):
            pin(text)
        case .fill(let n):
            // Recent copies live in memory only (nothing is saved), so this never touches the Pinned folder.
            for i in 1...n { ClipboardStore.shared.remember(.text("energy probe copy \(i)")) }
        case .todayPage:
            let prefs = Preferences.shared
            prefs.design.addPage(CanvasGeometry.fullPage(.today))
        case .widgetsPage:
            let prefs = Preferences.shared
            prefs.design.addPage(CanvasGeometry.page(from: [.focus, .meeting, .clipboard], customs: prefs.customWidgets))
        }
    }

    /// The installed Perch shares ~/Library/Application Support/Perch/Pinned with any probe build,
    /// so a hook must never save there. Hook pins go to a throwaway store in a temporary folder.
    static let pinSandbox = FileManager.default.temporaryDirectory.appendingPathComponent("perch-widget-hook-pins", isDirectory: true)
    static let sandboxStore = ClipboardStore(directory: pinSandbox, pasteboard: NSPasteboard(name: NSPasteboard.Name("app.perch.test.hookpins")))

    static func pin(_ text: String) {
        let store = sandboxStore
        store.remember(.text(text))
        if let clip = store.recents.first { store.pin(clip) }
    }

    /// For the probe's state file.
    static func state() -> [String: Any] {
        let prefs = Preferences.shared
        var work: [String] = []
        if FocusController.shared.isRunning { work.append("focus") }
        if CallWatch.shared.isRunning { work.append("meetingMode") }
        if ClipboardStore.shared.isRunning { work.append("clipboard") }
        return [
            "features": Feature.allCases.filter { prefs.isOn($0) }.map(\.rawValue).sorted(),
            "widgetWork": work,
            "focusRunning": ActivityCenter.shared.hasPomodoro,
            "callActive": CallWatch.shared.session != nil,
            "pinned": ClipboardStore.shared.pinned.count,
            "hookPinned": sandboxStore.pinned.count,
        ]
    }
}
#endif
