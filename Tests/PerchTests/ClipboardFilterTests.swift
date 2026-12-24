import Testing
import AppKit
@testable import Perch

/// W-6 T-64: app exclusions and the type filter. Private pasteboard and temp folders only.
@MainActor
@Suite("Clipboard filter and exclusions", .serialized)
struct ClipboardFilterTests {
    private func makeStore() -> (ClipboardStore, NSPasteboard, URL) {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-clipf-\(UUID().uuidString)")
        let pb = NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)"))
        return (ClipboardStore(directory: d, pasteboard: pb), pb, d)
    }
    private func copy(_ s: String, _ pb: NSPasteboard) { pb.clearContents(); pb.setString(s, forType: .string) }
    private func image() -> NSImage {
        let i = NSImage(size: NSSize(width: 4, height: 4)); i.lockFocus(); NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill(); i.unlockFocus(); return i
    }

    // AC-13
    @Test func AC13_excludedAppIsNotRecordedOthersAre() {
        let (store, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        let ex: Set<String> = ["com.apple.TextEdit"]
        copy("from textedit", pb); #expect(ClipboardStore.capture(pb, frontApp: "com.apple.TextEdit", excluded: ex) == nil)
        store.check(frontApp: "com.apple.TextEdit", excluded: ex)
        #expect(store.recents.isEmpty)
        copy("from notes", pb); store.check(frontApp: "com.apple.Notes", excluded: ex)
        #expect(store.recents.count == 1 && store.recents[0].sourceApp == "com.apple.Notes")
    }

    // AC-13
    @Test func AC13_removingFromListOnlyAffectsLaterCopies() {
        let (store, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        copy("kept one", pb); store.check(frontApp: "com.apple.Notes", excluded: [])
        copy("skipped", pb); store.check(frontApp: "com.apple.TextEdit", excluded: ["com.apple.TextEdit"])
        #expect(store.recents.map(\.id).count == 1)
        let before = store.recents
        copy("now recorded", pb); store.check(frontApp: "com.apple.TextEdit", excluded: [])
        #expect(store.recents.count == 2 && store.recents[1] == before[0])
    }

    // AC-13
    @Test func AC13_emptyListExcludesNothing_concealedStillBlocked() {
        let (_, pb, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        copy("hello world", pb)
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.TextEdit", excluded: []) == .text("hello world"))
        pb.setString("x", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.Notes", excluded: ["com.other"]) == nil)
        // A password app stays blocked even if the list is empty.
        copy("hello world", pb)
        #expect(ClipboardStore.capture(pb, frontApp: "com.apple.Passwords", excluded: []) == nil)
    }

    // AC-13
    @Test func AC13_removeClipsFromAppKeepsPinsAndOtherApps() {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        store.remember(.text("a1"), sourceApp: "com.a")
        store.remember(.text("a2"), sourceApp: "com.a")
        store.remember(.text("b1"), sourceApp: "com.b")
        store.pin(store.recents.first { $0.sourceApp == "com.a" }!)
        store.removeClips(from: "com.a")
        #expect(store.pinned.count == 1 && store.pinned[0].sourceApp == "com.a")
        #expect(store.recents.map(\.sourceApp) == ["com.b"])
    }

    // AC-13: the option store holds ids only and add/remove work.
    @Test func AC13_exclusionListAddRemove() {
        let (store, _, d) = makeStore(); defer { try? FileManager.default.removeItem(at: d) }
        let suite = "app.perch.test.opts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!; defer { defaults.removePersistentDomain(forName: suite) }
        let o = WidgetOptions(defaults: defaults)
        store.remember(.text("x"), sourceApp: "com.a")
        ClipboardExclusions.add("com.a", removeExisting: false, options: o, store: store)
        ClipboardExclusions.add("com.a", removeExisting: false, options: o, store: store)
        #expect(o.clipboardExcludedApps == ["com.a"] && store.recents.count == 1)
        #expect(WidgetOptions(defaults: defaults).clipboardExcludedApps == ["com.a"])
        ClipboardExclusions.add("com.b", removeExisting: true, options: o, store: store)
        ClipboardExclusions.remove("com.a", options: o)
        #expect(o.clipboardExcludedApps == ["com.b"])
        ClipboardExclusions.removeAll(options: o)
        #expect(o.clipboardExcludedApps.isEmpty)
    }

    private func samples() -> [ClipboardStore.Clip] {
        [.init(content: .text("invoice notes")), .init(content: .text("https://example.com/invoice")), .init(content: .image(image()))]
    }

    // AC-14
    @Test func AC14_typeFilters() {
        let c = samples()
        #expect(ClipboardStore.filtered(c, filter: .all, query: "").count == 3)
        #expect(ClipboardStore.filtered(c, filter: .links, query: "").map(\.id) == [c[1].id])
        #expect(ClipboardStore.filtered(c, filter: .images, query: "").map(\.id) == [c[2].id])
        #expect(ClipboardStore.filtered(c, filter: .text, query: "").map(\.id) == [c[0].id])
        #expect(ClipboardStore.Clip(content: .text("www.apple.com")).kind == .link)
        #expect(ClipboardStore.Clip(content: .files([URL(fileURLWithPath: "/tmp/a")])).kind == .files)
    }

    // AC-14
    @Test func AC14_searchAndFilterTogether_emptyState() {
        let c = samples()
        #expect(ClipboardStore.filtered(c, filter: .links, query: "invoice").map(\.id) == [c[1].id])
        #expect(ClipboardStore.filtered(c, filter: .text, query: "invoice").map(\.id) == [c[0].id])
        #expect(ClipboardStore.filtered(c, filter: .all, query: "invoice").count == 2)
        #expect(ClipboardStore.filtered(c, filter: .links, query: "zzz").isEmpty)
        #expect(ClipFilter.all.emptyText(query: "") == "Nothing here")
        #expect(ClipFilter.links.emptyText(query: "zzz").hasPrefix("Nothing here"))
        #expect(ClipFilter.links.emptyText(query: "zzz").contains("zzz"))
    }

    // AC-14: the tile layout applies the filter.
    @Test func AC14_tileLayoutAppliesFilter() {
        let c = samples()
        let v = ClipboardTileLayout.visible(pinned: [], recent: c, query: "", fit: .medium, filter: .images)
        #expect(v.recent.map(\.id) == [c[2].id])
    }
}
