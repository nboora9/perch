import Testing
import AppKit
@testable import Perch

/// A fake that is a real `NSSharingService` object, so delegate callbacks can name it.
private final class FakeEmail: NSSharingService {
    private var _recipients: [String]?
    private var _subject: String?
    private weak var _delegate: NSSharingServiceDelegate?
    override var recipients: [String]? { get { _recipients } set { _recipients = newValue } }
    override var subject: String? { get { _subject } set { _subject = newValue } }
    override var delegate: NSSharingServiceDelegate? { get { _delegate } set { _delegate = newValue } }
    var canDo = true
    var performed: [[Any]] = []
    init() { super.init(title: "fake", image: NSImage(), alternateImage: nil, handler: {}) }
    override func canPerform(withItems items: [Any]?) -> Bool { canDo }
    override func perform(withItems items: [Any]) { performed.append(items) }
}

@Suite("Feedback delivery")
struct FeedbackDeliveryTests {
    static let sys = SystemInfo(perch: "9.9 (build 99)", macOS: "26.0.0", mac: "Mac99,1")
    static func plan() -> BundlePlan {
        FeedbackBundle.plan(BundleInputs(kind: .glitch, text: "it flickers", system: sys))
    }
    static func rig() -> (FeedbackDelivery, URL, URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-delivery-test-\(UUID().uuidString)")
        let dl = base.appendingPathComponent("Downloads"), work = base.appendingPathComponent("work")
        try! FileManager.default.createDirectory(at: dl, withIntermediateDirectories: true)
        let d = FeedbackDelivery()
        d.downloads = dl; d.workRoot = work
        return (d, dl, base)
    }
    static func zips(_ dir: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".zip") }
    }

    // AC-8 (REQ-8): building and previewing a plan writes nothing and calls nothing.
    @Test func AC8_noSendMeansNothingHappens() {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fake = FakeEmail()
        d.makeEmail = { fake }
        _ = Self.plan().readableText     // preview
        #expect(fake.performed.isEmpty)
        #expect(Self.zips(dl).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: d.workRoot.path))
    }

    // AC-8 + AC-10 (REQ-8, 10): Send calls the service exactly once, with the right pieces.
    @Test func AC10_composeOpenedOnceWithRecipientSubjectBodyAndZip() throws {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fake = FakeEmail()
        d.makeEmail = { fake }
        var outcomes: [SendOutcome] = []
        let plan = Self.plan()
        d.send(plan) { outcomes.append($0) }
        #expect(outcomes == [.emailOpened])
        #expect(fake.performed.count == 1)
        #expect(fake.recipients == [Brand.feedbackEmail])
        #expect(fake.subject?.contains("Glitch") == true)
        #expect(fake.subject?.contains("9.9") == true)
        let items = fake.performed[0]
        #expect(items.count == 2)
        #expect(items[0] as? String == plan.readableText)
        let zip = try #require(items[1] as? URL)
        #expect(zip.pathExtension == "zip")
        // Kept for Mail until the next launch's sweep (design risk 2).
        #expect(FileManager.default.fileExists(atPath: zip.path))
        #expect(Self.zips(dl).isEmpty)
    }

    // AC-11 (REQ-11): no service -> Downloads, reveal, note.
    @Test func AC11_noServiceSavesAndReveals() throws {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        d.makeEmail = { nil }
        var revealed: [URL] = []
        d.reveal = { revealed = $0 }
        var outcome: SendOutcome?
        d.send(Self.plan()) { outcome = $0 }
        guard case let .saved(url, note)? = outcome else { Issue.record("not saved: \(String(describing: outcome))"); return }
        #expect(url.deletingLastPathComponent().standardizedFileURL == dl.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(revealed == [url])
        #expect(note.contains("Attach this file to an email to"))
        #expect(note.contains(Brand.feedbackEmail))
    }

    // AC-11 (REQ-11): a service that cannot perform also falls back.
    @Test func AC11_cannotPerformFallsBack() {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fake = FakeEmail(); fake.canDo = false
        d.makeEmail = { fake }
        var revealed: [URL] = []
        d.reveal = { revealed = $0 }
        var outcome: SendOutcome?
        d.send(Self.plan()) { outcome = $0 }
        #expect(fake.performed.isEmpty)
        #expect(Self.zips(dl).count == 1)
        #expect(revealed.count == 1)
        if case .saved? = outcome {} else { Issue.record("expected saved") }
    }

    // AC-11 (REQ-11): the compose service fails after perform -> same zip goes to Downloads.
    @Test func AC11_didFailToShareLeadsToFallback() {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fake = FakeEmail()
        d.makeEmail = { fake }
        var revealed: [URL] = []
        d.reveal = { revealed = $0 }
        var outcomes: [SendOutcome] = []
        d.send(Self.plan()) { outcomes.append($0) }
        #expect(outcomes == [.emailOpened])
        d.sharingService(fake, didFailToShareItems: [], error: NSError(domain: "t", code: 1))
        #expect(outcomes.count == 2)
        if case .saved? = outcomes.last {} else { Issue.record("expected saved second") }
        #expect(Self.zips(dl).count == 1)
        #expect(revealed.count == 1)
    }

    // AC-11 (REQ-11): a name clash gets " 2".
    @Test func AC11_nameClashAddsNumber() {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        d.makeEmail = { nil }; d.reveal = { _ in }
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        d.now = { t }
        d.send(Self.plan()) { _ in }
        d.send(Self.plan()) { _ in }
        #expect(Self.zips(dl).count == 2)
        #expect(Self.zips(dl).contains { $0.hasSuffix(" 2.zip") })
    }

    // Leftover cleanup (design risk 2).
    @Test func sweepRemovesOldEntriesOnly() throws {
        let (d, _, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let old = d.workRoot.appendingPathComponent("old"), fresh = d.workRoot.appendingPathComponent("fresh")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 86_400)], ofItemAtPath: old.path)
        d.sweepLeftovers()
        #expect(!fm.fileExists(atPath: old.path))
        #expect(fm.fileExists(atPath: fresh.path))
    }

    // AC-24 (REQ-25): the zip is kept after hand-off until quit; the sweep removes only
    // day-old folders; a failed hand-off leaves the zip in Downloads and nothing in the work folder.
    @Test func test_AC24_zipKeptUntilQuit() throws {
        let (d, _, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let fake = FakeEmail()
        d.makeEmail = { fake }
        d.send(Self.plan()) { _ in }
        let zip = try #require(fake.performed[0][1] as? URL)
        #expect(zip.path.hasPrefix(d.workRoot.path))
        d.sharingService(fake, didShareItems: fake.performed[0])   // hand-off completes
        #expect(fm.fileExists(atPath: zip.path))
        d.removeSessionWork()                                      // Perch quits
        #expect(!fm.fileExists(atPath: zip.path))
    }

    @Test func test_AC24_sweepKeepsAnHourOldRemovesTwoDays() throws {
        let (d, _, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let two = d.workRoot.appendingPathComponent("two-days"), hour = d.workRoot.appendingPathComponent("one-hour")
        try fm.createDirectory(at: two, withIntermediateDirectories: true)
        try fm.createDirectory(at: hour, withIntermediateDirectories: true)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 86_400)], ofItemAtPath: two.path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3_600)], ofItemAtPath: hour.path)
        d.sweepLeftovers()
        #expect(!fm.fileExists(atPath: two.path))
        #expect(fm.fileExists(atPath: hour.path))
    }

    @Test func test_AC24_failedHandOffLeavesZipInDownloadsOnly() throws {
        let (d, dl, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        let fm = FileManager.default
        let fake = FakeEmail(); fake.canDo = false
        d.makeEmail = { fake }
        d.send(Self.plan()) { _ in }
        #expect(Self.zips(dl).count == 1)
        let left = (try? fm.subpathsOfDirectory(atPath: d.workRoot.path)) ?? []
        #expect(left.filter { !$0.contains("/") }.allSatisfy { fm.fileExists(atPath: d.workRoot.appendingPathComponent($0).path) })
        #expect(left.allSatisfy { !$0.hasSuffix(".zip") && !$0.hasSuffix(".txt") && !$0.hasSuffix(".json") })
    }

    @Test func test_AC24_workFolderIsOwnerOnly() throws {
        let (d, _, base) = Self.rig(); defer { try? FileManager.default.removeItem(at: base) }
        d.makeEmail = { FakeEmail() }
        d.send(Self.plan()) { _ in }
        let mode = try FileManager.default.attributesOfItem(atPath: d.workRoot.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
        let sub = try FileManager.default.contentsOfDirectory(atPath: d.workRoot.path)
        #expect(!sub.isEmpty)
        for name in sub {
            let m = try FileManager.default.attributesOfItem(atPath: d.workRoot.appendingPathComponent(name).path)[.posixPermissions] as? Int
            #expect(m == 0o700)
        }
    }
}
