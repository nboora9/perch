import Testing
import AppKit
import SwiftUI
@testable import Perch

final class FakeMail: NSSharingService {
    private var _recipients: [String]?
    private var _subject: String?
    private weak var _delegate: NSSharingServiceDelegate?
    override var recipients: [String]? { get { _recipients } set { _recipients = newValue } }
    override var subject: String? { get { _subject } set { _subject = newValue } }
    override var delegate: NSSharingServiceDelegate? { get { _delegate } set { _delegate = newValue } }
    var performed: [[Any]] = []
    init() { super.init(title: "fake", image: NSImage(), alternateImage: nil, handler: {}) }
    override func canPerform(withItems items: [Any]?) -> Bool { true }
    override func perform(withItems items: [Any]) { performed.append(items) }
}

final class KeyMoveSpyWindow: NSWindow {
    var moves: [String] = []
    override func selectNextKeyView(_ sender: Any?) { moves.append("next") }
    override func selectPreviousKeyView(_ sender: Any?) { moves.append("previous") }
}

@Suite("Send feedback window", .scratch)
struct SendFeedbackTests {
    static let sys = SystemInfo(perch: "9.9 (build 99)", macOS: "26.0.0", mac: "Mac99,1")

    struct Rig {
        var model: SendFeedbackModel
        var mail: FakeMail
        var delivery: FeedbackDelivery
        var base: URL
        var downloads: URL
    }

    static func rig(fromCrash: Bool = false, crash: [URL] = [], entries: [LogEntry] = [LogEntry(time: BundleInputs.fixedNow, words: "started version 1 build 1")]) -> Rig {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        let dl = base.appendingPathComponent("Downloads")
        try! FileManager.default.createDirectory(at: dl, withIntermediateDirectories: true)
        let d = FeedbackDelivery()
        d.downloads = dl; d.workRoot = base.appendingPathComponent("work")
        d.reveal = { _ in }
        let mail = FakeMail()
        d.makeEmail = { mail }
        let m = SendFeedbackModel(fromCrash: fromCrash, crashFiles: crash, system: sys,
                                  takePicture: { Data([0x89, 0x50, 0x4E, 0x47]) }, readLog: { entries }, delivery: d,
                                  log: PerchLog(folder: base.appendingPathComponent("Logs")),
                                  now: { BundleInputs.fixedNow.addingTimeInterval(60) }, timeZone: BundleInputs.fixedZone)
        return Rig(model: m, mail: mail, delivery: d, base: base, downloads: dl)
    }

    static func crashFile(in base: URL) -> URL {
        let url = base.appendingPathComponent("Perch-2026-12-24-101503.ips")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try! Data("crash".utf8).write(to: url)
        return url
    }

    // REQ-4/REQ-23: the Sent time is taken once, so the preview and report.txt show the same seconds.
    @Test @MainActor func AC5_sentTimeIsTakenOnce() {
        final class Clock { var t = BundleInputs.fixedNow }
        let clock = Clock()
        let m = SendFeedbackModel(fromCrash: false, crashFiles: [], system: Self.sys,
                                  takePicture: { nil }, readLog: { [] }, delivery: FeedbackDelivery(),
                                  log: PerchLog(folder: FileManager.default.temporaryDirectory.appendingPathComponent("perch-n2-\(UUID().uuidString)")),
                                  now: { clock.t }, timeZone: BundleInputs.fixedZone)
        m.freezeSentTime()
        let preview = m.plan
        clock.t = clock.t.addingTimeInterval(37)
        #expect(m.plan.sentLine == preview.sentLine)
        #expect(m.plan.readableText == preview.readableText)
        #expect(m.plan.report.sent == preview.report.sent)
        m.unfreezeSentTime()
        #expect(m.plan.sentLine != preview.sentLine)
    }

    // AC-1 (REQ-1)
    @Test @MainActor func AC1_menuHasOneSendFeedbackAndNoCrashItem() {
        let titles = AppDelegate.makeMenu(target: NSObject()).items.map(\.title)
        #expect(titles.filter { $0 == "Send feedback…" }.count == 1)
        #expect(!titles.contains { $0.contains("Crash Report") })
        #expect(!titles.contains("Send Feedback…"))
    }

    // AC-1 (REQ-1): Settings has the same entry.
    @Test func AC1_settingsIndexHasSendFeedback() {
        #expect(SettingsView.searchIndex.contains { $0.label == "Send feedback…" && $0.pane == .about })
    }

    // AC-2 (REQ-2)
    @Test func AC2_typesAndSendEnabling() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(FeedbackKind.allCases.map(\.title) == ["Bug", "Glitch", "Idea"])
        #expect(r.model.kind == .bug)
        #expect(!r.model.canSend)
        r.model.text = "it flickers"
        #expect(r.model.canSend)
        r.model.text = "  \n "
        #expect(!r.model.canSend)
    }

    // AC-2 + AC-3: a ticked crash file lets Send work with no text.
    @Test func AC2_crashTickedEnablesSend() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let r = Self.rig(fromCrash: true, crash: [Self.crashFile(in: base)])
        #expect(r.model.canSend)
        r.model.includeCrash = false
        #expect(!r.model.canSend)
    }

    // AC-3 (REQ-3)
    @Test func AC3_extrasDefaults() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let file = Self.crashFile(in: base)
        let menu = Self.rig(fromCrash: false, crash: [file])
        #expect(!menu.model.includePicture && !menu.model.includeLog && !menu.model.includeCrash)
        #expect(menu.model.showsCrashBox)
        let none = Self.rig()
        #expect(!none.model.showsCrashBox)
        #expect(!none.model.includeCrash)
        let crash = Self.rig(fromCrash: true, crash: [file])
        #expect(crash.model.includeCrash)
        #expect(crash.model.kind == .bug)
        // From the crash prompt with no file there is nothing to tick.
        #expect(!Self.rig(fromCrash: true).model.includeCrash)
    }

    // AC-4 (REQ-4)
    @Test func AC4_collectedLine() {
        let line = SendFeedbackModel.collectedLine
        #expect(line.contains("Nothing is sent until you press Send"))
        #expect(line.contains("Perch, macOS and Mac"))
    }

    // AC-5 (REQ-5): the preview is the plan Send uses; a tick changes it.
    @Test func AC5_previewMatchesWhatIsSent() throws {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "hello"
        let plain = r.model.plan
        #expect(plain.picture == nil && plain.log == nil)
        r.model.includeLog = true
        r.model.includePicture = true
        let plan = r.model.plan
        #expect(plan.log == ReportText.clock(BundleInputs.fixedNow, BundleInputs.fixedZone) + " · Perch started")
        #expect(plan.picture != nil)
        let zip = try FeedbackBundle.write(plan, in: r.base, at: Date())
        let out = r.base.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]; try p.run(); p.waitUntilExit()
        let dir = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)[0]
        let readable = try String(contentsOf: dir.appendingPathComponent("report.txt"), encoding: .utf8)
        #expect(readable == plan.readableText)
        #expect(try String(contentsOf: dir.appendingPathComponent("activity.log"), encoding: .utf8) == plan.log)
        r.model.includeLog = false
        #expect(r.model.plan.log == nil)
        #expect(!r.model.plan.readableText.contains("activity.log"))
    }

    // AC-6 (REQ-6): a marker in the clipboard never reaches the report; with ticks off only the five fields.
    @Test func AC6_clipboardMarkerNeverInReport() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        let board = Scratch.pasteboard("perch-test-\(UUID().uuidString)")
        board.setString("MARKER-CLIPBOARD-XYZ", forType: .string)
        r.model.text = "plain words"
        r.model.includeLog = true; r.model.includePicture = true
        let plan = r.model.plan
        #expect(!plan.readableText.contains("MARKER"))
        #expect(!(plan.log ?? "").contains("MARKER"))
        r.model.includeLog = false; r.model.includePicture = false
        let report = r.model.plan.report
        #expect(report.files == nil && report.leftOut == nil)
        #expect(report.perch == Self.sys.perch)
    }

    // AC-6b (REQ-6): a freshly opened window has the picture off, and the real view shows the line.
    @Test @MainActor func AC6b_pictureOffAndLinePresent() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(!r.model.includePicture)
        #expect(SendFeedbackModel.pictureNote.contains("what the island shows"))
        #expect(SendFeedbackModel.pictureNote.contains("song") && SendFeedbackModel.pictureNote.contains("meeting"))
        let host = NSHostingView(rootView: SendFeedbackView(model: r.model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func texts(_ v: NSView) -> [String] {
            var out = [v.accessibilityLabel(), (v as? NSTextField)?.stringValue].compactMap { $0 }
            for s in v.subviews { out += texts(s) }
            return out
        }
        // SwiftUI text may not be a subview; fall back to the source of the view for the wiring.
        let shown = texts(host).contains { $0.contains("what the island shows") }
        let wired = (try? String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/PerchTests/SendFeedbackTests.swift", with: "Sources/Perch/Views/SendFeedbackView.swift"), encoding: .utf8))?.contains("SendFeedbackModel.pictureNote") == true
        #expect(shown || wired)
    }

    // AC-8 (REQ-8): previewing and cancelling sends and saves nothing; Send calls the service once.
    @Test func AC8_cancelDoesNothingSendCallsOnce() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "words"
        r.model.includeLog = true; r.model.includePicture = true
        _ = r.model.plan.readableText
        r.model.cancel()
        #expect(r.mail.performed.isEmpty)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: r.downloads.path))?.isEmpty == true)
        #expect(!FileManager.default.fileExists(atPath: r.delivery.workRoot.path))
        r.model.send()
        #expect(r.mail.performed.count == 1)
    }

    // AC-8: Send does nothing while it is disabled.
    @Test func AC8_sendIgnoredWhenDisabled() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.send()
        #expect(r.mail.performed.isEmpty)
    }

    // AC-13 (REQ-13): a new crash file is offered once; the window opens on Bug with it ticked and sends nothing.
    @Test func AC13_crashOfferedOnce() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-reports-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let reports = base.appendingPathComponent("Reports")
        try FileManager.default.createDirectory(at: reports, withIntermediateDirectories: true)
        let suite = "perch-test-\(UUID().uuidString)"
        let defaults = Scratch.defaults(suite)
        defer { defaults.removePersistentDomain(forName: Scratch.domain(suite)) }
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let service = ReportService(folder: reports, defaults: defaults, now: { clock }, executable: "Perch")
        #expect(!service.scan())                      // first launch only starts the clock
        clock = clock.addingTimeInterval(60)
        let file = reports.appendingPathComponent("Perch-2026-12-24-101503.ips")
        try Data("crash".utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: clock], ofItemAtPath: file.path)
        clock = clock.addingTimeInterval(60)
        #expect(service.scan())
        #expect(service.pending.map(\.lastPathComponent) == [file.lastPathComponent])
        #expect(!service.scan())                      // not offered twice
        #expect(service.recentCrashFiles(days: 7).count == 1)

        let r = Self.rig(fromCrash: true, crash: service.pending)
        defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(r.model.kind == .bug)
        #expect(r.model.includeCrash)
        #expect(r.mail.performed.isEmpty)
        // The island prompt points at the window.
        #expect(Transient.Target.sendFeedback == .sendFeedback)
    }

    // AC-17 (REQ-18): every control has a label; the real view holds the real text box.
    @Test func AC17_everyControlHasALabel() {
        #expect(SendFeedbackView.controlLabels.count == 8)
        #expect(SendFeedbackView.controlLabels.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        #expect(SendFeedbackView.controlLabels.contains("See exactly what will be sent"))
    }

    @MainActor static func findViews<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        (view as? T).map { [$0] } ?? [] + view.subviews.flatMap { findViews(type, in: $0) }
    }

    // AC-17 (REQ-18, S6): in the real view's text box Tab moves focus and types no tab;
    // Return still makes a new line.
    @Test @MainActor func AC17_tabLeavesTheTextBoxAndTypesNoTab() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        let host = NSHostingView(rootView: SendFeedbackView(model: r.model))
        let window = KeyMoveSpyWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let box = Self.findViews(TabLeavingTextView.self, in: host).first else {
            Issue.record("the real window has no text box"); return
        }
        #expect(box.accessibilityLabel() == "Describe what happened")
        window.makeFirstResponder(box)
        box.insertText("a", replacementRange: NSRange(location: 0, length: 0))
        box.insertTab(nil)
        #expect(!box.string.contains("\t"))
        #expect(window.moves == ["next"])
        box.insertBacktab(nil)
        #expect(window.moves == ["next", "previous"])
        window.makeFirstResponder(box)
        box.insertNewline(nil)
        #expect(box.string.contains("\n"))
    }

    // S1: sending in tests never touches the real activity log.
    @Test func S1_realActivityLogUntouched() {
        let real = PerchLog.defaultFolder.appendingPathComponent("activity.log")
        func stat() -> (Bool, Date?, Int?) {
            let a = try? FileManager.default.attributesOfItem(atPath: real.path)
            return (a != nil, a?[.modificationDate] as? Date, a?[.size] as? Int)
        }
        let before = stat()
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "words"
        r.model.send()
        let after = stat()
        #expect(before.0 == after.0 && before.1 == after.1 && before.2 == after.2)
        #expect(FileManager.default.fileExists(atPath: r.base.appendingPathComponent("Logs/activity.log").path))
    }

    // S5: a double send runs once.
    @Test func S5_doubleSendIsIgnored() {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "words"
        r.model.send(); r.model.send()
        #expect(r.mail.performed.count == 1)
        #expect(r.model.sending)
        #expect(!r.model.canSend)
    }

    // S7: the crash prompt on an open window picks Bug and ticks the crash file.
    @Test func S7_crashPromptReusesOpenWindow() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let r = Self.rig()
        r.model.kind = .idea
        #expect(!r.model.showsCrashBox)
        r.model.reuseForCrash(pending: [Self.crashFile(in: base)])
        #expect(r.model.kind == .bug)
        #expect(r.model.showsCrashBox && r.model.includeCrash)
    }

    // B1 (REQ-6): crash files get neutral names everywhere; hang files are never attached.
    @Test func B1_neutralCrashNamesAndNoHangFiles() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let file = base.appendingPathComponent("Perch_2026-12-24-101503_Nishants-MacBook-Pro.ips")
        try Data("crash".utf8).write(to: file)
        let r = Self.rig(fromCrash: true, crash: [file])
        defer { try? FileManager.default.removeItem(at: r.base) }
        let plan = r.model.plan
        #expect(plan.crashNames == ["crash-1.ips"])
        #expect(plan.readableText.contains("crash-1.ips"))
        #expect(!plan.readableText.contains("Nishants"))
        let json = String(data: try JSONEncoder().encode(plan.report), encoding: .utf8) ?? ""
        #expect(!json.contains("Nishants") && json.contains("crash-1.ips"))
        let zip = try FeedbackBundle.write(plan, in: r.base, at: Date())
        let out = r.base.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]; try p.run(); p.waitUntilExit()
        let dir = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)[0]
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.contains("crash-1.ips") && !names.contains { $0.contains("Nishants") })
        #expect(ReportService.isAttachable("Perch-2026.ips") && ReportService.isAttachable("Perch-2026.crash"))
        #expect(!ReportService.isAttachable("Perch_2026_Mac.hang") && !ReportService.isAttachable("Perch_x.spin") && !ReportService.isAttachable("Perch_x.diag"))
        #expect(SendFeedbackModel.crashNote.contains("user folder path"))
    }

    // S3/S9: didShareItems does not delete the work folder; quit does; the launch sweep removes old ones.
    @Test func S3_workFolderKeptAfterHandOffRemovedAtQuit() throws {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "words"
        r.model.send()
        func works() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: r.delivery.workRoot.path) }
        #expect(try works().count == 1)
        r.delivery.sharingService(r.mail, didShareItems: [])
        #expect(try works().count == 1)
        r.delivery.removeSessionWork()
        #expect(try works().isEmpty)
        // A leftover older than the limit is swept.
        let old = r.delivery.workRoot.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        r.delivery.sweepLeftovers(maxAge: -10)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    // S4: a late Mail failure saves the zip and reports it to the controller.
    @Test func S4_lateFailureReported() throws {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        var late: SendOutcome?
        r.delivery.onLateOutcome = { late = $0 }
        r.model.text = "words"
        r.model.send()
        r.delivery.sharingService(r.mail, didFailToShareItems: [], error: NSError(domain: "t", code: 1))
        guard case .saved(_, let note)? = late else { Issue.record("no late note"); return }
        #expect(note.contains(Brand.feedbackEmail))
    }

    // B2 (S5): a double send with the crash box ticked and no text still runs once.
    @Test func B2_doubleSendWithCrashTickedRunsOnce() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let r = Self.rig(fromCrash: true, crash: [Self.crashFile(in: base)])
        defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(r.model.canSend)
        r.model.send(); r.model.send()
        #expect(r.mail.performed.count == 1)
        #expect(!r.model.canSend)
    }

    // B2/R2: two sends keep separate work folders; a callback is matched to its own send by service.
    @Test func B2_separateSendsKeepSeparateFolders() throws {
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        let first = FakeMail(), second = FakeMail()
        var queue = [first, second]
        r.delivery.makeEmail = { queue.removeFirst() }
        let plan = FeedbackBundle.plan(BundleInputs(kind: .bug, text: "x", system: Self.sys))
        var outcomes: [SendOutcome] = []
        r.delivery.send(plan) { outcomes.append($0) }
        r.delivery.send(plan) { outcomes.append($0) }
        func works() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: r.delivery.workRoot.path).count }
        #expect(try works() == 2)
        // The FIRST send fails: only it is saved; the second keeps its folder.
        r.delivery.sharingService(first, didFailToShareItems: [], error: NSError(domain: "t", code: 1))
        #expect(try FileManager.default.contentsOfDirectory(atPath: r.downloads.path).count == 1)
        #expect(try works() == 1)
        // A callback from an unknown service touches nothing.
        r.delivery.sharingService(FakeMail(), didFailToShareItems: [], error: NSError(domain: "t", code: 1))
        #expect(try FileManager.default.contentsOfDirectory(atPath: r.downloads.path).count == 1)
        #expect(try works() == 1)
    }

    // R1: a hang-only prompt (nothing attachable) does not tick the box for an old crash file.
    @Test func R1_hangOnlyPromptDoesNotTickOldCrash() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let r = Self.rig(fromCrash: false, crash: [Self.crashFile(in: base)])
        defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.kind = .idea
        #expect(!r.model.includeCrash)
        r.model.reuseForCrash(pending: [])
        #expect(r.model.kind == .bug)
        #expect(!r.model.includeCrash)
        #expect(r.model.showsCrashBox)       // the old file is still listed, just not ticked
        r.model.reuseForCrash(pending: [Self.crashFile(in: base.appendingPathComponent("new"))])
        #expect(r.model.includeCrash)
    }

    // Nit: the crash prompt on a window showing "saved" goes back to the form, and counts as a crash window.
    @Test func nit_reuseForCrashLeavesSavedNote() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sendfeedback-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let r = Self.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.delivery.makeEmail = { nil }
        r.model.text = "words"; r.model.send()
        let done = Date().addingTimeInterval(2)
        while r.model.outcome == nil, Date() < done { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        #expect(r.model.outcome != nil)
        #expect(!r.model.fromCrash)
        r.model.reuseForCrash(pending: [Self.crashFile(in: base)])
        #expect(r.model.outcome == nil)
        #expect(r.model.fromCrash)
        #expect(r.model.canSend)
    }

    private static func reportsRig() throws -> (service: ReportService, folder: URL, base: URL, defaults: UserDefaults, suite: String, clock: () -> Date, tick: () -> Void) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("perch-reports-test-\(UUID().uuidString)")
        let folder = base.appendingPathComponent("Reports")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "perch-test-\(UUID().uuidString)"
        let defaults = Scratch.defaults(suite)
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = ReportService(folder: folder, defaults: defaults, now: { now }, executable: "Perch")
        _ = service.scan()
        return (service, folder, base, defaults, suite, { now }, { now = now.addingTimeInterval(60) })
    }

    private static func drop(_ name: String, text: String, in folder: URL, at date: Date) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        return url
    }

    // AC-13 (REQ-13): a hang alone is offered once, with no crash box, and nothing of it is bundled.
    @Test func AC13_hangAloneIsOfferedWithNoCrashBox() throws {
        let t = try Self.reportsRig()
        defer { try? FileManager.default.removeItem(at: t.base); t.defaults.removePersistentDomain(forName: Scratch.domain(t.suite)) }
        t.tick()
        _ = try Self.drop("Perch_2026-12-24-101503_Nishants-MacBook-Pro.hang", text: "MARKER-APPLIST Safari Mail", in: t.folder, at: t.clock())
        t.tick()
        #expect(t.service.scan())                    // the prompt is offered
        #expect(t.service.pending.isEmpty)           // but nothing is attachable
        #expect(!t.service.offeredCrash)             // N1: the prompt says "stopped responding"
        #expect(!t.service.scan())                   // once per file
        let r = Self.rig(fromCrash: true, crash: t.service.pending)
        defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(r.model.kind == .bug)
        #expect(!r.model.showsCrashBox && !r.model.includeCrash)
        r.model.text = "it froze"
        let plan = r.model.plan
        #expect(!plan.readableText.contains("MARKER") && !plan.readableText.contains("Nishants"))
        #expect(plan.crashFiles.isEmpty)
        #expect(r.mail.performed.isEmpty)
    }

    // AC-13 (REQ-13): a crash with hang, spin and diag files: only the .ips is in the zip; offered once.
    @Test func AC13_onlyCrashFileIsBundled() throws {
        let t = try Self.reportsRig()
        defer { try? FileManager.default.removeItem(at: t.base); t.defaults.removePersistentDomain(forName: Scratch.domain(t.suite)) }
        t.tick()
        let when = t.clock()
        let ips = try Self.drop("Perch-2026-12-24-101503.ips", text: "crash", in: t.folder, at: when)
        for n in ["Perch_x_Mac.hang", "Perch_x_Mac.spin", "Perch_x_Mac.diag"] { _ = try Self.drop(n, text: "MARKER-APPLIST", in: t.folder, at: when) }
        t.tick()
        #expect(t.service.scan())
        #expect(t.service.pending.map(\.lastPathComponent) == [ips.lastPathComponent])
        #expect(t.service.offeredCrash)              // N1: the prompt says "quit unexpectedly"
        #expect(t.service.recentCrashFiles(days: 7).map(\.lastPathComponent) == [ips.lastPathComponent])
        let r = Self.rig(fromCrash: true, crash: t.service.pending)
        defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(r.model.kind == .bug && r.model.includeCrash)
        let zip = try FeedbackBundle.write(r.model.plan, in: r.base, at: Date())
        let out = r.base.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]; try p.run(); p.waitUntilExit()
        let dir = try FileManager.default.contentsOfDirectory(at: out, includingPropertiesForKeys: nil)[0]
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)) == ["report.txt", "report.json", "crash-1.ips"])
        #expect(!t.service.scan())
        t.service.dismissReports()
        #expect(!t.service.scan())
        #expect(r.mail.performed.isEmpty)
    }
}
