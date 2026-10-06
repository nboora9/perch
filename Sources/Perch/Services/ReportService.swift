import AppKit
import Combine
import Foundation

/// Gets feedback and crash reports to the developer by email, with nothing sent unless the
/// person clicks (decisions 16 and 17). After a crash, macOS writes a report to
/// ~/Library/Logs/DiagnosticReports; at the next launch Perch notices it, says so once, and
/// Send Report opens an email with it attached.
final class ReportService: ObservableObject {
    static let shared = ReportService()

    /// Crash and hang reports written since the person last sent or dismissed them.
    @Published private(set) var pending: [URL] = []

    private let defaults = UserDefaults.standard
    private static let seenKey = "reportsSeenUntil"
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")

    /// Reads the reports folder; true if there's something new to offer.
    @discardableResult
    func scan() -> Bool {
        // First launch: start the clock now, so reports from before Perch was installed
        // (or from an older build) aren't offered.
        guard let seen = defaults.object(forKey: Self.seenKey) as? Date else {
            defaults.set(Date(), forKey: Self.seenKey)
            return false
        }
        let exe = Bundle.main.executableURL?.lastPathComponent ?? "Perch"
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        pending = urls.filter { Self.isReport($0.lastPathComponent, executable: exe) }
            .filter { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) > seen }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        return !pending.isEmpty
    }

    /// "Perch-2026-10-02-113741.ips", "Perch_2026-10-02-113741_Mac.hang" and the like.
    static func isReport(_ name: String, executable: String) -> Bool {
        guard name.hasPrefix(executable + "-") || name.hasPrefix(executable + "_") else { return false }
        return ["ips", "crash", "hang", "diag", "spin"].contains((name as NSString).pathExtension)
    }

    /// Opens an email to the developer with the reports attached; then they're done with.
    func sendReports() {
        let subject = "\(Brand.name) crash report · \(Self.versionLine)"
        let body = """
        \(Brand.name) quit unexpectedly. The report is attached.

        What were you doing just before? (optional)


        —
        \(Self.systemLines)
        """
        compose(subject: subject, body: body, attachments: pending)
        markSeen()
    }

    func dismissReports() { markSeen() }

    /// Feedback from the menu or Settings: an email with the details filled in.
    func sendFeedback() {
        let body = """
        What did you expect to happen?


        What happened instead? (A screenshot or recording helps: ⇧⌘5)


        —
        \(Self.systemLines)
        """
        compose(subject: "\(Brand.name) feedback · \(Self.versionLine)", body: body, attachments: [])
    }

    private func markSeen() {
        defaults.set(Date(), forKey: Self.seenKey)
        pending = []
    }

    /// Mail can attach files; any other mail app gets a mailto link, with the reports shown in
    /// Finder so they can be dragged in.
    private func compose(subject: String, body: String, attachments: [URL]) {
        if !attachments.isEmpty, let mail = NSSharingService(named: .composeEmail) {
            mail.recipients = [Brand.feedbackEmail]
            mail.subject = subject
            let items: [Any] = [body] + attachments
            if mail.canPerform(withItems: items) {
                mail.perform(withItems: items)
                return
            }
        }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = Brand.feedbackEmail
        let note = attachments.isEmpty ? body : body + "\n\n(Please attach the report that's selected in Finder.)"
        parts.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: note)]
        if let url = parts.url { NSWorkspace.shared.open(url) }
        if !attachments.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(attachments) }
    }

    static var versionLine: String {
        "\(UpdateService.currentVersion) (build \(UpdateService.currentBuild))"
    }

    static var systemLines: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(Brand.name) \(versionLine) · macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion) · \(String(cString: model))"
    }
}
