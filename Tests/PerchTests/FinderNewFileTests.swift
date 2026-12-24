import Testing
import Foundation
@testable import Perch

@Suite("Finder new file")
struct FinderNewFileTests {
    private func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("perch-nf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // AC-25
    @Test func newFileNameCheckIgnoresCase() throws {
        #expect(FinderNewFile.uniqueName(taken: ["Untitled.txt"]) == "untitled 2.txt")
        #expect(FinderNewFile.uniqueName(taken: ["UNTITLED.TXT", "Untitled 2.txt"]) == "untitled 3.txt")
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("a".utf8).write(to: dir.appendingPathComponent("Untitled.txt"))
        try Data("b".utf8).write(to: dir.appendingPathComponent("untitled 2.txt"))
        let made = try #require(FinderNewFile().makeFile(in: dir, rename: false))
        #expect(made.lastPathComponent == "untitled 3.txt")
        #expect(try Data(contentsOf: made).isEmpty)
        #expect(try String(contentsOf: dir.appendingPathComponent("Untitled.txt"), encoding: .utf8) == "a")
        #expect(try String(contentsOf: dir.appendingPathComponent("untitled 2.txt"), encoding: .utf8) == "b")
    }

    // AC-25
    @Test func newFileCreationIsExclusive() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = FinderNewFile()
        var fired = 0
        f.beforeCreate = { url in
            // A file appears between the check and the create, only for the first name.
            if fired == 0 { try? Data("mine".utf8).write(to: url) }
            fired += 1
        }
        let made = try #require(f.makeFile(in: dir, rename: false))
        #expect(made.lastPathComponent == "untitled 2.txt")
        #expect(try String(contentsOf: dir.appendingPathComponent("untitled.txt"), encoding: .utf8) == "mine")
        #expect(try Data(contentsOf: made).isEmpty)
    }

    // AC-25
    @Test func newFileSurvivesUnlistableFolder() throws {
        let dir = try tempDir()
        defer {
            chmod(dir.path, 0o700)
            try? FileManager.default.removeItem(at: dir)
        }
        let existing = dir.appendingPathComponent("untitled.txt")
        try Data("keep".utf8).write(to: existing)
        chmod(dir.path, 0o300)   // write + search, no read: listing fails, create still works
        let made = FinderNewFile().makeFile(in: dir, rename: false)
        chmod(dir.path, 0o700)
        #expect(try String(contentsOf: existing, encoding: .utf8) == "keep")
        if let made { #expect(made != existing) }
    }

    // REQ-28: the shortcut works off the main thread, and a failure is reported, not swallowed.
    @MainActor @Test func newFileRequestRunsOffMainAndReportsFailure() async throws {
        let f = FinderNewFile()
        var message: String?
        f.onFailure = { message = $0 }
        var ranOnMain: Bool?
        let start = Date()
        await withCheckedContinuation { cont in
            f.request(folder: { ranOnMain = Thread.isMainThread; Thread.sleep(forTimeInterval: 0.3); return nil }, rename: false) { _ in cont.resume() }
            // request() itself returned without waiting for the slow Finder.
            #expect(Date().timeIntervalSince(start) < 0.2)
        }
        #expect(ranOnMain == false)
        #expect(message != nil)
    }

    // REQ-28: both scripts carry a short timeout.
    @Test func finderScriptsHaveATimeout() {
        #expect(FinderNewFile.scriptTimeout <= 5)
    }

    // REQ-15: the delayed Return is dropped when another app is in front at send time.
    @Test func returnNotPostedWhenFinderLostFocus() async {
        var front: String? = FrontAppWatch.finder
        var posted = 0
        FinderNewFile.pressReturnIfStillFinder(delay: 0.05, frontmost: { front }, post: { posted += 1 })
        front = "com.apple.TextEdit"   // user switched during the delay
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(posted == 0)
    }

    // REQ-15: Finder still in front at send time: Return is posted once.
    @Test func returnPostedWhenFinderStillFront() async {
        var posted = 0
        FinderNewFile.pressReturnIfStillFinder(delay: 0.05, frontmost: { FrontAppWatch.finder }, post: { posted += 1 })
        // Wait up to 5 s: window tests in the same run can keep the main thread busy for about a second.
        for _ in 0..<100 where posted == 0 { try? await Task.sleep(nanoseconds: 50_000_000) }
        try? await Task.sleep(nanoseconds: 100_000_000)   // and still only once
        #expect(posted == 1)
    }
}
