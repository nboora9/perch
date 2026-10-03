import Combine
import Foundation

/// Whether gating is switched on. Off in every build until the free/paid map (P1-30) and
/// the store (P1-11) are decided, so beta testers never lose a feature they can't buy.
/// The 1.0 release turns it on with `PerchLicensing = enforced` in Info.plist; Debug
/// builds can force it on to test (diagnostics `license:`).
enum LicensePolicy {
    static var enforced: Bool {
        #if DEBUG
        if let forced = UserDefaults.standard.string(forKey: "debugLicenseState"), !forced.isEmpty { return forced != "off" }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "PerchLicensing") as? String == "enforced"
    }

    /// Where Buy goes. Nil until the store is chosen (P1-11).
    static let buyURL: URL? = nil
}

extension Notification.Name {
    /// A locked capability was tried; the object is its `Capability.rawValue`.
    static let perchCapabilityLocked = Notification.Name("PerchCapabilityLocked")
}

/// Owns the licence state: the trial clock, the licence file, and what's allowed.
/// Everything works offline; nothing here talks to a server.
final class LicenseStore: ObservableObject {
    static let shared = LicenseStore()

    @Published private(set) var state: LicenseState = .free

    private let defaults = UserDefaults.standard
    private static let trialKey = "trialStarted"

    /// ~/Library/Application Support/Perch/Licence
    static let folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Perch/Licence", isDirectory: true)
    static var licenceFile: URL { folder.appendingPathComponent("Perch.licence") }
    /// A second record of the trial start, so clearing preferences doesn't restart it.
    private static var trialFile: URL { folder.appendingPathComponent(".trial") }

    /// Major version of this build: licences cover every release up to their `major`.
    /// 0.x betas count as 1 so a 1.x licence covers them.
    static var appMajor: Int {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        return max(Int(v.split(separator: ".").first ?? "1") ?? 1, 1)
    }

    private init() { refresh() }

    /// Gating is switched off: everything allowed, and the trial clock doesn't start.
    func allows(_ capability: Capability) -> Bool {
        LicensePolicy.enforced ? state.allows(capability) : true
    }

    /// For the moment something is started: true if allowed; otherwise says so once on the
    /// island (its locked line) and returns false. Never changes any saved data.
    func check(_ capability: Capability) -> Bool {
        if allows(capability) { return true }
        NotificationCenter.default.post(name: .perchCapabilityLocked, object: capability.rawValue)
        return false
    }

    func refresh() {
        #if DEBUG
        if let forced = defaults.string(forKey: "debugLicenseState") {
            switch forced {
            case "trial": state = .trial(until: Date().addingTimeInterval(LicenseState.trialLength)); return
            case "free": state = .free; return
            case "licensed": state = .licensed(License(id: "debug", name: "Debug", major: 99, issued: "2026-10-03")); return
            default: break
            }
        }
        #endif
        if LicensePolicy.enforced { recordTrialStart() }
        state = LicenseState.resolve(trialStarted: trialStarted, now: Date(), license: installedLicence())
    }

    /// Checks and installs a licence. The text is kept as a file, so it survives reboots,
    /// Wi-Fi off and preference resets.
    @discardableResult
    func activate(_ text: String) -> Result<License, License.Problem> {
        let result = License.verify(text, appMajor: Self.appMajor)
        if case .success = result {
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? text.trimmingCharacters(in: .whitespacesAndNewlines).write(to: Self.licenceFile, atomically: true, encoding: .utf8)
            refresh()
        }
        return result
    }

    /// Removes the licence from this Mac, to move it to another (P1-13). Nothing else changes.
    func deactivate() {
        try? FileManager.default.removeItem(at: Self.licenceFile)
        refresh()
    }

    private func installedLicence() -> License? {
        guard let text = try? String(contentsOf: Self.licenceFile, encoding: .utf8),
              case .success(let licence) = License.verify(text, appMajor: Self.appMajor) else { return nil }
        return licence
    }

    /// The earliest start either record knows of; a date in the future is ignored.
    private var trialStarted: Date? {
        let fromFile = (try? String(contentsOf: Self.trialFile, encoding: .utf8))
            .flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.map(Date.init(timeIntervalSince1970:))
        let fromDefaults = defaults.object(forKey: Self.trialKey) as? Date
        return [fromFile, fromDefaults].compactMap { $0 }.filter { $0 <= Date() }.min()
    }

    private func recordTrialStart() {
        let start = trialStarted ?? Date()
        defaults.set(start, forKey: Self.trialKey)
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? String(start.timeIntervalSince1970).write(to: Self.trialFile, atomically: true, encoding: .utf8)
    }
}
