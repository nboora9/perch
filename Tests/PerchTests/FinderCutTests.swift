import Testing
import AppKit
@testable import Perch

@Suite("Finder cut: one paste, one move")
struct FinderCutTests {
    private func press(_ c: FinderCut, _ type: CGEventType = .keyDown, key: Int64 = 9, repeatKey: Bool = false) -> FinderCut.Route {
        c.route(type: type, key: key, flags: .maskCommand, autorepeat: repeatKey,
                editingText: { false }, clipboardUnchanged: { true })
    }

    /// AC-8 (REQ-11): after a cut, one ⌘V is swallowed and moves exactly once.
    @Test func AC8_oneCommandVMovesOnce() {
        let c = FinderCut()
        #expect(press(c, key: 7) == .cut)
        c.setPendingForTest(5)
        #expect(press(c) == .move)
        #expect(!c.debugPending)
        // keyUp is swallowed with it; a second fresh press is an ordinary paste.
        #expect(press(c, .keyUp) == .swallow)
        #expect(press(c) == .pass)
    }

    /// AC-8 (REQ-11): auto-repeat while ⌘V is held is swallowed, never a second move or a stray paste.
    @Test func AC8_autorepeatWhileHeldIsSwallowed() {
        let c = FinderCut()
        c.setPendingForTest(5)
        #expect(press(c) == .move)
        for _ in 0..<5 { #expect(press(c, repeatKey: true) == .swallow) }
        #expect(press(c, .keyUp) == .swallow)
        // After release, repeats of a key Perch did not handle pass through.
        #expect(press(c, repeatKey: true) == .pass)
    }

    /// AC-8 (REQ-11): a held ⌘X cuts once.
    @Test func AC8_autorepeatOfCutDoesNotCutAgain() {
        let c = FinderCut()
        #expect(press(c, key: 7) == .cut)
        #expect(press(c, key: 7, repeatKey: true) == .swallow)
        #expect(press(c, .keyUp, key: 7) == .swallow)
    }

    /// AC-7 (REQ-10): when editing text, nothing is held, so key-up and repeats pass.
    @Test func AC7_textEditingPassesEverything() {
        let c = FinderCut()
        c.setPendingForTest(5)
        let down = c.route(type: .keyDown, key: 9, flags: .maskCommand, autorepeat: false, editingText: { true }, clipboardUnchanged: { true })
        #expect(down == .pass)
        #expect(press(c, repeatKey: true) == .pass)
        #expect(press(c, .keyUp) == .pass)
    }

    /// AC-9 (REQ-11): only one tap exists however often Finder is activated or start is repeated.
    @Test func AC9_oneTapAtATime() {
        let c = FinderCut()
        var starts = 0, stops = 0
        c.startTap = { starts += 1 }
        c.stopTap = { stops += 1 }
        c.frontChanged(isFinder: true, pid: 10)
        c.frontChanged(isFinder: true, pid: 10)
        c.frontChanged(isFinder: true, pid: 10)
        #expect(starts == 1 && stops == 0)
        c.frontChanged(isFinder: false, pid: 20)
        c.frontChanged(isFinder: false, pid: 20)
        #expect(starts == 1 && stops == 1 && !c.tapWanted)
        c.frontChanged(isFinder: true, pid: 10)
        #expect(starts == 2 && c.tapWanted)
        c.stop()   // never started via start(): a no-op
        #expect(stops == 1)
    }

    /// Leaving Finder mid-press forgets the held key, so it cannot swallow a later key-up wrongly.
    @Test func AC9_leavingFinderClearsHeldKeys() {
        let c = FinderCut()
        c.startTap = {}; c.stopTap = {}
        c.frontChanged(isFinder: true, pid: 10)
        c.setPendingForTest(5)
        #expect(press(c) == .move)
        c.frontChanged(isFinder: false, pid: nil)
        #expect(press(c, .keyUp) == .pass)
    }

    // MARK: capture and move (AC-8, REQ-11)

    private func cutter(_ sel: FinderCut.Selection, count: Int = 12) -> (FinderCut, () -> [[URL]]) {
        let c = FinderCut()
        var written: [[URL]] = []
        c.readSelection = { sel }
        c.writePasteboard = { written.append($0); return count }
        return (c, { written })
    }

    /// AC-8: a cut with a selection marks pending with the URLs and the count the write made.
    @Test func AC8_cutMarksPendingWithURLsAndCount() {
        let file = URL(fileURLWithPath: "/tmp/a.jpg")
        let (c, written) = cutter(.files([file]))
        #expect(c.performCut())
        #expect(c.pendingChangeCount == 12)
        #expect(written() == [[file]])
        #expect(c.debugLastCut == "ok 1 files")
        // ⌘V with the clipboard still at that count moves; after a change it passes.
        func v(_ unchanged: Bool) -> FinderCut.Route {
            c.route(type: .keyDown, key: 9, flags: .maskCommand, autorepeat: false,
                    editingText: { false }, clipboardUnchanged: { unchanged })
        }
        #expect(v(false) == .pass)
        c.setPendingForTest(12)
        #expect(v(true) == .move)
    }

    /// AC-8: an empty selection or a failure gives no cut, and clears an older one.
    @Test func AC8_noSelectionOrFailureMeansNoCut() {
        for (sel, text) in [(FinderCut.Selection.none, "no selection"),
                            (.files([]), "no selection"),
                            (.failed("-1712 timed out"), "failed: -1712 timed out")] {
            let (c, written) = cutter(sel)
            c.setPendingForTest(3)
            #expect(!c.performCut())
            #expect(!c.debugPending && written().isEmpty)
            #expect(c.debugLastCut == text)
        }
    }

    /// AC-8: the move asks Finder for the open folder, never replaces, and escapes names.
    @Test func AC8_moveScriptNeverReplaces() {
        let s = FinderCut.moveScript([URL(fileURLWithPath: "/Users/me/a \"b\".jpg")])
        #expect(s.contains("move {POSIX file \"/Users/me/a \\\"b\\\".jpg\"} to dest"))
        #expect(s.contains("front Finder window"))
        #expect(!s.contains("replacing"))
    }

    /// AC-8: a failed move is reported, a good one is silent.
    @Test func AC8_moveFailureIsReported() async throws {
        for ok in [true, false] {
            let c = FinderCut()
            var ran: [String] = [], told: [String] = []
            c.runScript = { ran.append($0); return ok }
            c.onFailure = { told.append($0) }
            c.setCutURLsForTest([URL(fileURLWithPath: "/tmp/a.jpg")])
            c.performMoveForTest()
            #expect(ran.count == 1)
            #expect(told.isEmpty == ok)
        }
    }

    /// AC-8: ⌘V is swallowed (move) and posts nothing itself: the route is .move, not a re-sent key.
    @Test func AC8_pasteWhileCopyUnconfirmedPassesAsOrdinaryPaste() {
        let c = FinderCut()   // nothing pending yet
        #expect(press(c) == .pass)
    }

    // MARK: same folder and name clash (AC-8, REQ-11)

    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-fc-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func touch(_ d: URL, _ n: String) throws -> URL {
        let u = d.appendingPathComponent(n); try Data().write(to: u); return u
    }
    private func cutter(dest: URL?, ran: @escaping (String) -> Void, told: @escaping (String) -> Void) -> FinderCut {
        let c = FinderCut()
        c.destinationFolder = { dest }
        c.runScript = { ran($0); return true }
        c.onFailure = { told($0) }
        return c
    }

    /// AC-8: pasting into the folder the files came from does nothing and shows no notice,
    /// even through a symlink or an unstandardized path.
    @Test func AC8_sameFolderDoesNothing() throws {
        let d = try tempDir(); defer { try? FileManager.default.removeItem(at: d) }
        let a = try touch(d, "a.jpg")
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("perch-fc-link-" + UUID().uuidString)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: d)
        defer { try? FileManager.default.removeItem(at: link) }
        for dest in [d, link, d.appendingPathComponent("x/..")] {
            var ran = 0, told = 0
            let c = cutter(dest: dest, ran: { _ in ran += 1 }, told: { _ in told += 1 })
            c.setCutURLsForTest([a])
            c.performMoveForTest()
            #expect(ran == 0 && told == 0)
        }
    }

    /// AC-8: if only some files are already there, only the others are moved.
    @Test func AC8_someAlreadyThereMovesTheRest() throws {
        let src = try tempDir(), dst = try tempDir()
        defer { try? FileManager.default.removeItem(at: src); try? FileManager.default.removeItem(at: dst) }
        let a = try touch(dst, "a.jpg"), b = try touch(src, "b.jpg")
        var scripts: [String] = [], told: [String] = []
        let c = cutter(dest: dst, ran: { scripts.append($0) }, told: { told.append($0) })
        c.setCutURLsForTest([a, b])
        c.performMoveForTest()
        #expect(scripts.count == 1 && told.isEmpty)
        #expect(scripts[0].contains(b.path) && !scripts[0].contains(a.path))
    }

    /// AC-8: a name clash never moves, and the notice names the file.
    @Test func AC8_nameClashNamesTheFileAndMovesNothing() throws {
        let src = try tempDir(), dst = try tempDir()
        defer { try? FileManager.default.removeItem(at: src); try? FileManager.default.removeItem(at: dst) }
        let moving = try touch(src, "logo.jpg"); _ = try touch(dst, "logo.jpg")
        var ran = 0, told: [String] = []
        let c = cutter(dest: dst, ran: { _ in ran += 1 }, told: { told.append($0) })
        c.setCutURLsForTest([moving])
        c.performMoveForTest()
        #expect(ran == 0)
        #expect(told == ["A file named \u{201C}logo.jpg\u{201D} is already in that folder."])
        #expect(FileManager.default.fileExists(atPath: moving.path))
    }

    /// AC-8: a clean move into another folder runs the script once, silently; an unreadable
    /// destination still falls back to the script (and its failure notice).
    @Test func AC8_cleanMoveAndFallback() throws {
        let src = try tempDir(), dst = try tempDir()
        defer { try? FileManager.default.removeItem(at: src); try? FileManager.default.removeItem(at: dst) }
        let a = try touch(src, "a.jpg")
        var ran = 0, told = 0
        let c = cutter(dest: dst, ran: { _ in ran += 1 }, told: { _ in told += 1 })
        c.setCutURLsForTest([a]); c.performMoveForTest()
        #expect(ran == 1 && told == 0)
        var ran2 = 0
        let f = FinderCut()
        f.destinationFolder = { nil }
        f.runScript = { _ in ran2 += 1; return false }
        var msg: [String] = []
        f.onFailure = { msg.append($0) }
        f.setCutURLsForTest([a]); f.performMoveForTest()
        #expect(ran2 == 1 && msg.count == 1)
    }
}

@Suite("Finder cut: the key tap answers fast")
struct FinderCutSpeedTests {
    /// AC-8 (REQ-11): a slow Accessibility answer never holds the tap; no answer counts as editing (key passes).
    @Test func AC8_slowAccessibilityPassesTheKeyQuickly() {
        let t0 = Date()
        let r = FinderCut.boundedEditing(pid: 1, budget: 0.03, ask: { _ in Thread.sleep(forTimeInterval: 0.5); return false })
        #expect(r == true)
        #expect(Date().timeIntervalSince(t0) < 0.3)
        #expect(FinderCut.boundedEditing(pid: 1, budget: 0.5, ask: { _ in false }) == false)
    }

    /// AC-8: an ordinary ⌘V (no cut) never asks Accessibility at all.
    @Test func AC8_ordinaryPasteSkipsAccessibility() {
        let c = FinderCut()
        var asked = false
        let r = c.route(type: .keyDown, key: 9, flags: .maskCommand, autorepeat: false,
                        editingText: { asked = true; return false }, clipboardUnchanged: { true })
        #expect(r == .pass && !asked)
    }
}
