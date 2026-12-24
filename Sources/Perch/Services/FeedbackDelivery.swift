import AppKit

// W-8 Feedback sender (REQ-8, 10, 11): hand the zip to the mail compose service, or save it.

protocol EmailComposing: AnyObject {
    var recipients: [String]? { get set }
    var subject: String? { get set }
    var delegate: NSSharingServiceDelegate? { get set }
    func canPerform(withItems: [Any]?) -> Bool
    func perform(withItems: [Any])
}
extension NSSharingService: EmailComposing {}

enum SendOutcome: Equatable {
    case emailOpened
    case saved(URL, note: String)
    case failed(String)
}

final class FeedbackDelivery: NSObject, NSSharingServiceDelegate {
    var makeEmail: () -> EmailComposing? = { NSSharingService(named: .composeEmail) }
    var downloads: URL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    var reveal: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var workRoot: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Perch-feedback")
    var now: () -> Date = Date.init
    /// Called when Mail fails after the window has already closed (the zip is then saved to
    /// Downloads); the controller shows the note as an island notice.
    var onLateOutcome: ((SendOutcome) -> Void)?

    // Kept while Mail may still read the attachment.
    // One entry per send, so one send's callback can never touch another send's folder.
    private struct Active {
        let service: EmailComposing
        let zip: URL
        let work: URL
        let completion: (SendOutcome) -> Void
    }
    private var active: [Active] = []
    /// Work folders made in this run; removed at quit (`removeSessionWork`).
    private var sessionWorks: [URL] = []

    private func takeActive(for service: NSSharingService) -> Active? {
        guard let i = active.firstIndex(where: { $0.service === service }) else { return nil }
        return active.remove(at: i)
    }

    static func note(for address: String) -> String { "Attach this file to an email to \(address)." }

    /// Nothing is written until this is called (REQ-8).
    func send(_ plan: BundlePlan, completion: @escaping (SendOutcome) -> Void) {
        let fm = FileManager.default
        let work = workRoot.appendingPathComponent(UUID().uuidString)
        let zip: URL
        do {
            try fm.createDirectory(at: workRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            sessionWorks.append(work)
            zip = try FeedbackBundle.write(plan, in: work, at: now())
        } catch {
            try? fm.removeItem(at: work)
            completion(.failed("Couldn't build the report: \(error.localizedDescription)"))
            return
        }

        let items: [Any] = [plan.readableText, zip]
        if let email = makeEmail(), email.canPerform(withItems: items) {
            email.recipients = [Brand.feedbackEmail]
            email.subject = "Perch feedback: \(plan.report.type.title) · \(plan.report.perch)"
            email.delegate = self
            active.append(Active(service: email, zip: zip, work: work, completion: completion))
            // The zip stays while Mail may read it lazily: it is removed at quit, or by the
            // launch sweep (day-old folders).
            completion(.emailOpened)
            email.perform(withItems: items)
            return
        }
        saveToDownloads(zip: zip, work: work, completion: completion)
    }

    private func saveToDownloads(zip: URL, work: URL, completion: (SendOutcome) -> Void) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
            var dest = downloads.appendingPathComponent(zip.lastPathComponent)
            var n = 2
            let base = zip.deletingPathExtension().lastPathComponent
            while fm.fileExists(atPath: dest.path) {
                dest = downloads.appendingPathComponent("\(base) \(n).zip")
                n += 1
            }
            try fm.moveItem(at: zip, to: dest)
            try? fm.removeItem(at: work)
            reveal([dest])
            completion(.saved(dest, note: Self.note(for: Brand.feedbackEmail)))
        } catch {
            try? fm.removeItem(at: work)
            completion(.failed("Couldn't save the report: \(error.localizedDescription)"))
        }
    }

    // MARK: NSSharingServiceDelegate

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        guard let entry = takeActive(for: sharingService) else { return }
        // The window has usually closed by now, so the result also goes to `onLateOutcome`.
        saveToDownloads(zip: entry.zip, work: entry.work) { [weak self] outcome in
            entry.completion(outcome)
            self?.onLateOutcome?(outcome)
        }
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        // Not deleted here: Mail may still be reading the zip. Quit and the launch sweep do it.
        _ = takeActive(for: sharingService)
    }

    /// Removes this run's work folders. Called when Perch quits.
    func removeSessionWork() {
        for work in sessionWorks { try? FileManager.default.removeItem(at: work) }
        sessionWorks = []
        active = []
    }

    /// Removes leftovers older than `maxAge` (a day). Run at launch.
    func sweepLeftovers(maxAge: TimeInterval = 86_400) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: workRoot, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = now().addingTimeInterval(-maxAge)
        for url in entries {
            let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if d < cutoff { try? fm.removeItem(at: url) }
        }
    }
}
