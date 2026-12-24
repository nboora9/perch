import Testing
import AppKit
@testable import Perch

/// W-6 T-78 QA: AC-15 gaps (walk every page, no swipe gesture, labels, privacy still applies).
@MainActor
@Suite("Clipboard paging QA")
struct ClipboardPagingQATests {
    private func clips(_ n: Int) -> [ClipboardStore.Clip] {
        (1...n).map { ClipboardStore.Clip(content: .text("c\($0)")) }
    }
    private func names(_ c: [ClipboardStore.Clip]) -> [String] {
        c.map { if case .text(let s) = $0.content { return s } else { return "?" } }
    }
    private var tileSource: String {
        let p = #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardPagingQATests.swift", with: "Sources/Perch/Widgets/ClipboardTile.swift")
        return (try? String(contentsOfFile: p, encoding: .utf8)) ?? ""
    }
    private var pagerSource: String {
        let p = #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardPagingQATests.swift", with: "Sources/Perch/Widgets/ClipboardPaging.swift")
        return (try? String(contentsOfFile: p, encoding: .utf8)) ?? ""
    }

    // AC-15: stepping right through 12 copies shows every one exactly once, at every tile size.
    @Test func AC15_walkingAllPagesShowsAllTwelveOnceEachSize() {
        for fit in [TileFit.small, .medium, .large] {
            let size = ClipboardPaging.pageSize(fit)
            var p = ClipboardPaging(); var seen: [String] = []
            for _ in 0..<ClipboardPaging.pageCount(total: 12, size: size) {
                seen += names(ClipboardTileLayout.paged(pinned: [], recent: clips(12), query: "", fit: fit, page: p.page).recent)
                p.step(1, total: 12, size: size)
            }
            #expect(seen == (1...12).map { "c\($0)" })
            #expect(!ClipboardPaging.canGoForward(page: p.page, total: 12, size: size))
            // and all the way back, ends disabled at both
            for _ in 0..<20 { p.step(-1, total: 12, size: size) }
            #expect(p.page == 0 && !ClipboardPaging.canGoBack(page: p.page, total: 12, size: size))
        }
    }

    // AC-15: the buttons are plain Buttons; the tile adds no drag, swipe or scroll gesture.
    @Test func AC15_noSwipeGestureInTile() {
        let s = tileSource + pagerSource
        #expect(!s.isEmpty)
        for banned in ["DragGesture", "swipe", "scrollWheel", "ScrollView", "MagnifyGesture", "highPriorityGesture", ".gesture(", "simultaneousGesture", "onScrollWheel"] {
            #expect(!s.contains(banned), "\(banned) found")
        }
    }

    // AC-15: no timer or polling in the paging code or the tile's pager.
    @Test func AC15_noTimerInPagingOrPager() {
        #expect(!pagerSource.contains("Timer") && !pagerSource.contains("Task") && !pagerSource.contains("asyncAfter"))
        let pagerFn = tileSource.components(separatedBy: "private func pagerRow").dropFirst().first?.components(separatedBy: "private var filterControl").first ?? ""
        #expect(!pagerFn.isEmpty)
        #expect(!pagerFn.contains("Timer") && !pagerFn.contains("asyncAfter") && !pagerFn.contains("TimelineView"))
    }

    // AC-15: keyboard and VoiceOver wiring exists on the tile.
    @Test func AC15_keyboardAndVoiceOverWiring() {
        let s = tileSource
        #expect(s.contains(".onKeyPress(.leftArrow)") && s.contains(".onKeyPress(.rightArrow)"))
        #expect(s.contains(".focusable()"))
        #expect(s.contains("ClipboardPaging.accessibilityLabel"))
        #expect(s.contains(".accessibilityLabel(ClipboardPaging.backButtonLabel)") && s.contains(".accessibilityLabel(ClipboardPaging.forwardButtonLabel)"))
        #expect(s.contains(".onAppear { paging.reset() }"))
        #expect(s.contains("clampToExisting"))
    }

    // AC-15: privacy hiding still applies: concealed/transient/password copies never enter the
    // history, so they can never appear on any page or in the count.
    @Test func AC15_privateCopiesNeverReachPages() {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-clipqa-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: d) }
        let pb = NSPasteboard(name: NSPasteboard.Name("app.perch.test.\(UUID().uuidString)"))
        let store = ClipboardStore(directory: d, pasteboard: pb)
        func copy(_ s: String, extra: String? = nil) {
            pb.clearContents(); pb.setString(s, forType: .string)
            if let e = extra { pb.setString("x", forType: NSPasteboard.PasteboardType(e)) }
        }
        copy("visible one"); store.check(frontApp: "com.apple.Notes", excluded: [])
        copy("secret", extra: "org.nspasteboard.ConcealedType"); store.check(frontApp: "com.apple.Notes", excluded: [])
        copy("transient", extra: "org.nspasteboard.TransientType"); store.check(frontApp: "com.apple.Notes", excluded: [])
        copy("from pw app"); store.check(frontApp: "com.apple.Passwords", excluded: [])
        copy("visible two"); store.check(frontApp: "com.apple.Notes", excluded: [])
        let v = ClipboardTileLayout.paged(pinned: store.pinned, recent: store.recents, query: "", fit: .medium)
        #expect(v.total == 2)
        #expect(Set(names(v.recent)) == ["visible one", "visible two"])
        // An excluded app's copy is likewise absent from the count.
        copy("from excluded"); store.check(frontApp: "com.x", excluded: ["com.x"])
        #expect(ClipboardTileLayout.paged(pinned: [], recent: store.recents, query: "", fit: .medium).total == 2)
    }
}
