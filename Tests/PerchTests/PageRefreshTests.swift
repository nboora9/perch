import Testing
import Foundation
@testable import Perch

@Suite("Page refresh: Your Mac, Today, Media and Shelf")
struct PageRefreshTests {
    private func page(_ items: [Item]) -> IslandCanvas {
        IslandCanvas(placements: items.enumerated().map { Placement(item: $0.element, x: CGFloat($0.offset) * 100, y: 100) })
    }

    // MARK: the one-time update

    @Test func systemAndNetworkBecomeYourMac() {
        let out = CanvasGeometry.refreshedPages([page([.tile(.system), .tile(.network)])])
        #expect(out.count == 1)
        #expect(out[0].placements.map(\.item) == [.tile(.mac)])
        #expect(out[0].placements[0].w == MacTile.size.width)
    }

    @Test func clockAndBatteryHealthWithButtonsBecomeToday() {
        let old = page([.tile(.clock), .tile(.batteryHealth), .part(.timerButton), .part(.awakeButton), .part(.lockButton)])
        let out = CanvasGeometry.refreshedPages([old])
        #expect(out[0].placements.map(\.item) == [.tile(.today)])
    }

    @Test func pagesArrangedAnyOtherWayAreLeftAlone() {
        let pages = [
            page([.tile(.media)]),
            page([.tile(.system)]),                                         // one of the two only
            page([.tile(.system), .tile(.network), .part(.volumeSlider)]),  // something else added
            page([.tile(.clock), .tile(.batteryHealth), .part(.muteButton)]),
            page([.tile(.clock), .tile(.calendar)]),
        ]
        #expect(CanvasGeometry.refreshedPages(pages) == pages)
    }

    @Test func newPagesSaveAndLoadByName() {
        for t in [Tile.mac, .today] {
            #expect(Tile(token: t.token) == t)
            #expect(Item(token: Item.tile(t).token) == .tile(t))
            #expect(Item.tile(t).baseSize(customs: []) == t.fixedSize)
        }
        #expect(Tile.builtIns.contains(.mac) && Tile.builtIns.contains(.today))
    }

    // MARK: wording

    @Test func agoAndUntilReadNaturally() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(PageFormat.ago(now.addingTimeInterval(-20), now: now) == "just now")
        #expect(PageFormat.ago(now.addingTimeInterval(-12 * 60), now: now) == "12 min ago")
        #expect(PageFormat.ago(now.addingTimeInterval(-3 * 3600), now: now) == "3 h ago")
        #expect(PageFormat.until(now.addingTimeInterval(25 * 60), now: now) == "in 25 min")
        #expect(PageFormat.until(now.addingTimeInterval(8 * 3600 + 5 * 60), now: now) == "in 8 h")
        #expect(PageFormat.until(now.addingTimeInterval(90 * 60), now: now) == "in 1 h 30 min")
        #expect(PageFormat.until(now.addingTimeInterval(30), now: now) == "now")
        #expect(PageFormat.uptime(158_400) == "1 day 20 h")
    }

    // MARK: Shelf suggestions

    @Test func onlyAPlainWebAddressCountsAsALink() {
        #expect(RecentFiles.webLink(" https://figma.com/file/Q4-launch \n")?.host == "figma.com")
        #expect(RecentFiles.webLink("http://example.com") != nil)
        #expect(RecentFiles.webLink("see https://example.com") == nil)
        #expect(RecentFiles.webLink("file:///Users/me/a.txt") == nil)
        #expect(RecentFiles.webLink("hunter2") == nil)
    }
}
