import Foundation

/// Page maths and state for the Clipboard tile's older-copies buttons (REQ-20). Pure: no timers,
/// no observers. The page is zero-based inside; labels and VoiceOver text are one-based.
struct ClipboardPaging: Equatable {
    /// The page being viewed (zero-based). Always read through `current(total:size:)`.
    private(set) var page = 0

    /// Copies per page: small 2, medium 4, large 8.
    static func pageSize(_ fit: TileFit) -> Int { ClipboardTileLayout.recentRows(fit) }

    static func pageCount(total: Int, size: Int) -> Int {
        guard total > 0, size > 0 else { return 1 }
        return (total + size - 1) / size
    }

    /// The page to show: the stored one, or the last page that exists.
    static func clamp(_ page: Int, total: Int, size: Int) -> Int {
        min(max(page, 0), pageCount(total: total, size: size) - 1)
    }

    /// Items on a page, as a range into the (already filtered) list.
    static func range(page: Int, total: Int, size: Int) -> Range<Int> {
        let p = clamp(page, total: total, size: size)
        let lo = min(p * size, total)
        return lo..<min(lo + size, total)
    }

    /// The row is hidden when everything fits on one page.
    static func showsRow(total: Int, size: Int) -> Bool { pageCount(total: total, size: size) > 1 }

    /// "5 - 8 of 12" (medium and large).
    static func label(page: Int, total: Int, size: Int) -> String {
        let r = range(page: page, total: total, size: size)
        guard !r.isEmpty else { return "0 of \(total)" }
        return "\(r.lowerBound + 1) - \(r.upperBound) of \(total)"
    }

    /// Distinct VoiceOver labels for the two buttons (left pages to newer copies, right to older).
    static let backButtonLabel = "Newer copies"
    static let forwardButtonLabel = "Older copies"

    static func accessibilityLabel(page: Int, total: Int, size: Int) -> String {
        "Older copies, page \(clamp(page, total: total, size: size) + 1) of \(pageCount(total: total, size: size))"
    }

    static func canGoBack(page: Int, total: Int, size: Int) -> Bool {
        clamp(page, total: total, size: size) > 0
    }
    static func canGoForward(page: Int, total: Int, size: Int) -> Bool {
        clamp(page, total: total, size: size) < pageCount(total: total, size: size) - 1
    }

    // MARK: state

    func current(total: Int, size: Int) -> Int { Self.clamp(page, total: total, size: size) }

    /// -1 for the left button, +1 for the right. Does not wrap.
    mutating func step(_ delta: Int, total: Int, size: Int) {
        let now = current(total: total, size: size)
        page = Self.clamp(now + delta, total: total, size: size)
    }

    /// After a delete or a narrower search: move to the last page that exists. A new copy only
    /// raises the count, so the page is left alone.
    mutating func clampToExisting(total: Int, size: Int) {
        page = Self.clamp(page, total: total, size: size)
    }

    /// Reopening the Clipboard tab.
    mutating func reset() { page = 0 }
}

/// Page maths for the island Shelf's two tabs (REQ-21). Reuses `ClipboardPaging`'s page maths;
/// only the page size (whole items that fit across the width) and the texts differ. Pure.
enum ShelfPaging {
    enum Tab { case files, clips }

    /// Width the Shelf spends outside its items: 10 pt padding each side plus 2 pt inside each side.
    static let sideChrome: CGFloat = 24
    /// Real item widths and gaps in ShelfWidget. A clip is 96 wide with 8 between; a file is its
    /// 58 pt name plus 4 pt padding each side (66) with 12 between. Keep in step with those views.
    static let clipWidth: CGFloat = 96, clipSpacing: CGFloat = 8
    static let fileWidth: CGFloat = 66, fileSpacing: CGFloat = 12
    static let normalWidth: CGFloat = 380

    /// Whole items that fit across `width`; never fewer than 1.
    static func pageSize(width: CGFloat, itemWidth: CGFloat, spacing: CGFloat) -> Int {
        let room = width - sideChrome
        guard room.isFinite, itemWidth > 0 else { return 1 }
        return max(Int(((room + spacing) / (itemWidth + spacing)).rounded(.down)), 1)
    }

    static func pageSize(_ tab: Tab, width: CGFloat) -> Int {
        switch tab {
        case .clips: return pageSize(width: width, itemWidth: clipWidth, spacing: clipSpacing)
        case .files: return pageSize(width: width, itemWidth: fileWidth, spacing: fileSpacing)
        }
    }

    static func backLabel(_ tab: Tab) -> String { tab == .clips ? "Newer copies" : "Earlier files" }

    /// "Older copies, page 2 of 3" / "Later files, page 2 of 3".
    static func forwardLabel(_ tab: Tab, page: Int, total: Int, size: Int) -> String {
        let name = tab == .clips ? "Older copies" : "Later files"
        return "\(name), page \(ClipboardPaging.clamp(page, total: total, size: size) + 1) of \(ClipboardPaging.pageCount(total: total, size: size))"
    }
}

/// Each Shelf tab keeps its own page; a tab switch or reopening the island returns both to page 1.
struct ShelfPagingState: Equatable {
    private(set) var files = ClipboardPaging()
    private(set) var clips = ClipboardPaging()

    func current(_ tab: ShelfPaging.Tab, total: Int, size: Int) -> Int {
        (tab == .files ? files : clips).current(total: total, size: size)
    }
    mutating func step(_ tab: ShelfPaging.Tab, _ delta: Int, total: Int, size: Int) {
        if tab == .files { files.step(delta, total: total, size: size) } else { clips.step(delta, total: total, size: size) }
    }
    /// After a removal, a clear or a resize: move to the last page that exists. Adding leaves it.
    mutating func clamp(_ tab: ShelfPaging.Tab, total: Int, size: Int) {
        if tab == .files { files.clampToExisting(total: total, size: size) } else { clips.clampToExisting(total: total, size: size) }
    }
    mutating func reset() { files.reset(); clips.reset() }
}
