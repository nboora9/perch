import CoreGraphics
import Foundation
import Testing
@testable import Perch

@Suite("Layout model")
struct LayoutModelTests {
    @Test(arguments: Tile.builtIns)
    func tileTokensRoundTrip(_ tile: Tile) {
        #expect(Item(token: Item.tile(tile).token) == .tile(tile))
    }

    @Test func customTileTokenRoundTrips() {
        let t = Tile.custom(UUID())
        #expect(Item(token: Item.tile(t).token) == .tile(t))
    }

    @Test func partTokensRoundTrip() {
        for plugin in PartPlugin.all {
            #expect(Item(token: Item.part(plugin.part).token) == .part(plugin.part), "\(plugin.key)")
        }
    }

    @Test func unknownTokenIsRejected() {
        #expect(Item(token: "tile:not-a-widget") == nil)
        #expect(Item(token: "") == nil)
    }

    @Test func designSurvivesAnEncodeDecodeRoundTrip() throws {
        var design = IslandDesign(resting: IslandCanvas(placements: [Placement(item: .part(.artwork), x: -112, y: 16)]),
                                  pages: [IslandCanvas(placements: [widget(.media, x: 0, y: 112, w: 300, h: 132)])])
        design.pages[0].placements[0].scale = 0.81
        let back = try JSONDecoder().decode(IslandDesign.self, from: JSONEncoder().encode(design))
        #expect(back == design)
    }

    /// Data safety: a design saved by an older Perch (before Controls, Glance, lock and unlock
    /// existed) must still load, with defaults filled in, never be thrown away.
    @Test func olderSavedDesignStillLoads() throws {
        let old = IslandDesign(resting: IslandCanvas(), pages: [IslandCanvas(placements: [widget(x: 0, y: 120)])])
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        for key in ["controls", "hover", "unlock", "lock", "hoverMusic"] { json.removeValue(forKey: key) }
        let decoded = try JSONDecoder().decode(IslandDesign.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.pages == old.pages)
        #expect(!decoded.controls.placements.isEmpty)
    }

    @Test(arguments: [
        (CGSize(width: 150, height: 132), TileFit.small),    // narrow
        (CGSize(width: 300, height: 80), .small),            // short
        (CGSize(width: 300, height: 132), .medium),
        (CGSize(width: 300, height: 176), .large),
        (CGSize(width: 200, height: 96), .medium),           // exactly on both thresholds
    ])
    func tileFitPicksALayoutForTheSize(_ size: CGSize, _ fit: TileFit) {
        #expect(TileFit(size) == fit)
    }
}

@Suite("Settings search")
struct SettingsSearchTests {
    @Test func findsASettingByName() {
        #expect(SettingsView.search("login").contains { $0.pane == .general })
    }

    @Test func everyWordMustMatch() {
        #expect(SettingsView.search("volume hud").allSatisfy { ($0.label + $0.pane.title).lowercased().contains("volume") })
        #expect(SettingsView.search("zzz nothing").isEmpty)
    }

    @Test func everyPaneIsSearchable() {
        for pane in SettingsView.Pane.allCases {
            #expect(SettingsView.searchIndex.contains { $0.pane == pane }, "\(pane)")
        }
    }
}
