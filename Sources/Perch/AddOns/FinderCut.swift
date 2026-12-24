import AppKit

/// INACTIVE in this release (REQ-43): Cut and paste is deferred, switched off and hidden. This file
/// describes the behaviour planned for a later release.
///
/// Cut and paste for files in Finder: ⌘X puts Finder's selection on the clipboard and remembers it was a cut;
/// the next ⌘V is swallowed and Finder is asked to move those files into the open folder
/// (the same result as Move Item Here, without posting keys). While you rename a file, ⌘X and
/// ⌘V stay ordinary text cut and paste. The key tap exists only while Finder is in front.
final class FinderCut {
    enum Decision: Equatable { case pass, cut, move }

    /// What ⌘X or ⌘V should do. Pure, so it can be tested.
    static func decide(key: Int64, flags: CGEventFlags, editingText: Bool,
                       cutPending: Bool, clipboardUnchanged: Bool) -> Decision {
        let mods = flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        guard mods == .maskCommand, !editingText else { return .pass }
        switch key {
        case 7: return .cut                                                     // X
        case 9: return cutPending && clipboardUnchanged ? .move : .pass         // V
        default: return .pass
        }
    }

    private(set) var isOn = false
    /// A cut is waiting for ⌘V, and the clipboard change count it made. The key tap reads it
    /// on its own thread and the main thread writes it, so access goes through the lock.
    private let lock = NSLock()
    private var _pending: Int?
    private var _finderPID: pid_t?
    private(set) var pendingChangeCount: Int? {
        get { lock.lock(); defer { lock.unlock() }; return _pending }
        set { lock.lock(); _pending = newValue; lock.unlock() }
    }
    /// Finder's process id while it is in front (set on main, read by the tap).
    private var finderPID: pid_t? {
        get { lock.lock(); defer { lock.unlock() }; return _finderPID }
        set { lock.lock(); _finderPID = newValue; lock.unlock() }
    }
    private let front = FrontAppWatch()
    /// On a thread of its own, like the mouse tap, so a busy main thread never makes typing in
    /// Finder lag. Only the clipboard check and the key press wait on main. Key-up is watched
    /// too, so a held ⌘X or ⌘V can be recognised as one press.
    private lazy var tap = EventTap(mask: CGEventMask((1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)), ownThread: true) { [weak self] type, event in
        self?.handle(type, event) ?? event
    }

    /// Starting and stopping the key tap; tests replace them so no real tap is made.
    var startTap: () -> Void = {}
    var stopTap: () -> Void = {}
    private var tapInstalled = false

    init() {
        startTap = { [unowned self] in self.tap.start() }
        stopTap = { [unowned self] in self.tap.stop() }
    }

    /// Whether the key tap is wanted now (Finder in front); at most one tap ever exists.
    var tapWanted: Bool { tapInstalled }

    func start() {
        guard !isOn else { return }
        isOn = true
        front.onChange = { [weak self] app in
            self?.frontChanged(isFinder: app?.bundleIdentifier == FrontAppWatch.finder, pid: app?.processIdentifier)
        }
        front.start()
    }

    /// The front app changed. The tap is installed once on entering Finder (activating Finder
    /// again changes nothing) and removed on leaving it.
    func frontChanged(isFinder: Bool, pid: pid_t?) {
        if isFinder {
            finderPID = pid
            guard !tapInstalled else { return }
            tapInstalled = true
            startTap()
        } else {
            if tapInstalled { stopTap() }
            tapInstalled = false
            finderPID = nil
            clearHeld()
        }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        front.stop()
        if tapInstalled { stopTap() }
        tapInstalled = false
        finderPID = nil
        pendingChangeCount = nil
        clearHeld()
    }

    /// Keys whose key-down Perch swallowed and whose key-up has not come yet. While a key is
    /// here, its auto-repeats and its key-up are swallowed too: the cut or move already
    /// happened, and a repeat that reached Finder would paste a second time.
    private var held: Set<Int64> = []
    private func clearHeld() { lock.lock(); held.removeAll(); lock.unlock() }

    enum Route: Equatable { case pass, swallow, cut, move }

    /// What to do with one key event. `editingText` and `clipboardUnchanged` are asked only
    /// for a fresh ⌘X or ⌘V press.
    func route(type: CGEventType, key: Int64, flags: CGEventFlags, autorepeat: Bool,
               editingText: () -> Bool, clipboardUnchanged: () -> Bool) -> Route {
        guard key == 7 || key == 9 else { return .pass }
        lock.lock()
        let isHeld = held.contains(key)
        if type == .keyUp {
            held.remove(key)
            lock.unlock()
            return isHeld ? .swallow : .pass
        }
        lock.unlock()
        if autorepeat { return isHeld ? .swallow : .pass }
        guard flags.contains(.maskCommand) else { return .pass }
        // ⌘V is only ever ours with a cut waiting and the clipboard untouched: check that first,
        // so an ordinary paste never waits on Accessibility inside the tap.
        let pending = pendingChangeCount != nil
        let unchanged = key == 9 && !pending ? false : clipboardUnchanged()
        if key == 9 && !(pending && unchanged) { return .pass }
        let decision = Self.decide(key: key, flags: flags, editingText: editingText(),
                                   cutPending: pending, clipboardUnchanged: unchanged)
        switch decision {
        case .pass: return .pass
        case .cut, .move:
            lock.lock(); held.insert(key); lock.unlock()
            if decision == .move { pendingChangeCount = nil }
            return decision == .cut ? .cut : .move
        }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> CGEvent? {
        guard !KeyPoster.isOurs(event) else { return event }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        guard key == 7 || key == 9, let finderPID else { return event }
        let r = route(type: type, key: key, flags: event.flags,
                      autorepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
                      editingText: { Self.boundedEditing(pid: finderPID) },
                      clipboardUnchanged: { self.pendingChangeCount == NSPasteboard.general.changeCount })   // an integer read
        noteRoute(r)
        switch r {
        case .pass:
            return event
        case .swallow:
            return nil
        case .cut:
            // No key is posted: Finder is asked for its selection (off the tap's thread) and the
            // files are put on the clipboard here. An older cut is forgotten while this one runs.
            pendingChangeCount = nil
            Self.queue.async { [weak self] in _ = self?.performCut() }
            return nil
        case .move:
            // No key is posted: ⌘⌥V depends on flags that a held ⌘ can merge away, and a plain
            // ⌘V reaching Finder would copy while the move runs. Finder is asked to move the files.
            let urls = cutURLs
            Self.queue.async { [weak self] in self?.move(urls) }
            return nil
        }
    }

    /// The tap callback must answer fast or macOS delivers the key anyway (the tap times out
    /// and ⌘V would paste a copy). The Accessibility question gets `editingBudget` seconds on
    /// another thread; no answer in time counts as "editing text", so the key passes untouched.
    static let editingBudget: TimeInterval = 0.04
    static func boundedEditing(pid: pid_t, budget: TimeInterval = editingBudget,
                               ask: @escaping (pid_t) -> Bool? = { AX.isEditingText(pid: $0) }) -> Bool {
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInteractive).async {
            box.value = ask(pid) ?? true
            done.signal()
        }
        return done.wait(timeout: .now() + budget) == .success ? box.value : true
    }
    private final class Box: @unchecked Sendable { var value = true }

    // MARK: the cut

    /// Work that waits on the clipboard or on Finder, one at a time, never on main or the tap.
    private static let queue = DispatchQueue(label: "perch.addon.findercut", qos: .userInitiated)

    private var _urls: [URL] = []
    private var cutURLs: [URL] { lock.lock(); defer { lock.unlock() }; return _urls }

    /// What Finder says is selected.
    enum Selection: Equatable { case files([URL]), none, failed(String) }

    /// Asks Finder for its selection (on main, 5 s limit). Replaceable in tests.
    var readSelection: () -> Selection = FinderCut.finderSelection

    /// Puts the files on the clipboard as a copy would, and returns the resulting change count.
    /// Replaceable in tests, so they never touch the real clipboard.
    var writePasteboard: ([URL]) -> Int = { urls in
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
        return pb.changeCount
    }

    /// The cut: read Finder's selection, put those files on the clipboard, and remember the
    /// count that write made and the files. No selection or a failure means no cut. No keys posted.
    @discardableResult
    func performCut() -> Bool {
        pendingChangeCount = nil
        switch readSelection() {
        case .files(let urls) where !urls.isEmpty:
            let count = writePasteboard(urls)
            lock.lock(); _urls = urls; _lastCut = "ok \(urls.count) files"; lock.unlock()
            pendingChangeCount = count
            return true
        case .files, .none:
            noteCut("no selection")
        case .failed(let err):
            noteCut("failed: \(err)")
        }
        return false
    }

    static let selectionTimeout = 5

    static let selectionScript = """
        with timeout of \(selectionTimeout) seconds
            tell application "Finder"
                set out to {}
                repeat with a in (get selection as alias list)
                    set end of out to POSIX path of a
                end repeat
                return out
            end tell
        end timeout
        """

    private static func finderSelection() -> Selection {
        onMain {
            var error: NSDictionary?
            guard let script = NSAppleScript(source: selectionScript) else { return .failed("no script") }
            let d = script.executeAndReturnError(&error)
            if let error { return .failed("\(error[NSAppleScript.errorNumber] ?? "?") \(error[NSAppleScript.errorMessage] ?? "")") }
            let n = d.numberOfItems
            guard n > 0 else { return .none }
            let urls = (1...n).compactMap { d.atIndex($0)?.stringValue }.filter { !$0.isEmpty }
                .map { URL(fileURLWithPath: $0) }
            return urls.isEmpty ? .none : .files(urls)
        }
    }

    /// Shown when the move failed (set by the app to show it on the island).
    var onFailure: (String) -> Void = { AddOnCenter.shared.notify("Move didn't work", $0) }

    /// Runs the move script; replaceable in tests.
    var runScript: (String) -> Bool = FinderCut.execute

    /// Finder's target folder (front window, else the Desktop); nil if it can't be read.
    /// Replaceable in tests.
    var destinationFolder: () -> URL? = FinderCut.finderDestination

    /// What a paste will do with the cut files.
    struct Plan: Equatable {
        var toMove: [URL]
        /// Set when a file to move already has that name in the destination.
        var clash: String?
        /// Every file is already in the destination: nothing to do, and no notice.
        var allAlreadyThere: Bool { toMove.isEmpty && clash == nil }
    }

    private static func canonical(_ u: URL) -> String { u.resolvingSymlinksInPath().standardizedFileURL.path }

    /// Decides the move before it runs: files already in `destination` are left out, and a name
    /// already taken there is reported (never overwritten). Pure apart from reading the disk.
    static func plan(_ urls: [URL], into destination: URL, fileManager fm: FileManager = .default) -> Plan {
        let dest = canonical(destination)
        let others = urls.filter { canonical($0.deletingLastPathComponent()) != dest }
        for u in others {
            let target = destination.appendingPathComponent(u.lastPathComponent).path
            if (try? fm.attributesOfItem(atPath: target)) != nil { return Plan(toMove: others, clash: u.lastPathComponent) }
        }
        return Plan(toMove: others, clash: nil)
    }

    static func clashMessage(_ name: String) -> String { "A file named \u{201C}\(name)\u{201D} is already in that folder." }

    private var _lastRoute = "none", _lastMove = "none", _lastCut = "none"
    private func noteCut(_ s: String) { lock.lock(); _lastCut = s; lock.unlock() }
    private func noteRoute(_ r: Route) {
        lock.lock(); _lastRoute = "\(r) @ \(Date().timeIntervalSince1970)"; lock.unlock()
    }
    private func noteMove(_ s: String) { lock.lock(); _lastMove = s; lock.unlock() }

    private func move(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        var toMove = urls
        if let dest = destinationFolder() {
            let p = Self.plan(urls, into: dest)
            if p.allAlreadyThere {
                noteMove("skipped: already in that folder")   // pasted where they came from: nothing to do, forget the cut
                lock.lock(); _urls = []; lock.unlock()
                return
            }
            if let name = p.clash { noteMove("clash: \(name)"); onFailure(Self.clashMessage(name)); return }
            toMove = p.toMove
        }
        let ok = runScript(Self.moveScript(toMove))
        noteMove(ok ? "ok" : "failed: \(Self.lastScriptError)")
        if !ok {
            onFailure("Finder couldn't move the files here, or a file with that name is already there.")
        }
    }

    /// Asks Finder for the folder a move would go to.
    private static func finderDestination() -> URL? {
        let source = """
            tell application "Finder"
                if (count of Finder windows) is 0 then
                    return POSIX path of (desktop as alias)
                else
                    return POSIX path of ((target of front Finder window) as alias)
                end if
            end tell
            """
        return onMain {
            var error: NSDictionary?
            guard let path = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue, error == nil, !path.isEmpty
            else { return nil }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
    }

    /// Moves into the front Finder window's folder (the Desktop with none open). No "replacing":
    /// a name that is already taken is never overwritten.
    static func moveScript(_ urls: [URL]) -> String {
        let items = urls.map { "POSIX file \"" + escape($0.path) + "\"" }.joined(separator: ", ")
        return """
            with timeout of \(moveTimeout) seconds
                tell application "Finder"
                    if (count of Finder windows) is 0 then
                        set dest to (desktop as alias)
                    else
                        set dest to (target of front Finder window) as alias
                    end if
                    move {\(items)} to dest
                end tell
            end timeout
            """
    }

    static let moveTimeout = 120

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// The last AppleScript error (number and message), for diagnostics.
    private(set) static var lastScriptError = ""

    /// NSAppleScript is not thread-safe and belongs on the main thread: run it there (the caller
    /// is a background queue, so waiting on main is fine).
    private static func onMain<T>(_ work: () -> T) -> T {
        Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work)
    }

    private static func execute(_ source: String) -> Bool {
        onMain {
            var error: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
            lastScriptError = error.map { "\($0[NSAppleScript.errorNumber] ?? "?") \($0[NSAppleScript.errorMessage] ?? "")" } ?? ""
            return error == nil
        }
    }

    #if DEBUG
    /// For the test channel: the cut is pending.
    /// Diagnostics: the last key route with its time, and the last move's result. (Tap timeouts
    /// are counted by EventTap, not here.)
    var debugLastRoute: String { lock.lock(); defer { lock.unlock() }; return _lastRoute }
    var debugLastMoveResult: String { lock.lock(); defer { lock.unlock() }; return _lastMove }
    var debugLastCut: String { lock.lock(); defer { lock.unlock() }; return _lastCut }
    var debugPending: Bool { pendingChangeCount != nil }
    func setPendingForTest(_ count: Int?) { pendingChangeCount = count }
    func setCutURLsForTest(_ urls: [URL]) { lock.lock(); _urls = urls; lock.unlock() }
    func performMoveForTest() { move(cutURLs) }
    #endif
}
