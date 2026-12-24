import AppKit
import Carbon.HIToolbox

/// ⌃⌥N in a Finder window makes an empty text file in the folder you're looking at, selects
/// it and starts its rename, like Windows' New › Text Document. The shortcut is registered
/// only while Finder is in front, so ⌃⌥N stays free in every other app. Asking Finder which
/// folder is open needs permission to control Finder, asked the first time.
final class FinderNewFile {
    /// "untitled.txt" for 1, "untitled 2.txt" and so on for more.
    static func candidate(_ n: Int, base: String = "untitled", ext: String = "txt") -> String {
        n <= 1 ? "\(base).\(ext)" : "\(base) \(n).\(ext)"
    }

    /// First free name, comparing case-insensitively ("Untitled.txt" takes "untitled.txt"). Pure, for tests.
    static func uniqueName(base: String = "untitled", ext: String = "txt", taken: Set<String>) -> String {
        candidate(firstFree(base: base, ext: ext, taken: taken), base: base, ext: ext)
    }

    private static func fold(_ s: String) -> String { s.folding(options: .caseInsensitive, locale: nil) }

    private static func firstFree(base: String, ext: String, taken: Set<String>) -> Int {
        let folded = Set(taken.map(fold))
        var n = 1
        while folded.contains(fold(candidate(n, base: base, ext: ext))) { n += 1 }
        return n
    }

    #if DEBUG
    /// Test hook, called just before each exclusive create.
    var beforeCreate: ((URL) -> Void)?
    #endif

    private(set) var isOn = false
    private var hotKey: UInt32?
    private let front = FrontAppWatch()
    #if DEBUG
    private(set) var lastMade = ""
    #endif

    func start() {
        guard !isOn else { return }
        isOn = true
        front.onChange = { [weak self] app in
            guard let self else { return }
            if app?.bundleIdentifier == FrontAppWatch.finder {
                if self.hotKey == nil {
                    self.hotKey = HotKeys.shared.register(key: kVK_ANSI_N, modifiers: HotKeys.control | HotKeys.option) { [weak self] in
                        self?.request()
                    }
                }
            } else {
                HotKeys.shared.unregister(self.hotKey)
                self.hotKey = nil
            }
        }
        front.start()
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        front.stop()
        HotKeys.shared.unregister(hotKey)
        hotKey = nil
    }

    /// How long Finder gets to answer before the script gives up.
    static let scriptTimeout = 5

    /// AppleScript runs one at a time on this queue, never on the main thread: a busy Finder
    /// (copying to a slow share, say) can take its time without freezing the island.
    private static let queue = DispatchQueue(label: "perch.addon.newfile", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false

    /// Shown when making the file failed (set by the app to show it on the island).
    var onFailure: (String) -> Void = { AddOnCenter.shared.notify("New text file didn't work", $0) }

    /// What the shortcut does: makes the file off the main thread, then tells the user if it
    /// failed. A second press while one is still running is ignored.
    func request(folder: @escaping () -> URL? = FinderNewFile.finderFolder, rename: Bool = true,
                 done: ((URL?) -> Void)? = nil) {
        lock.lock()
        if busy { lock.unlock(); return }
        busy = true
        lock.unlock()
        Self.queue.async { [weak self] in
            let made = self.flatMap { me in folder().flatMap { me.makeFile(in: $0, rename: rename) } }
            DispatchQueue.main.async {
                guard let self else { return }
                self.lock.lock(); self.busy = false; self.lock.unlock()
                if made == nil { self.onFailure("Finder didn't answer in time, or that folder can't be written to.") }
                done?(made)
            }
        }
    }

    /// The folder of the frontmost Finder window (the Desktop when none is open). Call it off
    /// the main thread; it gives up after `scriptTimeout` seconds.
    static func finderFolder() -> URL? {
        let script = NSAppleScript(source: """
            with timeout of \(scriptTimeout) seconds
                tell application "Finder"
                    if (count of Finder windows) is 0 then return POSIX path of (desktop as alias)
                    return POSIX path of (target of front Finder window as alias)
                end tell
            end timeout
            """)
        var error: NSDictionary?
        guard let path = script?.executeAndReturnError(&error).stringValue, error == nil else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Posts Return after `delay`, but only if Finder is still in front when the delay is over;
    /// if the user switched app meanwhile, nothing is sent. Frontmost check and post are injectable for tests.
    static func pressReturnIfStillFinder(delay: TimeInterval = 0.25,
                                         frontmost: @escaping () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier },
                                         post: @escaping () -> Void = { KeyPoster.press(CGKeyCode(kVK_Return), flags: []) },
                                         queue: DispatchQueue = .main) {
        guard frontmost() == FrontAppWatch.finder else { return }
        queue.asyncAfter(deadline: .now() + delay) {
            guard frontmost() == FrontAppWatch.finder else { return }
            post()
        }
    }

    /// Makes the file in `folder` (or Finder's front folder), then selects it and starts its
    /// rename. Returns the new file. Waits on Finder, so not for the main thread: use `request`.
    @discardableResult
    func makeFile(in folder: URL? = nil, rename: Bool = true) -> URL? {
        guard let folder = folder ?? Self.finderFolder() else { return nil }
        // The listing is only a first guess (empty if the folder can't be listed); the
        // exclusive create below is what guarantees nothing is overwritten.
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        var n = Self.firstFree(base: "untitled", ext: "txt", taken: taken)
        var made: URL?
        for _ in 0..<10_000 {
            let url = folder.appendingPathComponent(Self.candidate(n))
            #if DEBUG
            beforeCreate?(url)
            #endif
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
            if fd >= 0 { close(fd); made = url; break }
            if errno == EEXIST { n += 1; continue }
            return nil
        }
        guard let url = made else { return nil }
        #if DEBUG
        lastMade = url.path
        #endif
        if rename {
            let escaped = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = NSAppleScript(source: "with timeout of \(Self.scriptTimeout) seconds\ntell application \"Finder\" to select (POSIX file \"\(escaped)\" as alias)\nend timeout")
            var error: NSDictionary?
            script?.executeAndReturnError(&error)
            // Return on a selected file starts its rename in Finder.
            if error == nil { Self.pressReturnIfStillFinder() }
        }
        return url
    }
}
