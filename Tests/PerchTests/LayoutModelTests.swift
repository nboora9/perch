import AppKit
import CoreGraphics
import SwiftUI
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

@Suite("Swipe direction")
struct SwipeDirectionTests {
    /// Settings › Gestures › Next page flips the default page swipes, and only those.
    @Test func nextPageFollowsTheSetting() {
        let prefs = Preferences.shared
        let saved = (prefs.swipeRightForNext, prefs.gestureMap)
        defer { prefs.swipeRightForNext = saved.0; prefs.gestureMap = saved.1 }
        prefs.gestureMap = [:]
        prefs.swipeRightForNext = true
        #expect(prefs.action(for: .swipeRight) == .nextPage)
        #expect(prefs.action(for: .swipeLeft) == .previousPage)
        prefs.swipeRightForNext = false
        #expect(prefs.action(for: .swipeRight) == .previousPage)
        #expect(prefs.action(for: .swipeLeft) == .nextPage)
        #expect(prefs.action(for: .swipeDown) == GestureKind.swipeDown.defaultAction)
        // A gesture you mapped yourself is never flipped.
        prefs.gestureMap = [GestureKind.swipeLeft.rawValue: PerchAction.playPause.rawValue]
        #expect(prefs.action(for: .swipeLeft) == .playPause)
    }
}

@Suite("Skins")
struct SkinTests {
    @Test func idsAreUniqueAndFindable() {
        #expect(Set(Skin.all.map(\.id)).count == Skin.all.count)
        #expect(Skin.all.allSatisfy { Skin.find($0.id) == $0 })
        #expect(Skin.find("") == nil)
    }

    @Test func everyCollectionHasSkins() {
        for c in Skin.Collection.allCases { #expect(Skin.all.contains { $0.collection == c }) }
    }

    /// Tripwire: skins are inspired by, never named after, other people's franchises (their
    /// names, houses and heroes are trademarks). Shipping one needs a licence first.
    @Test func noFranchiseNames() {
        let banned = ["spider", "bat", "super", "marvel", "avenger", "potter", "hogwarts", "gryffindor", "slytherin",
                      "ravenclaw", "hufflepuff", "thrones", "stark", "lannister", "targaryen", "baratheon", "greyjoy",
                      "tyrell", "martell", "tully", "arryn", "winterfell", "thor", "iron man", "wakanda",
                      "infinity", "thanos", "naruto", "konoha", "demon slayer", "tanjiro", "saiyan", "goku", "dragon ball",
                      "evangelion", "gundam", "bts", "army", "bangtan"]
        for skin in Skin.all {
            let name = skin.name.lowercased()
            #expect(!banned.contains { name.contains($0) }, "\(skin.name)")
        }
    }

    /// The official Perch skin is the default and keeps the app's own widget colours and icon.
    @Test func perchIsTheOfficialDefault() {
        let perch = Skin.find(Skin.defaultID)
        #expect(perch?.collection == .perch)
        #expect(perch?.emblem == .perchMark)
        #expect(perch?.fontDesign == .rounded)
    }

    /// Every themed world answers at least opening or news with a moment of its own, and
    /// volume and brightness never get one (they change constantly).
    @Test func everySkinHasAMoment() {
        for skin in Skin.all {
            #expect(skin.effect(for: .open) != nil || skin.effect(for: .alert) != nil, "\(skin.name)")
            #expect((skin.effect(for: .open)?.duration ?? 0) <= 1.2, "\(skin.name)")
            if let close = skin.effect(for: .close), let open = skin.effect(for: .open) {
                #expect(close.duration <= open.duration, "exit should be quicker than entry: \(skin.name)")
            }
        }
    }
}

/// UI UX Pro Max `color-accessible-pairs`: text on every skin keeps 4.5:1, in both appearances.
@Suite("Skin contrast")
struct SkinContrastTests {
    func luminance(_ c: Color) -> Double {
        let n = NSColor(c).usingColorSpace(.sRGB)!
        func ch(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * ch(n.redComponent) + 0.7152 * ch(n.greenComponent) + 0.0722 * ch(n.blueComponent)
    }
    func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    @Test(arguments: Skin.all.map(\.id))
    func whiteTextOnDarkBody(_ id: String) {
        let skin = Skin.find(id)!
        for tone in [skin.top, skin.deep] { #expect(ratio(1, luminance(tone)) >= 4.5, "\(id)") }
    }

    @Test(arguments: Skin.all.map(\.id))
    func blackTextOnLightBody(_ id: String) {
        let skin = Skin.find(id)!
        for tone in [skin.deep.mixed(with: .white, 0.9), skin.deep.mixed(with: .white, 0.8)] { #expect(ratio(0, luminance(tone)) >= 4.5, "\(id)") }
    }
}

/// Widget figures in each skin's palette: bright on the dark body, deep on the pale one.
@Suite("Skin palette contrast")
struct SkinPaletteContrastTests {
    let base = SkinContrastTests()

    @Test(arguments: Skin.all.map(\.id))
    func paletteReadsOnBothBodies(_ id: String) {
        let skin = Skin.find(id)!
        for colour in skin.palette {
            #expect(base.ratio(base.luminance(colour), base.luminance(skin.deep)) >= 4.5, "\(id) dark")
            let deepVersion = colour.mixed(with: .black, 0.7)
            #expect(base.ratio(base.luminance(deepVersion), base.luminance(skin.deep.mixed(with: .white, 0.9))) >= 4.5, "\(id) light")
        }
    }
}

@Suite("Empty pages stay last")
struct EmptyPageLastTests {
    private func page(_ t: Tile) -> IslandCanvas { CanvasGeometry.fullPage(t) }

    @Test func aNewPageGoesInFrontOfTheEmptyOne() {
        var d = IslandDesign(resting: IslandCanvas(), pages: [page(.today), IslandCanvas()])
        let i = d.addPage(page(.vitals))
        #expect(i == 1)
        #expect(d.pages.map { $0.placements.isEmpty } == [false, false, true])
        var full = IslandDesign(resting: IslandCanvas(), pages: [page(.today)])
        #expect(full.addPage(page(.mac)) == 1)
    }

    @Test func reorderingKeepsEmptyPagesLast() {
        let e = IslandCanvas(), a = page(.today), b = page(.mac)
        #expect(IslandDesign.emptyLast([a, e, b]).map(\.id) == [a.id, b.id, e.id])
    }

    @Test func packsBuildTheirIslands() {
        let std = Onboarding.Preset.standard.design(customs: [])
        #expect(std.pages.count == 7)
        #expect(std.pages[3].placements.first?.item == .tile(.rings))
        #expect(std.pages[3].placements.first?.w == ScreenTimePage.size.width)
        #expect(std.resting.placements.map { "\($0.item)@\($0.x)" } == CanvasGeometry.defaultResting().placements.map { "\($0.item)@\($0.x)" })
        let own = Onboarding.Preset.scratch.design(customs: [])
        #expect(own.resting.placements.isEmpty && own.hover.placements.isEmpty)
        #expect(own.pages.count == 1 && own.pages[0].placements.isEmpty)
        #expect(Onboarding.Preset.builder.pages.first == .agents)
        for p in Onboarding.Preset.allCases { #expect(!p.detail.isEmpty) }
    }
}
