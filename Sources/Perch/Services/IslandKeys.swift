import AppKit

/// Keyboard access to an island opened from the keyboard (⌃⌥I or ⌃⌥C), without taking focus
/// from the app you're in (P1-21). A key tap that exists only while that island is open and
/// lets through every key except the few it uses:
///   ← → pages (in Controls: volume)   ↑ ↓ brightness in Controls   Space play/pause   Esc close.
/// It stops itself the moment the island closes, however it closes.
final class IslandKeys {
    enum Key { case left, right, up, down, space, escape }

    /// Return true when the key was used (it's then swallowed).
    var onKey: (Key) -> Bool = { _ in false }
    /// Asked on every key; false ends the session (the island has closed).
    var stillOpen: () -> Bool = { false }
    /// Any other key: you're typing in your app again. The key goes through; the session ends.
    var onOtherKey: () -> Void = {}

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isActive: Bool { tap != nil }
    #if DEBUG
    private(set) var seen = 0
    private(set) var last = ""
    #endif

    func start() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<IslandKeys>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        #if DEBUG
        seen += 1
        #endif
        guard stillOpen() else {
            DispatchQueue.main.async { self.stop() }
            return Unmanaged.passUnretained(event)
        }
        // Only bare keys; anything with ⌘ ⌥ ⌃ belongs to the app in front.
        let mods = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
        guard mods.isEmpty else {
            // ⌃⌥ is Perch's own hotkey family (⌃⌥I, ⌃⌥C); its handler decides. Anything else ends it.
            if !mods.contains([.maskControl, .maskAlternate]) { DispatchQueue.main.async { self.onOtherKey() } }
            return Unmanaged.passUnretained(event)
        }
        let key: Key?
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case 123: key = .left
        case 124: key = .right
        case 126: key = .up
        case 125: key = .down
        case 49: key = .space
        case 53: key = .escape
        default: key = nil
        }
        guard let key else {
            DispatchQueue.main.async { self.onOtherKey() }
            return Unmanaged.passUnretained(event)
        }
        let used = onKey(key)
        #if DEBUG
        last = "type=\(type.rawValue) code=\(event.getIntegerValueField(.keyboardEventKeycode)) mods=\(mods.rawValue) key=\(key) used=\(used)"
        #endif
        return used ? nil : Unmanaged.passUnretained(event)
    }
}
