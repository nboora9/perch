import Foundation
import AppKit

/// Free-form requests Perch's own grammar can't handle go to Claude, with Perch's
/// abilities offered as tools. Raw HTTPS to the Messages API (there's no Swift SDK).
/// The conversation is kept append-only for the session and starts fresh after a
/// quiet spell. Scripts and shell commands are only offered when switched on in
/// Settings, and every one still waits for a click on the island.
final class Jarvis {
    static let shared = Jarvis()

    struct Reply { let text: String; let ok: Bool }

    /// Runs a Perch command (same executor as voice). Set by the controller.
    var run: (VoiceCommand) -> String = { _ in "" }
    /// Live state for `get_status`. Set by the controller.
    var status: () -> [String: Any] = { [:] }

    private var history: [[String: Any]] = []
    private var lastUse = Date.distantPast
    private let prefs = Preferences.shared

    // MARK: entry point

    @MainActor
    func ask(_ text: String) async -> Reply {
        guard let key = ClaudeKey.load() else { return Reply(text: "Add your Claude API key in Settings.", ok: false) }
        if Date().timeIntervalSince(lastUse) > 600 || history.count > 40 { history = [] }
        lastUse = Date()

        let stamp = Date().formatted(date: .abbreviated, time: .shortened)
        history.append(["role": "user", "content": "[\(stamp), \(TimeZone.current.identifier)] \(text)"])

        for _ in 0..<8 {
            let response: [String: Any]
            do {
                response = try await send(key: key)
            } catch let e as APIError {
                history.removeLast()  // drop the unanswered turn so the next request is well-formed
                return Reply(text: e.message, ok: false)
            } catch {
                history.removeLast()
                return Reply(text: "Couldn't reach Claude: \(error.localizedDescription)", ok: false)
            }

            let content = response["content"] as? [[String: Any]] ?? []
            let stop = response["stop_reason"] as? String ?? ""
            if stop == "refusal" {
                history.removeLast()
                return Reply(text: "Claude declined that request.", ok: false)
            }
            // Append the assistant turn exactly as returned (thinking blocks included).
            history.append(["role": "assistant", "content": content])

            guard stop == "tool_use" else {
                let said = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
                    .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                return Reply(text: said.isEmpty ? "Done." : said, ok: stop != "max_tokens")
            }

            var results: [[String: Any]] = []
            for block in content where block["type"] as? String == "tool_use" {
                let id = block["id"] as? String ?? ""
                let name = block["name"] as? String ?? ""
                let input = block["input"] as? [String: Any] ?? [:]
                let (output, isError) = await execute(name, input)
                var r: [String: Any] = ["type": "tool_result", "tool_use_id": id, "content": output]
                if isError { r["is_error"] = true }
                results.append(r)
            }
            history.append(["role": "user", "content": results])
        }
        return Reply(text: "That took too many steps — try asking more simply.", ok: false)
    }

    // MARK: HTTP

    struct APIError: Error { let message: String }

    private func send(key: String) async throws -> [String: Any] {
        var body: [String: Any] = [
            "model": prefs.claudeModel,
            "max_tokens": 16000,
            "system": Self.systemPrompt,
            "tools": tools,
            "messages": history,
            "output_config": ["effort": prefs.claudeEffort],
        ]
        var betas: [String] = []
        // Server-side fallback if a request is declined by a safety classifier.
        if ["claude-opus-5", "claude-fable-5-1", "claude-opus-5-5"].contains(prefs.claudeModel) {
            body["fallbacks"] = "default"
            betas.append("server-side-fallback-2026-07-01")
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        if !betas.isEmpty { request.setValue(betas.joined(separator: ","), forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard code == 200 else {
            let detail = (json["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
            switch code {
            case 401: throw APIError(message: "That Claude API key wasn't accepted.")
            case 429: throw APIError(message: "Claude is rate-limiting right now — try again in a moment.")
            case 500...599: throw APIError(message: "Claude is busy right now — try again shortly.")
            default: throw APIError(message: "Claude said: \(detail)")
            }
        }
        return json
    }

    // MARK: tools

    private static let systemPrompt = """
    You are Perch, a voice assistant that lives in the notch of the user's Mac. Requests are \
    usually spoken, so they can be loose or misheard; infer the intent. Your reply appears in a \
    small strip on the island and may be read aloud: keep it to one or two short sentences, \
    plain text, no markdown or lists.

    Act through the tools. Prefer Perch's own tools (perch_action, set_level, change_setting, \
    open_app, open_url) over scripts. Use get_status rather than guessing the current state. \
    Only reach for run_applescript or run_shell when nothing else can do the job; the user \
    approves each one on screen, so give a plain one-line summary of what it will do. If no \
    tool can do what was asked, say so briefly instead of improvising.
    """

    private var tools: [[String: Any]] {
        let actions = PerchAction.allCases.filter { $0 != .none && $0 != .peek }.map(\.rawValue)
        let settings = ["glass", "clear", "solid", "tinted", "lightTheme", "darkTheme", "systemTheme",
                        "bouncy", "snappy", "smooth", "reduceMotion", "haptics", "hover", "visualizer", "seconds",
                        "analogClock", "batteryAlerts", "bluetoothAlerts", "focusAlerts", "spokenReplies", "learn",
                        "swipePages", "awake", "darkMode"]
        func tool(_ name: String, _ description: String, _ props: [String: Any]) -> [String: Any] {
            ["name": name, "description": description, "strict": true,
             "input_schema": ["type": "object", "properties": props, "required": Array(props.keys),
                              "additionalProperties": false]]
        }
        var list: [[String: Any]] = [
            tool("perch_action", "Run one of Perch's built-in actions: media control, volume/brightness/keyboard-light steps, open/close the island or its pages, show controls, keep awake, toggle macOS Dark Mode, lock the screen, open \(Brand.name) settings or edit mode.",
                 ["action": ["type": "string", "enum": actions]]),
            tool("set_level", "Set system volume, display brightness or keyboard backlight to an exact percentage.",
                 ["target": ["type": "string", "enum": ["volume", "brightness", "keyboard"]],
                  "percent": ["type": "integer", "description": "0 to 100"]]),
            tool("change_setting", "Change a \(Brand.name) setting. Style choices (glass, clear, solid, tinted, light/dark/system theme, bouncy/snappy/smooth motion) are applied as-is and ignore `on`; the rest are switched on or off. 'awake' keeps the Mac awake; 'darkMode' is macOS Dark Mode.",
                 ["setting": ["type": "string", "enum": settings], "on": ["type": "boolean"]]),
            tool("open_app", "Open (or bring forward) an installed Mac app by name.", ["name": ["type": "string"]]),
            tool("quit_app", "Quit a running Mac app by name.", ["name": ["type": "string"]]),
            tool("open_url", "Open a web address or URL scheme in the default handler.", ["url": ["type": "string"]]),
            tool("get_status", "Current time, battery, volume, brightness, keyboard light, Dark Mode, what's playing, the front app and \(Brand.name)'s appearance settings.", [:]),
            tool("get_usage_insights", "Patterns \(Brand.name) has learned from how this Mac is used: suggested app for this hour, habits, most-used apps.", [:]),
            tool("note_for_developer", "Pass feedback about \(Brand.name) itself to the developer (Claude Code), e.g. a feature request or a bug.",
                 ["text": ["type": "string"]]),
        ]
        if prefs.claudeAllowScripts {
            list.append(tool("run_applescript", "Run an AppleScript on the Mac after the user approves it on screen.",
                             ["script": ["type": "string"], "summary": ["type": "string", "description": "One plain sentence shown to the user for approval."]]))
            list.append(tool("run_shell", "Run a zsh command on the Mac after the user approves it on screen. Returns stdout/stderr (trimmed).",
                             ["command": ["type": "string"], "summary": ["type": "string", "description": "One plain sentence shown to the user for approval."]]))
        }
        return list
    }

    @MainActor
    private func execute(_ name: String, _ input: [String: Any]) async -> (String, Bool) {
        switch name {
        case "perch_action":
            guard let a = (input["action"] as? String).flatMap(PerchAction.init(rawValue:)) else { return ("Unknown action.", true) }
            let r = run(.action(a))
            return (r.isEmpty ? "Done: \(a.title)." : r, false)
        case "set_level":
            guard let t = (input["target"] as? String).flatMap(AdjustTarget.init(rawValue:)),
                  let p = input["percent"] as? Int else { return ("Bad level.", true) }
            return (run(.setLevel(t, Double(min(max(p, 0), 100)) / 100)), false)
        case "change_setting":
            guard let key = input["setting"] as? String else { return ("Bad setting.", true) }
            return (run(.setting(key, input["on"] as? Bool)), false)
        case "open_app":
            return (run(.openApp(input["name"] as? String ?? "")), false)
        case "quit_app":
            return (run(.quitApp(input["name"] as? String ?? "")), false)
        case "open_url":
            guard let s = input["url"] as? String, let url = URL(string: s) else { return ("Not a valid URL.", true) }
            NSWorkspace.shared.open(url)
            return ("Opened \(s).", false)
        case "get_status":
            let data = (try? JSONSerialization.data(withJSONObject: status(), options: [.sortedKeys])) ?? Data()
            return (String(decoding: data, as: UTF8.self), false)
        case "get_usage_insights":
            let u = UsageStore.shared
            var lines = u.insights.map { "\($0.title): \($0.detail)" }
            if let s = u.suggestion { lines.append("Suggested app now: \(s.name)") }
            let top = u.appTotals(days: 7).prefix(5).map { "\($0.name) \(Int($0.minutes)) min" }
            if !top.isEmpty { lines.append("Most used apps this week: " + top.joined(separator: ", ")) }
            return (lines.isEmpty ? "Not enough history yet." : lines.joined(separator: "\n"), false)
        case "note_for_developer":
            return (run(.feedback(input["text"] as? String ?? "")), false)
        case "run_applescript":
            guard prefs.claudeAllowScripts, let script = input["script"] as? String else { return ("Scripts are switched off in Settings.", true) }
            guard await VoiceService.shared.confirm(input["summary"] as? String ?? "Run an AppleScript", detail: script) else {
                return ("The user declined.", true)
            }
            var error: NSDictionary?
            let out = NSAppleScript(source: script)?.executeAndReturnError(&error)
            if let error { return ("AppleScript error: \(error[NSAppleScript.errorMessage] ?? error)", true) }
            return (out?.stringValue ?? "Done.", false)
        case "run_shell":
            guard prefs.claudeAllowScripts, let command = input["command"] as? String else { return ("Shell commands are switched off in Settings.", true) }
            guard await VoiceService.shared.confirm(input["summary"] as? String ?? "Run a shell command", detail: command) else {
                return ("The user declined.", true)
            }
            return await Self.shell(command)
        default:
            return ("Unknown tool \(name).", true)
        }
    }

    private static func shell(_ command: String) async -> (String, Bool) {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/zsh")
                p.arguments = ["-lc", command]
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do { try p.run() } catch { return c.resume(returning: (error.localizedDescription, true)) }
                DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if p.isRunning { p.terminate() } }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let text = String(decoding: data.prefix(4000), as: UTF8.self)
                c.resume(returning: ("exit \(p.terminationStatus)\n\(text)", p.terminationStatus != 0))
            }
        }
    }
}
