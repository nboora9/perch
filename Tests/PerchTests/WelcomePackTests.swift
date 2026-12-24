import CoreGraphics
import Foundation
import Testing
@testable import Perch

/// W-5 Starter packs. Pure functions over hand-built `PackState` only: no Preferences,
/// no UserDefaults, no live apply/undo.
@Suite("Welcome packs")
struct WelcomePackTests {
    typealias Preset = Onboarding.Preset
    typealias Page = Onboarding.PageChoice

    // MARK: helpers

    private func arrangement(_ c: IslandCanvas) -> [String] {
        c.placements.map { "\($0.item.token)|\($0.x)|\($0.y)|\($0.scale)|\($0.w ?? -1)|\($0.h ?? -1)" }
    }

    private func state(_ design: IslandDesign, features: [String] = []) -> PackState {
        PackState(design: design, screenTimeStyle: "rings", agentsWing: .trail, featuresOff: features)
    }

    private func standard() -> IslandDesign { Preset.standard.design(customs: []) }

    private func custom(_ name: String = "Note") -> CustomWidget {
        CustomWidget(name: name, kind: .note, symbol: "note.text")
    }

    /// Index of the first canvas that shows this page.
    private func index(of page: Page, in d: IslandDesign) -> Int? {
        d.pages.firstIndex { c in
            switch page {
            case .screenTime: return c.contains(.tile(.rings)) && !c.contains(.tile(.smartStack))
            case .smartStack: return c.contains(.tile(.smartStack))
            case .media: return c.contains(.tile(.media))
            case .shelf: return c.contains(.tile(.shelf))
            case .today: return c.contains(.tile(.today))
            case .calendar: return c.contains(.tile(.calendar))
            case .mac: return c.contains(.tile(.mac))
            case .vitals: return c.contains(.tile(.vitals))
            case .agents: return c.contains(.tile(.agents))
            }
        }
    }

    // MARK: AC-1

    @Test func test_AC1_everyPackHasFourToSevenDistinctKnownPages() {
        #expect(Preset.allCases == [.standard, .music, .builder, .focus, .minimal, .scratch])
        #expect(Page.allCases.count == 9)
        for p in Preset.allCases where p != .scratch {
            #expect((4...7).contains(p.pages.count), "\(p.title)")
            #expect(Set(p.pages).count == p.pages.count, "\(p.title)")
            #expect(p.pages.allSatisfy { Page.allCases.contains($0) })
        }
    }

    // MARK: AC-2

    @Test func test_AC2_focusHasFivePagesInOrderWithDetailedScreenTime() {
        #expect(Preset.focus.pages == [.today, .calendar, .screenTime, .smartStack, .media])
        #expect(Preset.focus.pages.count == 5)
        let r = WelcomePacks.applied(.focus, pages: Preset.focus.pages, mode: .replace,
                                     to: state(standard()), customs: [])
        #expect(r.state.design.pages.count == 5)
        let order = Preset.focus.pages.map { index(of: $0, in: r.state.design) }
        #expect(order == [0, 1, 2, 3, 4])
        #expect(r.state.screenTimeStyle == ScreenTimeStyle.detailed.rawValue)
    }

    // MARK: AC-3

    @Test func test_AC3_standardMusicDeveloperMatchInventory() {
        #expect(Preset.standard.pages == [.media, .shelf, .today, .screenTime, .mac, .vitals, .agents])
        #expect(Preset.music.pages == [.media, .shelf, .today, .screenTime, .calendar])
        #expect(Preset.builder.pages == [.agents, .vitals, .mac, .today, .shelf, .media])
        #expect(Preset.standard.screenTimeStyle == .summary)
        #expect(Preset.music.screenTimeStyle == .rings)
        #expect(Preset.builder.screenTimeStyle == .summary)
        #expect(Preset.standard.agentsWing == .bird)
        #expect(Preset.music.agentsWing == .bird)
        #expect(Preset.builder.agentsWing == .words)
        #expect(Preset.music.title == "Music")
        #expect(Preset.music.rawValue == "music")
        let old = CanvasGeometry.resting(from: CompactLayout(leading: [.artwork, .title],
                                                             trailing: [.previous, .playPause, .next], below: []),
                                         customs: [])
        #expect(arrangement(Preset.music.design(customs: []).resting) == arrangement(old))
        for p in [Preset.standard, .music, .builder] {
            let d = p.design(customs: [])
            #expect(d.pages.count == p.pages.count, "\(p.title)")
            #expect(p.pages.compactMap { index(of: $0, in: d) } == Array(0..<p.pages.count), "\(p.title)")
        }
    }

    // MARK: AC-4

    @Test func test_AC4_yourOwnIsOneEmptyPageWithEmptyRestingAndHover() {
        let d = Preset.scratch.design(customs: [])
        #expect(Preset.scratch.pages.isEmpty)
        #expect(d.pages.count == 1 && d.pages[0].placements.isEmpty)
        #expect(d.resting.placements.isEmpty)
        #expect(d.hover.placements.isEmpty)
    }

    // MARK: AC-5 (REQ-8: each description names every page)

    @Test func test_AC5_descriptionsNameEveryPage() {
        let words: [Page: [String]] = [
            .media: ["music", "song"], .shelf: ["shelf"], .today: ["today", "your day"],
            .screenTime: ["screen time"], .smartStack: ["smart stack"], .calendar: ["calendar"],
            .mac: ["your mac"], .vitals: ["vitals"], .agents: ["agents"],
        ]
        for p in Preset.allCases where p != .scratch {
            let text = p.detail.lowercased()
            for page in p.pages {
                #expect(words[page]!.contains { text.contains($0) }, "\(p.title) description misses \(page)")
            }
        }
        #expect(!Preset.scratch.detail.isEmpty)
    }

    // MARK: AC-6

    @Test func test_AC6_minimalIsQuiet() {
        #expect(Preset.minimal.pages == [.today, .media, .calendar, .screenTime])
        #expect(Preset.minimal.agentsWing == .nothing)
        let d = Preset.minimal.design(customs: [])
        #expect(arrangement(d.resting) == arrangement(CanvasGeometry.defaultResting()))
        #expect(arrangement(d.hover) == arrangement(CanvasGeometry.defaultHover()))
        #expect(d.pages.count == 4)
    }

    // MARK: AC-8

    @Test func test_AC8_needsAskFalseForFreshAndForLastApplied() {
        #expect(!WelcomePacks.needsAsk(current: standard(), lastApplied: nil, customs: []))
        #expect(WelcomePacks.isUntouched(standard(), lastApplied: nil))
        let applied = Preset.focus.design(customs: [])
        // Fresh ids on the same arrangement still count as untouched.
        var same = applied
        same.pages = same.pages.map { c in
            var n = c; n.id = UUID(); n.placements = c.placements.map { var p = $0; p.id = UUID(); return p }; return n
        }
        #expect(!WelcomePacks.needsAsk(current: same, lastApplied: applied, customs: []))
        // With a last-applied pack, a fresh Standard is no longer "untouched".
        #expect(WelcomePacks.needsAsk(current: standard(), lastApplied: applied, customs: []))
    }

    @Test func test_AC8_needsAskTrueAfterAnyChangeOrWithCustomWidgets() {
        let base = standard()
        var moved = base
        moved.pages[0].placements[0].x += 12
        #expect(WelcomePacks.needsAsk(current: moved, lastApplied: nil, customs: []))
        var removed = base
        removed.pages.removeLast()
        #expect(WelcomePacks.needsAsk(current: removed, lastApplied: nil, customs: []))
        var added = base
        added.addPage(Page.shelf.canvas(customs: []))
        #expect(WelcomePacks.needsAsk(current: added, lastApplied: nil, customs: []))
        var resized = base
        resized.pages[0].placements[0].scale += 0.2
        #expect(WelcomePacks.needsAsk(current: resized, lastApplied: nil, customs: []))
        #expect(WelcomePacks.needsAsk(current: base, lastApplied: nil, customs: [custom()]))
    }

    @Test func test_AC8_addMissingKeepsExistingPagesIdsAndHidden() {
        var d = Preset.focus.design(customs: [])   // today, calendar, screenTime, smartStack, media
        d.pages[1].hidden = true
        d.pages[0].placements[0].x += 7            // a user tweak that must survive
        let before = d
        let r = WelcomePacks.applied(.standard, pages: Preset.standard.pages, mode: .addMissing,
                                     to: state(d), customs: [])
        let after = r.state.design
        // Every original page is still there, same canvas id, same placements (ids included), same hidden flag.
        for c in before.pages { #expect(after.pages.contains(c)) }
        #expect(after.pages.first { $0.id == before.pages[1].id }?.hidden == true)
        // Only missing pages were added: shelf, mac, vitals, agents.
        #expect(after.pages.count == before.pages.count + 4)
        for page in Preset.standard.pages { #expect(WelcomePacks.isPresent(page, in: after), "\(page)") }
        // Nothing else changed.
        var a = after; a.pages = before.pages
        #expect(a == before)
        // Applying again adds nothing.
        let again = WelcomePacks.applied(.standard, pages: Preset.standard.pages, mode: .addMissing,
                                         to: r.state, customs: [])
        #expect(again.state.design == r.state.design)
    }

    @Test func test_AC8_hiddenPageCountsAsPresent() {
        var d = standard()
        d.pages[0].hidden = true
        #expect(WelcomePacks.isPresent(.media, in: d))
        let r = WelcomePacks.applied(.standard, pages: [.media], mode: .addMissing, to: state(d), customs: [])
        #expect(r.state.design.pages.count == d.pages.count)
    }

    @Test func test_AC8_customWidgetsAreNeverTouched() throws {
        let w = custom("Mine")
        let customs = [w]
        var d = standard()
        d.pages[0].placements.append(Placement(item: .tile(.custom(w.id)), x: 0, y: 150))
        for mode in [PackMode.replace, .addMissing] {
            let r = WelcomePacks.applied(.minimal, pages: Preset.minimal.pages, mode: mode,
                                         to: state(d), customs: customs)
            #expect(customs == [w], "\(mode)")
            // Still decodable, unchanged.
            let data = try JSONEncoder().encode(customs)
            #expect(try JSONDecoder().decode([CustomWidget].self, from: data) == [w])
            _ = r
        }
        // addMissing keeps the custom widget's placement on the island.
        let kept = WelcomePacks.applied(.minimal, pages: Preset.minimal.pages, mode: .addMissing,
                                        to: state(d), customs: customs)
        #expect(kept.state.design.pages.contains { $0.contains(.tile(.custom(w.id))) })
    }

    @Test func test_AC8_nothingChangesBeforeAnswer() {
        // applied() is pure: the input state is a value and is unchanged by computing a result.
        let s = state(standard(), features: ["vitals"])
        let copy = s
        _ = WelcomePacks.applied(.focus, pages: Preset.focus.pages, mode: .replace, to: s, customs: [])
        #expect(s == copy)
    }

    // MARK: AC-9

    @Test(arguments: [PackMode.replace, PackMode.addMissing])
    func test_AC9_undoRestoresExactly(_ mode: PackMode) {
        var d = Preset.focus.design(customs: [])
        d.pages[2].hidden = true
        let s = PackState(design: d, screenTimeStyle: "rings", agentsWing: .trail,
                          featuresOff: ["vitals", "mac", "today", "agents", "other"])
        let r = WelcomePacks.applied(.standard, pages: Preset.standard.pages, mode: mode, to: s, customs: [])
        #expect(r.state != s)
        let back = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [])
        #expect(back.design == s.design)                 // ids included
        #expect(back.screenTimeStyle == s.screenTimeStyle)
        #expect(back.agentsWing == s.agentsWing)
        #expect(Set(back.featuresOff) == Set(s.featuresOff))
    }

    /// One apply, as `WelcomePacks.apply` does it, using the pure pieces only.
    private func step(_ preset: Preset, from s: PackState, saved: (design: IslandDesign, extras: PackBefore?)?,
                      lastApplied: IslandDesign?) -> (state: PackState, saved: (design: IslandDesign, extras: PackBefore?)) {
        let r = WelcomePacks.applied(preset, pages: preset.pages, mode: .replace, to: s, customs: [])
        let save = WelcomePacks.undoSave(savedDesign: saved?.design, savedExtras: saved?.extras, lastApplied: lastApplied,
                                         current: s, before: r.before)
        return (r.state, save)
    }

    // AC-9: custom layout -> Music -> Minimal -> undo restores the custom layout.
    @Test func test_AC9_customLayoutSurvivesTwoPacksInARow() {
        var mine = standard()
        mine.pages.removeLast()          // the user's own layout
        let start = PackState(design: mine, screenTimeStyle: "rings", agentsWing: .trail, featuresOff: ["vitals"])
        let a = step(.music, from: start, saved: nil, lastApplied: nil)
        let b = step(.minimal, from: a.state, saved: a.saved, lastApplied: a.state.design)
        let back = WelcomePacks.undone(b.state, before: b.saved.design, extras: b.saved.extras, customs: [])
        #expect(back.design == mine)
        #expect(back.screenTimeStyle == "rings")
        #expect(back.agentsWing == .trail)
        #expect(back.featuresOff.contains("vitals"))
    }

    // AC-9: features turned on by either pack are turned off again by one undo.
    @Test func test_AC9_featuresFromBothPacksGoBack() {
        let start = PackState(design: standard(), screenTimeStyle: nil, agentsWing: .bird,
                              featuresOff: ["vitals", "today", "mac"])
        let a = step(.music, from: start, saved: nil, lastApplied: nil)     // turns on today
        let b = step(.builder, from: a.state, saved: a.saved, lastApplied: a.state.design)  // vitals, mac
        let back = WelcomePacks.undone(b.state, before: b.saved.design, extras: b.saved.extras, customs: [])
        #expect(Set(back.featuresOff) == Set(start.featuresOff))
    }

    // AC-9: a layout changed after a pack is the user's newer work, so it is the one saved.
    @Test func test_AC9_changedAfterPackIsSavedNotTheOlder() {
        let start = PackState(design: standard(), screenTimeStyle: nil, agentsWing: .bird, featuresOff: [])
        let a = step(.music, from: start, saved: nil, lastApplied: nil)
        var edited = a.state
        edited.design.pages.removeLast()
        let b = step(.focus, from: edited, saved: a.saved, lastApplied: a.state.design)
        #expect(b.saved.design == edited.design)
    }

    // AC-8: the ask text is true in each case.
    @Test func test_AC8_askReasonAndWording() {
        let applied = Preset.focus.design(customs: [])
        var changed = applied; changed.pages.removeLast()
        #expect(WelcomePacks.askReason(current: applied, lastApplied: applied, customs: []) == nil)
        #expect(WelcomePacks.askReason(current: changed, lastApplied: applied, customs: []) == .changedSincePack)
        #expect(WelcomePacks.askReason(current: applied, lastApplied: applied, customs: [custom()]) == .customWidgetsOnly)
        #expect(WelcomePacks.askReason(current: changed, lastApplied: nil, customs: []) == .neverApplied)
        let onlyCustom = WelcomePacks.askMessage(.focus, reason: .customWidgetsOnly, hasCustoms: true)
        #expect(!onlyCustom.contains("changed your island"))
        #expect(onlyCustom.contains("stay in Edit Island but lose their place on the island"))
        let never = WelcomePacks.askMessage(.focus, reason: .neverApplied, hasCustoms: false)
        #expect(!never.contains("since a pack was applied"))
        #expect(!never.contains("custom widgets"))
        #expect(WelcomePacks.askMessage(.focus, reason: .changedSincePack, hasCustoms: false)
            .contains("since a pack was applied"))
    }

    @Test func test_AC9_undoRestoresUnsetScreenTimeStyle() {
        let s = PackState(design: standard(), screenTimeStyle: nil, agentsWing: .bird, featuresOff: [])
        let r = WelcomePacks.applied(.music, pages: Preset.music.pages, mode: .replace, to: s, customs: [])
        #expect(r.state.screenTimeStyle == "rings")
        let back = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [])
        #expect(back.screenTimeStyle == nil)
    }

    @Test func test_AC9_undoTurnsOffOnlyFeaturesThePackTurnedOn() {
        // "today" was already on; the pack turns on only vitals.
        let s = state(standard(), features: ["vitals"])
        let r = WelcomePacks.applied(.builder, pages: [.vitals, .today, .media], mode: .replace, to: s, customs: [])
        #expect(r.before.featuresTurnedOn == ["vitals"])
        #expect(r.state.featuresOff.isEmpty)
        let back = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [])
        #expect(Set(back.featuresOff) == ["vitals"])
    }

    @Test func test_AC9_undoOnOldSaveRestoresDesignOnly() {
        let s = state(standard(), features: ["vitals"])
        let r = WelcomePacks.applied(.builder, pages: Preset.builder.pages, mode: .replace, to: s, customs: [])
        let back = WelcomePacks.undone(r.state, before: s.design, extras: nil, customs: [])
        #expect(back.design == s.design)
        #expect(back.screenTimeStyle == r.state.screenTimeStyle)
        #expect(back.agentsWing == r.state.agentsWing)
        #expect(back.featuresOff == r.state.featuresOff)
    }

    @Test func test_AC9_undoPrunesDeletedCustomWidget() {
        let w = custom()
        var d = standard()
        d.pages[0].placements.append(Placement(item: .tile(.custom(w.id)), x: 0, y: 150))
        let s = state(d)
        let r = WelcomePacks.applied(.minimal, pages: Preset.minimal.pages, mode: .replace, to: s, customs: [w])
        // The widget was deleted before undo.
        let back = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [])
        #expect(!back.design.pages.contains { $0.contains(.tile(.custom(w.id))) })
        // Alive: kept.
        let kept = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [w])
        #expect(kept.design.pages.contains { $0.contains(.tile(.custom(w.id))) })
    }

    @Test func test_AC9_designJSONRoundTripKeepsEquality() throws {
        var d = Preset.focus.design(customs: [])
        d.pages[0].hidden = true
        let back = try JSONDecoder().decode(IslandDesign.self, from: JSONEncoder().encode(d))
        #expect(back == d)
        let b = PackBefore(screenTimeStyle: nil, agentsWing: "bird", featuresTurnedOn: ["mac"])
        #expect(try JSONDecoder().decode(PackBefore.self, from: JSONEncoder().encode(b)) == b)
    }

    // MARK: AC-10

    @Test func test_AC10_freshStandardNeedsNoQuestion() {
        #expect(WelcomePacks.needsAsk(current: Preset.standard.design(customs: []), lastApplied: nil, customs: []) == false)
    }

    // MARK: AC-11

    @Test func test_AC11_packTurnsOnItsFeatures() {
        let all = ["vitals", "mac", "today", "agents"]
        let s = state(standard(), features: all)
        let std = WelcomePacks.applied(.standard, pages: Preset.standard.pages, mode: .replace, to: s, customs: [])
        #expect(std.state.featuresOff.isEmpty)
        #expect(Set(std.before.featuresTurnedOn) == Set(all))
        let min = WelcomePacks.applied(.minimal, pages: Preset.minimal.pages, mode: .replace, to: s, customs: [])
        #expect(min.before.featuresTurnedOn == ["today"])
        #expect(Set(min.state.featuresOff) == ["vitals", "mac", "agents"])
        #expect(min.state.screenTimeStyle == ScreenTimeStyle.summary.rawValue)
        #expect(min.state.agentsWing == .nothing)
        #expect(std.state.agentsWing == .bird)
    }
}
