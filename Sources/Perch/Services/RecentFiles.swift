import AppKit

/// What you just made on this Mac, for the empty Shelf to offer: the newest screenshot and
/// the newest download from the last half hour, found through Spotlight's index (so Perch
/// doesn't read your folders), plus the last link you copied when clipboard history is on.
/// It only looks while the empty Shelf is on screen.
final class RecentFiles: ObservableObject {
    static let shared = RecentFiles()

    struct Suggestion: Identifiable, Equatable {
        enum Kind { case screenshot, download, link }
        let kind: Kind
        let url: URL
        let date: Date
        var id: String { url.absoluteString }
        var name: String { kind == .link ? (url.host.map { $0 + url.path } ?? url.absoluteString) : url.lastPathComponent }
    }

    @Published private(set) var suggestions: [Suggestion] = []
    static let window: TimeInterval = 30 * 60

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var viewers = 0

    func attach() { viewers += 1; if viewers == 1 { start() } }
    func detach() { viewers = max(viewers - 1, 0); if viewers == 0 { stop() } }

    private func start() {
        let since = Date().addingTimeInterval(-Self.window) as NSDate
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.predicate = NSPredicate(format: "(kMDItemIsScreenCapture == 1 AND kMDItemFSCreationDate >= %@) OR (kMDItemDownloadedDate >= %@)", since, since)
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSCreationDateKey, ascending: false)]
        let center = NotificationCenter.default
        for name in [NSNotification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(center.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in self?.collect() })
        }
        query = q
        q.start()
        collect()
    }

    private func stop() {
        query?.stop()
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func collect() {
        var shot: Suggestion?, download: Suggestion?
        if let q = query {
            q.disableUpdates()
            defer { q.enableUpdates() }
            for case let item as NSMetadataItem in q.results {
                guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: path), !url.lastPathComponent.hasPrefix(".") else { continue }
                let created = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date ?? .distantPast
                if (item.value(forAttribute: "kMDItemIsScreenCapture") as? Bool) == true {
                    if shot == nil || created > shot!.date { shot = Suggestion(kind: .screenshot, url: url, date: created) }
                } else if let got = item.value(forAttribute: "kMDItemDownloadedDate") as? [Date] ?? (item.value(forAttribute: "kMDItemDownloadedDate") as? Date).map({ [$0] }),
                          let when = got.max() {
                    if download == nil || when > download!.date { download = Suggestion(kind: .download, url: url, date: when) }
                }
            }
        }
        var next = [shot, download].compactMap { $0 }
        if let link = Self.lastLink() { next.append(link) }
        if next != suggestions { suggestions = next }
    }

    /// The newest copied web link from the clipboard history, if it's recent.
    static func lastLink(now: Date = Date()) -> Suggestion? {
        guard Preferences.shared.clipboardHistory else { return nil }
        for clip in ClipboardStore.shared.clips where now.timeIntervalSince(clip.date) <= window {
            if case .text(let s) = clip.content, let url = webLink(s) {
                return Suggestion(kind: .link, url: url, date: clip.date)
            }
        }
        return nil
    }

    /// The text as a web address, if that's all it is.
    static func webLink(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(" "), !t.contains("\n"), let url = URL(string: t),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// Puts a suggestion on the Shelf. Files stay where they are; a link becomes a small
    /// .webloc file the Shelf owns, so it can be dragged into a browser or a message.
    static func park(_ s: Suggestion, on shelf: ShelfStore) {
        switch s.kind {
        case .screenshot, .download:
            shelf.add([s.url])
        case .link:
            let name = (s.url.host ?? "Link").replacingOccurrences(of: "/", with: "-")
            let file = ShelfStore.newSlot().appendingPathComponent("\(name).webloc")
            let plist: [String: Any] = ["URL": s.url.absoluteString]
            guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                  (try? data.write(to: file)) != nil else { return }
            shelf.add([file], owned: true)
        }
    }
}
