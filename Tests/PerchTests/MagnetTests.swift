import CoreGraphics
import Foundation
import Testing
@testable import Perch

@Suite("Magnet snapping and tidy")
struct MagnetTests {
    let bar = CanvasGeometry.barHeight

    @Test func movingNearAnEdgeSnapsOntoIt() {
        let anchor = widget(x: -100, y: 120)                 // left edge at -160
        let moving = widget(x: -95, y: 300)                  // left edge at -155: 5 pt off
        let (q, guides) = Magnet.move(moving, among: [anchor], customs: [], bar: bar)
        #expect(q.frame(customs: []).minX == -160)
        #expect(guides.x == [-160])
    }

    @Test func movingFarAwayDoesNotSnap() {
        let anchor = widget(x: -100, y: 120)
        let moving = widget(x: 137, y: 333)                  // nowhere near any line
        let (q, guides) = Magnet.move(moving, among: [anchor], customs: [], bar: bar)
        #expect(q == moving)
        #expect(guides == .none)
    }

    @Test func movingBesideANeighbourSettlesAtTheStandardGap() {
        let anchor = widget(x: -100, y: 120)                 // right edge at -40
        let moving = widget(x: 25, y: 120)                   // left edge at -35: 5 pt off the edge
        let (q, guides) = Magnet.move(moving, among: [anchor], customs: [], bar: bar)
        #expect(q.frame(customs: []).minX - anchor.frame(customs: []).maxX == Magnet.gap)
        #expect(guides.x == [anchor.frame(customs: []).maxX])
    }

    @Test func movingNearTheCentreLineCentresIt() {
        let (q, guides) = Magnet.move(widget(x: 4, y: 300), among: [], customs: [], bar: bar)
        #expect(q.x == 0)
        #expect(guides.x == [0])
    }

    @Test func resizeLandsOnTheFourPointGrid() {
        let (s, _) = Magnet.resize(left: 0, top: 0, width: 141, height: 99, id: UUID(), among: [], customs: [])
        #expect(s == CGSize(width: 140, height: 100))
    }

    @Test func resizeMatchesANeighboursWidthWhenClose() {
        let other = widget(x: 500, y: 500, w: 160, h: 90)
        let (s, guides) = Magnet.resize(left: 0, top: 0, width: 157, height: 120, id: UUID(), among: [other], customs: [])
        #expect(s.width == 160)
        #expect(!guides.x.isEmpty)
    }

    @Test func tidyPacksWidgetsWithEvenGapsAndNoOverlaps() {
        let canvas = IslandCanvas(placements: [
            widget(.clock, x: -200, y: 130), widget(.calendar, x: 15, y: 150), widget(.battery, x: 180, y: 140),
        ])
        let t = Magnet.tidy(canvas, customs: [], maxWidth: 600, bar: bar)
        #expect(noOverlaps(t.placements))
        let frames = t.placements.map { $0.frame(customs: []) }.sorted { $0.minX < $1.minX }
        for (a, b) in zip(frames, frames.dropFirst()) { #expect(b.minX - a.maxX == Magnet.gap) }
        #expect(frames.allSatisfy { $0.minY == bar + 6 })            // one row, top-aligned under the bar
        #expect(abs(frames.first!.minX + frames.last!.maxX) < 0.01)  // centred
    }

    @Test func tidyKeepsReadingOrder() {
        let canvas = IslandCanvas(placements: [
            widget(.battery, x: 200, y: 130), widget(.clock, x: -200, y: 130), widget(.calendar, x: 0, y: 130),
        ])
        let t = Magnet.tidy(canvas, customs: [], maxWidth: 600, bar: bar)
        let order = t.placements.sorted { $0.x < $1.x }.map(\.item)
        #expect(order == [.tile(.clock), .tile(.calendar), .tile(.battery)])
    }

    @Test func tidyWrapsIntoRowsWhenTooWide() {
        let canvas = IslandCanvas(placements: (0..<4).map { widget(x: CGFloat($0) * 130, y: 130) })
        let t = Magnet.tidy(canvas, customs: [], maxWidth: 260, bar: bar)   // room for two per row
        #expect(noOverlaps(t.placements))
        let rows = Set(t.placements.map { $0.frame(customs: []).minY })
        #expect(rows.count == 2)
        #expect(t.placements.allSatisfy { abs($0.frame(customs: []).minX) <= 130 && abs($0.frame(customs: []).maxX) <= 130 })
    }

    @Test func tidyLeavesSmallPartsOnTheMenuBarAlone() {
        let part = Placement(item: .part(.battery), x: 140, y: 12)
        let canvas = IslandCanvas(placements: [part, widget(x: 80, y: 200)])
        let t = Magnet.tidy(canvas, customs: [], maxWidth: 600, bar: bar)
        #expect(t.placements[0] == part)
    }
}
