import AppKit
import Combine

/// Something an agent did that may deserve the notch: a result, a question, a request.
struct AgentCard: Identifiable, Equatable {
    enum Kind: Equatable { case approval, done, failed, question }
    let id = UUID()
    let kind: Kind
    var session: AgentSession
    /// For an approval: which request the buttons answer.
    var approvalID: UUID?
    /// For an approval: the tool it wants to use ("Bash", "Edit").
    var action: String?

    static func == (a: AgentCard, b: AgentCard) -> Bool { a.id == b.id && a.session == b.session }
}

/// Follows every connected agent: who's working, who's waiting for you, what finished.
/// Main thread only.
final class AgentCenter: ObservableObject {
    static let shared = AgentCenter()

    @Published private(set) var ledger = AgentLedger()
    /// Requests waiting for Allow or Deny from the notch.
    @Published private(set) var approvals: [Approval] = []
    /// When each tool was last heard from, so Settings can say it's working.
    @Published private(set) var lastHeard: [AgentTool: Date] = [:]

    struct Approval: Identifiable, Equatable {
        let id = UUID()
        let session: String
        let tool: AgentTool
        let action: String
        let detail: String
        let asked: Date
        fileprivate let connection: AgentConnection
        static func == (a: Approval, b: Approval) -> Bool { a.id == b.id }
    }

    /// Something worth showing happened. The controller decides whether the notch opens.
    var onCard: (AgentCard) -> Void = { _ in }
    /// A request was answered or withdrawn: a card showing it should go.
    var onApprovalGone: (UUID) -> Void = { _ in }

    private let server = AgentSocketServer()
    private let chatWatch = ChatAppWatch()
    private var observers: [NSObjectProtocol] = []
    private var tick: Timer?
    private let prefs = Preferences.shared

    var isListening: Bool { server.isListening }

    func start() {
        AgentLink.writeLauncher()
        server.onMessage = { [weak self] envelope, connection in self?.receive(envelope, connection: connection) }
        server.start()
        chatWatch.onEvent = { [weak self] event, pid in self?.apply(event, host: (event.tool.bundleID, pid)) }
        updateChatWatch()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.cameToFront(app)
        })
        // Results drop off after a while even when nothing else happens.
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.ledger.prune(Date()) }
        RunLoop.main.add(t, forMode: .common)
        tick = t
    }

    func stop() {
        server.stop()
        chatWatch.stop()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        tick?.invalidate()
        for a in approvals { a.connection.reply(nil) }
        approvals = []
    }

    /// The chat apps are watched only while that's switched on, and only while they run.
    func updateChatWatch() {
        if prefs.isOn(.agents), prefs.agentsWatchChatApps { chatWatch.start() } else { chatWatch.stop() }
    }

    // MARK: events

    private func receive(_ envelope: [String: Any], connection: AgentConnection) {
        guard let tool = (envelope["tool"] as? String).flatMap(AgentTool.init(rawValue:)),
              let payload = envelope["payload"] as? [String: Any],
              prefs.isOn(.agents), let event = AgentHookParser.parse(tool: tool, payload) else {
            connection.reply(nil)
            return
        }
        lastHeard[tool] = Date()
        let host = Self.host(among: (envelope["ancestors"] as? [Int]) ?? [])

        guard case .needsApproval(let action, let detail) = event.kind else {
            connection.reply(nil)
            apply(event, host: host)
            return
        }
        // Allow and Deny from the notch are off, or you're already in the app it runs in:
        // its own prompt asks, and the notch only shows that it's waiting.
        let session = apply(event, host: host, announce: false)
        let answerable = prefs.agentsApproveFromNotch && !Self.isFront(host.pid, bundle: host.bundle)
        guard answerable, let session else {
            connection.reply(nil)
            if let session { announce(AgentCard(kind: .question, session: session, action: action)) }
            return
        }
        let approval = Approval(session: session.id, tool: tool, action: action, detail: detail, asked: Date(), connection: connection)
        connection.onClose = { [weak self] in self?.withdraw(approval.id) }
        approvals.append(approval)
        announce(AgentCard(kind: .approval, session: session, approvalID: approval.id, action: action))
    }

    @discardableResult
    private func apply(_ event: AgentEvent, host: (bundle: String?, pid: Int32?), announce shows: Bool = true) -> AgentSession? {
        let before = ledger.sessions.first { $0.id == event.key }
        let session = ledger.apply(event, host: host)
        // A new turn or an ended session: any request it had is over.
        switch event.kind {
        case .started, .resumed, .finished, .failed, .ended:
            for a in approvals where a.session == event.key { a.connection.reply(nil); drop(a.id) }
        default: break
        }
        guard shows, let session else { return session }
        switch event.kind {
        case .finished:
            // Only a turn that was seen starting (or a script's one-off) is news.
            if before?.state != .done || event.tool == .script { announce(AgentCard(kind: .done, session: session)) }
        case .failed:
            announce(AgentCard(kind: .failed, session: session))
        case .needsInput:
            announce(AgentCard(kind: .question, session: session))
        default: break
        }
        return session
    }

    private func announce(_ card: AgentCard) { onCard(card) }

    // MARK: answering

    func approval(_ id: UUID?) -> Approval? { approvals.first { $0.id == id } }

    /// Allow or Deny from the notch.
    func answer(_ id: UUID, allow: Bool) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        a.connection.onClose = {}
        a.connection.reply(AgentHookConfig.decision(allow: allow, tool: a.tool))
        drop(id)
        ledger.resume(a.session)   // allowed or not, it carries on
    }

    /// Hands a request back to the tool's own prompt (you went to it, or it timed out).
    private func release(_ id: UUID) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        a.connection.onClose = {}
        a.connection.reply(nil)
        drop(id)
    }

    /// The hook went away unanswered: it was answered in the tool, or the tool stopped. Either
    /// way it isn't waiting for you any more.
    private func withdraw(_ id: UUID) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        drop(id)
        if !approvals.contains(where: { $0.session == a.session }) { ledger.resume(a.session) }
    }

    private func drop(_ id: UUID) {
        approvals.removeAll { $0.id == id }
        onApprovalGone(id)
    }

    /// You went to the app an agent is waiting in: its own prompt takes over from the notch.
    private func cameToFront(_ app: NSRunningApplication) {
        for a in approvals {
            guard let s = ledger.sessions.first(where: { $0.id == a.session }) else { continue }
            if s.hostPID == app.processIdentifier || (s.hostPID == nil && s.hostBundle == app.bundleIdentifier) { release(a.id) }
        }
    }

    // MARK: opening

    /// Brings forward the app the agent runs in, and counts its result as seen.
    func open(_ sessionID: String) {
        guard let s = ledger.sessions.first(where: { $0.id == sessionID }) else { return }
        ledger.markSeen(sessionID)
        if let pid = s.hostPID, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        } else if let bundle = s.hostBundle ?? s.tool.bundleID,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func markAllSeen() { ledger.markSeen() }
    func markSeen(_ sessionID: String) { ledger.markSeen(sessionID) }
    func remove(_ sessionID: String) { ledger.remove(sessionID) }

    // MARK: hosts

    /// The app among a hook's ancestors: Terminal, VS Code, the Claude app.
    static func host(among ancestors: [Int]) -> (bundle: String?, pid: Int32?) {
        for pid in ancestors {
            if let app = NSRunningApplication(processIdentifier: pid_t(pid)), app.activationPolicy == .regular {
                return (app.bundleIdentifier, app.processIdentifier)
            }
        }
        return (nil, nil)
    }

    static func isFront(_ pid: Int32?, bundle: String?) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if let pid { return front.processIdentifier == pid }
        return bundle != nil && front.bundleIdentifier == bundle
    }

    /// Whether you're looking at the app this session runs in right now.
    func isWatched(_ session: AgentSession) -> Bool {
        Self.isFront(session.hostPID, bundle: session.hostBundle ?? session.tool.bundleID)
    }

    // MARK: counts for the resting island

    var working: Int { ledger.working }
    var waiting: Int { ledger.waiting }
    var unseenDone: Int { ledger.unseenDone }
    var hasAnything: Bool { !ledger.sessions.isEmpty }
    /// Something to show on the resting island: working, waiting, or a result not yet seen.
    var isActive: Bool { working > 0 || waiting > 0 || unseenDone > 0 }

    #if DEBUG || ENERGY_PROBE
    /// Test channel: feeds a hook payload in as if a hook had sent it.
    func inject(tool: AgentTool, payload: [String: Any], host: (bundle: String?, pid: Int32?) = (nil, nil)) {
        guard let event = AgentHookParser.parse(tool: tool, payload) else { return }
        lastHeard[tool] = Date()
        apply(event, host: host)
    }
    #endif
}
