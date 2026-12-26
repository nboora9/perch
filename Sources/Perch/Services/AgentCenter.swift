import AppKit
import Combine

/// Something an agent did that may deserve the notch: a result, a question, a request.
struct AgentCard: Identifiable, Equatable {
    enum Kind: Equatable { case approval, done, failed, question, result(AgentNotice.Kind) }
    let id = UUID()
    let kind: Kind
    var session: AgentSession
    /// For an approval: which request the buttons answer.
    var approvalID: UUID?
    /// For an approval: the tool it wants to use ("Bash", "Edit").
    var action: String?

    static func == (a: AgentCard, b: AgentCard) -> Bool { a.id == b.id && a.session == b.session }

    /// A card for something that halts the agent (question, plan, form, idle wait from a hooked
    /// tool): it stays until the wait clears. Permission and script cards leave on their own.
    var halts: Bool {
        switch kind {
        case .question:
            return AgentTool.hooked.contains(session.tool) && [.question, .plan, .input, .idle].contains(session.wait?.kind)
        case .result(.needsDecision):
            // A decision card stays until it is put away.
            return session.notice?.pending == true
        default:
            return false
        }
    }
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
        fileprivate let channel: any AgentReplyChannel
        static func == (a: Approval, b: Approval) -> Bool { a.id == b.id }
    }

    /// Something worth showing happened. The controller decides whether the notch opens.
    var onCard: (AgentCard) -> Void = { _ in }
    /// A request was answered or withdrawn: a card showing it should go.
    var onApprovalGone: (UUID) -> Void = { _ in }
    /// A session's wait is over (answered, resumed, finished, ended): its card should go.
    var onWaitCleared: (_ sessionKey: String) -> Void = { _ in }
    /// A session's needs-decision notice is over (put away, new prompt, session end, host quit).
    var onDecisionCleared: (_ sessionKey: String) -> Void = { _ in }

    // Seams, so tests never look at the real front app, the real preference or real windows.
    var isFront: (_ pid: Int32?, _ bundle: String?) -> Bool = { AgentCenter.isFront($0, bundle: $1) }
    var approveFromNotch: () -> Bool = { Preferences.shared.agentsApproveFromNotch }
    var now: () -> Date = { Date() }
    var resultNoticesOn: () -> Bool = { Preferences.shared.agentsResultNotices }
    var activateHost: (_ bundle: String?, _ pid: Int32?) -> Void = { AgentCenter.activate(bundle: $0, pid: $1) }

    /// How long the hook waits for an answer before it gives up (AgentLink's deadline).
    static let hookTimeout: TimeInterval = 585
    /// A Stop that arrived while a request was open: shown when the request is gone.
    private var pendingStop: [String: (event: AgentEvent, host: (bundle: String?, pid: Int32?))] = [:]
    private var hostNames: [String: String] = [:]
    /// Sessions whose wait card was held back because you were looking at their app. Keys only.
    private var hiddenWhileWatched: Set<String> = []
    /// Hash of (type, title, text) -> when a notice was last shown. No text is kept.
    private var recentNotices: [Int: Date] = [:]
    static let repeatWindow: TimeInterval = 10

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
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.hostQuit(pid: app.processIdentifier, bundle: app.bundleIdentifier)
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
        for a in approvals { a.channel.onClose = {}; a.channel.reply(nil) }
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
              prefs.isOn(.agents) else {
            connection.reply(nil)
            return
        }
        handle(tool: tool, payload: payload, host: Self.host(among: (envelope["ancestors"] as? [Int]) ?? []), channel: connection)
    }

    /// One hook payload and the connection it came on. Shared with the debug injector.
    func handle(tool: AgentTool, payload: [String: Any], host: (bundle: String?, pid: Int32?), channel: any AgentReplyChannel) {
        if tool == .script {
            // A notice never gets a decision back (REQ-4).
            channel.reply(nil)
            receiveNotice(payload, host: host)
            return
        }
        guard let event = AgentHookParser.parse(tool: tool, payload) else {
            channel.reply(nil)
            return
        }
        lastHeard[tool] = Date()

        guard case .needsApproval(let action, let detail) = event.kind else {
            // A question or plan is answered in the app itself: no decision from Perch, ever.
            channel.reply(nil)
            AgentLog.note("event \(tool.rawValue) \(Self.name(event.kind)) src=\(Self.knownSource(payload["hook_event_name"])) host=\(host.bundle ?? "-")")
            apply(event, host: host)
            return
        }
        // Perch answers only when it really can. Otherwise the tool's own prompt asks at once
        // and the card says where to go.
        let session = apply(event, host: host, announce: false)
        let reason = AgentAnswerPolicy.check(tool: tool, hostBundle: host.bundle, channelOpen: channel.isOpen,
                                             approveFromNotch: approveFromNotch(), hostInFront: isFront(host.pid, host.bundle))
        AgentLog.note("request \(tool.rawValue) host=\(host.bundle ?? "-") reason=\(reason)")
        guard reason == .ok, let session else {
            channel.reply(nil)
            if let session { announce(AgentCard(kind: .question, session: session, action: action)) }
            return
        }
        let approval = Approval(session: session.id, tool: tool, action: action, detail: detail, asked: Date(), channel: channel)
        channel.onClose = { [weak self] in
            AgentLog.note("withdraw \(tool.rawValue) connection closed")
            self?.withdraw(approval.id)
        }
        approvals.append(approval)
        announce(AgentCard(kind: .approval, session: session, approvalID: approval.id, action: action))
    }

    /// The hook event's name for the log, only if it is one Perch knows; anything else is "-".
    static func knownSource(_ value: Any?) -> String {
        let known: Set<String> = ["UserPromptSubmit", "PermissionRequest", "PreToolUse", "PostToolUse", "Notification", "Stop", "StopFailure", "SessionEnd"]
        guard let s = value as? String, known.contains(s) else { return "-" }
        return s
    }

    private static func name(_ kind: AgentEvent.Kind) -> String {
        switch kind {
        case .started: return "started"
        case .needsApproval: return "needsApproval"
        case .needsInput: return "needsInput"
        case .waits(let w): return "waits.\(w.kind.rawValue)"
        case .resumed: return "resumed"
        case .finished: return "finished"
        case .failed: return "failed"
        case .notice(let n): return "notice.\(n.kind.rawValue)"
        case .ended: return "ended"
        }
    }

    /// Every `perch-hook notify` payload, from the socket or the debug injector (REQ-1 to 7, 10).
    /// Logs fixed words only, never the title, text or folder.
    private func receiveNotice(_ payload: [String: Any], host: (bundle: String?, pid: Int32?)) {
        let status = AgentHookParser.noticeStatus(payload)
        if status == .unknown {
            AgentLog.note("notice ignored reason=unknown-type")
            return
        }
        guard var event = AgentHookParser.parse(tool: .script, payload) else { return }
        lastHeard[.script] = Date()
        guard case .notice(let n) = event.kind else {
            // `--started`: as before.
            apply(event, host: host)
            return
        }
        guard resultNoticesOn() else {
            AgentLog.note("notice ignored reason=switch-off")
            return
        }
        // The same notice again within ten seconds: once is enough.
        let at = now()
        recentNotices = recentNotices.filter { at.timeIntervalSince($0.value) < Self.repeatWindow }
        var hasher = Hasher()
        hasher.combine(n.kind.rawValue); hasher.combine(n.title); hasher.combine(n.text)
        let key = hasher.finalize()
        if recentNotices[key] != nil {
            AgentLog.note("notice ignored reason=repeat")
            return
        }
        recentNotices[key] = at
        // Join the followed session that sent it, so its own "finished" card is not a second one.
        let found = ledger.joinResult(cwd: payload["cwd"] as? String, host: host)
        if found.ambiguous { AgentLog.note("notice join ambiguous") }
        var applyHost = host
        if let target = found.target, let s = ledger.sessions.first(where: { $0.id == target }) {
            event = AgentEvent(tool: s.tool, session: String(target.dropFirst(s.tool.rawValue.count + 1)), cwd: nil, kind: .notice(n))
            applyHost = (nil, nil)
        }
        AgentLog.note("notice \(n.kind.rawValue) joined=\(found.target == nil ? "no" : "yes") host=\(host.bundle ?? "-")")
        apply(event, host: applyHost)
    }

    @discardableResult
    private func apply(_ event: AgentEvent, host: (bundle: String?, pid: Int32?), announce shows: Bool = true) -> AgentSession? {
        let before = ledger.sessions.first { $0.id == event.key }
        // A request still waiting is not cancelled by other activity of its session (another tool
        // finishing, a step, a stop): it ends when answered, when its connection closes, or
        // when the session ends or a new prompt is sent.
        let live = approvals.contains { $0.session == event.key }
        let (session, change) = ledger.applyReporting(event, host: host, holdWaiting: live)
        if change == .cleared { clearedWait(event.key) }
        if before?.notice?.pending == true, ledger.sessions.first(where: { $0.id == event.key })?.notice?.pending != true {
            decisionCleared(event.key)
        }
        switch event.kind {
        case .finished, .failed:
            if live { pendingStop[event.key] = (event, host) }
        case .started:
            pendingStop[event.key] = nil
            for a in approvals where a.session == event.key { AgentLog.note("release new prompt"); release(a.id) }
        case .ended:
            pendingStop[event.key] = nil
            for a in approvals where a.session == event.key { AgentLog.note("release session ended"); release(a.id, closeCard: false) }
        default: break
        }
        guard shows, let session else { return session }
        switch event.kind {
        case .finished where live:
            break   // a request is still open: no done card over it
        case .failed where live:
            break
        case .finished where before?.notice?.duringTurn == true:
            // Its result already showed this turn (REQ-6): no second card.
            AgentLog.note("card skipped reason=notice-this-turn")
        case .finished:
            // Only a turn that was seen starting (or a script's one-off) is news.
            if before?.state != .done || event.tool == .script { announce(AgentCard(kind: .done, session: session)) }
        case .failed where before?.notice?.kind == .failed && before?.notice?.duringTurn == true:
            AgentLog.note("card skipped reason=notice-this-turn")
        case .failed:
            announce(AgentCard(kind: .failed, session: session))
        case .notice(let n):
            announce(AgentCard(kind: .result(n.kind), session: session))
        case .needsInput:
            announce(AgentCard(kind: .question, session: session))
        case .waits:
            if change == .shown { announce(AgentCard(kind: .question, session: session)) }
        default: break
        }
        return session
    }

    private func announce(_ card: AgentCard) { onCard(card) }

    /// The card for the oldest session still halted on a question, plan, form or idle wait.
    func oldestWaitingCard(excluding: Set<String>) -> AgentCard? {
        ledger.sessions
            .filter { $0.isHalted && !excluding.contains($0.id) }
            .sorted { $0.since < $1.since }
            .compactMap { card(for: $0) }
            .first
    }

    /// The card a halted session shows: its question, plan, form or idle wait, else its pending decision.
    func card(for s: AgentSession) -> AgentCard? {
        let q = AgentCard(kind: .question, session: s)
        if q.halts { return q }
        let r = AgentCard(kind: .result(.needsDecision), session: s)
        return r.halts ? r : nil
    }

    /// An app quit: sessions that were waiting in it are gone, with their waits and cards.
    /// Matched by process when it is known, else by app. Other sessions are left alone.
    func hostQuit(pid: Int32, bundle: String?) {
        for s in ledger.sessions where s.isHalted {
            let mine = s.hostPID != nil ? s.hostPID == pid : (s.hostBundle != nil && s.hostBundle == bundle)
            guard mine else { continue }
            if ledger.endWaiting(s.id) {
                AgentLog.note("wait cleared host quit")
                if s.wait != nil { clearedWait(s.id) }
                if s.notice?.pending == true { decisionCleared(s.id) }
            }
        }
    }

    /// A needs-decision notice is over: its card goes. A wait of the same session keeps its hold.
    private func decisionCleared(_ key: String) {
        if ledger.sessions.first(where: { $0.id == key })?.wait == nil { hiddenWhileWatched.remove(key) }
        onDecisionCleared(key)
    }

    /// Open or close on a result card: the decision is put away, the result counts as seen.
    func putAwayNotice(_ sessionKey: String) {
        if ledger.putAway(sessionKey) {
            AgentLog.note("decision put away")
            decisionCleared(sessionKey)
        }
    }

    /// The session's wait is over: its card goes, and nothing is left to re-show.
    private func clearedWait(_ key: String) {
        hiddenWhileWatched.remove(key)
        onWaitCleared(key)
    }

    /// The wait card was held back because you were in the agent's app. Remembered by key only,
    /// so the card can come back if you leave while it is still waiting.
    func holdWhileWatched(_ sessionKey: String) { hiddenWhileWatched.insert(sessionKey) }

    /// You moved to another app: waits held back for being watched show now, if still waiting.
    func reshowHiddenWaits() {
        for key in hiddenWhileWatched {
            guard let s = ledger.sessions.first(where: { $0.id == key }), let card = card(for: s) else {
                hiddenWhileWatched.remove(key); continue
            }
            guard !isFront(s.hostPID, s.hostBundle ?? s.tool.bundleID) else { continue }
            hiddenWhileWatched.remove(key)
            announce(card)
        }
    }

    // MARK: answering

    func approval(_ id: UUID?) -> Approval? { approvals.first { $0.id == id } }

    enum AnswerOutcome: Equatable { case sent, couldNotAnswer, gone }

    /// Allow or Deny from the notch. Sends nothing if the hook is no longer there.
    @discardableResult
    func answer(_ id: UUID, allow: Bool) -> AnswerOutcome {
        guard let a = approvals.first(where: { $0.id == id }) else { return .gone }
        guard a.channel.isOpen else {
            // The hook went away: nothing to answer. The card says where to answer instead.
            AgentLog.note("answer \(a.tool.rawValue) closed: nothing sent")
            a.channel.onClose = {}
            drop(id, closeCard: false)
            return .couldNotAnswer
        }
        a.channel.onClose = {}
        a.channel.reply(AgentHookConfig.decision(allow: allow, tool: a.tool))
        AgentLog.note("answer \(a.tool.rawValue) \(allow ? "allow" : "deny") sent")
        drop(id)
        pendingStop[a.session] = nil   // answered: the agent carries on, that Stop is stale
        if ledger.resume(a.session) { clearedWait(a.session) }   // allowed or not, it carries on
        return .sent
    }

    /// The buttons of this request still answer it. A closed connection withdraws its request,
    /// so "exists" is the same as "the hook is still there".
    func canAnswer(approvalID: UUID?) -> Bool { approval(approvalID) != nil }

    enum CardForm: Equatable {
        case answer
        case goThere(app: String, canOpen: Bool)
    }

    /// Allow and Deny while Perch can answer; otherwise one button to the app that asks.
    func cardForm(_ card: AgentCard) -> CardForm {
        if card.kind == .approval, canAnswer(approvalID: card.approvalID) { return .answer }
        let s = ledger.sessions.first { $0.id == card.session.id } ?? card.session
        return .goThere(app: hostName(s), canOpen: canOpen(s))
    }

    /// The app an agent runs in, as you know it.
    func hostName(_ s: AgentSession) -> String {
        let bundle = s.hostBundle ?? s.tool.bundleID
        // The fixed table first; LaunchServices only for an unknown app, once per app.
        if AgentHost.isKnown(bundle) { return AgentHost.name(bundle: bundle, fallback: s.tool.name) }
        let key = "\(bundle ?? "")|\(s.tool.name)"
        if let cached = hostNames[key] { return cached }
        let name = Self.displayName(bundle: bundle) ?? s.tool.name
        hostNames[key] = name
        return name
    }

    func canOpen(_ s: AgentSession) -> Bool { s.hostPID != nil || s.hostBundle != nil || s.tool.bundleID != nil }

    /// Brings the app a session runs in to the front. Works after the ledger dropped the session.
    func goThere(_ session: AgentSession) {
        ledger.markSeen(session.id)
        activateHost(session.hostBundle ?? session.tool.bundleID, session.hostPID)
    }

    /// Hands a request back to the tool's own prompt (you went to it, or it timed out).
    private func release(_ id: UUID, closeCard: Bool = true) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        a.channel.onClose = {}
        a.channel.reply(nil)
        drop(id, closeCard: closeCard)
        replayStop(a.session)
    }

    /// The request is gone: show the result of a Stop that came while it was open.
    @discardableResult
    private func replayStop(_ session: String) -> Bool {
        guard !approvals.contains(where: { $0.session == session }), let p = pendingStop.removeValue(forKey: session) else { return false }
        apply(p.event, host: p.host)
        return true
    }

    /// The hook went away unanswered: it was answered in the tool, or the tool stopped. Either
    /// way it isn't waiting for you any more.
    private func withdraw(_ id: UUID) {
        guard let a = approvals.first(where: { $0.id == id }) else { return }
        // A request that sat for the hook's whole wait expired: the tool now asks in its own
        // window. The card says where to go and the session stays waiting.
        let expired = now().timeIntervalSince(a.asked) >= Self.hookTimeout - 15
        drop(id, closeCard: !expired)
        if replayStop(a.session) { return }
        if !expired, !approvals.contains(where: { $0.session == a.session }), ledger.resume(a.session) { clearedWait(a.session) }
    }

    private func drop(_ id: UUID, closeCard: Bool = true) {
        approvals.removeAll { $0.id == id }
        if closeCard { onApprovalGone(id) }
    }

    /// You went to the app an agent is waiting in: its own prompt takes over from the notch.
    private func cameToFront(_ app: NSRunningApplication) {
        reshowHiddenWaits()
        for a in approvals {
            guard let s = ledger.sessions.first(where: { $0.id == a.session }) else { continue }
            if s.hostPID == app.processIdentifier || (s.hostPID == nil && s.hostBundle == app.bundleIdentifier) { AgentLog.note("release host came to front"); release(a.id) }
        }
    }

    // MARK: opening

    /// Brings forward the app the agent runs in, and counts its result as seen.
    func open(_ sessionID: String) {
        guard let s = ledger.sessions.first(where: { $0.id == sessionID }) else { return }
        goThere(s)
    }

    static func activate(bundle: String?, pid: Int32?) {
        if let pid, let app = NSRunningApplication(processIdentifier: pid) {
            app.activate()
        } else if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func displayName(bundle: String?) -> String? {
        guard let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func markAllSeen() { ledger.markSeen() }
    func markSeen(_ sessionID: String) { ledger.markSeen(sessionID) }
    func remove(_ sessionID: String) {
        let pending = ledger.sessions.first { $0.id == sessionID }?.notice?.pending == true
        ledger.remove(sessionID)
        if pending { hiddenWhileWatched.remove(sessionID); onDecisionCleared(sessionID) }
    }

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
        if tool == .script { receiveNotice(payload, host: host); return }
        guard let event = AgentHookParser.parse(tool: tool, payload) else { return }
        lastHeard[tool] = Date()
        apply(event, host: host)
    }

    /// Test channel: a request arriving on the given (stub) connection.
    func injectRequest(tool: AgentTool, payload: [String: Any], host: (bundle: String?, pid: Int32?) = (nil, nil), channel: any AgentReplyChannel) {
        handle(tool: tool, payload: payload, host: host, channel: channel)
    }
    #endif
}

/// When a card may show, as a pure function, so the type rules are tested without the island.
enum AgentCardGate {
    struct Context: Equatable {
        var agentsOn, showDone, resultsOn, important, watched, editing, focus, call, quiet, panelOpen: Bool
    }
    /// `.line` is the short line along the top shown over an open panel.
    enum Decision: Equatable { case show, line, hide(String) }

    static func decide(_ card: AgentCard, _ c: Context) -> Decision {
        guard c.agentsOn else { return .hide("off") }
        if card.kind == .done, !c.showDone { return .hide("finish-off") }
        if case .result = card.kind, !c.resultsOn { return .hide("results-off") }
        if card.kind != .approval, c.watched { return .hide("app-in-front") }
        // Waits, failed results and decisions show even when AI agents isn't Important.
        let alwaysShows = card.halts || card.kind == .result(.failed) || card.kind == .result(.needsDecision)
        if !alwaysShows, !c.important { return .hide("not-important") }
        if c.editing { return .hide("editing") }
        if c.focus { return .hide("focus") }
        if c.call { return .hide("call") }
        if c.quiet { return .hide("quiet") }
        if c.panelOpen { return .line }
        return .show
    }

    /// A fixed word for the log: never a title, text or folder.
    static func word(_ kind: AgentCard.Kind) -> String {
        switch kind {
        case .approval: return "approval"
        case .done: return "done"
        case .failed: return "failed"
        case .question: return "question"
        case .result(let k): return "result.\(k.rawValue)"
        }
    }
}
