import Testing
import AppKit
@testable import Perch

/// W-6 Clipboard tile. Uses a private named pasteboard and a temporary folder: never the real clipboard.
@MainActor
@Suite("Clipboard tile", .serialized)
struct ClipboardTileTests {
    private func makeStore(_ dir: URL? = nil) -> (ClipboardStore, NSPasteboard, URL) {
        let d = dir ?? FileManager.default.temporaryDirectory.appendingPathComponent("perch-clip-\(UUID().uuidString)")
        let pb = NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)"))
        return (ClipboardStore(directory: d, pasteboard: pb), pb, d)
    }

    // AC-8: concealed or password-app copies never appear (with the new source/exclusion seam present).
    @Test func AC8_concealedAndPasswordAppCopiesAreNeverRecorded() {
        let (store, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        pb.clearContents()
        pb.setString("hello there", forType: .string)
        pb.setString("x", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.TextEdit") == nil)
        pb.clearContents(); pb.setString("hello there", forType: .string)
        #expect(ClipboardStore.capture(pb, frontApp: "com.1password.1password") == nil)
        store.check(frontApp: "com.1password.1password")
        #expect(store.recents.isEmpty)
    }

    // AC-8: a normal copy is recorded with the app it came from, newest first.
    @Test func AC8_copiesAreRecordedNewestFirstWithSourceApp() {
        let (store, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        pb.clearContents(); pb.setString("first copy", forType: .string)
        store.check(frontApp: "com.apple.TextEdit")
        pb.clearContents(); pb.setString("second copy", forType: .string)
        store.check(frontApp: "com.apple.Safari")
        #expect(store.recents.map(\.content) == [.text("second copy"), .text("first copy")])
        #expect(store.recents.map(\.sourceApp) == ["com.apple.Safari", "com.apple.TextEdit"])
    }

    // AC-8: pins survive a restart (a new store on the same folder); unpinned clips do not.
    @Test func AC8_pinsSurviveRestartButRecentsDoNot() throws {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        store.remember(.text("keep me")); store.remember(.text("forget me")); store.remember(.files([URL(fileURLWithPath: "/tmp/a.txt")]))
        let img = NSImage(size: NSSize(width: 8, height: 8)); img.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 8, height: 8).fill(); img.unlockFocus()
        store.remember(.image(img))
        for c in store.recents where c.content != .text("forget me") { store.pin(c) }
        #expect(store.pinned.count == 3)
        #expect(store.recents.map(\.content) == [.text("forget me")])

        let (reborn, _, _) = makeStore(d)
        #expect(reborn.recents.isEmpty)
        #expect(reborn.pinned.count == 3)
        #expect(reborn.pinned.allSatisfy { $0.pinned })
        #expect(reborn.pinned.contains { $0.content == .text("keep me") })
        #expect(reborn.pinned.contains { $0.content == .files([URL(fileURLWithPath: "/tmp/a.txt")]) })
        #expect(reborn.pinned.contains { if case .image = $0.content { return true } else { return false } })
    }

    // AC-8: saved files are owner-only; unpin and clearPins remove them.
    @Test func AC8_pinFilesAreOwnerOnlyAndRemovedWhenUnpinned() throws {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        let img = NSImage(size: NSSize(width: 8, height: 8)); img.lockFocus(); NSColor.blue.setFill(); NSRect(x: 0, y: 0, width: 8, height: 8).fill(); img.unlockFocus()
        store.remember(.image(img)); store.remember(.text("t"))
        store.recents.forEach { store.pin($0) }
        let fm = FileManager.default
        let names = try fm.contentsOfDirectory(atPath: d.path)
        #expect(names.contains("pins.json") && names.contains { $0.hasSuffix(".png") })
        for n in names {
            let perms = try fm.attributesOfItem(atPath: d.appendingPathComponent(n).path)[.posixPermissions] as? Int
            #expect(perms == 0o600)
        }
        store.pinned.filter { if case .image = $0.content { return true } else { return false } }.forEach { store.unpin($0) }
        #expect(try fm.contentsOfDirectory(atPath: d.path).allSatisfy { !$0.hasSuffix(".png") })
        #expect(store.recents.count == 1 && !store.recents[0].pinned)
        store.clearPins()
        let (reborn, _, _) = makeStore(d)
        #expect(reborn.pinned.isEmpty)
    }

    // AC-8 (REQ-11): pins are outside the limit; clear() keeps them; remembering a pinned item doesn't duplicate it.
    @Test func AC8_pinsAreOutsideTheLimitAndClearKeepsThem() {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        store.remember(.text("pinned one")); store.pin(store.recents[0])
        let limit = max(Preferences.shared.clipboardLimit, 1)
        for i in 0..<(limit + 3) { store.remember(.text("copy \(i)")) }
        #expect(store.recents.count == limit)
        #expect(store.pinned.count == 1)
        store.remember(.text("pinned one"))
        #expect(store.recents.count == limit)
        store.clear()
        #expect(store.recents.isEmpty && store.pinned.count == 1)
    }

    // AC-8 (REQ-12): clicking a clip puts it on the clipboard; nothing else is pasted.
    @Test func AC8_copyPutsItBackOnThePasteboardAndOnlyThere() {
        let (store, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        store.remember(.text("old")); store.remember(.text("newer"))
        let old = store.recents[1]
        store.copy(old)
        #expect(pb.string(forType: .string) == "old")
        #expect(store.recents.first?.content == .text("old"))   // now the latest
        store.check(frontApp: nil)                             // our own write isn't a new copy
        #expect(store.recents.count == 2)
        let other = NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)"))
        store.copy(old, to: other)
        #expect(other.string(forType: .string) == "old")
    }

    // AC-8 (REQ-12): the store never posts keys: copy has no paste path (source check).
    @Test func AC8_copyNeverPastes() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardTileTests.swift", with: "Sources/Perch/Services/ClipboardStore.swift"), encoding: .utf8)
        #expect(!src.contains("KeyPoster") && !src.contains("CGEvent"))
    }

    // AC-8: search is case- and diacritic-insensitive, on text and file names.
    @Test func AC8_searchIgnoresCaseAndAccents() {
        let clips = [
            ClipboardStore.Clip(content: .text("Café menu")),
            ClipboardStore.Clip(content: .text("grocery list")),
            ClipboardStore.Clip(content: .files([URL(fileURLWithPath: "/tmp/Report-Q3.pdf")])),
        ]
        #expect(ClipboardStore.matching(clips, query: "cafe").count == 1)
        #expect(ClipboardStore.matching(clips, query: "GROCERY").count == 1)
        #expect(ClipboardStore.matching(clips, query: "report").count == 1)
        #expect(ClipboardStore.matching(clips, query: "  ").count == 3)
        #expect(ClipboardStore.matching(clips, query: "zzz").isEmpty)
    }

    // AC-8: tile sizes: 2 / 4 / 8 rows, search from medium, pins section on large.
    @Test func AC8_tileLayoutBySize() {
        let recent = (0..<12).map { ClipboardStore.Clip(content: .text("c\($0)")) }
        let pins = [ClipboardStore.Clip(content: .text("pin"), pinned: true)]
        let s = ClipboardTileLayout.visible(pinned: pins, recent: recent, query: "", fit: .small)
        let m = ClipboardTileLayout.visible(pinned: pins, recent: recent, query: "", fit: .medium)
        let l = ClipboardTileLayout.visible(pinned: pins, recent: recent, query: "", fit: .large)
        #expect(s.recent.count == 2 && s.pinned.isEmpty)
        #expect(m.recent.count == 4 && m.pinned.isEmpty)
        #expect(l.recent.count == 7 && l.pinned.count == 1)   // a pin counts against the 8 rows
        #expect(!ClipboardTileLayout.showsSearch(.small) && ClipboardTileLayout.showsSearch(.medium))
        #expect(ClipboardTileLayout.visible(pinned: pins, recent: recent, query: "c1", fit: .large).recent.count == 3) // c1, c10, c11
    }

    // AC-8: `clips` (read by the Shelf and Recent Files) is pinned first, then recent, no duplicates.
    @Test func AC8_clipsIncludesPinnedFirstWithoutDuplicates() {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        store.remember(.text("a")); store.remember(.text("b")); store.remember(.text("c"))
        store.pin(store.recents[2])   // "a"
        #expect(store.clips.map(\.content) == [.text("a"), .text("c"), .text("b")])
        #expect(store.recents.map(\.content) == [.text("c"), .text("b")])
        #expect(store.clips.count == Set(store.clips.map(\.id)).count)
    }

    // The seam for the type filter and exclusions.
    @Test func linksAreRecognisedForTheTypeFilter() {
        #expect(ClipboardStore.Clip(content: .text("https://example.com/a")).isLink)
        #expect(!ClipboardStore.Clip(content: .text("see https://example.com")).isLink)
        #expect(!ClipboardStore.Clip(content: .text("plain")).isLink)
    }

    // The service runs only while history is on.
    @Test func serviceIsRunningOnlyWhileWatching() {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        #expect(!store.isRunning)
        store.watch(); #expect(store.isRunning)
        store.stopWatching(clearing: true); #expect(!store.isRunning)
    }
}
