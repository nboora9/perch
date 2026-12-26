import Testing
import AppKit
import CoreAudio
@testable import Perch

@Suite("Add-ons", .serialized, .scratch)
struct AddOnTests {
    @Test func everyAddOnExplainsItself() {
        #expect(AddOn.allCases.count == 5)   // AC-43: cut and paste is gone
        for a in AddOn.allCases {
            #expect(!a.title.isEmpty && a.title.count <= 34, "\(a)")
            #expect(a.summary.count > 20 && a.summary.count < 110, "\(a)")
        }
        #expect(Set(AddOn.allCases.map(\.symbol)).count == AddOn.allCases.count)
    }

    @Test func welcomeTourOffersAddOnsLast() {
        let steps = Onboarding.Step.allCases
        #expect(steps.firstIndex(of: .addons)! == steps.firstIndex(of: .done)! - 1)
    }

    @Test func settingsHasAnAddOnsPane() {
        #expect(SettingsView.Pane.allCases.contains(.addons))
        #expect(SettingsView.search("snap windows").contains { $0.pane == .addons })
        #expect(SettingsView.search("alt tab").contains { $0.pane == .addons })
    }

    // REQ-7 / REQ-5: Accessibility revoked while add-ons run stops them all (no real add-on is started).
    @MainActor @Test func revokedAccessibilityStopsEveryAddOn() {
        let center = AddOnCenter()
        var trusted = true
        var wanted: Set<AddOn> = [.mouseScroll, .snapWindows]
        var started: [AddOn: Bool] = [:]
        center.isTrusted = { trusted }
        center.wantedProvider = { wanted }
        center.driver = { started[$0] = $1 }
        center.refresh()
        #expect(center.running == [.mouseScroll, .snapWindows])
        // The periodic check sees nothing changed.
        center.recheckTrust()
        #expect(center.running == [.mouseScroll, .snapWindows])
        trusted = false
        center.recheckTrust()
        #expect(center.running.isEmpty)
        #expect(started[.mouseScroll] == false && started[.snapWindows] == false)
        // Granted again: they come back.
        trusted = true
        center.recheckTrust()
        #expect(center.running == [.mouseScroll, .snapWindows])
        wanted = []
        center.refresh()
        #expect(center.running.isEmpty)
    }

    // REQ-6 / AC-4: no timer while trusted (the system notification is listened for instead);
    // the timer exists only while wanted and untrusted; nothing at all when nothing is wanted.
    @MainActor @Test func accessibilityIsPolledOnlyWhileMissing() {
        let center = AddOnCenter()
        var trusted = true
        var wanted: Set<AddOn> = []
        center.isTrusted = { trusted }
        center.wantedProvider = { wanted }
        center.driver = { _, _ in }
        center.refresh()
        #expect(!center.isPolling && !center.isListening)
        wanted = [.snapWindows]
        center.refresh()
        #expect(!center.isPolling && center.isListening)
        trusted = false
        center.recheckTrust()
        #expect(center.isPolling && !center.isListening)
        trusted = true
        center.recheckTrust()
        #expect(!center.isPolling && center.isListening)
        wanted = []
        center.refresh()
        #expect(!center.isPolling && !center.isListening)
    }

    // REQ-6 / REQ-7: the system notification triggers a (debounced) re-check that notices a revoke.
    @MainActor @Test func theSystemNotificationTriggersARecheck() async throws {
        let center = AddOnCenter()
        var trusted = true
        center.isTrusted = { trusted }
        center.wantedProvider = { [.mouseScroll] }
        center.driver = { _, _ in }
        center.recheckDelay = 0.01
        center.refresh()
        #expect(center.running == [.mouseScroll])
        trusted = false
        center.trustNotificationArrived()
        center.trustNotificationArrived()   // debounced into one look
        #expect(center.running == [.mouseScroll])
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(center.running.isEmpty)
        #expect(center.isPolling && !center.isListening)
    }

    // AC-6 / AC-40: the per-app volume setting is gone from Settings search.
    @Test func volumeForEachAppFindsNothing() {
        #expect(SettingsView.search("volume for each app").isEmpty)
    }

    // AC-1 / REQ-2: a fresh defaults domain has every add-on off.
    @MainActor @Test func freshInstallHasAddOnsOff() {
        let name = "perch.test.fresh.\(UUID().uuidString)"
        let d = Scratch.defaults(name)
        defer { d.removePersistentDomain(forName: Scratch.domain(name)) }
        #expect(d.stringArray(forKey: "addonsOn") == nil)
        // Same expression Preferences uses at launch.
        #expect((d.stringArray(forKey: "addonsOn") ?? []).isEmpty)
        // The test process has its own (fresh) defaults domain, not com.nishant.perch.
        #expect(Preferences.shared.addonsOn.isEmpty)
    }

    // MARK: Cut and paste is gone (REQ-45, REQ-46, REQ-44)

    // AC-42: the Finder move tip is exactly this line, and search finds the Add-ons pane for it.
    @Test func AC42_tipLineIsExactAndSearchable() {
        #expect(AddOnsSettingsPane.moveTip == "In Finder, copy a file, then press ⌥⌘V to move it.")
        for q in ["move file", "move files", "option command v", "finder move"] {
            #expect(SettingsView.search(q).contains { $0.pane == .addons }, "\(q)")
        }
        #expect(SettingsView.searchIndex.contains { $0.pane == .addons && $0.anchor == "Move files in Finder" })
    }

    // AC-42: the tip is plain text outside any switch, drawn once, with no condition on
    // Accessibility or on any add-on being on.
    @Test func AC42_tipIsPlainTextShownOnce() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("Sources/Perch/Views/AddOnsSettings.swift"), encoding: .utf8)
        #expect(src.components(separatedBy: "Self.moveTip").count == 2)
        let tip = try #require(src.range(of: "Text(Self.moveTip)"))
        let after = String(src[tip.upperBound...].prefix(260))
        #expect(!after.contains("Toggle"))
    }

    // AC-43: five add-ons, none of them cut and paste, and search finds nothing for it.
    @Test func AC43_fiveAddOnsNoCutAndPaste() {
        #expect(AddOn.allCases.count == 5)
        #expect(Set(AddOn.allCases) == [.mouseScroll, .quitLastWindow, .snapWindows, .newFile, .windowSwitcher])
        #expect(!AddOn.allCases.map(\.title).contains("Cut and paste files"))
        #expect(!AddOn.allCases.contains { $0.keys?.contains("⌘X") == true })
        for q in ["cut and paste", "cut files", "⌘X", "scissors"] {
            #expect(!SettingsView.search(q).contains { $0.pane == .addons }, "\(q)")
        }
        #expect(!SettingsView.searchIndex.contains { $0.label.lowercased().contains("cut and paste") })
    }

    // AC-43: no source file watches ⌘X or ⌘V or knows the old add-on.
    @Test func AC43_noCutAndPasteIdentifiersInSources() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/Perch")
        let files = try #require(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        var checked = 0
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            checked += 1
            for needle in ["finderCut", "FinderCut", "kVK_ANSI_X"] {
                #expect(!text.contains(needle), "\(needle) in \(url.lastPathComponent)")
            }
        }
        #expect(checked > 50)
    }

    // AC-44: an old saved list holding the removed id: it never starts or counts, the rest start.
    @MainActor @Test func AC44_oldSavedIdIsIgnoredOthersStart() {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        let olds: [[String]] = [["finderCut"], ["snapWindows", "finderCut", "newFile"]] + AddOn.allCases.map { ["finderCut", $0.rawValue] }
        for old in olds {
            prefs.addonsOn = old
            let center = AddOnCenter()
            var driven: [AddOn: Bool] = [:]
            center.isTrusted = { true }
            center.driver = { driven[$0] = $1 }
            center.refresh()
            let known = Set(old.compactMap(AddOn.init(rawValue:)))
            #expect(center.running == known, "\(old)")
            #expect(Set(driven.filter(\.value).keys) == known)
            #expect(driven.count == 5)
            #expect(prefs.addonsOn == old)   // no other saved state changed
        }
    }

    // AC-44: without Accessibility, only the unknown id saved: nothing is wanted, no watcher.
    @MainActor @Test func AC44_onlyOldIdWaitsForNothing() {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        prefs.addonsOn = ["finderCut"]
        let center = AddOnCenter()
        center.isTrusted = { false }
        center.refresh()
        #expect(center.running.isEmpty && !center.isPolling && !center.isListening)
        // Others saved with it do wait for Accessibility, as before.
        prefs.addonsOn = ["finderCut", "newFile"]
        center.refresh()
        #expect(center.running.isEmpty && center.isPolling)
        center.isTrusted = { true }
        center.refresh()
        #expect(!center.isPolling)
    }

    // AC-44: the live subscription path (start()) also drops the unknown id.
    @MainActor @Test func AC44_startPathIgnoresOldId() async {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        prefs.addonsOn = ["finderCut", "mouseScroll"]
        let center = AddOnCenter()
        var driven: [AddOn: Bool] = [:]
        center.isTrusted = { true }
        center.driver = { driven[$0] = $1 }
        center.start()
        for _ in 0..<100 where center.running != [.mouseScroll] { try? await Task.sleep(nanoseconds: 50_000_000) }
        #expect(driven[.mouseScroll] == true)
        #expect(center.running == [.mouseScroll])
    }

    // AC-44: empty and malformed stored values read as "all off" (the same read Preferences does).
    @MainActor @Test func AC44_emptyAndMalformedSavedValues() {
        let cases: [Any?] = [nil, [String](), "finderCut", 7, ["a": "b"], [1, 2], [Any]()]
        for value in cases {
            let name = "perch.test.malformed.\(UUID().uuidString)"
            let d = Scratch.defaults(name)
            defer { d.removePersistentDomain(forName: Scratch.domain(name)) }
            if let value { d.set(value, forKey: "addonsOn") }
            let saved = Preferences.readAddonsOn(d)   // Preferences' own read
            let center = AddOnCenter()
            var driven: [AddOn: Bool] = [:]
            center.isTrusted = { true }
            center.driver = { driven[$0] = $1 }
            center.wantedProvider = { Set(saved.compactMap(AddOn.init(rawValue:))) }
            center.refresh()
            #expect(center.running.isEmpty, "\(String(describing: value))")
            #expect(driven.values.allSatisfy { !$0 })
        }
        // Junk entries inside a valid list are skipped, the real ones kept.
        let junk = ["", "💥", "finderCut", "newFile", "NEWFILE"]
        let center = AddOnCenter()
        center.isTrusted = { true }
        center.driver = { _, _ in }
        center.wantedProvider = { Set(junk.compactMap(AddOn.init(rawValue:))) }
        center.refresh()
        #expect(center.running == [.newFile])
    }

    // MARK: mouse scroll

    @Test func aWheelNotchIsTurnedRound() throws {
        let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 3, wheel2: -1, wheel3: 0))
        #expect(MouseScroll.isWheelNotch(e))
        let before = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        MouseScroll.reverse(e)
        #expect(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3)
        #expect(e.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 1)
        #expect(e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -before)
    }

    @Test func smoothScrollingIsLeftAlone() throws {
        let e = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 12, wheel2: 0, wheel3: 0))
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        #expect(!MouseScroll.isWheelNotch(e))
    }

    // MARK: quit on last window

    @Test func quitsOnlyAnAppThatJustLostItsLastWindow() {
        #expect(QuitOnLastWindow.shouldQuit(bundleID: "com.apple.TextEdit", windowsLeft: 0, hadWindows: true))
        #expect(!QuitOnLastWindow.shouldQuit(bundleID: "com.apple.TextEdit", windowsLeft: 1, hadWindows: true))
        #expect(!QuitOnLastWindow.shouldQuit(bundleID: "com.apple.TextEdit", windowsLeft: 0, hadWindows: false))
        #expect(!QuitOnLastWindow.shouldQuit(bundleID: nil, windowsLeft: 0, hadWindows: true))
    }

    @Test func finderAndMediaPlayersAreLeftAlone() {
        for id in ["com.apple.finder", "com.apple.Music", "com.spotify.client", "com.apple.podcasts", "com.apple.TV"] {
            #expect(!QuitOnLastWindow.shouldQuit(bundleID: id, windowsLeft: 0, hadWindows: true), "\(id)")
        }
    }

    @Test func onlyDocumentWindowsKeepAnAppOpen() {
        #expect(QuitOnLastWindow.countsAsWindow(subrole: "AXStandardWindow"))
        #expect(QuitOnLastWindow.countsAsWindow(subrole: "AXDialog"))
        #expect(!QuitOnLastWindow.countsAsWindow(subrole: "AXFloatingWindow"))
        #expect(!QuitOnLastWindow.countsAsWindow(subrole: nil))
    }

    // MARK: snapping

    @Test func snapsFillHalvesWithoutGaps() {
        let v = CGRect(x: 0, y: 33, width: 1511, height: 945)
        let l = WindowSnap.frame(for: .left, in: v), r = WindowSnap.frame(for: .right, in: v)
        #expect(l == CGRect(x: 0, y: 33, width: 755, height: 945))
        #expect(r == CGRect(x: 755, y: 33, width: 756, height: 945))
        #expect(l.maxX == r.minX && r.maxX == v.maxX)
        let t = WindowSnap.frame(for: .top, in: v), b = WindowSnap.frame(for: .bottom, in: v)
        #expect(t.maxY == b.minY && b.maxY == v.maxY && t.minY == v.minY)
        #expect(WindowSnap.frame(for: .full, in: v) == v)
    }

    @Test func snapsWorkOnASecondScreen() {
        let v = CGRect(x: -1920, y: -200, width: 1920, height: 1055)
        #expect(WindowSnap.frame(for: .right, in: v) == CGRect(x: -960, y: -200, width: 960, height: 1055))
    }

    // MARK: new file

    @Test func newFilesNeverOverwrite() {
        #expect(FinderNewFile.uniqueName(taken: []) == "untitled.txt")
        #expect(FinderNewFile.uniqueName(taken: ["untitled.txt"]) == "untitled 2.txt")
        #expect(FinderNewFile.uniqueName(taken: ["untitled.txt", "untitled 2.txt", "untitled 3.txt"]) == "untitled 4.txt")
    }

    @Test func newFileIsMadeEmptyBesideOthers() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-newfile-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        FileManager.default.createFile(atPath: dir.appendingPathComponent("untitled.txt").path, contents: Data("keep".utf8))
        let made = try #require(FinderNewFile().makeFile(in: dir, rename: false))
        #expect(made.lastPathComponent == "untitled 2.txt")
        #expect(try Data(contentsOf: made).isEmpty)
        #expect(try String(contentsOf: dir.appendingPathComponent("untitled.txt"), encoding: .utf8) == "keep")
    }

    // MARK: window switcher

    @Test func switcherListsTheStackFirstThenTheRest() {
        let stack: [(pid: pid_t, frame: CGRect)] = [(2, CGRect(x: 10, y: 10, width: 500, height: 400)),
                                                    (1, CGRect(x: 0, y: 30, width: 800, height: 600))]
        let windows: [(pid: pid_t, frame: CGRect?)] = [(1, CGRect(x: 0, y: 30, width: 800, height: 600)),
                                                       (1, nil),                                           // minimized
                                                       (2, CGRect(x: 11, y: 10, width: 500, height: 401))]
        #expect(WindowSwitcher.order(stack: stack, windows: windows) == [2, 0, 1])
    }

    @Test func switcherSelectionWraps() {
        #expect(WindowSwitcher.step(3, count: 4, forward: true) == 0)
        #expect(WindowSwitcher.step(0, count: 4, forward: false) == 3)
        #expect(WindowSwitcher.step(0, count: 0, forward: true) == 0)
    }
}

@Suite("Copy Text in Image")
struct TextGrabTests {
    @Test func offeredForPicturesOnly() {
        #expect(TextGrab.canRead(URL(fileURLWithPath: "/tmp/Screenshot.png")))
        #expect(TextGrab.canRead(URL(fileURLWithPath: "/tmp/photo.JPG")))
        #expect(!TextGrab.canRead(URL(fileURLWithPath: "/tmp/notes.txt")))
        #expect(!TextGrab.canRead(URL(fileURLWithPath: "/tmp/folder")))
    }

    // AC-20: the menu entry needs a single selected picture (the `!many` condition lives in ExpandedView).
    @Test func copyTextOnlyForASingleSelectedPicture() throws {
        let src = try String(contentsOfFile: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Perch/Views/ExpandedView.swift").path, encoding: .utf8)
        #expect(src.contains("let readable = !many && TextGrab.canRead(item.url)"))
        #expect(src.contains("many = shelf.selection.count > 1 && selected"))
        #expect(src.contains("(readable ? [(\"Copy Text in Image\""))
    }

    @Test func readsTextOnThisMac() throws {
        let size = NSSize(width: 900, height: 220)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 54, weight: .medium), .foregroundColor: NSColor.black]
            ("Perch reads pictures" as NSString).draw(at: NSPoint(x: 30, y: 120), withAttributes: attrs)
            ("Invoice 4217" as NSString).draw(at: NSPoint(x: 30, y: 30), withAttributes: attrs)
            return true
        }
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let text = try #require(TextGrab.text(in: cg))
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        #expect(lines.first?.contains("Perch reads pictures") == true)
        #expect(lines.last?.contains("4217") == true)
    }

    @Test func aBlankPictureHasNoText() throws {
        let image = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in NSColor.white.setFill(); r.fill(); return true }
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(TextGrab.text(in: cg) == nil)
    }
}
