import Testing
import Foundation
@testable import Perch

/// W-6 REQ-20 / AC-15: the Clipboard tile's older-copies paging (pure maths and state).
@MainActor
@Suite("Clipboard paging")
struct ClipboardPagingTests {
    private func clips(_ n: Int, prefix: String = "c", pinned: Bool = false) -> [ClipboardStore.Clip] {
        (1...max(n, 1)).prefix(n).map { ClipboardStore.Clip(content: .text("\(prefix)\($0)"), pinned: pinned) }
    }
    private func names(_ c: [ClipboardStore.Clip]) -> [String] {
        c.map { if case .text(let s) = $0.content { return s } else { return "?" } }
    }
    private func label(_ page: Int, _ total: Int, _ size: Int) -> String {
        ClipboardPaging.label(page: page, total: total, size: size)
    }

    // AC-15: page size per tile size.
    @Test func AC15_pageSizePerTileSize() {
        #expect(ClipboardPaging.pageSize(.small) == 2)
        #expect(ClipboardPaging.pageSize(.medium) == 4)
        #expect(ClipboardPaging.pageSize(.large) == 8)
    }

    // AC-15: 12 clips on medium open on items 1-4 with the left button off and the right on.
    @Test func AC15_mediumOpensOnFirstPage() {
        let v = ClipboardTileLayout.paged(pinned: [], recent: clips(12), query: "", fit: .medium)
        #expect(names(v.recent) == ["c1", "c2", "c3", "c4"])
        #expect(v.total == 12)
        #expect(label(0, 12, 4) == "1 - 4 of 12")
        #expect(!ClipboardPaging.canGoBack(page: 0, total: 12, size: 4))
        #expect(ClipboardPaging.canGoForward(page: 0, total: 12, size: 4))
    }

    // AC-15: two right clicks reach 9-12, the right button is off, and it does not wrap.
    @Test func AC15_rightTwiceReachesLastPageAndDoesNotWrap() {
        var p = ClipboardPaging()
        p.step(1, total: 12, size: 4); p.step(1, total: 12, size: 4)
        let v = ClipboardTileLayout.paged(pinned: [], recent: clips(12), query: "", fit: .medium, page: p.page)
        #expect(names(v.recent) == ["c9", "c10", "c11", "c12"])
        #expect(label(p.page, 12, 4) == "9 - 12 of 12")
        #expect(!ClipboardPaging.canGoForward(page: p.page, total: 12, size: 4))
        #expect(ClipboardPaging.canGoBack(page: p.page, total: 12, size: 4))
        p.step(1, total: 12, size: 4)
        #expect(p.page == 2)          // no wrap forward
        p.reset(); p.step(-1, total: 12, size: 4)
        #expect(p.page == 0)          // no wrap back
    }

    // AC-15: middle page has both buttons on; a short last page labels correctly.
    @Test func AC15_middlePageAndPartialLastPage() {
        #expect(ClipboardPaging.canGoBack(page: 1, total: 12, size: 4))
        #expect(ClipboardPaging.canGoForward(page: 1, total: 12, size: 4))
        #expect(label(1, 12, 4) == "5 - 8 of 12")
        #expect(label(2, 10, 4) == "9 - 10 of 10")
    }

    // AC-15: four or fewer clips hide the whole row.
    @Test func AC15_oneOrFewerPagesHidesRow() {
        #expect(!ClipboardPaging.showsRow(total: 4, size: 4))
        #expect(!ClipboardPaging.showsRow(total: 0, size: 4))
        #expect(ClipboardPaging.showsRow(total: 5, size: 4))
        #expect(!ClipboardPaging.showsRow(total: 2, size: 2))
        #expect(!ClipboardPaging.showsRow(total: 8, size: 8))
        #expect(ClipboardPaging.showsRow(total: 9, size: 8))
    }

    // AC-15: small has 2 per page: one dot per page, current one marked (page count and index).
    @Test func AC15_smallDotsOnePerPage() {
        #expect(ClipboardPaging.pageCount(total: 12, size: 2) == 6)
        #expect(ClipboardPaging.pageCount(total: 11, size: 2) == 6)
        let v = ClipboardTileLayout.paged(pinned: [], recent: clips(12), query: "", fit: .small, page: 2)
        #expect(names(v.recent) == ["c5", "c6"])
        #expect(ClipboardPaging.clamp(2, total: 12, size: 2) == 2)   // dot 3 is the marked one
    }

    // AC-15: on large, pins stay on top of every page and only unpinned copies page.
    @Test func AC15_largePinsOnEveryPageAndPageOverUnpinned() {
        let pins = clips(2, prefix: "pin", pinned: true)
        for page in 0...1 {
            let v = ClipboardTileLayout.paged(pinned: pins, recent: clips(12), query: "", fit: .large, page: page)
            #expect(names(v.pinned) == ["pin1", "pin2"])
            #expect(v.total == 12)
        }
        let second = ClipboardTileLayout.paged(pinned: pins, recent: clips(12), query: "", fit: .large, page: 1)
        #expect(second.size == 6)   // 2 pins + 6 copies = the 8 rows
        #expect(names(second.recent) == ["c7", "c8", "c9", "c10", "c11", "c12"])
    }

    // AC-15: on small and medium pins count as the first items (page one).
    @Test func AC15_pinsAreFirstItemsOnSmallAndMedium() {
        let pins = clips(2, prefix: "pin", pinned: true)
        let v = ClipboardTileLayout.paged(pinned: pins, recent: clips(5), query: "", fit: .medium)
        #expect(names(v.recent) == ["pin1", "pin2", "c1", "c2"])
        #expect(v.pinned.isEmpty)
        #expect(v.total == 7)
    }

    // AC-15: search and type filter apply first; the label counts matches.
    @Test func AC15_searchAndFilterFirstLabelCountsMatches() {
        var all = clips(5, prefix: "other")
        all += (1...7).map { ClipboardStore.Clip(content: .text("report \($0)")) }
        all += [ClipboardStore.Clip(content: .text("https://example.com"))]
        let s = ClipboardTileLayout.paged(pinned: [], recent: all, query: "report", fit: .medium)
        #expect(s.total == 7)
        #expect(names(s.recent) == ["report 1", "report 2", "report 3", "report 4"])
        #expect(label(0, s.total, 4) == "1 - 4 of 7")
        let f = ClipboardTileLayout.paged(pinned: [], recent: all, query: "", fit: .medium, filter: .links)
        #expect(f.total == 1)
        #expect(!ClipboardPaging.showsRow(total: f.total, size: 4))
    }

    // AC-15: while on page 3 a new copy arrives: page 3 stays, the count rises.
    @Test func AC15_newCopyKeepsPageAndUpdatesCount() {
        var p = ClipboardPaging()
        p.step(1, total: 12, size: 4); p.step(1, total: 12, size: 4)
        p.clampToExisting(total: 13, size: 4)
        #expect(p.page == 2)
        #expect(label(p.page, 13, 4) == "9 - 12 of 13")
    }

    // AC-15: reopening the tab returns to page 1.
    @Test func AC15_reopenResetsToPageOne() {
        var p = ClipboardPaging()
        p.step(1, total: 12, size: 4)
        p.reset()
        #expect(p.page == 0)
    }

    // AC-15: deleting items (or a narrower search) so the page is gone moves to the last that exists.
    @Test func AC15_clampAfterDeleteOrNarrowerSearch() {
        var p = ClipboardPaging()
        p.step(1, total: 12, size: 4); p.step(1, total: 12, size: 4)
        p.clampToExisting(total: 6, size: 4)
        #expect(p.page == 1)
        #expect(label(p.page, 6, 4) == "5 - 6 of 6")
        p.clampToExisting(total: 0, size: 4)
        #expect(p.page == 0)
        // The view also reads a clamped page before the state catches up.
        let v = ClipboardTileLayout.paged(pinned: [], recent: clips(6), query: "", fit: .medium, page: 9)
        #expect(names(v.recent) == ["c5", "c6"])
    }

    // AC-15: VoiceOver text.
    // AC-15: the two buttons carry distinct labels matching their direction.
    @Test func AC15_buttonLabelsDistinct() {
        #expect(ClipboardPaging.backButtonLabel == "Newer copies")
        #expect(ClipboardPaging.forwardButtonLabel == "Older copies")
        #expect(ClipboardPaging.backButtonLabel != ClipboardPaging.forwardButtonLabel)
    }

    @Test func AC15_voiceOverLabel() {
        #expect(ClipboardPaging.accessibilityLabel(page: 1, total: 12, size: 4) == "Older copies, page 2 of 3")
        #expect(ClipboardPaging.accessibilityLabel(page: 0, total: 3, size: 4) == "Older copies, page 1 of 1")
    }

    // AC-15: arrow keys use the same step as the buttons (left newer, right older, no wrap).
    @Test func AC15_arrowKeysStepLikeButtons() {
        var p = ClipboardPaging()
        p.step(1, total: 12, size: 4)
        #expect(p.page == 1)
        p.step(-1, total: 12, size: 4)
        #expect(p.page == 0)
    }

    // AC-15: paging is pure value maths: the type holds no timer, task or observer.
    @Test func AC15_pagingHoldsNoTimer() {
        let mirror = Mirror(reflecting: ClipboardPaging())
        #expect(mirror.children.count == 1)
        #expect(mirror.children.first?.value is Int)
    }
}
