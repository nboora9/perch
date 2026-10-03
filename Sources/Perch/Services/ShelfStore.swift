import AppKit
import Combine
import UniformTypeIdentifiers

/// Something parked in the notch. Files dragged from Finder are only referenced; things
/// that arrive without a home of their own — a screenshot's floating thumbnail, an image
/// from a browser, a file promise — are kept in Perch's own Shelf folder (`owned`) until
/// they're removed from the shelf.
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let owned: Bool
    let icon: NSImage
    var name: String { url.lastPathComponent }

    init(id: UUID = UUID(), url: URL, owned: Bool) {
        self.id = id
        self.url = url
        self.owned = owned
        let icon: NSImage
        if owned, let image = NSImage(contentsOf: url), image.isValid {
            icon = image   // a screenshot shows as itself, not a generic PNG icon
        } else {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        }
        icon.size = NSSize(width: 64, height: 64)
        self.icon = icon
    }

    static func == (a: ShelfItem, b: ShelfItem) -> Bool { a.id == b.id }
}

/// Drag files onto the notch to stash them, drag them back out to move them on.
/// The list survives relaunches; Perch-held files are deleted only when removed.
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = [] { didSet { save() } }

    /// ~/Library/Application Support/Perch/Shelf — where promised files are received.
    static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Perch/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private struct Saved: Codable { let id: UUID; let path: String; let owned: Bool }
    private static let key = "shelfItems"

    init() {
        let saved = (UserDefaults.standard.data(forKey: Self.key))
            .flatMap { try? JSONDecoder().decode([Saved].self, from: $0) } ?? []
        items = saved.compactMap { s in
            let url = URL(fileURLWithPath: s.path)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return ShelfItem(id: s.id, url: url, owned: s.owned)
        }
        sweepOrphans()
    }

    /// A fresh, empty folder for one incoming item, so names never collide.
    static func newSlot() -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// How many more items Perch Free has room for; nil when the Shelf is unlimited.
    var freeRoom: Int? {
        LicenseStore.shared.allows(.unlimitedShelf) ? nil : max(Capability.freeShelfLimit - items.count, 0)
    }

    /// How many incoming items to take, and how many of the oldest to let go. Under the
    /// Perch Free cap nothing already on the Shelf is ever removed to make room (P1-31):
    /// new items are turned away instead. Otherwise the user's own limit applies, oldest
    /// out first.
    static func admit(current: Int, incoming: Int, userLimit: Int, freeCap: Int?) -> (accept: Int, evict: Int) {
        if let freeCap { return (min(incoming, max(freeCap - current, 0)), 0) }
        return (incoming, max(current + incoming - max(userLimit, 1), 0))
    }

    func add(_ urls: [URL], owned: Bool = false) {
        let fresh = urls.filter { url in !items.contains { $0.url == url } }
        let freeCap = LicenseStore.shared.allows(.unlimitedShelf) ? nil : Capability.freeShelfLimit
        let (accept, evict) = Self.admit(current: items.count, incoming: fresh.count,
                                         userLimit: Preferences.shared.shelfLimit, freeCap: freeCap)
        if accept < fresh.count {
            _ = LicenseStore.shared.check(.unlimitedShelf)
            // Copies Perch made for this drop and can't keep; the originals are untouched.
            if owned { fresh.dropFirst(accept).forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }
        }
        var next = items + fresh.prefix(accept).map { ShelfItem(url: $0, owned: owned) }
        next.prefix(evict).forEach(discard)
        next.removeFirst(min(evict, next.count))
        items = next
    }

    /// Keeps raw image data (a drag that carries pixels but no file) as a PNG on the shelf.
    func add(image: NSImage, name: String = "Image") {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        let stamp = Date().formatted(.dateTime.year().month().day().hour().minute().second())
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        let url = Self.newSlot().appendingPathComponent("\(name) \(stamp).png")
        guard (try? png.write(to: url)) != nil else { return }
        add([url], owned: true)
    }

    func remove(_ item: ShelfItem) {
        discard(item)
        items.removeAll { $0.id == item.id }
    }

    func clear() {
        items.forEach(discard)
        items.removeAll()
    }

    func reveal(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func open(_ item: ShelfItem) {
        NSWorkspace.shared.open(item.url)
    }

    /// Hands everything on the shelf to the AirDrop sharing service.
    func airdropAll() {
        guard !items.isEmpty else { return }
        let urls = items.map(\.url)
        guard let service = NSSharingService(named: .sendViaAirDrop) else { return }
        service.perform(withItems: urls)
    }

    // MARK: storage

    /// Deletes a Perch-held file (and its slot folder). Referenced files are never touched.
    private func discard(_ item: ShelfItem) {
        guard item.owned, item.url.path.hasPrefix(Self.folder.path) else { return }
        try? FileManager.default.removeItem(at: item.url.deletingLastPathComponent())
    }

    /// Slots no shelf item points at any more (e.g. after a crash) are cleared on launch.
    private func sweepOrphans() {
        let kept = Set(items.filter(\.owned).map { $0.url.deletingLastPathComponent().standardizedFileURL.path })
        let slots = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        for slot in slots where !kept.contains(slot.standardizedFileURL.path) {
            try? FileManager.default.removeItem(at: slot)
        }
    }

    private func save() {
        let saved = items.map { Saved(id: $0.id, path: $0.url.path, owned: $0.owned) }
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }
}
