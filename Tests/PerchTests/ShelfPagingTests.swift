import XCTest
@testable import Perch

/// AC-16 (REQ-21): the Shelf's paging maths and states. The buttons, arrow keys and layout are
/// SwiftUI and are checked by hand; everything they read is here.
final class ShelfPagingTests: XCTestCase {
    private let w = ShelfPaging.normalWidth

    func test_AC16_pageSizeAtNormalWidth() {
        XCTAssertEqual(ShelfPaging.pageSize(.clips, width: w), 3)
        XCTAssertEqual(ShelfPaging.pageSize(.files, width: w), 4)
    }

    func test_AC16_pageSizeFollowsWidthAndNeverBelowOne() {
        // 5 files need 5*66 + 4*12 + 24 = 402 across.
        XCTAssertEqual(ShelfPaging.pageSize(.files, width: 402), 5)
        XCTAssertEqual(ShelfPaging.pageSize(.files, width: 401), 4)
        XCTAssertEqual(ShelfPaging.pageSize(.clips, width: 128), 1)
        XCTAssertEqual(ShelfPaging.pageSize(.clips, width: 0), 1)
        XCTAssertEqual(ShelfPaging.pageSize(.files, width: 10), 1)
    }

    func test_AC16_clipsSevenAtNormalWidth() {
        let n = ShelfPaging.pageSize(.clips, width: w)
        XCTAssertEqual(ClipboardPaging.label(page: 0, total: 7, size: n), "1 - 3 of 7")
        XCTAssertFalse(ClipboardPaging.canGoBack(page: 0, total: 7, size: n))
        XCTAssertTrue(ClipboardPaging.canGoForward(page: 0, total: 7, size: n))
        var s = ShelfPagingState()
        s.step(.clips, 1, total: 7, size: n); s.step(.clips, 1, total: 7, size: n)
        let p = s.current(.clips, total: 7, size: n)
        XCTAssertEqual(ClipboardPaging.range(page: p, total: 7, size: n), 6..<7)
        XCTAssertEqual(ClipboardPaging.label(page: p, total: 7, size: n), "7 - 7 of 7")
        XCTAssertFalse(ClipboardPaging.canGoForward(page: p, total: 7, size: n))
        s.step(.clips, 1, total: 7, size: n)   // no wrap
        XCTAssertEqual(s.current(.clips, total: 7, size: n), 2)
    }

    func test_AC16_filesSevenAtNormalWidth() {
        let n = ShelfPaging.pageSize(.files, width: w)
        XCTAssertEqual(ClipboardPaging.label(page: 0, total: 7, size: n), "1 - 4 of 7")
        var s = ShelfPagingState()
        s.step(.files, 1, total: 7, size: n)
        let p = s.current(.files, total: 7, size: n)
        XCTAssertEqual(ClipboardPaging.range(page: p, total: 7, size: n), 4..<7)
        XCTAssertFalse(ClipboardPaging.canGoForward(page: p, total: 7, size: n))
        XCTAssertTrue(ClipboardPaging.canGoBack(page: p, total: 7, size: n))
    }

    func test_AC16_middlePageEnablesBoth() {
        XCTAssertTrue(ClipboardPaging.canGoBack(page: 1, total: 12, size: 3))
        XCTAssertTrue(ClipboardPaging.canGoForward(page: 1, total: 12, size: 3))
    }

    func test_AC16_rowHiddenWhenAllFit() {
        XCTAssertFalse(ClipboardPaging.showsRow(total: 3, size: ShelfPaging.pageSize(.clips, width: w)))
        XCTAssertTrue(ClipboardPaging.showsRow(total: 4, size: ShelfPaging.pageSize(.clips, width: w)))
        XCTAssertFalse(ClipboardPaging.showsRow(total: 4, size: ShelfPaging.pageSize(.files, width: w)))
        XCTAssertTrue(ClipboardPaging.showsRow(total: 5, size: ShelfPaging.pageSize(.files, width: w)))
        XCTAssertFalse(ClipboardPaging.showsRow(total: 0, size: 3))
    }

    func test_AC16_voiceOverLabels() {
        XCTAssertEqual(ShelfPaging.backLabel(.clips), "Newer copies")
        XCTAssertEqual(ShelfPaging.forwardLabel(.clips, page: 1, total: 7, size: 3), "Older copies, page 2 of 3")
        XCTAssertEqual(ShelfPaging.backLabel(.files), "Earlier files")
        XCTAssertEqual(ShelfPaging.forwardLabel(.files, page: 1, total: 9, size: 4), "Later files, page 2 of 3")
    }

    func test_AC16_eachTabKeepsItsOwnPage() {
        var s = ShelfPagingState()
        s.step(.files, 1, total: 12, size: 4)
        XCTAssertEqual(s.current(.files, total: 12, size: 4), 1)
        XCTAssertEqual(s.current(.clips, total: 12, size: 3), 0)
        s.step(.clips, 1, total: 12, size: 3); s.step(.clips, 1, total: 12, size: 3)
        XCTAssertEqual(s.current(.files, total: 12, size: 4), 1)
        XCTAssertEqual(s.current(.clips, total: 12, size: 3), 2)
    }

    func test_AC16_newItemKeepsPage() {
        var s = ShelfPagingState()
        s.step(.files, 1, total: 12, size: 4)
        s.clamp(.files, total: 13, size: 4)   // a file was parked
        XCTAssertEqual(s.current(.files, total: 13, size: 4), 1)
        XCTAssertEqual(ClipboardPaging.label(page: 1, total: 13, size: 4), "5 - 8 of 13")
    }

    func test_AC16_resetOnTabSwitchOrReopen() {
        var s = ShelfPagingState()
        s.step(.files, 1, total: 12, size: 4); s.step(.clips, 1, total: 12, size: 3)
        s.reset()
        XCTAssertEqual(s.current(.files, total: 12, size: 4), 0)
        XCTAssertEqual(s.current(.clips, total: 12, size: 3), 0)
    }

    func test_AC16_clampAfterRemovalAndClear() {
        var s = ShelfPagingState()
        s.step(.files, 1, total: 9, size: 4); s.step(.files, 1, total: 9, size: 4)   // page 3 of 3
        s.clamp(.files, total: 5, size: 4)   // dragged out / deleted
        XCTAssertEqual(s.current(.files, total: 5, size: 4), 1)
        s.clamp(.files, total: 0, size: 4)   // cleared
        XCTAssertEqual(s.current(.files, total: 0, size: 4), 0)
        // growing again does not bring back the old page
        XCTAssertEqual(s.current(.files, total: 20, size: 4), 0)
    }

    func test_AC16_clampWhenShelfIsResizedWider() {
        var s = ShelfPagingState()
        s.step(.files, 1, total: 7, size: 4)
        s.clamp(.files, total: 7, size: 7)
        XCTAssertEqual(s.current(.files, total: 7, size: 7), 0)
    }

    func test_AC16_selectionSurvivesPageChange() {
        let shelf = ShelfStore(sweeping: false)
        let ids = Set((0..<3).map { _ in UUID() })
        shelf.selection = ids
        var s = ShelfPagingState()
        s.step(.files, 1, total: 7, size: 4); s.step(.files, -1, total: 7, size: 4); s.reset()
        XCTAssertEqual(shelf.selection, ids)   // paging state never touches the store's selection
    }

    func test_AC16_noTimerOrPolling() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/PerchTests/ShelfPagingTests.swift", with: "Sources/Perch/Widgets/ClipboardPaging.swift"))
        for banned in ["Timer", "DispatchSource", "asyncAfter", "NotificationCenter"] {
            XCTAssertFalse(src.contains(banned), banned)
        }
    }
}
