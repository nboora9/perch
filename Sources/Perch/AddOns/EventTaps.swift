import AppKit
import Carbon.HIToolbox

/// A Core Graphics event tap with a closure, for the add-ons. It exists only between
/// `start()` and `stop()`; with `ownThread` it runs on a thread of its own, so a busy main
/// thread never makes scrolling or typing lag.
final class EventTap {
    /// Return nil to swallow the event.
    typealias Handler = (CGEventType, CGEvent) -> CGEvent?

    private let mask: CGEventMask
    private let ownThread: Bool
    private let place: CGEventTapPlacement
    private let handler: Handler
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    var isActive: Bool { tap != nil }

    init(mask: CGEventMask, ownThread: Bool = false, place: CGEventTapPlacement = .headInsertEventTap,
         handler: @escaping Handler) {
        self.mask = mask
        self.ownThread = ownThread
        self.place = place
        self.handler = handler
    }

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = me.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let out = me.handler(type, event) else { return nil }
            return Unmanaged.passUnretained(out)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: place, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.source = source
        if ownThread {
            let ready = DispatchSemaphore(value: 0)
            let thread = Thread { [weak self] in
                let rl = CFRunLoopGetCurrent()
                self?.runLoop = rl
                CFRunLoopAddSource(rl, source, .commonModes)
                ready.signal()
                CFRunLoopRun()
            }
            thread.name = "Perch add-on tap"
            thread.qualityOfService = .userInteractive
            self.thread = thread
            thread.start()
            ready.wait()
        } else {
            runLoop = CFRunLoopGetMain()
            CFRunLoopAddSource(runLoop, source, .commonModes)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let runLoop, let source { CFRunLoopRemoveSource(runLoop, source, .commonModes) }
        CFMachPortInvalidate(tap)
        if ownThread, let runLoop { CFRunLoopStop(runLoop) }
        self.tap = nil
        source = nil
        runLoop = nil
        thread = nil
    }

    deinit { stop() }
}

/// System-wide shortcuts through Carbon hot keys: macOS delivers only the registered key
/// combinations to Perch, so nothing watches the rest of your typing. Registration is
/// exclusive, so a combination another registration already holds is reported, not hidden.
final class HotKeys: ObservableObject {
    static let shared = HotKeys()

    struct Combo: Hashable {
        let key: Int
        let modifiers: UInt32
    }

    typealias Registrar = (Combo, EventHotKeyID) -> (OSStatus, EventHotKeyRef?)

    /// Combinations whose last registration failed.
    @Published private(set) var failed: Set<Combo> = []

    private let registrar: Registrar
    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var fakeIDs: Set<UInt32> = []
    private var nextID: UInt32 = 1
    private var installed = false

    init(registrar: @escaping Registrar = HotKeys.carbon) { self.registrar = registrar }

    /// Carbon modifier masks.
    static let command = UInt32(cmdKey), option = UInt32(optionKey), control = UInt32(controlKey), shift = UInt32(shiftKey)

    /// The real registration, exclusive so conflicts are reported.
    static let carbon: Registrar = { combo, hotKeyID in
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(combo.key), combo.modifiers, hotKeyID, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &ref)
        return (status, ref)
    }

    /// Registers a shortcut; returns its id, or nil if it can't be registered (the combination
    /// is then recorded in `failed`).
    func register(key: Int, modifiers: UInt32, _ handler: @escaping () -> Void) -> UInt32? {
        installHandler()
        let combo = Combo(key: key, modifiers: modifiers)
        let id = nextID
        nextID += 1
        let (status, ref) = registrar(combo, EventHotKeyID(signature: OSType(0x50524348), id: id))   // "PRCH"
        guard status == noErr else {
            failed.insert(combo)
            return nil
        }
        if failed.contains(combo) { failed.remove(combo) }
        if let ref { refs[id] = ref } else { fakeIDs.insert(id) }
        handlers[id] = handler
        return id
    }

    func unregister(_ id: UInt32?) {
        guard let id else { return }
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        fakeIDs.remove(id)
        handlers[id] = nil
    }

    func unregister(_ ids: [UInt32]) { ids.forEach { unregister($0) } }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotKeys.shared.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
