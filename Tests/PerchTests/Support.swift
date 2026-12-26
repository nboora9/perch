import CoreGraphics
@testable import Perch

/// A widget of a fixed size at a given centre. Giving `w` and `h` keeps tests independent
/// of each widget's natural width and of the user's settings.
func widget(_ tile: Tile = .clock, x: CGFloat, y: CGFloat, w: CGFloat = 120, h: CGFloat = 100) -> Placement {
    Placement(item: .tile(tile), x: x, y: y, w: w, h: h)
}

let notch = CanvasGeometry.defaultNotch   // 180 × 32, the size Perch designs for

/// True when no two frames in the list touch or overlap.
func noOverlaps(_ placements: [Placement]) -> Bool {
    let frames = placements.map { $0.frame(customs: []) }
    for i in frames.indices {
        for j in frames.indices where j > i && frames[i].intersects(frames[j]) { return false }
    }
    return true
}

// MARK: - Throwaway settings domains and pasteboards

import Foundation
import AppKit
import Testing

/// Throwaway settings domains and named pasteboards: a named pasteboard stays registered until released,
/// and a settings domain would leave a plist behind. A test that needs either asks `Scratch` for it and
/// puts `.scratch` on its suite: everything handed out is removed when that test finishes.
final class TestScratch: @unchecked Sendable {
    @TaskLocal static var current: TestScratch?

    private let lock = NSLock()
    private var domains: [(defaults: UserDefaults, name: String)] = []
    private var boards: [NSPasteboard] = []

    func defaults(_ name: String) -> UserDefaults {
        let domain = Scratch.domain(name)
        let d = UserDefaults(suiteName: domain)!
        lock.lock(); domains.append((d, domain)); lock.unlock()
        return d
    }

    func pasteboard(_ name: String) -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name(name))
        lock.lock(); boards.append(pb); lock.unlock()
        return pb
    }

    func cleanUp() {
        lock.lock(); let d = domains, b = boards; domains = []; boards = []; lock.unlock()
        for (defaults, domain) in d {
            defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(atPath: domain + ".plist")
        }
        for pb in b { pb.releaseGlobally() }
    }
}

enum Scratch {
    /// Settings domains live in a temporary folder, not in ~/Library/Preferences: a domain named by a
    /// full path is stored at that path. (A plain suite name leaves an empty plist in Preferences that
    /// `removePersistentDomain` does not delete, and the system writes it back when the process exits.)
    private static let folder: String = {
        let dir = NSTemporaryDirectory() + "perch-test-domains-\(getpid())"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The domain name a throwaway `UserDefaults` called `name` really uses.
    static func domain(_ name: String) -> String { folder + "/" + name }

    /// A private settings domain called `name`, removed when the test ends.
    static func defaults(_ name: String) -> UserDefaults { scope().defaults(name) }
    /// A private named pasteboard, released when the test ends.
    static func pasteboard(_ name: String) -> NSPasteboard { scope().pasteboard(name) }

    private static func scope() -> TestScratch {
        if let s = TestScratch.current { return s }
        Issue.record("Scratch used in a test whose suite is missing the .scratch trait, so nothing would be cleaned up")
        return TestScratch()
    }
}

/// Gives each test case its own `TestScratch` and cleans it up when the case finishes.
struct ScratchTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        // A suite nested in a suite carries the trait twice; the inner scope reuses the outer one.
        guard testCase != nil, TestScratch.current == nil else { try await function(); return }
        let scratch = TestScratch()
        defer { scratch.cleanUp() }
        try await TestScratch.$current.withValue(scratch) { try await function() }
    }
}

extension Trait where Self == ScratchTrait {
    static var scratch: ScratchTrait { ScratchTrait() }
}
