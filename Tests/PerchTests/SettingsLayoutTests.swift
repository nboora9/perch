import Testing
import SwiftUI
@testable import Perch

@Suite("Settings layout")
struct SettingsLayoutTests {
    @Test func everyPaneIsInExactlyOneGroup() {
        let grouped = SettingsView.PaneGroup.allCases.flatMap(\.panes)
        #expect(grouped.count == SettingsView.Pane.allCases.count)
        #expect(Set(grouped) == Set(SettingsView.Pane.allCases))
    }

    @Test func noTwoPanesShareAColour() {
        let tints = SettingsView.Pane.allCases.map { NSColor($0.tint).usingColorSpace(.sRGB)!.description }
        #expect(Set(tints).count == tints.count)
    }

    @Test func everyPaneSaysWhatItHolds() {
        for pane in SettingsView.Pane.allCases {
            #expect(!pane.subtitle.isEmpty && pane.subtitle.count < 90, "\(pane)")
        }
    }

    /// People who learned the old panes can still type their names.
    @Test func oldPaneNamesStillFindTheirSettings() {
        let old: [(String, SettingsView.Pane)] = [("hover", .pointer), ("gestures", .pointer), ("lock", .motion),
                                                  ("clock face", .appearance), ("feedback", .about), ("huds", .media),
                                                  ("drops", .shelf), ("iphone battery", .phone), ("time sync", .about),
                                                  ("lock screen", .alerts)]
        for (words, pane) in old {
            #expect(SettingsView.search(words).contains { $0.pane == pane }, "\(words)")
        }
    }

    /// One home per setting: a label appears in only one pane.
    @Test func noSettingLivesInTwoPanes() {
        var home: [String: SettingsView.Pane] = [:]
        let generic: Set = ["Show Folder", "Clear…", "Arrange…", "Play", "Speed", "Shows for", "Visualizer", "Remove", "Focus",
                              "Shelf", "Claude API key"]   // Privacy & Data lists what each keeps
        for entry in SettingsView.searchIndex where !generic.contains(entry.label) {
            if let other = home[entry.label] { #expect(other == entry.pane, "\(entry.label) is in \(other) and \(entry.pane)") }
            home[entry.label] = entry.pane
        }
    }
}

@Suite("App types in Settings")
struct AppTypeSettingsTests {
    /// AC-13
    @Test func appTypeSearch() {
        for words in ["app types", "entertainment", "productivity", "reset app type"] {
            let hits = SettingsView.search(words).filter { $0.pane == .insights && $0.anchor != nil }
            #expect(!hits.isEmpty, "\(words)")
        }
        #expect(SettingsView.search("entertainment").contains { $0.anchor == "Change an app's type" })
        #expect(SettingsView.search("reset app type").contains { $0.anchor == "Reset All App Types to Automatic…" })
    }

    /// AC-14
    @Test func appTypeHelp() {
        let foot = SettingsHelp.appTypesFootnote
        for word in ["Browsers", "this Mac", "Screen Time page"] { #expect(foot.contains(word), "\(word)") }
        #expect(SettingsHelp.info["Change an app's type"]?.text.contains("Browsers") == true)
        #expect(SettingsHelp.tips["Change an app's type"] != nil)
        #expect(SettingsHelp.tips["Reset All App Types to Automatic…"] != nil)
    }
}

@Suite("Settings help and restore")
struct SettingsHelpTests {
    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/Perch")

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: views.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func everySettingSearchCanReachHasATooltip() {
        let anchors = Set(SettingsView.searchIndex.compactMap(\.anchor))
        #expect(anchors.count > 100)
        for anchor in anchors {
            #expect(SettingsHelp.tips[anchor] != nil, "no tooltip for “\(anchor)”")
        }
    }

    @Test func tooltipsAreOneShortLine() {
        for (label, tip) in SettingsHelp.tips {
            #expect(tip.count <= 80 && !tip.contains("\n") && !tip.hasSuffix("."), "\(label)")
        }
    }

    @Test func everyInfoButtonHasItsExplanation() throws {
        let text = try ["Views/SettingsView.swift", "Views/VitalsSettings.swift"].map(Self.source).joined()
        let titles = Set(try text.matches(of: Regex<(Substring, Substring)>(#"InfoLabel\("([^"]+)"\)"#)).map { String($0.1) })
        #expect(titles.count >= 15 && titles.count <= 20, "an ⓘ is for the few settings that need it")
        #expect(titles == Set(SettingsHelp.info.keys))
        for title in titles {
            #expect(SettingsHelp.tips[title] != nil, "\(title)")
        }
    }

    /// Restoring must land exactly on what a fresh install starts with.
    @Test func restoreMatchesAFreshInstall() throws {
        let prefs = try Self.source("Preferences.swift")
        let initBody = String(prefs[prefs.range(of: "private init() {")!.lowerBound...])
        for name in ["restoreMotionDefaults", "restorePointerDefaults", "restoreVitalsDefaults"] {
            let start = prefs.range(of: "func \(name)() {")!.upperBound
            let body = prefs[start..<prefs[start...].firstIndex(of: "}")!]
            let pairs = body.split(whereSeparator: { $0 == ";" || $0 == "\n" }).map { $0.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) } }
            #expect(pairs.count >= 10)
            for pair in pairs where pair.count == 2 {
                let (key, value) = (pair[0], pair[1])
                guard let line = initBody.split(separator: "\n").first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(key) = ") }) else {
                    Issue.record("\(key) isn't read in init"); continue
                }
                let fresh: String
                if let m = line.firstMatch(of: try Regex<(Substring, Substring)>(#"== nil \? ([^:]+) :"#)) { fresh = String(m.1) }
                else if let m = line.firstMatch(of: try Regex<(Substring, Substring)>(#"\?\? ([^\s/]+)\s*(?://.*)?$"#)) { fresh = String(m.1) }
                else if line.contains("d.bool(forKey:") { fresh = "false" }
                else if line.contains("d.double(forKey:") || line.contains("d.integer(forKey:") { fresh = "0" }
                else { Issue.record("can't read the default of \(key): \(line)"); continue }
                #expect(fresh.trimmingCharacters(in: .whitespaces) == value, "\(key): restores \(value), a fresh install has \(fresh)")
            }
        }
    }

    @Test func restoringLeavesNothingChanged() {
        let prefs = Preferences.shared
        prefs.restoreMotionDefaults()
        prefs.restorePointerDefaults()
        #expect(prefs.motionChanges == 0)
        #expect(prefs.pointerChanges == 0)
    }
}
