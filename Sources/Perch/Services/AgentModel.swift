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

/// One thing an agent told Perch, the same shape whichever tool said it.
struct AgentEvent: Equatable {
    enum Kind: Equatable {
        /// You sent it something: it's working.
        case started
        /// It wants to run something and is waiting for Allow or Deny.
        case needsApproval(action: String, detail: String)
        /// It asked you something (a question, a choice).
        case needsInput(String)
        /// Back to work after waiting (a tool ran).
        case resumed
        /// The turn finished; its last words.
        case finished(String?)
        case failed(String?)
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

        switch json["hook_event_name"] as? String {
        case "UserPromptSubmit":
            return event(.started)
        case "PermissionRequest":
            let name = (json["tool_name"] as? String) ?? "a tool"
            return event(.needsApproval(action: name, detail: describe(json["tool_input"])))
        case "PostToolUse":
            var e = event(.resumed)
            e.step = json["tool_name"] as? String
            e.stepDetail = AgentStep.brief(json["tool_input"])
            return e
        case "Stop":
            // A subagent's own stop isn't the session's turn ending.
            if json["agent_id"] != nil { return nil }
            return event(.finished(json["last_assistant_message"] as? String))
        case "StopFailure":
            return event(.failed(json["last_assistant_message"] as? String))
        case "Notification":
            // permission_prompt repeats a PermissionRequest that's already showing; the rest
            // (signed in, quotas) aren't about the work.
            let asks: Set = ["elicitation_dialog", "agent_needs_input"]
            guard let type = json["notification_type"] as? String, asks.contains(type) else { return nil }
            return event(.needsInput((json["message"] as? String) ?? "\(tool.name) has a question"))
        case "SessionEnd":
            return event(.ended)
        default:
            return nil
        }
    }

    /// `perch notify "Build finished"`, with an optional status and title.
    private static func parseNotify(_ json: [String: Any]) -> AgentEvent? {
        let message = (json["message"] as? String).map(clean) ?? ""
        let title = (json["title"] as? String).map(clean)
        guard !message.isEmpty || title?.isEmpty == false else { return nil }
        let session = title?.isEmpty == false ? title! : "notify"
        let text = message.isEmpty ? nil : message
        switch json["status"] as? String {
        case "failed", "error": return AgentEvent(tool: .script, session: session, cwd: nil, kind: .failed(text))
        case "needs", "input", "waiting": return AgentEvent(tool: .script, session: session, cwd: nil, kind: .needsInput(text ?? session))
        case "started", "working": return AgentEvent(tool: .script, session: session, cwd: nil, kind: .started)
        default: return AgentEvent(tool: .script, session: session, cwd: nil, kind: .finished(text))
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

    /// Whitespace collapsed to single spaces.
    static func clean(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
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

    var title: String { project.isEmpty ? tool.name : "\(tool.name) · \(project)" }
}

/// Keeps the sessions up to date from events. A value type, so it's tested on its own.
struct AgentLedger: Equatable {
    private(set) var sessions: [AgentSession] = []

    /// Finished work stays listed this long, then drops off.
    static let keepFinished: TimeInterval = 2 * 3600

    @discardableResult
    mutating func apply(_ e: AgentEvent, at now: Date = Date(), host: (bundle: String?, pid: Int32?) = (nil, nil), holdWaiting: Bool = false) -> AgentSession? {
        prune(now)
        if case .ended = e.kind {
            // A closed session that finished stays listed so its result can still be read.
            sessions.removeAll { $0.id == e.key && ($0.state == .working || $0.state == .waiting) }
            return nil
        }
        var s = sessions.first { $0.id == e.key }
            ?? AgentSession(id: e.key, tool: e.tool, project: AgentHookParser.project(e.cwd), state: .working, since: now)
        if let cwd = e.cwd, !cwd.isEmpty { s.project = AgentHookParser.project(cwd) }
        if let b = host.bundle { s.hostBundle = b }
        if let p = host.pid { s.hostPID = p }
        let was = s.state
        // A request is still open: other events of the session don't end the wait.
        let hold = holdWaiting && was == .waiting
        switch e.kind {
        case .finished, .failed:
            if hold { return s }
        default: break
        }
        switch e.kind {
        case .started:
            s.state = .working; s.line = nil; s.turnStarted = now; s.seen = false
            s.step = nil; s.stepDetail = nil; s.stepAt = nil; s.steps = 0; s.trail = []
        case .resumed:
            // A step of a turn in progress. A late tool event never reopens a finished turn,
            // nor brings back a session that has gone.
            guard sessions.contains(where: { $0.id == s.id }), s.state == .working || s.state == .waiting else { return s }
            if let step = e.step {
                s.step = step; s.stepDetail = e.stepDetail; s.stepAt = now; s.steps += 1
                s.trail = Array((s.trail + [step]).suffix(AgentSession.trailLength))
            }
            if s.state == .waiting, !hold { s.state = .working; s.line = nil }
        case .needsApproval(let action, let detail):
            s.state = .waiting; s.line = detail.isEmpty ? action : detail; s.seen = false
            if s.turnStarted == nil { s.turnStarted = now }
        case .needsInput(let text):
            s.state = .waiting; s.line = AgentHookParser.summary(text); s.seen = false
        case .finished(let text):
            s.state = .done; s.line = AgentHookParser.summary(text); s.seen = false
        case .failed(let text):
            s.state = .failed; s.line = AgentHookParser.summary(text) ?? "Stopped with an error"; s.seen = false
        case .ended:
            break
        }
        if s.state != was { s.since = now }
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s } else { sessions.append(s) }
        return s
    }

    mutating func markSeen(_ id: String? = nil) {
        for i in sessions.indices where id == nil || sessions[i].id == id { sessions[i].seen = true }
    }

    mutating func remove(_ id: String) { sessions.removeAll { $0.id == id } }

    /// Answered from the notch: back to work.
    mutating func resume(_ id: String, at now: Date = Date()) {
        guard let i = sessions.firstIndex(where: { $0.id == id }), sessions[i].state == .waiting else { return }
        sessions[i].state = .working
        sessions[i].line = nil
        sessions[i].since = now
    }

    /// Finished results older than `keepFinished` drop off; working ones stay, however long.
    mutating func prune(_ now: Date) {
        sessions.removeAll { ($0.state == .done || $0.state == .failed) && now.timeIntervalSince($0.since) > Self.keepFinished }
    }

    var working: Int { sessions.filter { $0.state == .working }.count }
    var waiting: Int { sessions.filter { $0.state == .waiting }.count }
    /// Finished and not looked at yet.
    var unseenDone: Int { sessions.filter { ($0.state == .done || $0.state == .failed) && !$0.seen }.count }
    /// Waiting first, then working, then the newest results.
    var ordered: [AgentSession] {
        func rank(_ s: AgentSession) -> Int {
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
    static func events(for tool: AgentTool) -> [(name: String, timeout: Int?, async: Bool)] {
        switch tool {
        case .claudeCode:
            return [("UserPromptSubmit", 5, false), ("PermissionRequest", 600, false), ("PostToolUse", 5, true),
                    ("Notification", 5, false), ("Stop", 5, false), ("StopFailure", 5, false), ("SessionEnd", 2, false)]
        case .codex:
            return [("UserPromptSubmit", 5, false), ("PermissionRequest", 600, false), ("Stop", 5, false), ("SessionEnd", 2, false)]
        default:
            return []
        }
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
            groups.append(["hooks": [handler]])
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
            let handlers: [[String: Any]] = ((hooks[e.name] as? [Any]) ?? []).flatMap { group -> [[String: Any]] in
                ((group as? [String: Any])?["hooks"] as? [Any])?.filter(isOurs).compactMap { $0 as? [String: Any] } ?? []
            }
            if !handlers.isEmpty { anyOurs = true }
            let ok = handlers.contains { h in
                (h["timeout"] as? Int) == e.timeout && ((h["async"] as? Bool) ?? false) == e.async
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
