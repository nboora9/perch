import Testing
import Foundation
@testable import Perch

/// W-6 QA (2026-12-24 re-verify): AC-14 menu at every size; REQ-1/REQ-10 wording of the Meeting mode lines.
@Suite("W-6 QA: filter menu and Meeting wording")
struct ClipboardMenuAndWordingQATests {
    @Test func AC14_typeFilterIsOneCompactMenuNotASegmentedControl() throws {
        let path = #filePath.replacingOccurrences(of: "Tests/PerchTests/ClipboardMenuAndWordingQATests.swift", with: "Sources/Perch/Widgets/ClipboardTile.swift")
        let src = try String(contentsOfFile: path, encoding: .utf8)
        #expect(src.contains("Menu {"))
        #expect(!src.contains(".pickerStyle(.segmented)"))
        #expect(ClipFilter.allCases.map(\.rawValue).sorted() == ["All", "Images", "Links", "Text"])
    }

    @Test func REQ10_meetingModeLinesNeverClaimAudioIsHeardOrOfferLeave() {
        let cost = Feature.meetingMode.cost.lowercased()
        let summary = Feature.meetingMode.summary.lowercased()
        #expect(cost.contains("no audio is heard"))
        #expect(!summary.contains("leave") && !cost.contains("leave"))
        #expect(!summary.contains("talking") && !cost.contains("talking while muted"))
        #expect(!cost.contains("record") && !summary.contains("record"))
    }
}
