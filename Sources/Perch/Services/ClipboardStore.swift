import AppKit
import Combine

/// The Shelf's clipboard: the last few things you copied, newest first, so an earlier copy is
/// a click away. Never a password: anything a password manager or macOS marks as concealed or
/// transient, anything copied in a password app, and anything shaped like a password is left
/// out. Recent clips live only in memory (gone when Perch quits). Pinned clips are chosen on
/// purpose, so they are kept on this Mac (owner-only files) and survive a restart.
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore(directory: ClipboardStore.defaultDirectory)

    struct Clip: Identifiable, Equatable {
        enum Content: Equatable {
            case text(String)
            case image(NSImage)
            case files([URL])
        }
        let id: UUID
        let content: Content
        let date: Date
        var pinned: Bool
        /// Bundle id of the frontmost app when this was copied (nil if unknown). Used by the
        /// exclusion list and "Don't record copies from <App>".
        var sourceApp: String?

        init(content: Content, id: UUID = UUID(), date: Date = Date(), pinned: Bool = false, sourceApp: String? = nil) {
            self.id = id; self.content = content; self.date = date; self.pinned = pinned; self.sourceApp = sourceApp
        }

        static func == (a: Clip, b: Clip) -> Bool { a.id == b.id && a.pinned == b.pinned }

        /// Same thing copied again (so it moves to the front instead of appearing twice).
        func sameContent(as other: Content) -> Bool {
            switch (content, other) {
            case (.text(let a), .text(let b)): return a == b
            case (.files(let a), .files(let b)): return a == b
            case (.image(let a), .image(let b)): return a.tiffRepresentation == b.tiffRepresentation
            default: return false
            }
        }

        /// A single web link (http, https, mailto, or a bare www. host): the seam for the type filter.
        var isLink: Bool {
            guard case .text(let s) = content else { return false }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, !t.contains(where: \.isWhitespace) else { return false }
            if t.lowercased().hasPrefix("www."), t.count > 4 { return true }
            guard let u = URL(string: t), let scheme = u.scheme?.lowercased() else { return false }
            return ["http", "https", "mailto"].contains(scheme)
        }

        enum Kind { case text, link, image, files }
        /// Computed from the content; nothing extra is stored.
        var kind: Kind {
            switch content {
            case .image: return .image
            case .files: return .files
            case .text: return isLink ? .link : .text
            }
        }
    }

    /// Recent (unpinned) copies, newest first. Memory only.
    @Published private(set) var recents: [Clip] = []
    /// Everything in history: pinned first, then recent. No duplicates. What the Shelf and
    /// Recent Files read.
    var clips: [Clip] { pinned + recents.filter { r in !pinned.contains { $0.id == r.id } } }
    /// Pinned copies, newest pin first. Kept out of `clipboardLimit`; saved on this Mac.
    @Published private(set) var pinned: [Clip] = []

    private var timer: Timer?
    private let pasteboard: NSPasteboard
    private var lastChange: Int
    private var subscriptions: Set<AnyCancellable> = []
    private let prefs = Preferences.shared
    private let directory: URL

    /// Where pins are saved: Application Support/Perch/Pinned.
    static var defaultDirectory: URL {
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Perch/Pinned", isDirectory: true)
    }

    /// `directory` is where pins are saved; tests pass a temporary one and their own pasteboard.
    init(directory: URL, pasteboard: NSPasteboard = .general) {
        self.directory = directory
        self.pasteboard = pasteboard
        self.lastChange = pasteboard.changeCount
        pinned = Self.loadPins(from: directory)
    }

    /// True while the clipboard is being watched (history on).
    var isWatching: Bool { timer != nil }

    func start() {
        prefs.$clipboardHistory.removeDuplicates().sink { [weak self] on in
            on ? self?.watch() : self?.stopWatching(clearing: true)
        }.store(in: &subscriptions)
        prefs.$clipboardLimit.sink { [weak self] limit in
            guard let self, self.recents.count > limit else { return }
            self.recents.removeLast(self.recents.count - limit)
        }.store(in: &subscriptions)
    }

    /// macOS has no "clipboard changed" event; its change count is one cheap read, checked
    /// twice a second only while clipboard history is on.
    func watch() {
        guard timer == nil else { return }
        lastChange = pasteboard.changeCount   // what was copied before stays out
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopWatching(clearing: Bool) {
        timer?.invalidate()
        timer = nil
        if clearing { recents = [] }
    }

    func check(frontApp: String? = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
               excluded: Set<String> = Set(WidgetOptions.shared.clipboardExcludedApps)) {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        guard let content = Self.capture(pasteboard, frontApp: frontApp, excluded: excluded) else { return }
        remember(content, sourceApp: frontApp)
    }

    func remember(_ content: Clip.Content, sourceApp: String? = nil) {
        // Something already pinned stays where it is rather than appearing twice.
        guard !pinned.contains(where: { $0.sameContent(as: content) }) else { return }
        var next = recents.filter { !$0.sameContent(as: content) }
        next.insert(Clip(content: content, sourceApp: sourceApp), at: 0)
        recents = Array(next.prefix(max(prefs.clipboardLimit, 1)))
    }

    func remove(_ clip: Clip) {
        recents.removeAll { $0.id == clip.id }
        if pinned.contains(where: { $0.id == clip.id }) {
            pinned.removeAll { $0.id == clip.id }
            savePins()
        }
    }

    /// Forgets the recent copies made in one app. Pins stay: they were chosen on purpose.
    func removeClips(from bundleID: String) {
        recents.removeAll { $0.sourceApp == bundleID }
    }

    /// Forgets recent copies. Pins stay; `clearPins()` removes those.
    func clear() { recents = [] }

    // MARK: pins

    func pin(_ clip: Clip) {
        guard !pinned.contains(where: { $0.id == clip.id }) else { return }
        recents.removeAll { $0.id == clip.id }
        var p = clip
        p.pinned = true
        pinned.insert(p, at: 0)
        savePins()
    }

    /// Back to the recent list (at the front), no longer saved.
    func unpin(_ clip: Clip) {
        guard let i = pinned.firstIndex(where: { $0.id == clip.id }) else { return }
        var c = pinned.remove(at: i)
        c.pinned = false
        recents = Array(([c] + recents.filter { !$0.sameContent(as: c.content) }).prefix(max(prefs.clipboardLimit, 1)))
        savePins()
    }

    func clearPins() {
        pinned = []
        savePins()
    }

    /// Puts a clip back on the clipboard, ready to paste. Never posts a key or pastes.
    func copy(_ clip: Clip, to target: NSPasteboard? = nil) {
        let pb = target ?? pasteboard
        pb.clearContents()
        switch clip.content {
        case .text(let s): pb.setString(s, forType: .string)
        case .image(let image): pb.writeObjects([image])
        case .files(let urls): pb.writeObjects(urls as [NSURL])
        }
        if pb === pasteboard {
            lastChange = pb.changeCount   // our own write isn't a new copy
            if !clip.pinned { remember(clip.content, sourceApp: clip.sourceApp) }   // but it is now the latest
        }
    }

    /// Clips whose text or file names contain `query`, ignoring case and accents. An empty
    /// query keeps everything.
    static func matching(_ clips: [Clip], query: String) -> [Clip] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return clips }
        func hit(_ s: String) -> Bool { s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return clips.filter { clip in
            switch clip.content {
            case .text(let s): return hit(s)
            case .files(let urls): return urls.contains { hit($0.lastPathComponent) }
            case .image: return false
            }
        }
    }

    /// The type filter and search together, in one place. Files show under All only.
    static func filtered(_ clips: [Clip], filter: ClipFilter, query: String) -> [Clip] {
        matching(clips.filter { filter.allows($0) }, query: query)
    }

    // MARK: saving pins (owner-only files on this Mac)

    private struct PinRecord: Codable {
        var id: UUID
        var date: Date
        var sourceApp: String?
        var kind: String          // "text", "files", "image"
        var text: String?
        var paths: [String]?
        var imageFile: String?
    }

    private var pinsFile: URL { directory.appendingPathComponent("pins.json") }

    /// Write to a temporary file in the same folder (owner-only), then swap it in, so a crash
    /// never leaves a half-written or missing file.
    @discardableResult
    private static func write(_ data: Data, to url: URL) -> Bool {
        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        do {
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
            return true
        } catch {
            try? fm.removeItem(at: tmp)
            return false
        }
    }

    private func savePins() {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var records: [PinRecord] = []
        var keep: Set<String> = ["pins.json"]
        for clip in pinned {
            var r = PinRecord(id: clip.id, date: clip.date, sourceApp: clip.sourceApp, kind: "text")
            switch clip.content {
            case .text(let s): r.text = s
            case .files(let urls): r.kind = "files"; r.paths = urls.map(\.path)
            case .image(let image):
                let name = clip.id.uuidString + ".png"
                if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    if !fm.fileExists(atPath: directory.appendingPathComponent(name).path) {
                        Self.write(png, to: directory.appendingPathComponent(name))
                    }
                    r.kind = "image"; r.imageFile = name; keep.insert(name)
                } else { continue }
            }
            records.append(r)
        }
        if let data = try? JSONEncoder().encode(records) { Self.write(data, to: pinsFile) }
        // Drop images of pins that no longer exist.
        for f in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] where f.hasSuffix(".png") && !keep.contains(f) {
            try? fm.removeItem(at: directory.appendingPathComponent(f))
        }
    }

    private static func loadPins(from directory: URL) -> [Clip] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("pins.json")),
              let records = try? JSONDecoder().decode([PinRecord].self, from: data) else { return [] }
        return records.compactMap { r in
            let content: Clip.Content
            switch r.kind {
            case "text": guard let t = r.text else { return nil }; content = .text(t)
            case "files": guard let p = r.paths, !p.isEmpty else { return nil }; content = .files(p.map { URL(fileURLWithPath: $0) })
            case "image":
                guard let f = r.imageFile, let img = NSImage(contentsOf: directory.appendingPathComponent(f)) else { return nil }
                content = .image(img)
            default: return nil
            }
            return Clip(content: content, id: r.id, date: r.date, pinned: true, sourceApp: r.sourceApp)
        }
    }

    // MARK: what may be kept

    /// Pasteboard markers that say "don't keep this" (nspasteboard.org): password managers set
    /// them on everything they copy, and macOS on secure fields.
    static let privateTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword", "de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping",
        "Pasteboard generator type", "net.antelle.keeweb",
    ]

    /// Apps whose copies are never kept, whatever they're marked.
    static let passwordApps: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx", "com.bitwarden.desktop", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal",
        "com.dashlane.Dashlane", "org.keepassxc.keepassxc", "com.keepersecurity.passwordmanager", "com.nordpass.macos.NordPass",
        "com.enpass.Enpass", "com.protonpass.mac",
    ]

    /// What a pasteboard holds, if it may be kept.
    /// Order: private types, password apps (neither can be switched off), the excluded list,
    /// then the password shape.
    static func capture(_ pb: NSPasteboard, frontApp: String?, excluded: Set<String> = []) -> Clip.Content? {
        let types = Set((pb.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: privateTypes) else { return nil }
        if let frontApp, passwordApps.contains(frontApp) { return nil }
        if let frontApp, excluded.contains(frontApp) { return nil }

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return .files(urls)
        }
        if let image = NSImage(pasteboard: pb), types.contains(NSPasteboard.PasteboardType.tiff.rawValue) || types.contains(NSPasteboard.PasteboardType.png.rawValue),
           !types.contains(NSPasteboard.PasteboardType.string.rawValue) {
            return .image(image)
        }
        if let text = pb.string(forType: .string) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !looksLikePassword(trimmed) else { return nil }
            return .text(text)
        }
        return nil
    }

    /// A single word with no spaces that mixes upper case, lower case, digits and symbols, the
    /// shape of a generated password or a key, and not a link, path or email address.
    static func looksLikePassword(_ s: String) -> Bool {
        guard (8...128).contains(s.count), !s.contains(where: \.isWhitespace) else { return false }
        if s.contains("://") || s.hasPrefix("/") || s.hasPrefix("~") || s.hasPrefix("www.") { return false }
        if s.contains("@"), s.contains("."), s.firstIndex(of: "@")! < s.lastIndex(of: ".")! { return false }   // an email address
        let upper = s.contains(where: \.isUppercase), lower = s.contains(where: \.isLowercase)
        let digit = s.contains(where: \.isNumber)
        let symbol = s.contains { !$0.isLetter && !$0.isNumber }
        // Long random tokens (API keys) with no symbols count too.
        let token = s.count >= 24 && upper && lower && digit
        return (upper && lower && digit && symbol) || token
    }
}

extension ClipboardStore: WidgetService {
    var isRunning: Bool { isWatching }
}

/// The tile's type filter.
enum ClipFilter: String, CaseIterable, Identifiable {
    case all = "All", text = "Text", links = "Links", images = "Images"
    var id: String { rawValue }

    func allows(_ clip: ClipboardStore.Clip) -> Bool {
        switch self {
        case .all: return true
        case .text: return clip.kind == .text
        case .links: return clip.kind == .link
        case .images: return clip.kind == .image
        }
    }

    /// The one line shown when nothing matches, saying what was asked.
    func emptyText(query: String) -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let noun: String
        switch self { case .all: noun = "copies"; case .text: noun = "text"; case .links: noun = "links"; case .images: noun = "images" }
        if q.isEmpty { return self == .all ? "Nothing here" : "Nothing here: no \(noun)" }
        return "Nothing here: no \(noun) match \u{201C}\(q)\u{201D}"
    }
}
