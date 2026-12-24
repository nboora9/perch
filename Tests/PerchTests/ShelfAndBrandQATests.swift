import Testing
import Foundation
@testable import Perch

/// W-6 QA (T-49/T-65/T-104): static checks for AC-16 (view wiring), AC-11 (no rival names in shipped text), AC-7 (no mic).
@Suite("Shelf and brand QA")
struct ShelfAndBrandQATests {
    private func src(_ rel: String) -> String {
        let root = #filePath.replacingOccurrences(of: "Tests/PerchTests/ShelfAndBrandQATests.swift", with: "")
        return (try? String(contentsOfFile: root + rel, encoding: .utf8)) ?? ""
    }
    private var shelfWidget: String {
        let s = src("Sources/Perch/Views/ExpandedView.swift")
        guard let a = s.range(of: "struct ShelfWidget: View") else { return "" }
        let rest = s[a.lowerBound...]
        let end = rest.range(of: "private func tab(")?.lowerBound ?? rest.endIndex  // ShelfWidget's own body and pager only
        return String(rest[..<end])
    }

    // AC-16: no sideways scroll or swipe gesture on either Shelf tab; buttons in the top row; no timer.
    @Test func AC16_shelfHasNoScrollOrGestureAndNoTimer() {
        let w = shelfWidget
        #expect(w.count > 500)
        for bad in ["ScrollView", "DragGesture", "scrollWheel", "MagnifyGesture", ".gesture(", "Timer", "onReceive", "asyncAfter"] {
            #expect(!w.contains(bad), "ShelfWidget contains \(bad)")
        }
        #expect(w.contains("pager(tab_)"))
        // The pager call sits before the items (in the top HStack), not after them.
        if let p = w.range(of: "pager(tab_)"), let items = w.range(of: "ShelfItemView(item: item)") {
            #expect(p.lowerBound < items.lowerBound)
        } else { Issue.record("pager or items not found") }
        #expect(w.contains(".onKeyPress(.leftArrow)") && w.contains(".onKeyPress(.rightArrow)"))
    }

    // AC-7: Meeting mode source never touches the microphone.
    @Test func AC7_widgetsNeverTouchMicrophone() {
        for f in ["CallWatch", "MeetingTile", "FocusController", "FocusTile", "ClipboardTile", "DayTimeline"] {
            let s = src("Sources/Perch/Widgets/\(f).swift")
            #expect(!s.isEmpty, "\(f) missing")
            for bad in ["AVCaptureDevice", "AVAudioEngine", "requestAccess(for: .audio", "AVAudioRecorder", "NSMicrophoneUsageDescription"] {
                #expect(!s.contains(bad), "\(f) uses \(bad)")
            }
        }
    }

    // AC-11: no rival app names in the app's own sources or Info.plist.
    @Test func AC11_noRivalNamesInSourcesOrResources() throws {
        let root = URL(fileURLWithPath: #filePath.replacingOccurrences(of: "Tests/PerchTests/ShelfAndBrandQATests.swift", with: ""))
        let names = ["notchnook", "boring.notch", "boringnotch", "alcove", "vorssaint", "notchnest", "notchbuddy", "atoll", "dynamic notch island"]
        var hits: [String] = []
        for dir in ["Sources", "Resources"] {
            guard let en = FileManager.default.enumerator(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil) else { continue }
            for case let u as URL in en {
                guard let raw = try? String(contentsOf: u, encoding: .utf8) else { continue }
                let t = raw.lowercased()
                for n in names where t.contains(n) { hits.append("\(u.lastPathComponent): \(n)") }
            }
        }
        #expect(hits.isEmpty, "\(hits)")
    }
}
