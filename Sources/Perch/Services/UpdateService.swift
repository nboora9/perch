import AppKit
import Combine
import CryptoKit
import Foundation

/// Keeps every shared copy of Perch updatable. Once a day (and at launch) it reads a small
/// signed feed; if a newer build is listed, it says so once on the island, and Install
/// downloads the installer, checks it against the feed, and opens it. The installer then
/// replaces Perch and reopens it.
///
/// The feed is `<payload>.<signature>` (base64url, Ed25519, the same shape as licences) so a
/// tampered feed or installer is refused. Signed with `scripts/publish-update.sh`, whose key
/// stays outside the repo. Until we have a Developer ID and Sparkle (P1-09), this is the path.
final class UpdateService: ObservableObject {
    static let shared = UpdateService()

    struct Release: Codable, Equatable {
        var version: String     // "0.9.0"
        var build: Int          // CFBundleVersion, compared to decide "newer"
        var pkg: String         // installer URL
        var sha256: String      // hex digest of the installer
        var notes: String?      // one line for the island and Settings
        var feed: String?       // where to look from now on, if the feed ever moves
    }

    struct Problem: Error { let message: String; init(_ m: String) { message = m } }

    enum Phase: Equatable { case idle, checking, upToDate, available(Release), downloading, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastChecked: Date?

    /// Ed25519 key the feed is signed with. Its private half is in ~/.perch-keys, never here.
    static let publicKey = "7BKXou9Wbt6gJlMWIh7PQ5DcWVesfeE46o3YTil3HN4"
    static let defaultFeed = "https://raw.githubusercontent.com/nboora9/perch-updates/main/latest.feed"

    private let defaults = UserDefaults.standard
    private var timer: Timer?

    var automatic: Bool {
        get { defaults.object(forKey: "checkForUpdates") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "checkForUpdates"); objectWillChange.send() }
    }

    private var feedURL: URL {
        URL(string: defaults.string(forKey: "updateFeed") ?? Self.defaultFeed)!
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// Launch: a first look after things settle, then about once a day. One small request.
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.automatic else { return }
            self.check(quietly: true)
        }
        let t = Timer(timeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            guard let self, self.automatic else { return }
            self.check(quietly: true)
        }
        t.tolerance = 3600
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Quietly: no "up to date" or error noise; only a found update is announced.
    func check(quietly: Bool = false) {
        if case .downloading = phase { return }
        phase = .checking
        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Perch/\(Self.currentVersion) (\(Self.currentBuild))", forHTTPHeaderField: "User-Agent")
        URLSession(configuration: .ephemeral).dataTask(with: request) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastChecked = Date()
                guard let data, (response as? HTTPURLResponse)?.statusCode == 200,
                      let text = String(data: data, encoding: .utf8),
                      let release = Self.verify(text) else {
                    PerchLog.shared.error("update check failed")
                    self.phase = quietly ? .idle : .failed("Couldn't reach the update server. Try again later.")
                    return
                }
                if let moved = release.feed, URL(string: moved) != nil { self.defaults.set(moved, forKey: "updateFeed") }
                if release.build > Self.currentBuild {
                    let isNew = self.defaults.integer(forKey: "announcedUpdateBuild") != release.build
                    self.phase = .available(release)
                    if isNew {
                        self.defaults.set(release.build, forKey: "announcedUpdateBuild")
                        NotificationCenter.default.post(name: .perchUpdateAvailable, object: nil)
                    }
                } else {
                    self.phase = .upToDate
                }
            }
        }.resume()
    }

    /// Downloads the installer, checks its digest against the signed feed, and opens it.
    func install() {
        guard case .available(let release) = phase, let url = URL(string: release.pkg) else { return }
        phase = .downloading
        URLSession(configuration: .ephemeral).downloadTask(with: url) { [weak self] temp, response, _ in
            let result: Result<URL, Problem> = {
                guard let temp, (response as? HTTPURLResponse)?.statusCode == 200,
                      let data = try? Data(contentsOf: temp) else { return .failure(Problem("The download didn't finish. Try again.")) }
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard digest == release.sha256.lowercased() else { return .failure(Problem("The download didn't match the signed release, so it wasn't opened.")) }
                let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Perch/Updates", isDirectory: true)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let dest = folder.appendingPathComponent("Install Perch \(release.version) (\(release.build)).pkg")
                try? FileManager.default.removeItem(at: dest)
                guard (try? data.write(to: dest)) != nil else { return .failure(Problem("Couldn't save the installer.")) }
                return .success(dest)
            }()
            DispatchQueue.main.async {
                switch result {
                case .success(let pkg):
                    self?.phase = .available(release)
                    NSWorkspace.shared.open(pkg)   // the installer explains the rest and reopens Perch
                case .failure(let problem):
                    PerchLog.shared.error("update install failed")
                    self?.phase = .failed(problem.message)
                }
            }
        }.resume()
    }

    /// Checks the feed's signature and reads the release, or returns nil.
    static func verify(_ text: String, publicKey: String = publicKey) -> Release? {
        let parts = text.filter { !$0.isWhitespace }.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let payload = Data(base64URL: String(parts[0])),
              let signature = Data(base64URL: String(parts[1])),
              let keyData = Data(base64URL: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              key.isValidSignature(signature, for: payload) else { return nil }
        return try? JSONDecoder().decode(Release.self, from: payload)
    }
}

extension Notification.Name {
    static let perchUpdateAvailable = Notification.Name("PerchUpdateAvailable")
}

