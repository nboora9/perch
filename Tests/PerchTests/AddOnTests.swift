import Testing
import AppKit
import CoreAudio
@testable import Perch

@Suite("Add-ons")
struct AddOnTests {
    @Test func everyAddOnExplainsItself() {
        #expect(AddOn.allCases.count == 6)   // finderCut kept in code, deferred (REQ-43)
        #expect(AddOn.offered.count == 5)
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
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        #expect(d.stringArray(forKey: "addonsOn") == nil)
        // Same expression Preferences uses at launch.
        #expect((d.stringArray(forKey: "addonsOn") ?? []).isEmpty)
        // The test process has its own (fresh) defaults domain, not com.nishant.perch.
        #expect(Preferences.shared.addonsOn.isEmpty)
    }

    // MARK: Cut and paste is off and hidden (REQ-43)

    // AC-41: not in the list, the tour or search.
    @Test func AC41_cutAndPasteIsNotListedTouredOrSearchable() {
        #expect(!AddOn.finderCut.isOffered)
        #expect(!AddOn.offered.contains(.finderCut))
        #expect(Set(AddOn.offered) == [.mouseScroll, .quitLastWindow, .snapWindows, .newFile, .windowSwitcher])
        for q in ["cut and paste", "cut paste", "move files", AddOn.finderCut.title] {
            #expect(!SettingsView.search(q).contains { $0.pane == .addons }, "\(q)")
        }
        #expect(SettingsView.search("snap windows").contains { $0.pane == .addons })
    }

    // AC-41: saved as on, it never starts: no key tap, no front-app watch, nothing running.
    @MainActor @Test func AC41_savedOnCutAndPasteCreatesNoTap() {
        let center = AddOnCenter()
        center.isTrusted = { true }
        center.wantedProvider = { [.finderCut] }
        center.refresh()
        #expect(!center.finderCut.isOn)
        #expect(!center.finderCut.tapWanted)
        #expect(center.running.isEmpty)
        #expect(!center.isListening && !center.isPolling)   // nothing wanted, nothing watched
        #expect(!center.isRunning(.finderCut))
    }

    // AC-41: the saved value is not rewritten, and the other add-ons still start.
    @MainActor @Test func AC41_savedValueKeptAndOthersStillStart() {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        prefs.addonsOn = ["finderCut", "snapWindows"]
        let center = AddOnCenter()
        var driven: [AddOn: Bool] = [:]
        center.isTrusted = { true }
        center.driver = { driven[$0] = $1 }
        center.refresh()
        #expect(prefs.addonsOn == ["finderCut", "snapWindows"])
        #expect(driven[.finderCut] == nil)          // never even asked to start or stop
        #expect(driven[.snapWindows] == true)
        #expect(center.running == [.snapWindows])
    }

    // MARK: Finder cut (deferred feature: REQ-11 / AC-8 return in a later release; the logic is kept and tested)

    @Test func finderCutTurnsCommandXIntoACut() {
        #expect(FinderCut.decide(key: 7, flags: .maskCommand, editingText: false, cutPending: false, clipboardUnchanged: true) == .cut)
    }

    @Test func finderPasteMovesOnlyAfterACut() {
        #expect(FinderCut.decide(key: 9, flags: .maskCommand, editingText: false, cutPending: true, clipboardUnchanged: true) == .move)
        #expect(FinderCut.decide(key: 9, flags: .maskCommand, editingText: false, cutPending: false, clipboardUnchanged: true) == .pass)
        // Something else was copied since: an ordinary paste.
        #expect(FinderCut.decide(key: 9, flags: .maskCommand, editingText: false, cutPending: true, clipboardUnchanged: false) == .pass)
    }

    @Test func renamingKeepsTextCutAndPaste() {
        #expect(FinderCut.decide(key: 7, flags: .maskCommand, editingText: true, cutPending: false, clipboardUnchanged: true) == .pass)
        #expect(FinderCut.decide(key: 9, flags: .maskCommand, editingText: true, cutPending: true, clipboardUnchanged: true) == .pass)
    }

    @Test func otherShortcutsPassThrough() {
        #expect(FinderCut.decide(key: 7, flags: [.maskCommand, .maskShift], editingText: false, cutPending: false, clipboardUnchanged: true) == .pass)
        #expect(FinderCut.decide(key: 9, flags: [.maskCommand, .maskAlternate], editingText: false, cutPending: true, clipboardUnchanged: true) == .pass)
        #expect(FinderCut.decide(key: 8, flags: .maskCommand, editingText: false, cutPending: false, clipboardUnchanged: true) == .pass)
        // Caps Lock doesn't stop it.
        #expect(FinderCut.decide(key: 7, flags: [.maskCommand, .maskAlphaShift], editingText: false, cutPending: false, clipboardUnchanged: true) == .cut)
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
