import SwiftUI
import AppKit

/// What the Clipboard tile shows at each size (pure, so it can be tested).
enum ClipboardTileLayout {
    /// Small: the newest 2 copies. Medium: search + 4 rows. Large: search + pins + 8 rows.
    static func recentRows(_ fit: TileFit) -> Int {
        switch fit { case .small: return 2; case .medium: return 4; case .large: return 8 }
    }
    static func showsSearch(_ fit: TileFit) -> Bool { fit != .small }
    static func showsPins(_ fit: TileFit) -> Bool { fit == .large }

    /// Row height and gap per size, chosen so the header, the rows and the page buttons fit the
    /// tile heights (small 110, medium 132, large 200) with the 8 pt padding. Tests measure it.
    static func rowHeight(_ fit: TileFit) -> CGFloat {
        switch fit { case .small: return 20; case .medium: return 18; case .large: return 16 }
    }
    static let rowSpacing: CGFloat = 2
    static let headerHeight: CGFloat = 22
    /// Large: at most this many pins sit above every page. More pins join the front of the
    /// paged copies, so every item stays reachable and the rows never overflow.
    static let maxPinsOnTop = 4

    /// Pinned clips (large only) and recent clips for a search, already trimmed to the rows
    /// that fit. Pinned clips that match always come first.
    static func visible(pinned: [ClipboardStore.Clip], recent: [ClipboardStore.Clip], query: String, fit: TileFit, filter: ClipFilter = .all, page: Int = 0)
        -> (pinned: [ClipboardStore.Clip], recent: [ClipboardStore.Clip]) {
        let r = paged(pinned: pinned, recent: recent, query: query, fit: fit, filter: filter, page: page)
        return (r.pinned, r.recent)
    }

    /// Same as `visible`, plus how many copies the pages run over (matches only, REQ-20) and
    /// the page size actually used. Search and the type filter apply first. On large, pins sit
    /// on every page and count against its 8 rows (the page holds the rest); on small and
    /// medium pins are simply the first items.
    static func paged(pinned: [ClipboardStore.Clip], recent: [ClipboardStore.Clip], query: String, fit: TileFit, filter: ClipFilter = .all, page: Int = 0)
        -> (pinned: [ClipboardStore.Clip], recent: [ClipboardStore.Clip], total: Int, size: Int) {
        let q = showsSearch(fit) ? query : ""
        let matchedPins = ClipboardStore.filtered(pinned, filter: filter, query: q)
        let matchedRecent = ClipboardStore.filtered(recent, filter: filter, query: q)
        let top = showsPins(fit) ? Array(matchedPins.prefix(maxPinsOnTop)) : []
        let pool = Array(matchedPins.dropFirst(top.count)) + matchedRecent
        let size = max(recentRows(fit) - top.count, 1)
        let r = ClipboardPaging.range(page: page, total: pool.count, size: size)
        return (top, Array(pool[r]), pool.count, size)
    }
}

/// Recent copies, newest first: click one to put it back on the clipboard (nothing is pasted).
struct ClipboardTile: View {
    @ObservedObject private var store: ClipboardStore
    @Environment(\.tileSize) private var tileSize
    @State private var query = ""
    @State private var copiedID: UUID?
    @State private var filter: ClipFilter = .all   // kept for the session only
    @State private var paging = ClipboardPaging()

    init(store: ClipboardStore = .shared) { self.store = store }

    private var fit: TileFit { tileSize.map(TileFit.init) ?? .medium }

    var body: some View {
        let v = ClipboardTileLayout.paged(pinned: store.pinned, recent: store.recents, query: query, fit: fit, filter: filter, page: paging.page)
        let size = v.size
        VStack(alignment: .leading, spacing: ClipboardTileLayout.rowSpacing) {
            header(total: v.total, size: size)
            if store.pinned.isEmpty && store.recents.isEmpty {
                empty(store.isWatching ? "Nothing copied yet" : "Clipboard history is off")
            } else if v.pinned.isEmpty && v.recent.isEmpty {
                empty(filter.emptyText(query: ClipboardTileLayout.showsSearch(fit) ? query : ""))
            } else {
                ForEach(v.pinned) { row($0) }
                ForEach(v.recent) { row($0) }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        // REQ-20: no timers; state changes only on a click, a key press, or the list changing.
        .onAppear { paging.reset() }
        .onChange(of: v.total) { _, t in paging.clampToExisting(total: t, size: size) }
        .focusable()
        .onKeyPress(.leftArrow) { step(-1, total: v.total, size: size) }
        .onKeyPress(.rightArrow) { step(1, total: v.total, size: size) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .personal()
    }

    private func step(_ delta: Int, total: Int, size: Int) -> KeyPress.Result {
        guard ClipboardPaging.showsRow(total: total, size: size) else { return .ignored }
        paging.step(delta, total: total, size: size)
        return .handled
    }

    /// One row on top at every size: search (medium, large), the type filter, and the page
    /// buttons when there is more than one page. One row leaves the height to the items.
    private func header(total: Int, size: Int) -> some View {
        HStack(spacing: 6) {
            if ClipboardTileLayout.showsSearch(fit) { searchField } else { Spacer(minLength: 0) }
            filterControl
            if ClipboardPaging.showsRow(total: total, size: size) { pagerRow(total: total, size: size) }
        }
        .frame(height: ClipboardTileLayout.headerHeight)
    }

    /// Left and right buttons with "5 - 8 of 12" (or dots on small, or "2 / 9" when there are many pages).
    private func pagerRow(total: Int, size: Int) -> some View {
        let page = paging.current(total: total, size: size)
        let count = ClipboardPaging.pageCount(total: total, size: size)
        return HStack(spacing: 2) {
            Button { paging.step(-1, total: total, size: size) } label: {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ClipboardPaging.canGoBack(page: page, total: total, size: size))
            .accessibilityLabel(ClipboardPaging.backButtonLabel)
            if fit == .small {
                if count <= 6 {
                    HStack(spacing: 3) {
                        ForEach(0..<count, id: \.self) { i in
                            Circle().fill(Color.primary.opacity(i == page ? 0.85 : 0.25)).frame(width: 5, height: 5)
                        }
                    }
                } else {
                    Text("\(page + 1) / \(count)").islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.6)).monospacedDigit()
                }
            } else {
                Text(ClipboardPaging.label(page: page, total: total, size: size))
                    .islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.6)).monospacedDigit()
                    .lineLimit(1).fixedSize()
            }
            Button { paging.step(1, total: total, size: size) } label: {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ClipboardPaging.canGoForward(page: page, total: total, size: size))
            .accessibilityLabel(ClipboardPaging.forwardButtonLabel)
        }
        .foregroundStyle(.primary.opacity(0.7))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ClipboardPaging.accessibilityLabel(page: page, total: total, size: size))
    }

    /// A compact menu at every size (the segmented control needed a whole row).
    private var filterControl: some View {
        Menu {
            Picker("Show", selection: $filter) { ForEach(ClipFilter.allCases) { Text($0.rawValue).tag($0) } }
        } label: { Text(filter == .all ? "All" : filter.rawValue).font(.system(size: 10, weight: .medium)) }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Filter copies by type")
            .accessibilityValue(filter.rawValue)
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
            TextField("Search copies", text: $query)
                .textFieldStyle(.plain).font(.system(size: 11))
                .accessibilityLabel("Search copies")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 10)) }
                    .buttonStyle(.plain).foregroundStyle(.primary.opacity(0.5)).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 7).frame(height: ClipboardTileLayout.headerHeight)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
    }

    private func empty(_ text: String) -> some View {
        Text(text).islandLabel(.medium, size: 11).foregroundStyle(.primary.opacity(0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ clip: ClipboardStore.Clip) -> some View {
        HStack(spacing: 4) {
            Button {
                store.copy(clip)
                copiedID = clip.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { if copiedID == clip.id { copiedID = nil } }
            } label: {
                HStack(spacing: 6) {
                    icon(clip)
                    Text(copiedID == clip.id ? "Copied" : title(clip))
                        .islandLabel(.medium, size: 11)
                        .foregroundStyle(.primary.opacity(copiedID == clip.id ? 1 : 0.8))
                        .lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label(clip))
            .accessibilityHint("Copies it again")
            if fit != .small {
                Button { clip.pinned ? store.unpin(clip) : store.pin(clip) } label: {
                    Image(systemName: clip.pinned ? "pin.slash" : "pin").font(.system(size: 10))
                        .frame(width: 20, height: ClipboardTileLayout.rowHeight(fit)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.primary.opacity(0.6))
                .accessibilityLabel(clip.pinned ? "Unpin this copy" : "Pin this copy")
                .help(clip.pinned ? "Unpin" : "Pin: keep it, even after Perch restarts")
                Button { store.remove(clip) } label: {
                    Image(systemName: "minus.circle").font(.system(size: 10))
                        .frame(width: 20, height: ClipboardTileLayout.rowHeight(fit)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.primary.opacity(0.6))
                .accessibilityLabel("Forget this copy")
                .help("Forget this copy")
            }
        }
        .frame(height: ClipboardTileLayout.rowHeight(fit))
        .contextMenu {
            if let app = clip.sourceApp, !WidgetOptions.shared.clipboardExcludedApps.contains(app) {
                Button("Don\u{2019}t record copies from \(ClipboardExclusions.appName(app))") {
                    ClipboardExclusions.add(app, removeExisting: false)
                }
            }
        }
    }

    @ViewBuilder
    private func icon(_ clip: ClipboardStore.Clip) -> some View {
        switch clip.content {
        case .text: Image(systemName: clip.pinned ? "pin.fill" : clip.isLink ? "link" : "text.alignleft").frame(width: 14)
        case .image(let image): Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            .frame(width: 18, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
        case .files: Image(systemName: "doc").frame(width: 14)
        }
    }

    private func title(_ clip: ClipboardStore.Clip) -> String {
        switch clip.content {
        case .text(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        case .image: return "Image"
        case .files(let urls): return urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
        }
    }

    private func label(_ clip: ClipboardStore.Clip) -> String {
        switch clip.content {
        case .text(let s): return "Copied text: \(s.prefix(80))"
        case .image: return "Copied image"
        case .files(let urls): return urls.count == 1 ? "Copied file \(urls[0].lastPathComponent)" : "\(urls.count) copied files"
        }
    }
}
