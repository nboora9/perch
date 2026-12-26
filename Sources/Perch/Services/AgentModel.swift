import Foundation

// AI Agents, the pure part: what each tool sends, what Perch makes of it, and how Perch's
// hooks are added to (and taken out of) another tool's settings without touching the rest.
// No AppKit here, so all of it is tested.

/// A tool whose agents Perch follows.
enum AgentTool: String, Codable, CaseIterable, Identifiable {
    case claudeCode = "claude", codex
    /// The chat apps: no hooks, so Perch watches their windows for a reply finishing.
    case claudeApp = "claude-app", chatGPT = "chatgpt"
    /// `perch notify`: anything else, from a script.
    case script = "notify"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .codex: return "Codex"
        case .claudeApp: return "Claude"
        case .chatGPT: return "ChatGPT"
        case .script: return "Script"
        }
    }

    var symbol: String {
        switch self {
        case .claudeCode: return "asterisk"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .claudeApp: return "bubble.left.fill"
        case .chatGPT: return "bubble.left.and.bubble.right.fill"
        case .script: return "terminal.fill"
        }
    }

    /// Each tool's own colour, so two agents side by side are told apart at a glance.
    var tintHex: String {
        switch self {
        case .claudeCode, .claudeApp: return "D97757"
        case .codex: return "8E9BFF"
        case .chatGPT: return "10A37F"
        case .script: return "98989D"
        }
    }

    /// The app that hosts the chat, for the chat apps.
    var bundleID: String? {
        switch self {
        case .claudeApp: return "com.anthropic.claudefordesktop"
        case .chatGPT: return "com.openai.chat"
        default: return nil
        }
    }

    /// Tools Perch connects through hooks in their settings files.
    static let hooked: [AgentTool] = [.claudeCode, .codex]
    static let chatApps: [AgentTool] = [.claudeApp, .chatGPT]
}

/// Something that halts an agent until you act, as the island knows it. Only short, cleaned
/// text is kept (never a plan's body or a question's options), and only while it is waiting.
struct AgentWait: Equatable {
    enum Kind: String, Equatable { case question, plan, input, permission, idle }
    var kind: Kind
    /// A question's header (up to 40 characters).
    var header: String? = nil
    /// The question, or the message Claude gave (up to 200 characters).
    var text: String? = nil
    /// Questions after the first.
    var more: Int = 0
    var toolUseID: String? = nil
    var promptID: String? = nil

    /// How specific it is, for merging repeats: question and plan 3, input 2, permission 1, idle 0.
    var rank: Int {
        switch kind {
        case .question, .plan: return 3
        case .input: return 2
        case .permission: return 1
        case .idle: return 0
        }
    }
}

/// A result an agent or script sent with `perch-hook notify --result`: done, failed, or waiting for
/// your decision. Only short, cleaned text; kept in memory, never logged.
struct AgentNotice: Equatable {
    enum Kind: String, Equatable { case success, failed, needsDecision = "needs-decision" }
    var kind: Kind
    /// Up to 40 characters.
    var title: String?
    /// Up to 140 characters, one line.
    var text: String?
    /// A needs-decision notice not yet put away; false for the other types.
    var pending: Bool
    /// Joined while the session's turn was open (set by the ledger).
    var duringTurn = false

    static let titleLimit = 40
    static let textLimit = 140
}

/// One thing an agent told Perch, the same shape whichever tool said it.
struct AgentEvent: Equatable {
    enum Kind: Equatable {
        /// You sent it something: it's working.
        case started
        /// It wants to run something and is waiting for Allow or Deny.
        case needsApproval(action: String, detail: String)
        /// It asked you something (a question, a choice).
        case needsInput(String)
        /// It is halted until you act: a question, a plan, a form, an idle wait.
        case waits(AgentWait)
        /// Back to work after waiting (a tool ran).
        case resumed
        /// The turn finished; its last words.
        case finished(String?)
        case failed(String?)
        /// A result sent by `perch-hook notify` (REQ-1).
        case notice(AgentNotice)
        /// The session closed.
        case ended
    }

    let tool: AgentTool
    let session: String
    let cwd: String?
    let kind: Kind
    /// The tool a step used (Edit, Bash, Grep…), for a step that just ran, and what it
    /// worked on in a word or two (a file name, a command).
    var step: String? = nil
    var stepDetail: String? = nil
    /// The tool call this event is about (PreToolUse and PostToolUse carry one), and whether
    /// a helper agent sent it.
    var toolUseID: String? = nil
    var subagent = false

    /// Perch's key for the session: the same id can't clash across tools.
    var key: String { tool.rawValue + ":" + session }
}

/// What a step was, as a symbol and a word: Edit is writing, Bash is running a command.
enum AgentStep {
    static func describe(_ tool: String?) -> (symbol: String, word: String) {
        guard let tool else { return ("ellipsis", "Thinking") }
        if tool.hasPrefix("mcp__") { return ("puzzlepiece.extension.fill", "Using a connector") }
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch": return ("pencil", "Writing")
        case "Bash", "BashOutput", "KillShell", "shell", "exec_command": return ("terminal.fill", "Running a command")
        case "Read": return ("doc.text.fill", "Reading")
        case "Grep", "Glob", "LS", "ToolSearch": return ("magnifyingglass", "Searching")
        case "WebFetch", "WebSearch": return ("globe", "On the web")
        case "Task", "Agent", "SendMessage": return ("person.2.fill", "With a helper")
        case "TodoWrite": return ("checklist", "Planning")
        default: return ("gearshape.fill", "Working")
        }
    }

    /// What a step worked on, in a word or two: "Layout.swift", "swift test", "“agentsBadge”",
    /// "github.com". Nil when there's nothing short to say.
    static func brief(_ input: Any?) -> String? {
        guard let d = input as? [String: Any] else { return nil }
        func cut(_ s: String, _ n: Int = 26) -> String { s.count > n ? String(s.prefix(n - 1)) + "…" : s }
        for key in ["file_path", "notebook_path", "path"] {
            if let p = d[key] as? String, !p.isEmpty { return cut((p as NSString).lastPathComponent) }
        }
        if let c = d["command"] as? String {
            let words = AgentHookParser.clean(c).split(separator: " ").prefix(3).joined(separator: " ")
            if !words.isEmpty { return cut(words) }
        }
        if let u = d["url"] as? String, let host = URL(string: u)?.host { return cut(host.replacingOccurrences(of: "www.", with: "")) }
        for key in ["pattern", "query"] {
            if let p = d[key] as? String, !p.isEmpty { return "\u{201C}" + cut(AgentHookParser.clean(p), 22) + "\u{201D}" }
        }
        if let s = d["description"] as? String, !s.isEmpty { return cut(AgentHookParser.clean(s)) }
        return nil
    }
}

/// What the island's right side shows while agents work and nothing else is there.
enum AgentWingStyle: String, CaseIterable, Identifiable {
    /// A little bird on its perch that reacts to each step.
    case bird
    /// What it's doing right now, in a word or two.
    case words
    /// Its last few steps, newest nearest the camera.
    case trail
    /// How long the turn has run.
    case timer
    /// Nothing: just the count on the left.
    case nothing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bird: return "Perch bird"; case .words: return "What it's doing"; case .trail: return "Step trail"
        case .timer: return "Timer"; case .nothing: return "Nothing"
        }
    }
}

enum AgentHookParser {
    /// Reads one hook payload. Claude Code and Codex send the same field names; events
    /// Perch doesn't show give nil.
    static func parse(tool: AgentTool, _ json: [String: Any]) -> AgentEvent? {
        if tool == .script { return parseNotify(json) }
        let session = (json["session_id"] as? String) ?? "default"
        let cwd = json["cwd"] as? String
        func event(_ kind: AgentEvent.Kind) -> AgentEvent { AgentEvent(tool: tool, session: session, cwd: cwd, kind: kind) }
        let promptID = json["prompt_id"] as? String

        switch json["hook_event_name"] as? String {
        case "UserPromptSubmit":
            return event(.started)
        case "PreToolUse":
            // Only the question and plan tools matter; the hook's matcher keeps the rest away.
            guard var w = questionWait(json) else { return nil }
            w.promptID = promptID
            var e = event(.waits(w)); e.toolUseID = w.toolUseID
            return e
        case "PermissionRequest":
            // A question or a plan is the app's to answer: shown, never offered Allow or Deny.
            if var w = questionWait(json) {
                w.promptID = promptID
                var e = event(.waits(w)); e.toolUseID = w.toolUseID
                return e
            }
            let name = (json["tool_name"] as? String) ?? "a tool"
            return event(.needsApproval(action: name, detail: describe(json["tool_input"])))
        case "PostToolUse":
            var e = event(.resumed)
            e.step = json["tool_name"] as? String
            e.stepDetail = AgentStep.brief(json["tool_input"])
            e.toolUseID = json["tool_use_id"] as? String
            e.subagent = json["agent_id"] != nil
            return e
        case "Stop":
            // A subagent's own stop isn't the session's turn ending.
            if json["agent_id"] != nil { return nil }
            return event(.finished(json["last_assistant_message"] as? String))
        case "StopFailure":
            return event(.failed(json["last_assistant_message"] as? String))
        case "Notification":
            // permission_prompt repeats a request that's already waiting (it only merges into it);
            // sign-in, quota and plugin notices aren't about the work.
            let message = (json["message"] as? String).map { String(clean($0).prefix(textLimit)) }
            switch json["notification_type"] as? String {
            case "permission_prompt":
                return event(.waits(AgentWait(kind: .permission, promptID: promptID)))
            case "idle_prompt":
                return event(.waits(AgentWait(kind: .idle, promptID: promptID)))
            case "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                return event(.waits(AgentWait(kind: .input, text: message?.isEmpty == false ? message : nil, promptID: promptID)))
            case "elicitation_complete", "elicitation_response":
                return event(.resumed)
            default:
                return nil
            }
        case "SessionEnd":
            return event(.ended)
        default:
            return nil
        }
    }

    static let headerLimit = 40
    static let textLimit = 200

    /// A question or plan wait from a tool call naming AskUserQuestion or ExitPlanMode; nil for
    /// any other tool. Reads only the first question's header and text and how many there are.
    static func questionWait(_ json: [String: Any]) -> AgentWait? {
        guard let name = json["tool_name"] as? String, AgentHookConfig.questionTools.contains(name) else { return nil }
        let id = json["tool_use_id"] as? String
        if name == "ExitPlanMode" { return AgentWait(kind: .plan, toolUseID: id) }
        var w = AgentWait(kind: .question, toolUseID: id)
        if let questions = (json["tool_input"] as? [String: Any])?["questions"] as? [[String: Any]], let first = questions.first {
            if let h = first["header"] as? String { let c = String(clean(h).prefix(headerLimit)); w.header = c.isEmpty ? nil : c }
            if let q = first["question"] as? String { let c = String(clean(q).prefix(textLimit)); w.text = c.isEmpty ? nil : c }
            w.more = questions.count - 1
        }
        return w
    }

    /// What a `notify` payload's status says. Missing is success; the old words still work.
    enum NoticeStatus: Equatable {
        case notice(AgentNotice.Kind)
        case started
        /// Not a type Perch knows (REQ-2): nothing is shown.
        case unknown
    }

    static func noticeStatus(_ json: [String: Any]) -> NoticeStatus {
        guard let raw = json["status"] else { return .notice(.success) }
        guard let word = (raw as? String)?.trimmingCharacters(in: .whitespaces).lowercased() else { return .unknown }
        switch word {
        case "", "success", "done": return .notice(.success)
        case "failed", "error": return .notice(.failed)
        case "needs-decision", "needs", "input", "waiting": return .notice(.needsDecision)
        case "started", "working": return .started
        default: return .unknown
        }
    }

    /// One short line: cleaned (no control or bidi characters, no line breaks, one space between
    /// words), cut to `limit` characters including the "…". Nil when nothing is left.
    static func oneLine(_ s: String, limit: Int) -> String? {
        let line = clean(s)
        guard !line.isEmpty else { return nil }
        if line.count <= limit { return line }
        return String(line.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// `perch notify "Build finished"`, with an optional status and title.
    private static func parseNotify(_ json: [String: Any]) -> AgentEvent? {
        let message = (json["message"] as? String).map(clean) ?? ""
        let title = (json["title"] as? String).map(clean)
        guard !message.isEmpty || title?.isEmpty == false else { return nil }
        let session = title?.isEmpty == false ? title! : "notify"
        switch noticeStatus(json) {
        case .unknown: return nil
        case .started: return AgentEvent(tool: .script, session: session, cwd: nil, kind: .started)
        case .notice(let kind):
            let n = AgentNotice(kind: kind,
                                title: (json["title"] as? String).flatMap { oneLine($0, limit: AgentNotice.titleLimit) },
                                text: (json["message"] as? String).flatMap { oneLine($0, limit: AgentNotice.textLimit) },
                                pending: kind == .needsDecision)
            return AgentEvent(tool: .script, session: session, cwd: nil, kind: .notice(n))
        }
    }

    /// What a tool call would do, in one line: a shell command as written, a file by name.
    static func describe(_ input: Any?) -> String {
        guard let input = input as? [String: Any] else { return "" }
        for key in ["command", "file_path", "path", "url", "pattern", "query", "description", "prompt"] {
            if let s = input[key] as? String, !s.isEmpty {
                let text = key == "file_path" || key == "path" ? (s as NSString).abbreviatingWithTildeInPath : s
                return String(clean(text).prefix(400))
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
           let s = String(data: data, encoding: .utf8) { return String(s.prefix(400)) }
        return ""
    }

    private static func isUnsafeScalar(_ u: Unicode.Scalar) -> Bool {
        if u.properties.generalCategory == .control { return true }
        switch u.value {
        case 0x202A...0x202E, 0x2066...0x2069, 0x200E, 0x200F, 0x061C: return true
        default: return false
        }
    }

    /// Whitespace collapsed to single spaces.
    static func clean(_ s: String) -> String {
        let line = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // No control or bidi-control characters in anything shown. Joiners (emoji, Persian) stay.
        return String(String.UnicodeScalarView(line.unicodeScalars.filter { !isUnsafeScalar($0) }))
    }

    /// An agent's last message, as one line worth reading in the notch: its first real
    /// sentence, without Markdown.
    static func summary(_ message: String?, limit: Int = 140) -> String? {
        guard let message else { return nil }
        // Prose first: lines inside a code block only if there's nothing else.
        var prose: [String] = [], code: [String] = []
        var inFence = false
        for line in message.split(whereSeparator: \.isNewline) {
            var s = String(line).trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("```") { inFence.toggle(); continue }
            while let f = s.first, "#>*-•".contains(f) { s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces) }
            s = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            guard !s.isEmpty else { continue }
            if inFence { code.append(s) } else { prose.append(s) }
        }
        guard let first = prose.first ?? code.first else { return nil }
        if first.count <= limit { return first }
        return String(first.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// The project's name: the folder it runs in.
    static func project(_ cwd: String?) -> String {
        guard let cwd, !cwd.isEmpty else { return "" }
        return (cwd as NSString).lastPathComponent
    }
}

/// An agent session as the notch shows it.
struct AgentSession: Identifiable, Equatable {
    enum State: Equatable { case working, waiting, done, failed }

    let id: String
    let tool: AgentTool
    var project: String
    var state: State
    /// What it said last (done, failed) or asks (waiting), one line.
    var line: String?
    /// When this state began.
    var since: Date
    /// When the turn began, so "done" can say how long it took.
    var turnStarted: Date?
    /// The app it runs in (Terminal, VS Code, Claude), to bring it forward on Open.
    var hostBundle: String?
    var hostPID: Int32?
    /// You've seen its result (opened it, or it showed while you watched).
    var seen = false
    /// The last step it took (a tool name), when, and how many this turn.
    var step: String?
    var stepDetail: String?
    var stepAt: Date?
    var steps = 0
    /// The last few steps' tools, oldest first.
    var trail: [String] = []
    static let trailLength = 6
    /// What it is halted on, while it is. Never kept once the wait clears.
    var wait: AgentWait?
    /// The full folder the agent works in, from its hook events. Memory only, never logged.
    var cwd: String?
    /// The latest result notice of this turn.
    var notice: AgentNotice?

    /// Halted on a wait, or on a needs-decision notice not yet put away.
    var isHalted: Bool { wait != nil || notice?.pending == true }

    var title: String { project.isEmpty ? tool.name : "\(tool.name) · \(project)" }
}

/// Keeps the sessions up to date from events. A value type, so it's tested on its own.
struct AgentLedger: Equatable {
    private(set) var sessions: [AgentSession] = []

    /// Finished work stays listed this long, then drops off.
    static let keepFinished: TimeInterval = 2 * 3600

    /// What an event did to the session's wait, for the island's card.
    enum WaitChange: Equatable { case none, shown, cleared }

    /// Tool call ids of questions and plans that were already answered, per session (ids only,
    /// no text), so a late event for an answered question doesn't bring it back.
    private var answered: [String: [String]] = [:]

    @discardableResult
    mutating func apply(_ e: AgentEvent, at now: Date = Date(), host: (bundle: String?, pid: Int32?) = (nil, nil), holdWaiting: Bool = false) -> AgentSession? {
        applyReporting(e, at: now, host: host, holdWaiting: holdWaiting).session
    }

    mutating func applyReporting(_ e: AgentEvent, at now: Date = Date(), host: (bundle: String?, pid: Int32?) = (nil, nil), holdWaiting: Bool = false) -> (session: AgentSession?, change: WaitChange) {
        prune(now)
        let hadWait = sessions.first { $0.id == e.key }?.wait != nil
        if case .ended = e.kind {
            // A closed session that finished stays listed so its result can still be read.
            sessions.removeAll { $0.id == e.key && ($0.state == .working || $0.state == .waiting) }
            // One that stays listed keeps its words, but a decision can no longer be pending.
            if let i = sessions.firstIndex(where: { $0.id == e.key }) { sessions[i].notice?.pending = false }
            answered[e.key] = nil
            return (nil, hadWait ? .cleared : .none)
        }
        let existing = sessions.first { $0.id == e.key }
        if case .waits(let n) = e.kind {
            if let id = n.toolUseID, answered[e.key]?.contains(id) == true { return (existing, .none) }
            // The generic permission notice only repeats a wait that is already showing: it
            // never starts a card, replaces one or changes one.
            if n.kind == .permission { return (existing, .none) }
        }
        var s = existing
            ?? AgentSession(id: e.key, tool: e.tool, project: AgentHookParser.project(e.cwd), state: .working, since: now)
        if let cwd = e.cwd, !cwd.isEmpty { s.project = AgentHookParser.project(cwd); s.cwd = cwd }
        if let b = host.bundle { s.hostBundle = b }
        if let p = host.pid { s.hostPID = p }
        let was = s.state
        // A request is still open: other events of the session don't end the wait.
        let hold = holdWaiting && was == .waiting
        switch e.kind {
        case .finished, .failed:
            if hold { return (s, .none) }
        default: break
        }
        var shown = false
        switch e.kind {
        case .started:
            s.state = .working; s.line = nil; s.turnStarted = now; s.seen = false; s.wait = nil; s.notice = nil
            s.step = nil; s.stepDetail = nil; s.stepAt = nil; s.steps = 0; s.trail = []
        case .resumed:
            // A step of a turn in progress. A late tool event never reopens a finished turn,
            // nor brings back a session that has gone.
            guard existing != nil, s.state == .working || s.state == .waiting else { return (s, .none) }
            if let step = e.step {
                s.step = step; s.stepDetail = e.stepDetail; s.stepAt = now; s.steps += 1
                s.trail = Array((s.trail + [step]).suffix(AgentSession.trailLength))
            }
            if s.state == .waiting, !hold {
                // A helper agent's tool is not the answer to a question the main agent asked.
                // A helper agent's tool never answers a question or plan, with or without an id.
                let helperOnly = e.subagent && [.question, .plan].contains(s.wait?.kind) && (s.wait?.toolUseID == nil || e.toolUseID != s.wait?.toolUseID)
                if !helperOnly { s.state = .working; s.line = nil; s.wait = nil }
            }
            // The answer to a question or plan: remember it, even if its own PreToolUse is late.
            if let id = e.toolUseID, let step = e.step, AgentHookConfig.questionTools.contains(step) {
                answered[e.key] = Array(((answered[e.key] ?? []) + [id]).suffix(8))
            }
        case .needsApproval(let action, let detail):
            s.state = .waiting; s.line = detail.isEmpty ? action : detail; s.seen = false
            s.wait = AgentWait(kind: .permission)
            if s.turnStarted == nil { s.turnStarted = now }
        case .needsInput(let text):
            s.state = .waiting; s.line = AgentHookParser.summary(text); s.seen = false
            s.wait = AgentWait(kind: .input, text: String(AgentHookParser.clean(text).prefix(AgentHookParser.textLimit)))
        case .waits(let n):
            if s.state == .waiting, let w = s.wait {
                let bothIDs = n.toolUseID != nil && w.toolUseID != nil
                let repeated = bothIDs ? n.toolUseID == w.toolUseID : (n.rank < w.rank || (n.rank == w.rank && n.kind == w.kind))
                if repeated {
                    // The same wait again: keep one, fill in what it didn't have.
                    var merged = w
                    if merged.header == nil { merged.header = n.header }
                    if merged.text == nil { merged.text = n.text }
                    if merged.toolUseID == nil { merged.toolUseID = n.toolUseID }
                    if merged.promptID == nil { merged.promptID = n.promptID }
                    s.wait = merged
                    if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s }
                    return (s, .none)
                }
            }
            s.state = .waiting; s.line = nil; s.seen = false; s.wait = n; shown = true
            if s.turnStarted == nil { s.turnStarted = now }
        case .notice(var n):
            if AgentTool.hooked.contains(s.tool) {
                // Joined to a followed session: the agent is still working; only its result is recorded.
                n.duringTurn = s.state == .working || s.state == .waiting
            } else {
                switch n.kind {
                case .success: s.state = .done
                case .failed: s.state = .failed
                case .needsDecision: s.state = .waiting; s.wait = nil
                }
                s.line = n.text
            }
            s.notice = n; s.seen = false
        case .finished(let text):
            s.state = .done; s.seen = false; s.wait = nil
            s.line = s.notice?.duringTurn == true ? (s.notice?.text ?? AgentHookParser.summary(text)) : AgentHookParser.summary(text)
        case .failed(let text):
            s.state = .failed; s.line = AgentHookParser.summary(text) ?? "Stopped with an error"; s.seen = false; s.wait = nil
        case .ended:
            break
        }
        if s.state != was { s.since = now }
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s } else { sessions.append(s) }
        let change: WaitChange = shown ? .shown : (hadWait && s.wait == nil ? .cleared : .none)
        return (s, change)
    }

    /// The session's host app quit while it was waiting: it is gone, with its wait. Sessions
    /// not waiting on something are left alone. True when a wait was cleared.
    @discardableResult
    mutating func endWaiting(_ id: String) -> Bool {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].isHalted else { return false }
        let s = sessions[i]
        if s.wait == nil, s.state == .done || s.state == .failed {
            // Only a decision was pending: the finished session stays listed, the decision is over.
            sessions[i].notice?.pending = false
            return true
        }
        sessions.removeAll { $0.id == id }
        answered[id] = nil
        return true
    }

    /// A needs-decision notice was opened or closed: it is no longer pending, the result counts as
    /// seen. A script session that was waiting for it is done. True when a decision was pending.
    @discardableResult
    mutating func putAway(_ id: String) -> Bool {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return false }
        sessions[i].seen = true
        guard sessions[i].notice?.pending == true else { return false }
        sessions[i].notice?.pending = false
        if !AgentTool.hooked.contains(sessions[i].tool), sessions[i].state == .waiting { sessions[i].state = .done }
        return true
    }

    /// Where a notice from `cwd` belongs: the key of the followed Claude Code or Codex session in
    /// that exact folder, in the same app. `ambiguous` when several turns are open there.
    func joinResult(cwd: String?, host: (bundle: String?, pid: Int32?),
                    normalize: (String) -> String = AgentLedger.normalizePath) -> (target: String?, ambiguous: Bool) {
        guard let cwd, !cwd.isEmpty, host.bundle != nil || host.pid != nil else { return (nil, false) }
        let folder = normalize(cwd)
        let candidates = sessions.filter { s in
            guard AgentTool.hooked.contains(s.tool), let c = s.cwd, normalize(c) == folder else { return false }
            if let a = s.hostPID, let b = host.pid { return a == b }
            if let a = s.hostBundle, let b = host.bundle { return a == b }
            return false
        }
        let open = candidates.filter { $0.state == .working || $0.state == .waiting }
        if open.count == 1 { return (open[0].id, false) }
        if open.count > 1 { return (nil, true) }
        return (candidates.max { $0.since < $1.since }?.id, false)
    }

    func joinTarget(cwd: String?, host: (bundle: String?, pid: Int32?),
                    normalize: (String) -> String = AgentLedger.normalizePath) -> String? {
        joinResult(cwd: cwd, host: host, normalize: normalize).target
    }

    static func normalizePath(_ p: String) -> String {
        URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path
    }

    mutating func markSeen(_ id: String? = nil) {
        for i in sessions.indices where id == nil || sessions[i].id == id { sessions[i].seen = true }
    }

    mutating func remove(_ id: String) { sessions.removeAll { $0.id == id } }

    /// Answered from the notch: back to work.
    @discardableResult
    mutating func resume(_ id: String, at now: Date = Date()) -> Bool {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].state == .waiting else { return false }
        let hadWait = sessions[i].wait != nil
        sessions[i].state = .working
        sessions[i].line = nil
        sessions[i].wait = nil
        sessions[i].since = now
        return hadWait
    }

    /// Finished results older than `keepFinished` drop off; working ones stay, however long.
    mutating func prune(_ now: Date) {
        sessions.removeAll { ($0.state == .done || $0.state == .failed) && now.timeIntervalSince($0.since) > Self.keepFinished }
    }

    var working: Int { sessions.filter { $0.state == .working }.count }
    var waiting: Int { sessions.filter { $0.state == .waiting || $0.notice?.pending == true }.count }
    /// Finished and not looked at yet.
    var unseenDone: Int { sessions.filter { ($0.state == .done || $0.state == .failed) && !$0.seen }.count }
    /// Waiting first, then working, then the newest results.
    var ordered: [AgentSession] {
        func rank(_ s: AgentSession) -> Int {
            if s.isHalted { return 0 }
            switch s.state { case .waiting: return 0; case .working: return 1; case .failed: return 2; case .done: return 3 }
        }
        return sessions.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.since > $1.since }
    }
}

/// How long something took, the way you'd say it: "40 s", "11 min", "1 h 5 min".
func agentDuration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded())
    if s < 60 { return "\(max(s, 1)) s" }
    let m = s / 60
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}

/// Adds Perch's hooks to a tool's JSON settings and takes them out again, leaving
/// everything else (your own hooks, other settings) exactly as it was.
enum AgentHookConfig {
    /// Every command Perch adds contains this, which is how its own entries are found again.
    static let marker = "perch-hook"

    /// The events each tool reports, and a timeout for the one that waits for you.
    static func events(for tool: AgentTool) -> [(name: String, timeout: Int?, async: Bool, matcher: String?)] {
        switch tool {
        case .claudeCode:
            return [("UserPromptSubmit", 5, false, nil), ("PermissionRequest", 600, false, nil),
                    ("PreToolUse", 5, true, questionMatcher), ("PostToolUse", 5, true, nil),
                    ("Notification", 5, false, nil), ("Stop", 5, false, nil), ("StopFailure", 5, false, nil), ("SessionEnd", 2, false, nil)]
        case .codex:
            return [("UserPromptSubmit", 5, false, nil), ("PermissionRequest", 600, false, nil), ("Stop", 5, false, nil), ("SessionEnd", 2, false, nil)]
        default:
            return []
        }
    }

    /// The tools whose waits are the app's to answer: Perch shows them, never Allow or Deny.
    static let questionTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]
    static let questionMatcher = "AskUserQuestion|ExitPlanMode"

    /// No matcher, "" and "*" all mean every tool.
    static func sameMatcher(_ a: String?, _ b: String?) -> Bool {
        func norm(_ m: String?) -> String? { (m == "" || m == "*") ? nil : m }
        return norm(a) == norm(b)
    }

    static func isOurs(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.contains(marker) == true
    }

    /// The settings with Perch's hooks added (replacing any older Perch entries).
    static func install(into root: [String: Any], tool: AgentTool, command: String) -> [String: Any] {
        var root = remove(from: root)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        for e in events(for: tool) {
            var handler: [String: Any] = ["type": "command", "command": command]
            if let t = e.timeout { handler["timeout"] = t }
            if e.async { handler["async"] = true }
            var groups = (hooks[e.name] as? [Any]) ?? []
            var group: [String: Any] = ["hooks": [handler]]
            if let m = e.matcher { group["matcher"] = m }
            groups.append(group)
            hooks[e.name] = groups
        }
        root["hooks"] = hooks
        return root
    }

    /// The settings without any of Perch's hooks. Groups left empty go; nothing else changes.
    static func remove(from root: [String: Any]) -> [String: Any] {
        var root = root
        guard var hooks = root["hooks"] as? [String: Any] else { return root }
        for (event, value) in hooks {
            guard let groups = value as? [Any] else { continue }
            var kept: [Any] = []
            for group in groups {
                guard var g = group as? [String: Any], let handlers = g["hooks"] as? [Any] else { kept.append(group); continue }
                let others = handlers.filter { !isOurs($0) }
                if others.count == handlers.count { kept.append(group); continue }
                if others.isEmpty { continue }
                g["hooks"] = others
                kept.append(g)
            }
            if kept.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = kept }
        }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        return root
    }

    /// Whether Perch's hooks are in these settings, for every event Perch needs.
    static func isInstalled(_ root: [String: Any], tool: AgentTool) -> Bool {
        guard let hooks = root["hooks"] as? [String: Any] else { return false }
        return events(for: tool).allSatisfy { e in
            ((hooks[e.name] as? [Any]) ?? []).contains { group in
                ((group as? [String: Any])?["hooks"] as? [Any])?.contains(where: isOurs) == true
            }
        }
    }

    enum InstallState: Equatable {
        /// No Perch hook at all.
        case none
        /// Every event has Perch's hook, with the timeout and async setting Perch expects.
        case current
        /// Perch's hooks are there but incomplete or out of date.
        case stale
    }

    /// Commands aren't compared: the launcher's path is fixed and rewritten at every start.
    static func installState(_ root: [String: Any], tool: AgentTool) -> InstallState {
        guard let hooks = root["hooks"] as? [String: Any] else { return .none }
        var anyOurs = false, allCurrent = true
        for e in events(for: tool) {
            let handlers: [(handler: [String: Any], matcher: String?)] = ((hooks[e.name] as? [Any]) ?? []).flatMap { group -> [(handler: [String: Any], matcher: String?)] in
                let g = group as? [String: Any]
                return (g?["hooks"] as? [Any])?.filter(isOurs).compactMap { h in
                    (h as? [String: Any]).map { ($0, g?["matcher"] as? String) }
                } ?? []
            }
            if !handlers.isEmpty { anyOurs = true }
            let ok = handlers.contains { h in
                (h.handler["timeout"] as? Int) == e.timeout && ((h.handler["async"] as? Bool) ?? false) == e.async
                    && Self.sameMatcher(h.matcher, e.matcher)
            }
            if !ok { allCurrent = false }
        }
        // Perch hooks on events this tool no longer needs also count as present.
        if !anyOurs {
            anyOurs = hooks.values.contains { ($0 as? [Any])?.contains { g in
                ((g as? [String: Any])?["hooks"] as? [Any])?.contains(where: isOurs) == true } == true }
        }
        if !anyOurs { return .none }
        return allCurrent ? .current : .stale
    }

    /// What a PermissionRequest hook prints for an answer; nil leaves the tool's own prompt.
    static func decision(allow: Bool?, tool: AgentTool) -> String? {
        guard let allow else { return nil }
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if !allow { decision["message"] = "Denied from the notch in Perch." }
        let out: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Whether Perch can really answer a permission request, in one place.
enum AgentAnswerPolicy {
    /// Hosts whose own prompt Perch can't answer for, per tool. Claude Code in VS Code (and in
    /// VS Code's terminal, which can't be told apart) starts here so no Allow is ever dead.
    /// Emptying this is the one-line switch if the extension is found to honour the answer.
    static let unanswerableHosts: [AgentTool: Set<String>] = [
        .claudeCode: ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
                      "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf"]
    ]

    enum Reason: Equatable { case ok, notHooked, approveOff, hostInFront, hostCannotAnswer, connectionClosed }

    static func check(tool: AgentTool, hostBundle: String?, channelOpen: Bool, approveFromNotch: Bool, hostInFront: Bool) -> Reason {
        guard AgentTool.hooked.contains(tool) else { return .notHooked }
        guard channelOpen else { return .connectionClosed }
        guard approveFromNotch else { return .approveOff }
        if hostInFront { return .hostInFront }
        if let b = hostBundle, unanswerableHosts[tool]?.contains(b) == true { return .hostCannotAnswer }
        return .ok
    }
}

/// The names of the apps agents run in.
enum AgentHost {
    private static let known: [String: String] = [
        "com.microsoft.VSCode": "Visual Studio Code",
        "com.microsoft.VSCodeInsiders": "Visual Studio Code - Insiders",
        "com.vscodium": "VSCodium",
        "com.todesktop.230313mzl4w4u92": "Cursor",
        "com.exafunction.windsurf": "Windsurf",
        "com.apple.Terminal": "Terminal",
        "com.googlecode.iterm2": "iTerm",
        "com.mitchellh.ghostty": "Ghostty",
        "dev.warp.Warp-Stable": "Warp",
        "com.anthropic.claudefordesktop": "Claude",
        "com.openai.chat": "ChatGPT",
    ]

    /// The fixed table's name for a host, else the fallback.
    static func name(bundle: String?, fallback: String) -> String {
        bundle.flatMap { known[$0] } ?? fallback
    }

    static func isKnown(_ bundle: String?) -> Bool { bundle.map { known[$0] != nil } ?? false }
}
