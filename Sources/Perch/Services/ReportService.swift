import AppKit
import Combine
import Foundation

/// Finds the crash and hang reports macOS writes to ~/Library/Logs/DiagnosticReports. At the
/// next launch Perch notices a new one and says so once; the "Send feedback" window (W-8)
/// is where it's reviewed and sent, and nothing is sent unless the person presses Send.
final class ReportService: ObservableObject {
    static let shared = ReportService()

    /// Crash and hang reports found since the person last sent or dismissed them.
    @Published private(set) var pending: [URL] = []
    /// True when the last scan found a crash file; false for a hang/spin/diag report alone.
    private(set) var offeredCrash = false

    private let defaults: UserDefaults
    private let folder: URL
    private let now: () -> Date
    private let executable: String?
    private static let seenKey = "reportsSeenUntil"
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")

    init(folder: URL = ReportService.folder, defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init, executable: String? = nil) {
        self.folder = folder
        self.defaults = defaults
        self.now = now
        self.executable = executable
    }

    private var exeName: String { executable ?? Bundle.main.executableURL?.lastPathComponent ?? "Perch" }

    private func reports() -> [(url: URL, date: Date)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { Self.isReport($0.lastPathComponent, executable: exeName) }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    /// Reads the reports folder; true if there's something new to offer. A report is offered
    /// once: offering it moves the "seen" date forward, so the next scan finds nothing new.
    /// The files stay in `pending` for this session so the window can attach them.
    @discardableResult
    func scan() -> Bool {
        // First launch: start the clock now, so reports from before Perch was installed
        // (or from an older build) aren't offered.
        guard let seen = defaults.object(forKey: Self.seenKey) as? Date else {
            defaults.set(now(), forKey: Self.seenKey)
            return false
        }
        // Crash and hang/freeze reports both trigger the prompt; only crash files (.ips/.crash)
        // are kept for attaching. A hang alone leaves `pending` empty.
        let fresh = reports().filter { $0.date > seen }.map(\.url)
        guard !fresh.isEmpty else { return false }
        pending = fresh.filter { Self.isAttachable($0.lastPathComponent) }
        offeredCrash = !pending.isEmpty
        defaults.set(now(), forKey: Self.seenKey)
        return true
    }

    /// The newest crash and hang files from the last `days` days (at most three), for the
    /// window's crash box.
    func recentCrashFiles(days: Int = 7) -> [URL] {
        let cutoff = now().addingTimeInterval(-Double(days) * 86_400)
        return Array(reports().filter { $0.date >= cutoff && Self.isAttachable($0.url.lastPathComponent) }.prefix(3).map(\.url))
    }

    /// "Perch-2026-10-02-113741.ips", "Perch_2026-10-02-113741_Mac.hang" and the like.
    static func isReport(_ name: String, executable: String) -> Bool {
        guard name.hasPrefix(executable + "-") || name.hasPrefix(executable + "_") else { return false }
        return ["ips", "crash", "hang", "diag", "spin"].contains((name as NSString).pathExtension)
    }

    /// Only crash files are attached: .hang, .spin and .diag files name the Mac and list every
    /// running app, which a report must never carry (W-8 REQ-6).
    static func isAttachable(_ name: String) -> Bool {
        ["ips", "crash"].contains((name as NSString).pathExtension.lowercased())
    }

    func dismissReports() {
        defaults.set(now(), forKey: Self.seenKey)
        pending = []
    }
}
