import AppKit
import AVFoundation
import Speech
import Combine

/// Perch's voice: press and hold the island (or ⌃⌥Space), speak, let go of the thought.
/// Speech is recognised on-device where the Mac supports it. Common commands are
/// understood instantly by `VoiceCommands`; anything else goes to Claude when that's
/// switched on in Settings › Voice & Claude.
final class VoiceService: NSObject, ObservableObject {
    static let shared = VoiceService()

    enum Phase: Equatable {
        case idle
        case listening(String)
        case thinking(String)
        case reply(String, ok: Bool)
        case confirm(String, detail: String)

        var isIdle: Bool { self == .idle }
        var isConfirm: Bool { if case .confirm = self { return true }; return false }
    }

    @Published private(set) var phase: Phase = .idle
    /// Microphone level 0…1, for the waveform.
    @Published private(set) var level: Double = 0

    /// Runs a parsed command and returns what to say back. Set by the controller.
    var run: (VoiceCommand) -> String = { _ in "" }
    /// Called whenever the voice UI should appear or go away.
    var onActiveChange: (Bool) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var silenceWork: DispatchWorkItem?
    private var hideWork: DispatchWorkItem?
    private var transcript = ""
    private let synth = AVSpeechSynthesizer()
    private var confirmation: CheckedContinuation<Bool, Never>?

    var isListening: Bool { if case .listening = phase { return true }; return false }

    // MARK: listening

    func toggle() {
        isListening ? finish() : start()
    }

    func start() {
        guard !isListening else { return }
        hideWork?.cancel()
        synth.stopSpeaking(at: .immediate)
        authorize { [weak self] ok, problem in
            guard let self else { return }
            guard ok else { return self.show(.reply(problem, ok: false), hideAfter: 4) }
            do { try self.beginRecognition() } catch {
                self.show(.reply("Couldn't start listening: \(error.localizedDescription)", ok: false), hideAfter: 4)
            }
        }
    }

    private func authorize(_ done: @escaping (Bool, String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    return done(false, "Allow Speech Recognition for \(Brand.name) in System Settings › Privacy & Security.")
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        granted ? done(true, "") : done(false, "Allow the Microphone for \(Brand.name) in System Settings › Privacy & Security.")
                    }
                }
            }
        }
    }

    private func beginRecognition() throws {
        guard let recognizer, recognizer.isAvailable else {
            throw NSError(domain: "\(Brand.name)", code: 1, userInfo: [NSLocalizedDescriptionKey: "speech recognition isn't available right now"])
        }
        transcript = ""
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.addsPunctuation = false
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            guard let data = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += data[i] * data[i] }
            let rms = sqrt(sum / Float(max(n, 1)))
            let lvl = min(Double(rms) * 9, 1)
            DispatchQueue.main.async { self?.level = (self?.level ?? 0) * 0.6 + lvl * 0.4 }
        }
        engine.prepare()
        try engine.start()
        if Preferences.shared.hapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        show(.listening(""))
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                    if self.isListening { self.phase = .listening(self.transcript) }
                    self.armSilence(final: result.isFinal)
                }
                if error != nil, self.isListening {
                    self.finish()
                }
            }
        }
        armSilence(final: false, initial: true)
    }

    /// Stop after a pause: 1.4 s of quiet once something's been said, 6 s if nothing has.
    private func armSilence(final: Bool, initial: Bool = false) {
        silenceWork?.cancel()
        if final { return finish() }
        let work = DispatchWorkItem { [weak self] in self?.finish() }
        silenceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (initial || transcript.isEmpty ? 6 : 1.4), execute: work)
    }

    func finish() {
        guard isListening else { return }
        silenceWork?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        level = 0
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return show(.reply("Didn't catch that.", ok: false), hideAfter: 2) }
        handle(text, source: "voice")
    }

    func cancel() {
        silenceWork?.cancel()
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request?.endAudio(); task?.cancel()
        request = nil; task = nil
        confirmation?.resume(returning: false); confirmation = nil
        show(.idle)
    }

    // MARK: understanding

    /// Typed, spoken or Siri-dictated text all end up here.
    func handle(_ text: String, source: String) {
        show(.thinking(text))
        let commands = VoiceCommands.parse(text)
        if !commands.isEmpty {
            let replies = commands.map { run($0) }.filter { !$0.isEmpty }
            UsageStore.shared.recordVoice(text, handledBy: "perch")
            respond(replies.isEmpty ? "Done." : replies.joined(separator: " "), ok: true)
            return
        }
        guard Preferences.shared.claudeEnabled, ClaudeKey.load() != nil else {
            UsageStore.shared.recordVoice(text, handledBy: "unknown")
            respond(Preferences.shared.claudeEnabled
                    ? "Add your Claude API key in \(Brand.name) Settings › Voice & Claude to handle that."
                    : "I don't know that one yet. Turn on Claude in Settings › Voice & Claude for anything else.", ok: false)
            return
        }
        UsageStore.shared.recordVoice(text, handledBy: "claude")
        Task { @MainActor in
            let reply = await Jarvis.shared.ask(text)
            self.respond(reply.text, ok: reply.ok)
        }
    }

    private func respond(_ text: String, ok: Bool) {
        show(.reply(text, ok: ok), hideAfter: max(2.4, min(Double(text.count) / 14, 8)))
        if Preferences.shared.spokenReplies, !text.isEmpty {
            let u = AVSpeechUtterance(string: text)
            u.rate = 0.52
            synth.speak(u)
        }
    }

    // MARK: confirmation, for anything that changes the Mac in a way you can't undo

    @MainActor
    func confirm(_ summary: String, detail: String) async -> Bool {
        hideWork?.cancel()
        show(.confirm(summary, detail: detail))
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            confirmation?.resume(returning: false)
            confirmation = c
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                // Unanswered requests are refused, never assumed.
                if let pending = self?.confirmation { self?.confirmation = nil; pending.resume(returning: false) }
            }
        }
        show(.thinking(ok ? "Running…" : "Cancelled"))
        return ok
    }

    func answerConfirmation(_ allow: Bool) {
        confirmation?.resume(returning: allow)
        confirmation = nil
    }

    // MARK: display

    private func show(_ p: Phase, hideAfter: Double? = nil) {
        phase = p
        onActiveChange(!p.isIdle)
        hideWork?.cancel()
        if let hideAfter {
            let work = DispatchWorkItem { [weak self] in self?.show(.idle) }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + hideAfter, execute: work)
        }
    }
}

/// The Claude API key, kept in the login keychain rather than in preferences.
enum ClaudeKey {
    private static let service = "app.perch.claude"

    static func load() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    static func save(_ key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - Commands

/// What a spoken sentence asks for.
enum VoiceCommand {
    case action(PerchAction)
    case setLevel(AdjustTarget, Double)
    case page(Int)
    case setting(String, Bool?)      // a named Perch setting, on/off (nil = set to that style)
    case openApp(String)
    case quitApp(String)
    case query(String)               // "time", "date", "battery", "volume", "brightness", "playing"
    case feedback(String)
    case timer(Double)               // minutes
    case pomodoro(Bool)              // start / stop
    case stopTimer
}

/// A fast, offline grammar for the things people say most. Sentences joined with "and"
/// or "then" become several commands.
enum VoiceCommands {
    static func parse(_ raw: String) -> [VoiceCommand] {
        let text = raw.lowercased()
            .replacingOccurrences(of: "%", with: " percent")
            .replacingOccurrences(of: "[^a-z0-9 ']", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let fb = match(text, "^(?:tell|ask) claude(?: that| to)? (.+)$") { return [.feedback(fb[0])] }
        let clauses = text.components(separatedBy: " and then ").flatMap { $0.components(separatedBy: " then ") }
            .flatMap { $0.components(separatedBy: " and ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var out: [VoiceCommand] = []
        for clause in clauses {
            guard let c = one(clause) else { return [] }  // any clause we can't read → let Claude try the whole thing
            out.append(c)
        }
        return out
    }

    private static func one(_ s: String) -> VoiceCommand? {
        let t = s.replacingOccurrences(of: "^(please |hey perch |perch |can you |could you )+", with: "", options: .regularExpression)
        let on = t.range(of: "\\b(enable|turn on|switch on|activate|start|show)\\b", options: .regularExpression) != nil
        let off = t.range(of: "\\b(disable|turn off|switch off|deactivate|stop|hide)\\b", options: .regularExpression) != nil
        let toggle: Bool? = on ? true : (off ? false : nil)

        // Timers: "set a timer for 5 minutes", "timer 90 seconds", "start a pomodoro".
        if let m = match(t, "^(?:set |start )?(?:a )?timer (?:for )?(\\d+) ?(seconds?|secs?|minutes?|mins?|hours?)?$")
            ?? match(t, "^(\\d+) ?(seconds?|secs?|minutes?|mins?|hours?) timer$"),
           let n = Double(m[0]) {
            let unit = m.count > 1 ? m[1] : "minutes"
            return .timer(unit.hasPrefix("s") ? n / 60 : (unit.hasPrefix("h") ? n * 60 : n))
        }
        if t.range(of: "^(start |begin )?(a )?(pomodoro|focus session|focus timer)$", options: .regularExpression) != nil { return .pomodoro(true) }
        if t.range(of: "^(stop|end|cancel) (the )?(pomodoro|focus session)$", options: .regularExpression) != nil { return .pomodoro(false) }
        if t.range(of: "^(stop|cancel|clear) (the )?timer$", options: .regularExpression) != nil { return .stopTimer }

        // Levels: "volume 40", "set brightness to 70 percent", "keyboard light 0".
        for (word, target) in [("volume|sound", AdjustTarget.volume), ("brightness|screen", .brightness),
                               ("keyboard(?: light| backlight)?|backlight", .keyboard)] {
            if let n = match(t, "(?:set )?(?:the )?(?:\(word))(?: level)?(?: to| at)? (\\d{1,3})(?: percent)?$")?.first, let v = Double(n) {
                return .setLevel(target, min(v, 100) / 100)
            }
            if t.range(of: "^(?:\(word)) (?:to )?(?:max|maximum|full)$|^(?:max|maximum|full) (?:\(word))$", options: .regularExpression) != nil {
                return .setLevel(target, 1)
            }
        }
        let table: [(String, VoiceCommand)] = [
            ("^(volume up|louder|turn (it|the volume) up|increase (the )?volume)$", .action(.volumeUp)),
            ("^(volume down|quieter|softer|turn (it|the volume) down|decrease (the )?volume|lower (the )?volume)$", .action(.volumeDown)),
            ("^(mute|unmute|silence|mute (the )?(sound|volume|mac))$", .action(.toggleMute)),
            ("^(brighter|brightness up|increase (the )?brightness|turn (the )?brightness up)$", .action(.brightnessUp)),
            ("^(dimmer|dim( the screen)?|brightness down|decrease (the )?brightness|turn (the )?brightness down)$", .action(.brightnessDown)),
            ("^(keyboard (light|backlight) (up|brighter))$", .action(.keyboardUp)),
            ("^(keyboard (light|backlight) (down|dimmer))$", .action(.keyboardDown)),
            ("^(play|pause|resume|play music|pause music|play pause|stop (the )?music)$", .action(.playPause)),
            ("^(next|skip|next (song|track)|skip (this )?(song|track))$", .action(.nextTrack)),
            ("^(previous|last|go back|previous (song|track)|last (song|track))$", .action(.previousTrack)),
            ("^(open|expand) (the )?island$", .action(.openIsland)),
            ("^(close|collapse|hide) (the )?island$", .action(.closeIsland)),
            ("^next page$", .action(.nextPage)),
            ("^(previous|last) page$", .action(.previousPage)),
            ("^(show )?(the )?controls?( center)?$|^control center$", .action(.showControls)),
            ("^(edit|customi[sz]e|arrange) (the )?island$", .action(.editIsland)),
            ("^(open )?(perch )?settings$|^preferences$", .action(.openSettings)),
            ("^lock( the)?( screen| mac| computer)?$", .action(.lockScreen)),
            ("^(what time is it|what's the time|whats the time|time)$", .query("time")),
            ("^(what's the date|whats the date|what day is it|today's date|date)$", .query("date")),
            ("^(battery|how much battery|battery (level|status)|what's my battery)$", .query("battery")),
            ("^(what's playing|whats playing|what song is this|now playing)$", .query("playing")),
            ("^(what's|whats|what is) (the )?(volume)$", .query("volume")),
        ]
        for (pattern, cmd) in table where t.range(of: pattern, options: .regularExpression) != nil { return cmd }

        if let page = match(t, "^(?:go to |show |open )?page (\\d)$")?.first, let n = Int(page) { return .page(n - 1) }
        if t.range(of: "keep (the )?(mac |computer |screen )?awake|caffeinate|caffeine", options: .regularExpression) != nil {
            return .setting("awake", off ? false : true)
        }
        if t.range(of: "\\bdark mode\\b", options: .regularExpression) != nil { return .setting("darkMode", toggle) }

        // Perch's own settings by name.
        let named: [(String, String)] = [
            ("glass|liquid glass|frosted", "glass"), ("clear|transparent|see through|see-through", "clear"),
            ("solid|black island", "solid"), ("tinted|colou?red", "tinted"),
            ("light theme|light island|light look", "lightTheme"), ("dark theme|dark island|dark look", "darkTheme"),
            ("system theme|automatic theme", "systemTheme"),
            ("bouncy", "bouncy"), ("snappy", "snappy"), ("smooth", "smooth"),
            ("reduce(d)? motion", "reduceMotion"), ("haptics?|haptic feedback", "haptics"),
            ("hover", "hover"), ("visuali[sz]er", "visualizer"), ("seconds", "seconds"),
            ("clock face|analog(ue)? clock", "analogClock"), ("battery alerts?", "batteryAlerts"),
            ("bluetooth alerts?", "bluetoothAlerts"), ("focus alerts?", "focusAlerts"),
            ("spoken replies|talk back|voice replies|speak(ing)?", "spokenReplies"),
            ("learning|insights|usage tracking", "learn"), ("swipe(s)? to change page|page swip(e|ing)", "swipePages"),
        ]
        for (pattern, key) in named where t.range(of: "\\b(\(pattern))\\b", options: .regularExpression) != nil {
            if ["glass", "clear", "solid", "tinted", "lightTheme", "darkTheme", "systemTheme", "bouncy", "snappy", "smooth"].contains(key) {
                if off { continue }
                return .setting(key, nil)
            }
            return .setting(key, toggle ?? true)
        }

        if let app = match(t, "^(?:open|launch|start|switch to|go to) (.+)$")?.first { return .openApp(app) }
        if let app = match(t, "^(?:quit|close|exit) (.+)$")?.first { return .quitApp(app) }
        return nil
    }

    private static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }

    /// Finds an installed app by spoken name: exact, then prefix, then contains.
    static func appURL(named spoken: String) -> URL? {
        let name = spoken.replacingOccurrences(of: "^(the )", with: "", options: .regularExpression)
            .replacingOccurrences(of: " app$", with: "", options: .regularExpression).lowercased()
        let fm = FileManager.default
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                    NSHomeDirectory() + "/Applications", "/Applications/Utilities"]
        var apps: [URL] = []
        for d in dirs {
            apps += (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil))?
                .filter { $0.pathExtension == "app" } ?? []
        }
        func base(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
        return apps.first { base($0) == name }
            ?? apps.first { base($0).hasPrefix(name) }
            ?? apps.first { base($0).contains(name) }
    }
}
