import Foundation
import Combine

/// W-8: the choices in the "Send feedback" window. The preview and Send read the same `plan`,
/// so what's shown is what's sent (REQ-5). Nothing is built or written until `send()` (REQ-8).
final class SendFeedbackModel: ObservableObject {
    @Published var kind: FeedbackKind = .bug
    @Published var text = ""
    @Published var includePicture = false {
        didSet {
            guard includePicture != oldValue else { return }
            picture = includePicture ? takePicture() : nil
        }
    }
    @Published var includeLog = false {
        didSet {
            guard includeLog != oldValue else { return }
            if includeLog { entries = readLog() }
        }
    }
    @Published var includeCrash: Bool
    @Published private(set) var outcome: SendOutcome?
    /// True from the first Send until a failure, so a double press can't send twice.
    @Published private(set) var sending = false

    /// True when opened from the crash prompt, or when the prompt was clicked on this window.
    private(set) var fromCrash: Bool
    @Published private(set) var crashFiles: [URL]
    var showsCrashBox: Bool { !crashFiles.isEmpty }

    static let collectedLine = "Sends your note, the type, and your Perch, macOS and Mac versions. Picture and log only if ticked. Nothing is sent until you press Send."
    static let pictureNote = "The picture may show what the island shows at that moment, such as the current song or a meeting."
    static let crashNote = "Crash files contain your Mac user folder path."

    private let system: SystemInfo
    private let takePicture: () -> Data?
    private let readLog: () -> [LogEntry]
    private let now: () -> Date
    private let timeZone: TimeZone
    private let delivery: FeedbackDelivery
    private let activityLog: PerchLog
    private var picture: Data?
    /// The "Sent" moment while the preview is open, so the preview and report.txt show the same time.
    private var frozenSentAt: Date?
    /// The activity log's entries: read at open and again when the log is ticked, so the
    /// preview and Send see the same ones. Errors in them show under "What Perch noticed".
    private var entries: [LogEntry]

    init(fromCrash: Bool, crashFiles: [URL], system: SystemInfo = .current,
         takePicture: @escaping () -> Data?, readLog: @escaping () -> [LogEntry],
         delivery: FeedbackDelivery, log activityLog: PerchLog = .shared,
         now: @escaping () -> Date = Date.init, timeZone: TimeZone = .current) {
        self.activityLog = activityLog
        self.crashFiles = crashFiles
        self.fromCrash = fromCrash
        self.includeCrash = fromCrash && !crashFiles.isEmpty
        self.system = system
        self.takePicture = takePicture
        self.readLog = readLog
        self.entries = readLog()
        self.now = now
        self.timeZone = timeZone
        self.delivery = delivery
    }

    /// Send needs words, or a crash file to send instead.
    var canSend: Bool {
        !sending && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (includeCrash && showsCrashBox))
    }

    /// Take the Sent time once when the preview opens; Send then uses the same moment.
    func freezeSentTime() { frozenSentAt = now() }
    func unfreezeSentTime() { frozenSentAt = nil }

    var plan: BundlePlan {
        FeedbackBundle.plan(BundleInputs(kind: kind, text: text, system: system,
                                         picture: includePicture ? picture : nil,
                                         entries: entries, includeLog: includeLog,
                                         sentAt: frozenSentAt ?? now(), timeZone: timeZone,
                                         crashFiles: includeCrash && showsCrashBox ? crashFiles : []))
    }

    func send() {
        guard canSend else { return }
        sending = true
        activityLog.note("feedback sent")
        delivery.send(plan) { [weak self] result in
            DispatchQueue.main.async {
                self?.outcome = result
                if case .failed = result { self?.sending = false }
            }
        }
    }

    /// The crash prompt was clicked while this window was already open: switch to Bug, add any
    /// newer crash files and tick the box.
    func reuseForCrash(pending: [URL]) {
        fromCrash = true
        // A window showing the "saved" note goes back to the form.
        outcome = nil
        sending = false
        kind = .bug
        let known = Set(crashFiles.map(\.path))
        crashFiles = pending.filter { !known.contains($0.path) } + crashFiles
        // Tick only for a new crash file; a hang-only prompt leaves the box as it was.
        if !pending.isEmpty { includeCrash = true }
    }

    /// Closing the window: nothing was sent or saved; the snapshots are dropped.
    func cancel() {
        picture = nil
        entries = []
    }
}
