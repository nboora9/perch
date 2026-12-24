import Testing
import Foundation
@testable import Perch

/// QA additions for AC-41 / REQ-43 (Cut and paste files is off and hidden in this release).
@Suite("Cut and paste hidden (AC-41)")
struct CutAndPasteHiddenTests {
    // AC-41: Settings search finds no add-on or help entry for it, by any of its words.
    @Test func AC41_noSearchPhraseFindsIt() {
        for q in ["cut and paste", "cut files", "command x", "⌘X", "cut", "scissors", "move item here"] {
            let hits = SettingsView.search(q)
            #expect(!hits.contains { $0.label.lowercased().contains("cut and paste") }, "\(q)")
            #expect(!hits.contains { $0.pane == .addons }, "\(q)")
        }
        // No index label mentions it.
        #expect(!SettingsView.searchIndex.contains { $0.label.lowercased().contains("cut and paste") })
    }

    // AC-41: the Settings list, the tour and the Accessibility warning all read AddOn.offered,
    // which has exactly the five others, none of them Cut and paste.
    @Test func AC41_fiveCardsNoneIsCutAndPaste() {
        #expect(AddOn.offered.count == 5)
        #expect(!AddOn.offered.map(\.title).contains("Cut and paste files"))
        #expect(!AddOn.offered.contains { $0.keys == "⌘X  ⌘V" })
    }

    // AC-41: saved on while Accessibility is missing does not start the 5 s re-check timer or
    // any watcher (it is not "wanted"), and a launch via start() with it saved runs nothing.
    @MainActor @Test func AC41_savedOnWaitsForNothing() {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        prefs.addonsOn = ["finderCut"]
        let center = AddOnCenter()
        center.isTrusted = { false }
        center.refresh()
        #expect(!center.isPolling && !center.isListening)
        #expect(center.running.isEmpty)
        #expect(!center.finderCut.isOn && !center.finderCut.tapWanted)
        center.isTrusted = { true }
        center.refresh()
        #expect(!center.isPolling && !center.isListening)
        #expect(center.running.isEmpty)
        #expect(prefs.addonsOn == ["finderCut"])
    }

    // AC-41: Cut and paste saved on together with all others: the other five run, it does not.
    @MainActor @Test func AC41_withAllOthersOnlyFiveAreDriven() {
        let prefs = Preferences.shared
        let before = prefs.addonsOn
        defer { prefs.addonsOn = before }
        prefs.addonsOn = AddOn.allCases.map(\.rawValue)
        let center = AddOnCenter()
        var asked: [AddOn] = []
        center.isTrusted = { true }
        center.driver = { a, _ in asked.append(a) }
        center.refresh()
        #expect(!asked.contains(.finderCut))
        #expect(center.running == Set(AddOn.offered))
        #expect(prefs.addonsOn.count == 6)
    }
}
