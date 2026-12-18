import Testing
import Foundation
@testable import Perch

@Suite("Features and page arrangements")
struct FeaturesTests {
    private func tile(_ t: Tile, x: CGFloat = 0, y: CGFloat = 104) -> Placement { Placement(item: .tile(t), x: x, y: y) }

    @Test func fullPageTilesBelongToTheirFeature() {
        #expect(Feature.owning(.tile(.vitals)) == .vitals)
        #expect(Feature.owning(.tile(.mac)) == .mac)
        #expect(Feature.owning(.tile(.today)) == .today)
        #expect(Feature.owning(.tile(.calendar)) == nil)
        #expect(Feature.owning(.part(.clock)) == nil)
    }

    @Test func comingSoonFeaturesCanNeverBeOn() {
        let prefs = Preferences.shared
        #expect(!prefs.isOn(.markets) && !prefs.isImportant(.markets))
        #expect(!Feature.agents.comingSoon && Feature.defaultImportant.contains(.agents))
    }

    @Test func onlyAlertingFeaturesCanBeImportant() {
        #expect(Feature.allCases.filter(\.canAlert).allSatisfy { !$0.alertExample.isEmpty })
        #expect(!Feature.mac.canAlert && !Feature.today.canAlert)
    }

    @Test func hiddenPagesAndSwitchedOffFeaturesLeaveTheIsland() {
        let prefs = Preferences.shared
        let saved = (prefs.design, prefs.featuresOff)
        defer { prefs.design = saved.0; prefs.featuresOff = saved.1 }

        var hidden = CanvasGeometry.fullPage(.today); hidden.hidden = true
        let mixed = IslandCanvas(placements: [tile(.vitals, x: -150), tile(.battery, x: 200)])
        prefs.design.pages = [IslandCanvas(placements: [tile(.media)]), hidden, CanvasGeometry.fullPage(.mac), mixed]
        prefs.featuresOff = []
        #expect(prefs.shownPages.count == 3)

        prefs.featuresOff = [Feature.mac.rawValue, Feature.vitals.rawValue]
        // Your Mac's page goes; the mixed page stays for its Battery, without Vitals on it.
        #expect(prefs.shownPages.count == 2)
        #expect(!prefs.isAvailable(.tile(.vitals)) && prefs.isAvailable(.tile(.battery)))
        #expect(prefs.shownPageIndex(containing: .tile(.battery)) == 1)
    }

    @Test func arrangementsLayOutWithoutOverlapAndCentred() {
        let page = IslandCanvas(placements: [tile(.vitals, x: -300, y: 150), tile(.battery, x: 260, y: 100), tile(.clock, x: 0, y: 260)])
        for a in PageArrangement.allCases {
            guard let laid = a.arranged(page, customs: [], bar: 32) else { continue }
            let frames = laid.placements.map { $0.frame(customs: []) }
            for i in frames.indices { for j in frames.indices where j > i {
                #expect(!frames[i].insetBy(dx: 1, dy: 1).intersects(frames[j]), "\(a): \(i) overlaps \(j)")
            } }
            let minX = frames.map(\.minX).min()!, maxX = frames.map(\.maxX).max()!
            #expect(abs(minX + maxX) < 1, "\(a) is centred")
            #expect(abs(frames.map(\.minY).min()! - 38) < 1, "\(a) starts under the bar")
        }
    }

    @Test func mainSideLeadsWithTheBiggestWidget() throws {
        let page = IslandCanvas(placements: [tile(.battery, x: -200), tile(.vitals, x: 200), tile(.clock, x: 0, y: 300)])
        let laid = try #require(PageArrangement.mainSide.arranged(page, customs: [], bar: 32))
        let vitals = laid.placements[1].frame(customs: []), battery = laid.placements[0].frame(customs: [])
        #expect(vitals.minX < battery.minX)
    }

    @Test func onlyArrangementsThatFitAreOffered() {
        let page = IslandCanvas(placements: [tile(.vitals), tile(.battery, y: 400)])
        let options = PageArrangement.options(for: page, customs: [], bar: 32, maxWidth: 860, maxBottom: 270)
        // A full page and a widget can't stack in the island's height, but sit side by side.
        #expect(!options.contains { $0.0 == .column })
        #expect(options.first?.0 == .row || options.first?.0 == .mainSide)
        #expect(PageArrangement.options(for: IslandCanvas(placements: [tile(.today, x: 80)]), customs: [], bar: 32,
                                        maxWidth: 860, maxBottom: 270).map(\.0) == [.centred])
    }

    @Test func oldPagesDecodeAsShown() throws {
        let json = #"{"id":"6BEC4BCF-437B-44A1-9354-A4744BB9B06B","placements":[]}"#
        let page = try JSONDecoder().decode(IslandCanvas.self, from: Data(json.utf8))
        #expect(page.hidden == nil && Preferences.shared.isShown(page))
    }

    @Test func everyStyleHasPagesAndEachPageFitsTheIsland() {
        for preset in Onboarding.Preset.allCases where preset != .scratch {
            #expect(!preset.pages.isEmpty, "\(preset)")
            #expect(Set(preset.pages).count == preset.pages.count, "\(preset) repeats a page")
        }
        for page in Onboarding.PageChoice.allCases {
            let frames = page.canvas(customs: []).placements.map { $0.frame(customs: []) }
            #expect(!frames.isEmpty)
            #expect(frames.allSatisfy { $0.minY >= CanvasGeometry.barHeight }, "\(page) sits under the camera row")
        }
        #expect(Onboarding.Preset.standard.pages == [.media, .shelf, .today, .screenTime, .mac, .vitals, .agents])
    }

    @Test func hoverAndLockDefaultsSitBesideTheCamera() {
        let notch = CanvasGeometry.defaultNotch
        for canvas in [CanvasGeometry.defaultHover(), CanvasGeometry.defaultLock()] {
            for p in canvas.placements {
                let f = p.frame(customs: [])
                #expect(f.maxX <= -notch.width / 2 || f.minX >= notch.width / 2, "\(p.item) is clear of the camera")
            }
        }
        #expect(!CanvasGeometry.defaultHover().contains(.part(.glance)))
        #expect(CanvasGeometry.defaultLock().contains(.part(.battery)))
    }
}

@Suite("Controls modules")
struct ControlsModulesTests {
    @Test func theContextFollowsWhatYoureDoing() {
        #expect(ControlContext.decide(call: true, onBattery: true, percent: 5, playing: true) == .call)
        #expect(ControlContext.decide(call: false, onBattery: true, percent: 20, playing: true) == .lowBattery)
        #expect(ControlContext.decide(call: false, onBattery: false, percent: 10, playing: true) == .music)
        #expect(ControlContext.decide(call: false, onBattery: true, percent: 21, playing: false) == .normal)
    }

    @Test func newControlsAreThePanelAndTheClassicOnesRemain() {
        #expect(CanvasGeometry.defaultControls().contains(.tile(.controls)))
        #expect(!CanvasGeometry.classicControls().contains(.tile(.controls)))
        #expect(Tile(token: Tile.controls.token) == .controls)
    }
}

@Suite("Resting default")
struct RestingDefaultTests {
    @Test func newUsersRestSlim() {
        let items = CanvasGeometry.defaultResting().placements.map(\.item)
        #expect(items == [.part(.artwork), .part(.playPause)])
        let p = CanvasGeometry.defaultResting().placements
        #expect(p[0].x < 0 && p[1].x > 0)
    }
}
