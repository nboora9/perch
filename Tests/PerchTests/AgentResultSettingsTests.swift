import Testing
import Foundation
@testable import Perch

// W-13 · Agent results on the island: Settings side (REQ-10, REQ-11). Text only; nothing is written
// to disk and no real agent or settings file is touched.

@Suite("AI Agents · result notices settings")
@MainActor
struct AgentResultSettingsTests {
    private let launcher = "$HOME/Library/Application Support/Perch/bin/perch-hook"

    @Test func test_AC10_switchIsOnByDefault() {
        // A fresh install has no stored value; the switch then reads on.
        if UserDefaults.standard.object(forKey: "agentsResultNotices") == nil {
            #expect(Preferences.shared.agentsResultNotices == true)
        }
    }

    @Test func test_AC11_resultCommandHasAllThreeTypesAndLauncher() {
        let c = AgentsSettingsPane.resultCommand(launcher: launcher)
        #expect(c.contains("--result success"))
        #expect(c.contains("--result failed"))
        #expect(c.contains("--result needs-decision"))
        #expect(c.contains("\"\(launcher)\" notify"))
        #expect(c.split(separator: "\n").count == 3)
    }

    @Test func test_AC11_agentInstructionIsOneSentenceWithThreeTypes() {
        let s = AgentsSettingsPane.agentInstruction(launcher: launcher)
        #expect(s.contains("--result success"))
        #expect(s.contains("--result failed"))
        #expect(s.contains("--result needs-decision"))
        #expect(s.contains(launcher))
        #expect(!s.contains("\n"))
        #expect(s.filter { $0 == "." }.count == 1 && s.hasSuffix("."))   // one sentence: a single full stop, at the end
    }
}
