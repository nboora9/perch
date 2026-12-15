import Foundation
import CoreGraphics

/// Anything that can be placed on the island: a small part (icon, button, readout) or a
/// full widget tile. Both are plugins — see `PartPlugin` and `Tile`.
enum Item: Hashable, Codable {
    case part(Part)
    case tile(Tile)

    var isCustom: Bool {
        switch self {
        case .part(.custom), .tile(.custom): return true
        default: return false
        }
    }

    var token: String {
        switch self {
        case .part(let p): return p.token
        case .tile(let t): return "tile:\(t.token)"
        }
    }

    init?(token: String) {
        if token.hasPrefix("tile:"), let tile = Tile(token: String(token.dropFirst(5))) {
            self = .tile(tile)
        } else if let part = Part(token: token) {
            self = .part(part)
        } else {
            return nil
        }
    }

    /// Unscaled size.
    func baseSize(customs: [CustomWidget]) -> CGSize {
        switch self {
        case .part(.glance):
            // The Glance strip's width is a setting (Settings › Hover), so it's read live.
            return CGSize(width: Preferences.shared.glanceWidth, height: 40)
        case .part(.trackInfo): return CGSize(width: 210, height: 30)
        case .part(let p): return CGSize(width: PartPlugin.info(for: p, customs: customs).width, height: 22)
        case .tile(.vitals): return VitalsTile.size
        case .tile(let t): return CGSize(width: IslandLayout.width(of: t, customs: customs), height: 132)
        }
    }

    /// How small and large a widget may be resized to.
    static let tileWidths: ClosedRange<CGFloat> = 96...620
    static let tileHeights: ClosedRange<CGFloat> = 72...232

    var scaleRange: ClosedRange<CGFloat> {
        switch self {
        case .part: return 0.7...2.6
        case .tile: return 0.6...1.4
        }
    }
}

/// One item on the island. Coordinates are relative to the island's top centre — the
/// middle of the camera — so a layout means the same thing on every screen.
struct Placement: Identifiable, Codable, Equatable {
    var id = UUID()
    var item: Item
    /// Horizontal offset of the item's centre from the island's centre line.
    var x: CGFloat
    /// Distance of the item's centre from the top of the screen.
    var y: CGFloat
    var scale: CGFloat = 1
    /// A widget's own width and height, set by resizing it (widgets only; small parts
    /// keep their proportions and use `scale`). Nil: its natural size × scale.
    var w: CGFloat? = nil
    var h: CGFloat? = nil

    func size(customs: [CustomWidget]) -> CGSize {
        if let w, let h { return CGSize(width: w, height: h) }
        let base = item.baseSize(customs: customs)
        return CGSize(width: base.width * scale, height: base.height * scale)
    }

    var isTile: Bool { if case .tile = item { return true }; return false }

    func frame(customs: [CustomWidget]) -> CGRect {
        let s = size(customs: customs)
        return CGRect(x: x - s.width / 2, y: y - s.height / 2, width: s.width, height: s.height)
    }
}

/// A free-form arrangement: the resting island, or one page of the open island.
struct IslandCanvas: Codable, Equatable, Identifiable {
    var id = UUID()
    var placements: [Placement] = []

    func contains(_ item: Item) -> Bool { placements.contains { $0.item == item } }
}

struct IslandDesign: Codable, Equatable {
    var resting: IslandCanvas
    var pages: [IslandCanvas]
    /// The Control Center–style panel shown on hover or pinch (per Settings › Gestures).
    var controls: IslandCanvas = CanvasGeometry.defaultControls()
    /// What resting the pointer on the island adds below the resting items (the Glance).
    var hover: IslandCanvas = CanvasGeometry.defaultHover()
    /// Shown for a moment after the Mac unlocks, and as it locks.
    var unlock: IslandCanvas = CanvasGeometry.defaultUnlock()
    var lock: IslandCanvas = CanvasGeometry.defaultLock()
    /// The Glance while music is playing: the track and its controls, with volume.
    var hoverMusic: IslandCanvas = CanvasGeometry.defaultHoverMusic()

    init(resting: IslandCanvas, pages: [IslandCanvas], controls: IslandCanvas = CanvasGeometry.defaultControls(),
         hover: IslandCanvas = CanvasGeometry.defaultHover()) {
        self.resting = resting
        self.pages = pages
        self.controls = controls
        self.hover = hover
    }

    // Older saves have no `controls`; decoding must not throw the whole design away.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        resting = try c.decode(IslandCanvas.self, forKey: .resting)
        pages = try c.decode([IslandCanvas].self, forKey: .pages)
        controls = try c.decodeIfPresent(IslandCanvas.self, forKey: .controls) ?? CanvasGeometry.defaultControls()
        hover = try c.decodeIfPresent(IslandCanvas.self, forKey: .hover) ?? CanvasGeometry.defaultHover()
        unlock = try c.decodeIfPresent(IslandCanvas.self, forKey: .unlock) ?? CanvasGeometry.defaultUnlock()
        lock = try c.decodeIfPresent(IslandCanvas.self, forKey: .lock) ?? CanvasGeometry.defaultLock()
        hoverMusic = try c.decodeIfPresent(IslandCanvas.self, forKey: .hoverMusic) ?? CanvasGeometry.defaultHoverMusic()
    }

    func pageIndex(containing item: Item) -> Int? {
        pages.firstIndex { $0.contains(item) }
    }

    func pruned(customs: [CustomWidget]) -> IslandDesign {
        let ids = Set(customs.map(\.id))
        func alive(_ p: Placement) -> Bool {
            switch p.item {
            case .part(.custom(let id)), .tile(.custom(let id)): return ids.contains(id)
            default: return true
            }
        }
        var copy = self
        copy.resting.placements.removeAll { !alive($0) }
        copy.controls.placements.removeAll { !alive($0) }
        copy.hover.placements.removeAll { !alive($0) }
        copy.unlock.placements.removeAll { !alive($0) }
        copy.lock.placements.removeAll { !alive($0) }
        copy.hoverMusic.placements.removeAll { !alive($0) }
        for i in copy.pages.indices { copy.pages[i].placements.removeAll { !alive($0) } }
        return copy
    }
}

/// The geometry rules every island follows, in one place.
enum CanvasGeometry {
    static let barHeight: CGFloat = 32
    /// What a rounded bottom corner takes from content beside it: an icon or a line of text
    /// sits this far in from the island's side wall, so it's centred in the rounded end
    /// (optically, as on the Dynamic Island) instead of pressing into the curve.
    static let cornerInset: CGFloat = 11
    /// Margins are measured from the island's frame; its flared top corners make the
    /// visible body narrower (6 pt each side closed, 10 pt open), so these include that.
    static let edgePad: CGFloat = 6 + cornerInset
    static let bottomPad: CGFloat = 8
    static let panelPad: CGFloat = 26
    static let panelBottomPad: CGFloat = 12
    static let footerHeight: CGFloat = 30
    static let cameraClearance: CGFloat = 6
    static let itemSpacing: CGFloat = 8

    static func bar(_ notch: CGSize) -> CGFloat { max(notch.height, barHeight) }

    /// How much of the island, from its right end, pulls down into Controls: the notch's right
    /// "ear", as Control Center is on iPhone. Anywhere else, pulling down opens the island.
    static let controlsShare: CGFloat = 0.3

    /// Whether a pull down starting at `x` (in the island's own width, 0 at its left end) is
    /// a pull for Controls.
    static func pullsControls(atX x: CGFloat, islandWidth: CGFloat) -> Bool {
        x >= islandWidth * (1 - controlsShare)
    }

    /// The camera housing, which nothing may cover.
    static func camera(_ notch: CGSize, physical: Bool) -> CGRect? {
        guard physical else { return nil }
        return CGRect(x: -notch.width / 2 - cameraClearance, y: 0,
                      width: notch.width + cameraClearance * 2, height: notch.height + 2)
    }

    /// Pushes an item off the camera by the shortest route: left, right or below.
    static func avoidingCamera(_ p: Placement, notch: CGSize, physical: Bool, customs: [CustomWidget]) -> Placement {
        guard let cam = camera(notch, physical: physical) else { return p }
        let f = p.frame(customs: customs)
        guard f.intersects(cam) else { return p }
        var left = p, right = p, below = p
        left.x = cam.minX - f.width / 2
        right.x = cam.maxX + f.width / 2
        below.y = cam.maxY + f.height / 2 + 2
        return [left, right, below].min { abs($0.x - p.x) + abs($0.y - p.y) < abs($1.x - p.x) + abs($1.y - p.y) }!
    }

    /// Finds the nearest spot where `p` touches neither the camera nor any other item,
    /// searching outward from where it was dropped, so nothing ever overlaps.
    static func settled(_ p: Placement, among others: [Placement], notch: CGSize, customs: [CustomWidget],
                        bounds: CGRect, maxRings: Int = 240) -> Placement {
        // Widgets keep the standard spacing from one another; small parts sit closer.
        let gap: CGFloat = p.isTile ? Magnet.gap - 0.5 : 4
        var blockers = others.filter { $0.id != p.id }.map { $0.frame(customs: customs).insetBy(dx: -gap, dy: -gap) }
        if let cam = camera(notch, physical: true) { blockers.append(cam) }
        let size = p.size(customs: customs)

        func fits(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let f = CGRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
            return bounds.contains(f) && !blockers.contains { $0.intersects(f) }
        }
        if fits(p.x, p.y) { return p }

        // Rings of candidates, nearest first; sideways moves are preferred a little,
        // since rows of icons are what people usually build.
        let step: CGFloat = 2
        for ring in 1...maxRings {
            var best: (CGFloat, CGFloat, CGFloat)?
            let r = CGFloat(ring) * step
            var t = -r
            while t <= r {
                for (dx, dy) in [(t, -r), (t, r), (-r, t), (r, t)] {
                    let cost = abs(dx) + abs(dy) * 1.3
                    if fits(p.x + dx, p.y + dy), best.map({ cost < $0.2 }) ?? true {
                        best = (p.x + dx, p.y + dy, cost)
                    }
                }
                t += step
            }
            if let best {
                var q = p
                q.x = best.0
                q.y = best.1
                return q
            }
        }
        return p
    }

    /// Where each item really sits on a given screen. Notch-less screens have no camera
    /// to work around, so items either side of it close in on the centre. Only items in the
    /// camera's band move: rows below it were never pushed apart by the camera, and moving
    /// them would slide a date or a clock under a centred slider.
    static func resolved(_ placements: [Placement], notch: CGSize, physical: Bool, customs: [CustomWidget]) -> [Placement] {
        placements.map { p in
            var q = avoidingCamera(p, notch: notch, physical: true, customs: customs)
            if !physical {
                let f = q.frame(customs: customs)
                let inCameraBand = f.minY < notch.height + 2
                let shift = notch.width / 2 + cameraClearance - 4
                if inCameraBand {
                    if f.minX >= notch.width / 2 { q.x -= shift } else if f.maxX <= -notch.width / 2 { q.x += shift }
                }
            }
            return q
        }
    }

    /// The island's size around a set of items: symmetric about the camera, at least
    /// as tall as the menu bar, with room for the page dots when open.
    static func size(of placements: [Placement], notch: CGSize, physical: Bool, customs: [CustomWidget], open: Bool) -> CGSize {
        let bar = bar(notch)
        guard !placements.isEmpty else {
            return open ? CGSize(width: 320, height: bar + 90) : (physical ? notch : CGSize(width: 120, height: bar))
        }
        var half: CGFloat = physical ? notch.width / 2 : 0
        var bottom: CGFloat = bar
        for p in placements {
            let f = p.frame(customs: customs)
            half = max(half, abs(f.minX), abs(f.maxX))
            bottom = max(bottom, f.maxY)
        }
        // A single row beside the camera sits inside the flared top corners; anything
        // taller is a panel with rounded bottom corners, and needs real margins or its
        // edges press against the curve.
        let isPanel = bottom > bar + 0.5
        var width = 2 * (half + (isPanel ? panelPad : edgePad))
        var height = isPanel ? bottom + panelBottomPad : bar
        if open {
            width = max(width, 320)
            height += footerHeight
        }
        return CGSize(width: width, height: height)
    }

    // MARK: defaults and migration

    static let defaultNotch = CGSize(width: 180, height: 32)

    /// A row of items starting at `x`, vertically centred on `y`.
    static func row(_ items: [Item], startX: CGFloat, y: CGFloat, customs: [CustomWidget]) -> [Placement] {
        var x = startX
        return items.map { item in
            let w = item.baseSize(customs: customs).width
            defer { x += w + itemSpacing }
            return Placement(item: item, x: x + w / 2, y: y)
        }
    }

    static func rowWidth(_ items: [Item], customs: [CustomWidget]) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return items.map { $0.baseSize(customs: customs).width }.reduce(0, +) + CGFloat(items.count - 1) * itemSpacing
    }

    static func resting(from c: CompactLayout, customs: [CustomWidget]) -> IslandCanvas {
        let gapHalf = defaultNotch.width / 2 + cameraClearance + 4
        let bar = barHeight
        let leading = c.leading.map(Item.part), trailing = c.trailing.map(Item.part), below = c.below.map(Item.part)
        var placements = row(leading, startX: -gapHalf - rowWidth(leading, customs: customs), y: bar / 2, customs: customs)
        placements += row(trailing, startX: gapHalf, y: bar / 2, customs: customs)
        placements += row(below, startX: -rowWidth(below, customs: customs) / 2, y: bar + 15, customs: customs)
        return IslandCanvas(placements: placements)
    }

    static func page(from tiles: [Tile], customs: [CustomWidget]) -> IslandCanvas {
        let items = tiles.map(Item.tile)
        let width = rowWidth(items, customs: customs) + CGFloat(max(items.count - 1, 0)) * 20
        var x = -width / 2
        let placements = items.map { item -> Placement in
            let w = item.baseSize(customs: customs).width
            defer { x += w + itemSpacing + 20 }
            return Placement(item: item, x: x + w / 2, y: barHeight + 6 + 66)
        }
        return IslandCanvas(placements: placements)
    }

    /// The Vitals page: one tall widget, centred under the camera.
    static func vitalsPage() -> IslandCanvas {
        let size = VitalsTile.size
        return IslandCanvas(placements: [Placement(item: .tile(.vitals), x: 0, y: barHeight + 6 + size.height / 2,
                                                   w: size.width, h: size.height)])
    }

    /// Control Center, notch-sized: three sliders stacked under the camera, a row of
    /// round toggles beneath them.
    static func defaultControls() -> IslandCanvas {
        let top = barHeight + 8
        var placements: [Placement] = []
        for (i, part) in [Part.brightnessSlider, .volumeSlider, .keyboardSlider].enumerated() {
            placements.append(Placement(item: .part(part), x: 0, y: top + 13 + CGFloat(i) * 32, scale: 1.2))
        }
        let buttons: [Part] = [.muteButton, .awakeButton, .darkModeButton, .lockButton, .voiceButton, .editButton, .settingsButton]
        let rowY = top + 13 + 3 * 32 + 4
        let spacing: CGFloat = 34
        let start = -spacing * CGFloat(buttons.count - 1) / 2
        for (i, part) in buttons.enumerated() {
            placements.append(Placement(item: .part(part), x: start + CGFloat(i) * spacing, y: rowY, scale: 1.15))
        }
        return IslandCanvas(placements: placements)
    }

    /// The Glance, centred just under the camera.
    static func defaultHover() -> IslandCanvas {
        IslandCanvas(placements: [Placement(item: .part(.glance), x: 0, y: barHeight + 4 + 20)])
    }

    /// Where an item sits beside the camera: `side` -1 is left, 1 right; `slot` counts
    /// outward from the camera, so items line up with the same gap a wing always has.
    static func wing(_ items: [Item], side: CGFloat, notch: CGSize = defaultNotch) -> [Placement] {
        var edge = notch.width / 2 + cameraClearance + 6
        return items.map { item in
            let w = item.baseSize(customs: []).width
            defer { edge += w + itemSpacing + 2 }
            return Placement(item: item, x: side * (edge + w / 2), y: barHeight / 2)
        }
    }

    /// Two wings whose outer edges line up, the way the Dynamic Island's compact view
    /// pins its content to the outside: the shorter wing slides outward, so neither side
    /// ends in an empty strip of island.
    static func balanced(left: [Item], right: [Item]) -> [Placement] {
        var l = wing(left, side: -1), r = wing(right, side: 1)
        let lEdge = l.map { -$0.frame(customs: []).minX }.max() ?? 0
        let rEdge = r.map { $0.frame(customs: []).maxX }.max() ?? 0
        if lEdge < rEdge { for i in l.indices { l[i].x -= rEdge - lEdge } }
        if rEdge < lEdge { for i in r.indices { r[i].x += lEdge - rEdge } }
        return l + r
    }

    /// Unlocking: the lock springs open by the time, the battery opposite.
    static func defaultUnlock() -> IslandCanvas {
        IslandCanvas(placements: balanced(left: [.part(.lockGlyph), .part(.clock)], right: [.part(.date), .part(.battery)]))
    }

    /// Hovering while music plays. Two columns either side of the camera — the artwork
    /// centred over the date, previous · play · next centred over the time — and a
    /// volume slider in the space between them, under the camera.
    static func defaultHoverMusic(notch: CGSize = defaultNotch) -> IslandCanvas {
        let column = notch.width / 2 + cameraClearance + 8 + 39
        let top = barHeight / 2, song = barHeight + 18, third = barHeight + 48
        let step: CGFloat = 27
        return IslandCanvas(placements: [
            Placement(item: .part(.artwork), x: -column, y: top, scale: 1.2),
            Placement(item: .part(.previous), x: column - step, y: top),
            Placement(item: .part(.playPause), x: column, y: top, scale: 1.15),
            Placement(item: .part(.next), x: column + step, y: top),
            Placement(item: .part(.trackInfo), x: 0, y: song),
            Placement(item: .part(.date), x: -column, y: third),
            Placement(item: .part(.volumeSlider), x: 0, y: third, scale: 0.8),
            Placement(item: .part(.clock), x: column, y: third),
        ])
    }

    /// Locking: the lock snaps shut opposite the time.
    static func defaultLock() -> IslandCanvas {
        IslandCanvas(placements: balanced(left: [.part(.lockGlyph)], right: [.part(.clock)]))
    }

    static func design(compact: CompactLayout, layout: IslandLayout, customs: [CustomWidget]) -> IslandDesign {
        IslandDesign(resting: resting(from: compact, customs: customs),
                     pages: layout.pages.map { page(from: $0.tiles, customs: customs) })
    }
}

// MARK: - Magnetic layout

/// Snaps what's being moved or resized to its neighbours, the way Keynote's smart guides
/// do: shared edges and centres line up, the gap between widgets settles at one
/// standard spacing, and sizes match a neighbour's when they come close — so a layout
/// built by hand still reads as designed. Coordinates are the canvas's: x from the
/// centre line, y from the top.
enum Magnet {
    /// The spacing widgets settle at, side by side or stacked.
    static let gap: CGFloat = 12
    /// How close something must come before it's pulled in.
    static let reach: CGFloat = 8

    struct Guides: Equatable {
        var x: [CGFloat] = []   // vertical lines, at these x
        var y: [CGFloat] = []   // horizontal lines, at these y
        static let none = Guides()
    }

    /// Pulls a moved item onto the nearest alignment, independently per axis.
    static func move(_ p: Placement, among others: [Placement], customs: [CustomWidget], bar: CGFloat) -> (Placement, Guides) {
        let f = p.frame(customs: customs)
        let frames = others.filter { $0.id != p.id }.map { $0.frame(customs: customs) }
        var q = p
        var guides = Guides()

        // x: (our edge's position, the target, where to draw the line)
        var xs: [(CGFloat, CGFloat, CGFloat)] = [(f.midX, 0, 0)]
        for o in frames {
            xs += [(f.minX, o.minX, o.minX), (f.maxX, o.maxX, o.maxX), (f.midX, o.midX, o.midX),
                   (f.minX, o.maxX + gap, o.maxX), (f.maxX, o.minX - gap, o.minX)]
        }
        if let best = xs.min(by: { abs($0.1 - $0.0) < abs($1.1 - $1.0) }), abs(best.1 - best.0) <= reach {
            q.x += best.1 - best.0
            guides.x = [best.2]
        }

        var ys: [(CGFloat, CGFloat, CGFloat)] = [(f.midY, bar / 2, bar / 2), (f.minY, bar + 6, bar + 6)]
        for o in frames {
            ys += [(f.minY, o.minY, o.minY), (f.maxY, o.maxY, o.maxY), (f.midY, o.midY, o.midY),
                   (f.minY, o.maxY + gap, o.maxY), (f.maxY, o.minY - gap, o.minY)]
        }
        if let best = ys.min(by: { abs($0.1 - $0.0) < abs($1.1 - $1.0) }), abs(best.1 - best.0) <= reach {
            q.y += best.1 - best.0
            guides.y = [best.2]
        }
        return (q, guides)
    }

    /// Snaps a widget being resized from its bottom-right corner (top-left stays put):
    /// its right and bottom edges line up with neighbours, and its width and height
    /// match a neighbour's when close, so sizes look related. Otherwise sizes land on
    /// a 4 pt grid.
    static func resize(left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat,
                       id: UUID, among others: [Placement], customs: [CustomWidget]) -> (CGSize, Guides) {
        let frames = others.filter { $0.id != id }.map { $0.frame(customs: customs) }
        var w = (width / 4).rounded() * 4, h = (height / 4).rounded() * 4
        var guides = Guides()
        let right = left + width, bottom = top + height

        var xs: [(CGFloat, CGFloat)] = []   // (new width, line x)
        var ys: [(CGFloat, CGFloat)] = []
        for o in frames {
            xs += [(o.maxX - left, o.maxX), (o.minX - gap - left, o.minX), (o.width, left + o.width)]
            ys += [(o.maxY - top, o.maxY), (o.minY - gap - top, o.minY), (o.height, top + o.height)]
        }
        if let best = xs.min(by: { abs($0.0 - width) < abs($1.0 - width) }), abs(best.0 - width) <= reach, best.0 > 40 {
            w = best.0; guides.x = [best.1]
        }
        if let best = ys.min(by: { abs($0.0 - height) < abs($1.0 - height) }), abs(best.0 - height) <= reach, best.0 > 40 {
            h = best.0; guides.y = [best.1]
        }
        _ = (right, bottom)
        return (CGSize(width: w, height: h), guides)
    }

    /// Lays the widgets on a canvas out neatly: kept in their reading order (rows top
    /// to bottom, left to right), packed into centred rows with even gaps, rows
    /// top-aligned under the camera. Small parts on the menu bar row are left alone.
    static func tidy(_ canvas: IslandCanvas, customs: [CustomWidget], maxWidth: CGFloat, bar: CGFloat) -> IslandCanvas {
        var out = canvas
        let movable = canvas.placements.enumerated().filter { $0.element.frame(customs: customs).minY >= bar - 1 || $0.element.isTile }
        guard !movable.isEmpty else { return canvas }
        // Reading order: group into rows by vertical overlap, then left to right.
        let ordered = movable.sorted { a, b in
            let fa = a.element.frame(customs: customs), fb = b.element.frame(customs: customs)
            if abs(fa.minY - fb.minY) > min(fa.height, fb.height) / 2 { return fa.minY < fb.minY }
            return fa.minX < fb.minX
        }
        var rows: [[(Int, CGSize)]] = [[]]
        var rowWidth: CGFloat = 0
        for (index, p) in ordered {
            let s = p.size(customs: customs)
            if !rows[rows.count - 1].isEmpty, rowWidth + gap + s.width > maxWidth {
                rows.append([]); rowWidth = 0
            }
            rowWidth += (rows[rows.count - 1].isEmpty ? 0 : gap) + s.width
            rows[rows.count - 1].append((index, s))
        }
        var top = bar + 6
        for row in rows where !row.isEmpty {
            let width = row.map(\.1.width).reduce(0, +) + gap * CGFloat(row.count - 1)
            let height = row.map(\.1.height).max() ?? 0
            var x = -width / 2
            for (index, s) in row {
                out.placements[index].x = x + s.width / 2
                out.placements[index].y = top + s.height / 2
                x += s.width + gap
            }
            top += height + gap
        }
        return out
    }
}
