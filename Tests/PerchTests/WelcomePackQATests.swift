import Foundation
import Testing
@testable import Perch

/// W-5 QA additions (merge tree only): interactions with Better widgets and the shared pack list.
@Suite("Welcome packs QA")
struct WelcomePackQATests {
    typealias Preset = Onboarding.Preset

    private func state(features: [String]) -> PackState {
        PackState(design: Preset.standard.design(customs: []), screenTimeStyle: nil, agentsWing: .bird, featuresOff: features)
    }

    /// Applying or undoing any pack never flips Focus, Meeting mode, Clipboard, Meetings or Markets.
    @Test(arguments: Preset.allCases, [PackMode.replace, PackMode.addMissing])
    func test_QA_packLeavesBetterWidgetSwitchesAlone(_ preset: Preset, _ mode: PackMode) {
        let untouched = [Feature.focus, .meetingMode, .clipboard, .meetings, .markets].map(\.rawValue)
        let off = untouched + ["vitals", "mac", "today", "agents"]
        let s = state(features: off)
        let r = WelcomePacks.applied(preset, pages: preset.pages, mode: mode, to: s, customs: [])
        for key in untouched { #expect(r.state.featuresOff.contains(key), "\(preset.title) turned on \(key)") }
        let back = WelcomePacks.undone(r.state, before: s.design, extras: r.before, customs: [])
        #expect(Set(back.featuresOff) == Set(off))
        // And with them on: still on.
        let on = WelcomePacks.applied(preset, pages: preset.pages, mode: mode, to: state(features: []), customs: [])
        #expect(on.state.featuresOff.isEmpty)
    }

    /// The tour and Settings list the same packs (both iterate Preset.allCases, 6 packs, unique titles/ids).
    @Test func test_QA_packListsAreTheSameAndUnique() {
        #expect(Preset.allCases.count == 6)
        #expect(Set(Preset.allCases.map(\.title)).count == 6)
        for p in Preset.allCases where p != .scratch {
            #expect(WelcomePackList.pageList(p) == p.pages.map(\.title).joined(separator: " · "))
        }
        #expect(WelcomePackList.pageList(.scratch).contains("empty"))
    }

    /// Replace with a user who has a hand-built extra page loses it only in .replace; addMissing keeps all.
    @Test func test_QA_addMissingNeverShrinksPageCount() {
        for p in Preset.allCases {
            var d = Preset.standard.design(customs: [])
            d.pages.removeLast()
            let r = WelcomePacks.applied(p, pages: p.pages, mode: .addMissing, to: state(features: []).with(d), customs: [])
            #expect(r.state.design.pages.count >= d.pages.count)
            for c in d.pages { #expect(r.state.design.pages.contains(c)) }
        }
    }
}

private extension PackState {
    func with(_ d: IslandDesign) -> PackState { var s = self; s.design = d; return s }
}
