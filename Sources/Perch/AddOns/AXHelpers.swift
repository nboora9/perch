import AppKit

/// What an Accessibility read said. `absent` means the app answered "nothing there"; `unknown`
/// means it did not answer (timeout, error). Unknown never makes Perch act.
enum AXRead<T> { case value(T), absent, unknown }

/// The raw Accessibility calls, so tests can swap in a fake.
struct AXBackend {
    var setTimeout: (AXUIElement, Float) -> Void
    var copy: (AXUIElement, String) -> (AXError, AnyObject?)
    var set: (AXUIElement, String, AnyObject) -> AXError
    var perform: (AXUIElement, String) -> AXError
    /// Registers a notification (this sends a message to the target app and waits for its answer).
    var observe: (AXObserver, AXUIElement, String, UnsafeMutableRawPointer?) -> AXError = { _, _, _, _ in .success }

    static let live = AXBackend(
        setTimeout: { _ = AXUIElementSetMessagingTimeout($0, $1) },
        copy: { el, attr in
            var v: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(el, attr as CFString, &v)
            return (err, v)
        },
        set: { AXUIElementSetAttributeValue($0, $1 as CFString, $2) },
        perform: { AXUIElementPerformAction($0, $1 as CFString) },
        observe: { AXObserverAddNotification($0, $1, $2 as CFString, $3) })
}

/// Accessibility helpers the add-ons share; the only file that calls AXUIElement* to read or
/// write. Every element gets a short timeout before use (including elements read from other
/// elements), so an app that has stopped answering can't stall Perch.
enum AX {
    static let timeout: Float = 0.25
    /// Internal; only AccessibilityTimeoutTests swaps it. Reads and writes go through a lock:
    /// the struct holds several closures, and a read racing a swap (Accessibility work runs on
    /// background queues while a test swaps the backend) could see a torn value and crash.
    /// The app itself never swaps it.
    static var backend: AXBackend {
        get { backendLock.lock(); defer { backendLock.unlock() }; return storedBackend }
        set { backendLock.lock(); storedBackend = newValue; backendLock.unlock() }
    }
    private static let backendLock = NSLock()
    private nonisolated(unsafe) static var storedBackend = AXBackend.live

    static func adopt(_ el: AXUIElement) -> AXUIElement {
        backend.setTimeout(el, timeout)
        return el
    }

    /// Registers for a notification on `el`. The element gets the short timeout first: adding
    /// an observer waits for the target app's answer, like a read. True if registered.
    @discardableResult
    static func observe(_ observer: AXObserver, _ el: AXUIElement, _ name: String, _ ref: UnsafeMutableRawPointer?) -> Bool {
        backend.observe(observer, adopt(el), name, ref) == .success
    }

    static func app(_ pid: pid_t) -> AXUIElement { adopt(AXUIElementCreateApplication(pid)) }

    static func read(_ el: AXUIElement, _ attr: String) -> AXRead<AnyObject> {
        let (err, v) = backend.copy(el, attr)
        switch err {
        case .success: return v.map { .value($0) } ?? .absent
        case .noValue, .attributeUnsupported: return .absent
        default: return .unknown
        }
    }

    static func element(_ el: AXUIElement, _ attr: String) -> AXRead<AXUIElement> {
        switch read(el, attr) {
        case .value(let v):
            guard CFGetTypeID(v) == AXUIElementGetTypeID() else { return .unknown }
            return .value(adopt(v as! AXUIElement))   // swiftlint:disable:this force_cast
        case .absent: return .absent
        case .unknown: return .unknown
        }
    }

    static func elements(_ el: AXUIElement, _ attr: String) -> AXRead<[AXUIElement]> {
        switch read(el, attr) {
        case .value(let v):
            guard let list = v as? [AXUIElement] else { return .unknown }
            return .value(list.map(adopt))
        case .absent: return .absent
        case .unknown: return .unknown
        }
    }

    // MARK: Existing callers: unknown becomes nil or []

    static func value(_ el: AXUIElement, _ attribute: String) -> AnyObject? {
        if case .value(let v) = read(el, attribute) { return v }
        return nil
    }

    static func string(_ el: AXUIElement, _ attribute: String) -> String? { value(el, attribute) as? String }

    static func windows(_ pid: pid_t) -> [AXUIElement] {
        if case .value(let list) = elements(app(pid), kAXWindowsAttribute) { return list }
        return []
    }

    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = value(el, kAXPositionAttribute), let s = value(el, kAXSizeAttribute) else { return nil }
        return rect(position: p, size: s)
    }

    /// Position and size as AXValues; nil if they aren't.
    static func rect(position p: AnyObject, size s: AnyObject) -> CGRect? {
        guard CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        // swiftlint:disable force_cast
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        // swiftlint:enable force_cast
        return CGRect(origin: point, size: size)
    }

    @discardableResult
    static func set(_ el: AXUIElement, _ attr: String, _ v: AnyObject) -> Bool {
        backend.set(adopt(el), attr, v) == .success
    }

    @discardableResult
    static func perform(_ el: AXUIElement, _ action: String) -> Bool {
        backend.perform(adopt(el), action) == .success
    }

    @discardableResult
    static func setFrame(_ el: AXUIElement, _ rect: CGRect) -> Bool {
        var origin = rect.origin, size = rect.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return false }
        // Size, move, size again: a window clamped by its old screen gets its full size.
        set(el, kAXSizeAttribute, s)
        let moved = set(el, kAXPositionAttribute, p)
        let sized = set(el, kAXSizeAttribute, s)
        return moved && sized
    }

    /// The focused window of the app in front.
    static func focusedWindow() -> AXUIElement? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        if case .value(let w) = element(app(front.processIdentifier), kAXFocusedWindowAttribute) { return w }
        return windows(front.processIdentifier).first
    }

    // MARK: Three-state answers

    /// How many document windows the app has; nil = unknown.
    static func documentWindowCount(_ pid: pid_t) -> Int? {
        guard case .value(let list) = elements(app(pid), kAXWindowsAttribute) else { return nil }
        var count = 0
        for w in list {
            let (err, v) = backend.copy(w, kAXSubroleAttribute)
            switch err {
            case .success, .noValue, .attributeUnsupported:
                if QuitOnLastWindow.countsAsWindow(subrole: v as? String) { count += 1 }
            case .invalidUIElement:
                continue   // already gone
            default:
                return nil
            }
        }
        return count
    }

    /// Whether the app is typing into a text field right now; nil = unknown.
    static func isEditingText(pid: pid_t) -> Bool? {
        switch element(app(pid), kAXFocusedUIElementAttribute) {
        case .unknown: return nil
        case .absent: return false
        case .value(let focused):
            switch read(focused, kAXRoleAttribute) {
            case .unknown: return nil
            case .absent: return false
            case .value(let r):
                let role = r as? String ?? ""
                return role == kAXTextFieldRole || role == kAXTextAreaRole || role == "AXComboBox" || role == "AXSearchField"
            }
        }
    }
}
