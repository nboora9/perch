import AppKit
import ApplicationServices

/// The Claude and ChatGPT apps have no hooks, so Perch watches their windows instead: while a
/// reply is being written they show a Stop button, and when it goes the reply is done.
///
/// Uses the Accessibility permission Perch already has, and only looks at buttons; it never
/// reads your conversations. A reply starts only after you send a message, so the app is
/// watched while it's in front (and for a little while after you leave it) or while a reply
/// is under way; an app sitting in the background costs nothing.
final class ChatAppWatch {
    /// A reply started or finished, with the app's process.
    var onEvent: (AgentEvent, Int32) -> Void = { _, _ in }

    private var timer: Timer?
    private var states: [Int32: AppState] = [:]

    private struct AppState {
        var replying = false
        /// Polls in a row without the Stop button, so a flicker isn't taken as done.
        var quietPolls = 0
        var startedAt: Date?
        /// Where the Stop button was last found, to look there first.
        var hint: AXUIElement?
        /// The composer the Stop button sat in: it outlives the button, so a new reply is
        /// usually found there without walking the whole window.
        var area: AXUIElement?
        var title: String?
    }

    /// When each app was last in front.
    private var lastFront: [Int32: Date] = [:]
    private var ticks = 0
    /// How long after leaving an app a reply you just sent is still caught.
    static let grace: TimeInterval = 4

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        states = [:]
        lastFront = [:]
    }

    private func poll() {
        guard AXIsProcessTrusted() else { return }
        ticks += 1
        let now = Date()
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let front { lastFront[front] = now }
        var alive: Set<Int32> = []
        for tool in AgentTool.chatApps {
            guard let bundle = tool.bundleID else { continue }
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundle) {
                let pid = app.processIdentifier
                alive.insert(pid)
                let replying = states[pid]?.replying ?? false
                let justLeft = pid != front && lastFront[pid].map { now.timeIntervalSince($0) < Self.grace } ?? false
                guard replying || pid == front || justLeft else { continue }
                // In front, waiting for you to send: the composer every second, the whole
                // window every third. Just left, or replying: the whole window if need be.
                check(app, tool: tool, pid: pid, walk: replying || justLeft || ticks % 3 == 0)
            }
        }
        states = states.filter { alive.contains($0.key) }
        lastFront = lastFront.filter { alive.contains($0.key) || now.timeIntervalSince($0.value) < Self.grace }
    }

    private func check(_ app: NSRunningApplication, tool: AgentTool, pid: Int32, walk: Bool) {
        var s = states[pid] ?? AppState()
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        // Claude is an Electron app: its page reaches Accessibility only when asked to.
        if tool == .claudeApp, states[pid] == nil {
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        let found = stopButton(in: root, hint: s.hint, area: s.area, walk: walk)
        s.hint = found
        if let found, let parent = Self.element(found, kAXParentAttribute) { s.area = parent }
        let session = "app-\(pid)"
        if found != nil {
            s.quietPolls = 0
            if !s.replying {
                s.replying = true
                s.startedAt = Date()
                s.title = Self.windowTitle(root)?.replacingOccurrences(of: "/", with: "∕")
                onEvent(AgentEvent(tool: tool, session: session, cwd: s.title, kind: .started), pid)
            }
        } else if s.replying {
            s.quietPolls += 1
            if s.quietPolls >= 2 {
                s.replying = false
                s.quietPolls = 0
                let title = Self.windowTitle(root)?.replacingOccurrences(of: "/", with: "∕") ?? s.title
                onEvent(AgentEvent(tool: tool, session: session, cwd: title,
                                   kind: .finished("Reply ready")), pid)
            }
        }
        states[pid] = s
    }

    // MARK: Accessibility

    /// Labels a reply's Stop button carries in these apps.
    static func isStopLabel(_ label: String) -> Bool {
        let l = label.lowercased().trimmingCharacters(in: .whitespaces)
        if l == "stop" { return true }
        return ["stop response", "stop generating", "stop streaming", "stop responding", "stop answering", "stop reply"]
            .contains { l.hasPrefix($0) }
    }

    private func stopButton(in root: AXUIElement, hint: AXUIElement?, area: AXUIElement?, walk: Bool) -> AXUIElement? {
        if let near = hint.flatMap({ Self.element($0, kAXParentAttribute) }) ?? area,
           let found = search(near, depth: 0, maxDepth: 4, budget: 200) {
            return found
        }
        guard walk, let windows = Self.attribute(root, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        for w in windows {
            if let found = search(w, depth: 0, maxDepth: 40, budget: 4000) { return found }
        }
        return nil
    }

    private var budgetLeft = 0

    private func search(_ element: AXUIElement, depth: Int, maxDepth: Int, budget: Int) -> AXUIElement? {
        if depth == 0 { budgetLeft = budget }
        budgetLeft -= 1
        guard budgetLeft > 0, depth <= maxDepth else { return nil }
        let role = Self.attribute(element, kAXRoleAttribute) as? String
        if role == kAXButtonRole as String {
            for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute] {
                if let label = Self.attribute(element, key) as? String, Self.isStopLabel(label) { return element }
            }
            return nil
        }
        // Text holds no buttons; skip it without asking for children.
        if role == kAXStaticTextRole as String || role == kAXImageRole as String { return nil }
        guard let children = Self.attribute(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        // The composer and its buttons sit at the bottom: look there first.
        for child in children.reversed() {
            if let found = search(child, depth: depth + 1, maxDepth: maxDepth, budget: budget) { return found }
        }
        return nil
    }

    private static func windowTitle(_ root: AXUIElement) -> String? {
        guard let w = element(root, kAXFocusedWindowAttribute),
              let t = attribute(w, kAXTitleAttribute) as? String else { return nil }
        let title = t.trimmingCharacters(in: .whitespaces)
        return title.isEmpty || ["Claude", "ChatGPT"].contains(title) ? nil : title
    }

    private static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
        return value
    }

    #if DEBUG
    /// Test channel: every button label in an app's windows, to learn what its Stop button says.
    static func buttonLabels(bundle: String) -> [String] {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return ["not running"] }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var out: [String] = []
        var budget = 6000
        func walk(_ e: AXUIElement, _ depth: Int) {
            budget -= 1
            guard budget > 0, depth < 45 else { return }
            if attribute(e, kAXRoleAttribute) as? String == kAXButtonRole as String {
                let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
                    .compactMap { attribute(e, $0) as? String }.filter { !$0.isEmpty }.joined(separator: " | ")
                out.append(label.isEmpty ? "(unlabelled)" : label)
            }
            for c in (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, depth + 1) }
        }
        for w in (attribute(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(w, 0) }
        return out
    }
    #endif
}
