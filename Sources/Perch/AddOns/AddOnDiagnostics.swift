import AppKit

#if DEBUG
/// Test-channel commands for the add-ons and Copy Text (Debug builds only; see
/// `NotchController.installDiagnostics`). Results go to $TMPDIR/perch-diagnostics/addons.json.
///   addon:<id>:on|off      switch an add-on
///   addons:state           write the state file
///   snap:<left|right|top|bottom|full>:<pid>   snap that app's first window
///   newfile:<folder>       make a text file there (no rename)
///   switcher:show|hide     show the window list (rendered to switcher.png) or hide it
///   switcher:pick:<n>      switch to entry n
///   ocr:<path>             read a picture's text into the state file
///   scroll:<lines>         post a wheel-mouse scroll event (for the scroll add-on)
enum AddOnDiagnostics {
    static var lastOCR: String?
    static var lastScroll: [Int64] = []
    private static var scrollProbe: EventTap?

    static func handle(_ command: String) -> Bool {
        let p = command.split(separator: ":", maxSplits: 2).map(String.init)
        let prefs = Preferences.shared
        switch p.first {
        case "addon":
            guard p.count == 3, let a = AddOn(rawValue: p[1]) else { return false }
            prefs.setOn(a, p[2] == "on")
        case "testonly":
            // testonly:<bundle prefix>|off — the quit add-on watches only these apps.
            QuitOnLastWindow.onlyBundlePrefix = p.count > 1 && p[1] != "off" ? p[1] : nil
        case "addons":
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { write() }
        case "snap":
            guard p.count == 3, let s = WindowSnap.Snap(rawValue: p[1]), let pid = pid_t(p[2]),
                  let w = AX.windows(pid).first else { return true }
            AddOnCenter.shared.snapWindows.snap(s, window: w)
        case "newfile":
            guard p.count >= 2 else { return true }
            AddOnCenter.shared.newFile.makeFile(in: URL(fileURLWithPath: p.dropFirst().joined(separator: ":")), rename: false)
        case "switcher":
            let s = AddOnCenter.shared.windowSwitcher
            if p.count > 1, p[1] == "show" {
                s.debugShow()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if let view = s.debugPanel?.contentView { render(view, "switcher.png") }
                }
            } else if p.count > 2, p[1] == "pick", let n = Int(p[2]) {
                s.choose(n)
            } else {
                s.cancel()
            }
        case "ocr":
            guard p.count >= 2 else { return true }
            let path = p.dropFirst().joined(separator: ":")
            let pb = NSPasteboard(name: .init("app.perch.test.ocr"))
            pb.clearContents()
            TextGrabStatus.shared.copy(from: URL(fileURLWithPath: path), pasteboard: pb) { _ in
                lastOCR = pb.string(forType: .string) ?? "<none>"
                write()
            }
        case "keys":
            // keys:<keycode>:<mods> — a real key press with modifiers (c ⌘, o ⌥, t ⌃, s ⇧), as
            // if typed, so the add-ons' own shortcuts and taps see it.
            // keys:<code>:<mods>:<bundle id> — pressed only if that app is in front at this
            // instant, so a test never types into whatever someone is using.
            let q = command.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard q.count == 4, let code = CGKeyCode(q[1]),
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == q[3] else { return true }
            let m = q[2]
            var flags: CGEventFlags = []
            if m.contains("c") { flags.insert(.maskCommand) }
            if m.contains("o") { flags.insert(.maskAlternate) }
            if m.contains("t") { flags.insert(.maskControl) }
            if m.contains("s") { flags.insert(.maskShift) }
            // Arrow keys from a real keyboard carry these two as well.
            if (123...126).contains(code) { flags.formUnion([.maskNumericPad, .maskSecondaryFn]) }
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
                e?.flags = flags
                e?.post(tap: .cghidEventTap)
            }
        case "poster":
            // poster:<code>:<mods>:<bundle id> — the same press through KeyPoster, as the add-ons send it.
            let q = command.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard q.count == 4, let code = CGKeyCode(q[1]),
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier == q[3] else { return true }
            var flags: CGEventFlags = []
            if q[2].contains("c") { flags.insert(.maskCommand) }
            if q[2].contains("o") { flags.insert(.maskAlternate) }
            KeyPoster.press(code, flags: flags)
        case "hold":
            // hold:<mods>:<down|up> — press or release modifier keys on their own (⌥ for the switcher).
            guard p.count == 3, NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.hasPrefix("app.perch.test") == true
                    || p[2] == "up" else { return true }
            let down = p[2] == "down"
            let src = CGEventSource(stateID: .hidSystemState)
            if p[1].contains("o") {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: down)
                e?.flags = down ? .maskAlternate : []
                e?.post(tap: .cghidEventTap)
            }
        case "scroll":
            // Posts a wheel notch and reads it back as an app would, through a listen-only
            // tap placed after Perch's own.
            guard p.count == 2, let lines = Int32(p[1]) else { return true }
            if scrollProbe == nil {
                scrollProbe = EventTap(mask: CGEventMask(1 << CGEventType.scrollWheel.rawValue), place: .tailAppendEventTap) { _, e in
                    if e.getIntegerValueField(.eventSourceUserData) == 0x5343 {
                        lastScroll = [e.getIntegerValueField(.scrollWheelEventDeltaAxis1),
                                      e.getIntegerValueField(.scrollWheelEventIsContinuous)]
                    }
                    return e
                }
                scrollProbe?.start()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
                e?.setIntegerValueField(.eventSourceUserData, value: 0x5343)
                e?.post(tap: .cghidEventTap)
            }
        default:
            return false
        }
        return true
    }

    static func write() {
        let c = AddOnCenter.shared
        var state: [String: Any] = [
            "trusted": AXIsProcessTrusted(),
            "on": Preferences.shared.addonsOn,
            "running": c.running.map(\.rawValue).sorted(),
            "finderCutPending": c.finderCut.debugPending,
            "finderCutLastRoute": c.finderCut.debugLastRoute,
            "finderCutLastMove": c.finderCut.debugLastMoveResult,
            "finderCutLastCut": c.finderCut.debugLastCut,
            "scrollFlipped": c.mouseScroll.flipped,
            "lastScroll": lastScroll,
            "quitWatched": c.quitLastWindow.watchedCount,
            "quitCount": c.quitLastWindow.quitCount,
            "lastQuit": c.quitLastWindow.lastQuit,
            "lastSnap": c.snapWindows.lastSnap,
            "snapKeys": c.snapWindows.ids.count,
            "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
            "mouse": "\(Int(NSEvent.mouseLocation.x)),\(Int(NSEvent.mouseLocation.y))",
            "focusedTitle": AX.focusedWindow().flatMap { AX.string($0, kAXTitleAttribute) } ?? "",
            "lastMade": c.newFile.lastMade,
            "switcher": c.windowSwitcher.entries.map { "\($0.app) — \($0.title)\($0.minimized ? " (min)" : "")" },
            "switcherShowing": c.windowSwitcher.isShowing,
            "ocr": lastOCR ?? "",
            "ocrMessage": TextGrabStatus.shared.message ?? "",
            "shortcutConflicts": ShortcutConflicts.conflicts(
                failed: HotKeys.shared.failed, running: c.running,
                finderInFront: ShortcutConflicts.finderIsInFront)
                .map(\.rawValue).sorted(),
        ]
        // Window frames of every regular app, for snap checks.
        var frames: [String: [String]] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.bundleIdentifier?.hasPrefix("app.perch.test") == true {
            frames["\(app.processIdentifier)"] = AX.windows(app.processIdentifier).compactMap(AX.frame).map {
                "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))"
            }
        }
        state["testFrames"] = frames
        state["screens"] = NSScreen.screens.map { s in
            let f = WindowSnap.axVisibleFrame(of: s)
            return "\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))"
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("addons.json"))
        }
    }

    static func render(_ view: NSView, _ name: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics")
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name))
    }
}
#endif
