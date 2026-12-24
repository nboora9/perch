import Testing
import SwiftUI
import AppKit
@testable import Perch

/// W-6 T-107: the Clipboard tile fits its tile (REQ-3, AC-2), paging matches what fits (REQ-20),
/// pins are saved atomically and tests never touch the real pins folder, and the privacy wording
/// is true (decision 8). Private temp folders and pasteboards only.
@MainActor
@Suite("Clipboard fit and privacy", .serialized)
struct ClipboardFitTests {
    private func store(copies: Int, pins: Int, dir: URL) -> ClipboardStore {
        let pb = NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)"))
        let s = ClipboardStore(directory: dir, pasteboard: pb)
        let saved = Preferences.shared.clipboardLimit
        Preferences.shared.clipboardLimit = 20
        defer { Preferences.shared.clipboardLimit = saved }
        for i in 0..<(copies + pins) { s.remember(.text("copy number \(i) with a rather long line of words to truncate")) }
        for _ in 0..<pins { if let c = s.recents.last { s.pin(c) } }
        return s
    }

    /// Height the tile needs at `size` (NSHostingView fitting height), against the tile's height.
    private func needed(_ s: ClipboardStore, _ size: CGSize) -> CGFloat {
        let v = NSHostingView(rootView: ClipboardTile(store: s).environment(\.tileSize, size).environmentObject(IslandState()).frame(width: size.width))
        return v.fittingSize.height
    }

    private let sizes: [(String, CGSize)] = [("small", CGSize(width: 150, height: 110)),
                                             ("medium", CGSize(width: 300, height: 132)),
                                             ("large", CGSize(width: 300, height: 200))]

    // AC-2 (REQ-3): the tile needs no more height than it has, at each size, even with several
    // pages of copies (so the page buttons show) and, on large, pins.
    @Test func AC2_tileFitsAtSmallMediumLarge() {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-fit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: d) }
        for pins in [0, 1, 4, 6] {
            let s = store(copies: 14, pins: pins, dir: d)
            for (name, size) in sizes {
                let h = needed(s, size)
                #expect(h <= size.height, "\(name) with \(pins) pins needs \(h) in \(size.height)")
            }
            s.clearPins()
        }
    }

    // AC-2: an empty or filtered-out tile also fits.
    @Test func AC2_emptyTileFits() {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-fit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: d) }
        let s = store(copies: 0, pins: 0, dir: d)
        for (name, size) in sizes { #expect(needed(s, size) <= size.height, "\(name)") }
    }

    // AC-15 (REQ-20): the page size is what is shown; on large pins count against the 8 rows.
    @Test func AC15_pageSizeIsWhatFits() {
        let pins = (0..<3).map { ClipboardStore.Clip(content: .text("pin\($0)"), pinned: true) }
        let recent = (0..<30).map { ClipboardStore.Clip(content: .text("c\($0)")) }
        for page in 0..<4 {
            let l = ClipboardTileLayout.paged(pinned: pins, recent: recent, query: "", fit: .large, page: page)
            #expect(l.pinned.count + l.recent.count <= ClipboardTileLayout.recentRows(.large))
            #expect(l.size == 5)
        }
        // Many pins: only a few sit on top, the rest page with the copies, so all stay reachable.
        let many = (0..<12).map { ClipboardStore.Clip(content: .text("p\($0)"), pinned: true) }
        let m = ClipboardTileLayout.paged(pinned: many, recent: recent, query: "", fit: .large)
        #expect(m.pinned.count == ClipboardTileLayout.maxPinsOnTop)
        #expect(m.total == 12 - ClipboardTileLayout.maxPinsOnTop + 30)
        #expect(m.pinned.count + m.recent.count <= 8)
        for fit in [TileFit.small, .medium] {
            let v = ClipboardTileLayout.paged(pinned: many, recent: recent, query: "", fit: fit)
            #expect(v.recent.count == ClipboardTileLayout.recentRows(fit) && v.pinned.isEmpty)
        }
    }

    // AC-15 (REQ-20): the row reads "Older copies, page 2 of 3"; the buttons keep distinct labels.
    @Test func AC15_voiceOverRowAndButtons() {
        #expect(ClipboardPaging.accessibilityLabel(page: 1, total: 12, size: 4) == "Older copies, page 2 of 3")
        #expect(ClipboardPaging.backButtonLabel == "Newer copies")
        #expect(ClipboardPaging.forwardButtonLabel == "Older copies")
    }

    // AC-8 (REQ-11): saving pins swaps a finished temporary file in; no delete-then-write, no leftovers.
    @Test func AC8_pinSaveIsAtomic() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-atomic-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: d) }
        let s = store(copies: 3, pins: 0, dir: d)
        for c in s.recents { s.pin(c) }
        s.unpin(s.pinned[0])
        let names = try FileManager.default.contentsOfDirectory(atPath: d.path)
        #expect(names == ["pins.json"], "no temporary files left: \(names)")
        let attrs = try FileManager.default.attributesOfItem(atPath: d.appendingPathComponent("pins.json").path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
        let again = ClipboardStore(directory: d, pasteboard: NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)")))
        #expect(again.pinned.count == 2)
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardFitTests.swift", with: "Sources/Perch/Services/ClipboardStore.swift"), encoding: .utf8)
        #expect(src.contains("replaceItemAt"))
        #expect(!src.contains("try? fm.removeItem(at: url)"))
    }

    // AC-8 / S13: no environment variable can move the pins folder.
    @Test func AC8_pinsFolderIsFixed() {
        setenv("PERCH_PINNED_DIR", "/tmp/elsewhere", 1)
        defer { unsetenv("PERCH_PINNED_DIR") }
        #expect(ClipboardStore.defaultDirectory.path.hasSuffix("Perch/Pinned"))
    }

    // Decision 8: Settings says pins are saved; "Clear Pins…" exists; history off keeps pins.
    @Test func decision8_privacyWordingAndClearPins() throws {
        let root = #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardFitTests.swift", with: "Sources/Perch/Views/")
        let view = try String(contentsOfFile: root + "SettingsView.swift", encoding: .utf8)
        #expect(!view.contains("In memory only"))
        #expect(!view.contains("kept in memory only"))
        #expect(view.contains("Clear Pins…") && view.contains("clearPins()"))
        #expect(view.contains("pinned copies are saved on this Mac") || view.contains("Pinned copies are saved on this Mac"))
        let help = try String(contentsOfFile: root + "SettingsHelp.swift", encoding: .utf8)
        for key in ["\"Focus tool\"", "\"Meeting mode tool\"", "\"Clipboard tool\"", "\"Pinned copies\""] { #expect(help.contains(key), "help for \(key)") }
        #expect(!help.lowercased().contains("microphone"))
        let index = try String(contentsOfFile: root + "SettingsIndex.swift", encoding: .utf8)
        for label in ["\"Focus\"", "\"Meeting mode\"", "\"Clipboard widget\"", "\"Day timeline\"", "\"Pinned copies\"", "\"Apps left out\"", "Turn on Do Not Disturb during a block"] {
            #expect(index.contains(label), "index has \(label)")
        }
        let kw = try String(contentsOfFile: root + "SettingsKeywords.swift", encoding: .utf8)
        #expect(kw.contains("pomodoro") && kw.contains("timeline") && kw.contains("clipboard pin search"))
        // Turning history off clears recent copies only.
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-d8-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: d) }
        let s = store(copies: 2, pins: 1, dir: d)
        s.stopWatching(clearing: true)
        #expect(s.recents.isEmpty && s.pinned.count == 1)
        s.clearPins()
        #expect(s.pinned.isEmpty)
    }
}
