import Testing
import AppKit
@testable import Perch

/// REQ-32. Every test uses its own pasteboard and its own TextGrabStatus; never the user's clipboard.
@MainActor
@Suite("Text grab feedback")
struct TextGrabFeedbackTests {
    private func pasteboard() -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("perch.test.\(UUID().uuidString)"))
        pb.clearContents()
        pb.setString("keep me", forType: .string)
        return pb
    }

    private func tempFile(_ name: String, _ write: (URL) throws -> Void) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-tg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try write(url)
        return url
    }

    private func blankPicture() throws -> URL {
        try tempFile("blank.png") { url in
            let image = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { r in
                NSColor.white.setFill(); r.fill(); return true
            }
            let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
            try rep.representation(using: .png, properties: [:])!.write(to: url)
        }
    }

    private func run(_ s: TextGrabStatus, _ url: URL, _ pb: NSPasteboard, clearAfter: TimeInterval = 4) async -> Int {
        await withCheckedContinuation { c in
            s.copy(from: url, pasteboard: pb, clearAfter: clearAfter) { c.resume(returning: $0) }
        }
    }

    // AC-29
    @Test func blankPictureReportsNoText() async throws {
        let s = TextGrabStatus(), pb = pasteboard(), url = try blankPicture()
        let n = await run(s, url, pb)
        #expect(n == 0)
        #expect(s.message(for: url) == TextGrabStatus.noText)
        #expect(pb.string(forType: .string) == "keep me")
    }

    // AC-29
    @Test func unreadableFileReportsNoText() async throws {
        let s = TextGrabStatus(), pb = pasteboard()
        let url = try tempFile("fake.png") { try "not a picture".write(to: $0, atomically: true, encoding: .utf8) }
        _ = await run(s, url, pb)
        #expect(s.message == "No text found")
        #expect(pb.string(forType: .string) == "keep me")
    }

    // AC-29: the message lives in state, so a menu opened later still sees it; it belongs to one file only.
    @Test func noTextMessageSurvivesMenuClosing() async throws {
        let s = TextGrabStatus(), pb = pasteboard(), url = try blankPicture()
        _ = await run(s, url, pb)
        for _ in 0..<2 { #expect(s.message(for: url) == TextGrabStatus.noText) }   // reopened twice
        #expect(s.message(for: URL(fileURLWithPath: "/tmp/other.png")) == nil)
    }

    // AC-29: clears after a short time
    @Test func messageClearsAfterTimeout() async throws {
        let s = TextGrabStatus(), pb = pasteboard(), url = try blankPicture()
        _ = await run(s, url, pb, clearAfter: 0.2)
        #expect(s.message != nil)
        try await Task.sleep(nanoseconds: 700_000_000)
        #expect(s.message == nil && s.url == nil)
    }

    // AC-29: clears on the next attempt, and an old timer does not clear a newer message
    @Test func nextAttemptClearsAndOldTimerIsIgnored() async throws {
        let s = TextGrabStatus(), pb = pasteboard(), url = try blankPicture()
        _ = await run(s, url, pb, clearAfter: 0.4)
        s.copy(from: url, pasteboard: pb, clearAfter: 30) { _ in }
        #expect(s.message == nil)                       // cleared at once
        try await Task.sleep(nanoseconds: 1_000_000_000)
        #expect(s.message(for: url) == TextGrabStatus.noText)   // first timer (0.4 s) did not clear the second message
    }
}
