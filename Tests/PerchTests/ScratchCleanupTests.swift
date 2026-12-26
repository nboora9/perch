import Testing
import AppKit

/// T-181: throwaway settings domains and pasteboards made by tests leave nothing behind.
@Suite("Test scratch cleanup")
struct ScratchCleanupTests {
    private var preferences: String { NSHomeDirectory() + "/Library/Preferences/" }

    // A settings domain is stored in a temporary folder, never in ~/Library/Preferences, and its file is gone after cleanUp.
    @Test func settingsDomainLeavesNothingInPreferences() {
        let name = "perch-test-selfcheck-\(UUID().uuidString)"
        let scratch = TestScratch()
        let d = scratch.defaults(name)
        d.set("x", forKey: "k")
        d.synchronize()
        #expect(d.string(forKey: "k") == "x")
        #expect(!FileManager.default.fileExists(atPath: preferences + name + ".plist"))
        scratch.cleanUp()
        #expect(!FileManager.default.fileExists(atPath: Scratch.domain(name) + ".plist"))
        #expect(!FileManager.default.fileExists(atPath: preferences + name + ".plist"))
    }

    // A named pasteboard made through the helper is released by cleanUp (a released board starts empty again).
    @Test func pasteboardIsReleasedByCleanUp() {
        let name = "perch-test-selfcheck-\(UUID().uuidString)"
        let scratch = TestScratch()
        let pb = scratch.pasteboard(name)
        pb.clearContents()
        pb.setString("hello", forType: .string)
        #expect(NSPasteboard(name: NSPasteboard.Name(name)).string(forType: .string) == "hello")
        scratch.cleanUp()
        #expect(NSPasteboard(name: NSPasteboard.Name(name)).string(forType: .string) == nil)
    }

    // The trait gives each test its own scratch, so Scratch.defaults works inside it.
    @Test(.scratch) func traitScopeIsAvailableInsideATest() {
        #expect(TestScratch.current != nil)
        let d = Scratch.defaults("perch-test-selfcheck-\(UUID().uuidString)")
        d.set(1, forKey: "n")
        #expect(d.integer(forKey: "n") == 1)
    }
}
