import Testing
import Foundation
@testable import Perch

/// W-8 T-86: the activity log (REQ-14..17).
@Suite("Perch activity log", .serialized, .scratch)
struct PerchLogTests {
    final class Clock { var t = Date(timeIntervalSince1970: 1_800_000_000); func now() -> Date { t } }

    private func folder() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("perchlog-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// Each log watches its own private defaults, so other tests changing real settings can't leak in.
    private func make(_ dir: URL, _ c: Clock, defaults: UserDefaults? = nil) -> PerchLog {
        PerchLog(folder: dir, now: c.now, defaults: defaults ?? Scratch.defaults("perchlog-\(UUID().uuidString)"))
    }

    // AC-14: each line is a time plus fixed words; markers from outside never appear.
    @Test func test_AC14_linesAreTimePlusFixedWords() {
        let c = Clock(), dir = folder(), log = make(dir, c)
        defer { try? FileManager.default.removeItem(at: dir) }
        let markers = ["MARKER-title", "https://marker.example/x", "secret-file.txt"]
        _ = markers   // the API takes only StaticString: these cannot be passed, so they cannot appear
        log.start()
        log.note("settings opened")
        log.note("island opened page", 2)
        log.error("update check failed")
        let state = IslandState()
        log.watch(state, pageFeature: { $0 == 0 ? "today" : nil })
        state.mode = .expanded
        state.mode = .peek
        state.mode = .controls
        state.mode = .collapsed
        let text = log.text()
        let rx = try! Regex(#"^\S+ [A-Za-z0-9 :.?]+$"#)
        let lines = text.split(separator: "\n")
        #expect(lines.count >= 7)
        for l in lines { #expect(l.wholeMatch(of: rx) != nil, "\(l)") }
        for m in markers { #expect(!text.contains(m)) }
        #expect(text.contains("island opened page: today") && text.contains("controls opened") && text.contains("island closed"))
        #expect(!text.contains("peek"))
        log.flushAtQuit()
        let disk = (try? String(contentsOf: dir.appendingPathComponent("activity.log"), encoding: .utf8)) ?? ""
        #expect(disk == log.text())
    }

    // AC-21 (REQ-22): pages are logged by feature key, never by number; no feature gives plain words.
    @Test func test_AC21_watchLogsFeatureKeyNotNumber() {
        let c = Clock(), dir = folder(), log = make(dir, c)
        defer { try? FileManager.default.removeItem(at: dir) }
        let state = IslandState()
        log.watch(state, pageFeature: { $0 == 0 ? "vitals" : nil })
        state.mode = .expanded
        state.page = 1
        state.page = 0
        let words = log.entries().map(\.words)
        #expect(words == ["island opened page: vitals", "island page changed", "island page: vitals"])
        #expect(log.entries().allSatisfy { $0.words.range(of: #"\d"#, options: .regularExpression) == nil })
    }

    // AC-14: a setting change logs its name only, never the value.
    @Test func test_AC14_settingChangeLogsNameNotValue() {
        let suite = "perchlog-\(UUID().uuidString)"
        let defaults = Scratch.defaults(suite)
        let c = Clock(), dir = folder(), log = make(dir, c, defaults: defaults)
        defer { try? FileManager.default.removeItem(at: dir); defaults.removePersistentDomain(forName: Scratch.domain(suite)) }
        log.start()
        defaults.set("VALUE-MARKER-123", forKey: "showNowPlaying")
        let text = log.text()
        #expect(text.contains("setting changed: showNowPlaying"))
        #expect(!text.contains("VALUE-MARKER"))
    }

    // AC-15: only the last 10 minutes survive.
    @Test func test_AC15_keepsLastTenMinutes() {
        let c = Clock(), dir = folder(), log = make(dir, c)
        defer { try? FileManager.default.removeItem(at: dir) }
        for i in 0..<25 { log.note("minute", i); c.t += 60 }
        let lines = log.text().split(separator: "\n")
        #expect(lines.count == 10)
        #expect(lines.first!.hasSuffix("minute 15") && lines.last!.hasSuffix("minute 24"))
    }

    // AC-15: 300 KB of lines gives at most 100 KB, oldest dropped first.
    @Test func test_AC15_capsAtOneHundredKB() {
        let c = Clock(), dir = folder(), log = make(dir, c)
        defer { try? FileManager.default.removeItem(at: dir) }
        for i in 0..<10_000 { log.note("a fairly long fixed line of words for size", i); c.t += 0.01 }
        let text = log.text()
        #expect(text.utf8.count <= PerchLog.cap)
        #expect(text.utf8.count > PerchLog.cap - 200)
        #expect(!text.contains("size 0\n") && text.hasSuffix("size 9999\n"))
    }

    // AC-15: leftovers older than 10 minutes are removed at launch; recent ones are kept.
    @Test func test_AC15_staleFileRemovedAtLaunch() {
        let c = Clock(), dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = make(dir, c)
        old.note("old line"); old.flushAtQuit()
        let file = dir.appendingPathComponent("activity.log")
        #expect(FileManager.default.fileExists(atPath: file.path))
        c.t += 30 * 60
        let fresh = make(dir, c)
        fresh.start()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!fresh.text().contains("old line"))

        let kept = make(dir, c)
        kept.note("recent line"); kept.flushAtQuit()
        c.t += 120
        let next = make(dir, c)
        next.start()
        #expect(next.text().contains("recent line"))
    }

    // AC-16: 1000 lines in 30 s: at most one write; one more at quit; no timers.
    @Test func test_AC16_batchedWrites() {
        let c = Clock(), dir = folder(), log = make(dir, c)
        defer { try? FileManager.default.removeItem(at: dir) }
        log.note("first")                        // first line: gap since never-written has passed
        for i in 0..<1000 { log.note("burst", i); c.t += 0.02 }   // 20 s
        #expect(log.writeCount <= 1)
        log.flushAtQuit()
        #expect(log.writeCount <= 2)
        c.t += 31
        log.note("later")
        #expect(log.writeCount == 3)
    }

    // AC-16: no timer or wake-up source in the log's source.
    @Test func test_AC16_sourceHasNoTimers() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/Perch/Services/PerchLog.swift").standardized
        let src = try String(contentsOf: url, encoding: .utf8)
        for word in ["Timer", "asyncAfter", "DispatchSource", "RunLoop"] { #expect(!src.contains(word), "\(word)") }
    }
}

