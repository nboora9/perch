import AppKit

/// Serialised AppleScript access to the media players. An actor so the (not thread-safe)
/// NSAppleScript instances are only ever touched one at a time.
actor AppleScriptRunner {

    enum Command { case playPause, next, previous }

    private struct Player {
        let name: String
        let bundleID: String
        let durationIsMilliseconds: Bool
    }

    private let players = [
        Player(name: "Music", bundleID: "com.apple.Music", durationIsMilliseconds: false),
        Player(name: "Spotify", bundleID: "com.spotify.client", durationIsMilliseconds: true)
    ]

    private var compiled: [String: NSAppleScript] = [:]

    // MARK: running apps

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private func activePlayers() -> [Player] {
        players.filter { isRunning($0.bundleID) }
    }

    // MARK: reading state

    func currentTrack() -> NowPlaying {
        var paused: NowPlaying?
        for player in activePlayers() {
            guard let raw = run(script: stateScript(for: player)), !raw.isEmpty else { continue }
            let parts = raw.components(separatedBy: "\u{1F}")
            guard parts.count >= 6 else { continue }
            let state = parts[0]
            guard state != "stopped", !parts[1].isEmpty else { continue }

            var np = NowPlaying()
            np.app = player.name
            np.title = parts[1]
            np.artist = parts[2]
            np.album = parts[3]
            let rawDuration = Double(parts[4]) ?? 0
            np.duration = player.durationIsMilliseconds ? rawDuration / 1000 : rawDuration
            np.position = Double(parts[5]) ?? 0
            np.isPlaying = state == "playing"
            np.artworkID = "\(player.name)|\(np.album)|\(np.title)"

            if np.isPlaying { return np }      // a playing app always wins
            if paused == nil { paused = np }
        }
        return paused ?? .empty
    }

    private func stateScript(for player: Player) -> String {
        """
        tell application id "\(player.bundleID)"
            set playerStateVal to (player state as text)
            if playerStateVal is "stopped" then return "stopped"
            set t to current track
            set nm to ""
            set ar to ""
            set al to ""
            set du to 0
            set ps to 0
            try
                set nm to (name of t as text)
            end try
            try
                set ar to (artist of t as text)
            end try
            try
                set al to (album of t as text)
            end try
            try
                set du to (duration of t)
            end try
            try
                set ps to (player position)
            end try
            return playerStateVal & (ASCII character 31) & nm & (ASCII character 31) & ar & (ASCII character 31) & al & (ASCII character 31) & (du as text) & (ASCII character 31) & (ps as text)
        end tell
        """
    }

    // MARK: artwork

    func artwork(for now: NowPlaying) -> NSImage? {
        guard !now.title.isEmpty else { return nil }
        if now.app == "Music" {
            let script = """
            tell application id "com.apple.Music"
                try
                    set d to raw data of artwork 1 of current track
                    return d
                on error
                    return ""
                end try
            end tell
            """
            if let data = runForData(script: script), data.count > 64 {
                return NSImage(data: data)
            }
            return nil
        }
        if now.app == "Spotify" {
            let script = """
            tell application id "com.spotify.client"
                try
                    return (artwork url of current track) as text
                on error
                    return ""
                end try
            end tell
            """
            if let urlString = run(script: script),
               let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
               let data = try? Data(contentsOf: url) {
                return NSImage(data: data)
            }
        }
        return nil
    }

    // MARK: transport

    func command(_ command: Command, app: String) {
        guard let player = players.first(where: { $0.name == app }), isRunning(player.bundleID) else {
            // Unknown player: fall back to a synthesized media key, which every app honours.
            MediaKeySender.send(command)
            return
        }
        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        }
        _ = run(script: "tell application id \"\(player.bundleID)\" to \(verb)")
    }

    func seek(to seconds: Double, app: String) {
        guard let player = players.first(where: { $0.name == app }), isRunning(player.bundleID) else { return }
        _ = run(script: "tell application id \"\(player.bundleID)\" to set player position to \(Int(seconds))")
    }

    // MARK: plumbing

    private func script(_ source: String) -> NSAppleScript? {
        if let existing = compiled[source] { return existing }
        guard let made = NSAppleScript(source: source) else { return nil }
        compiled[source] = made
        return made
    }

    private func run(script source: String) -> String? {
        guard let s = script(source) else { return nil }
        var error: NSDictionary?
        let result = s.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.stringValue
    }

    private func runForData(script source: String) -> Data? {
        guard let s = script(source) else { return nil }
        var error: NSDictionary?
        let result = s.executeAndReturnError(&error)
        if error != nil { return nil }
        return result.data
    }
}

/// Synthesizes the hardware media keys, for players we can't script.
enum MediaKeySender {
    static func send(_ command: AppleScriptRunner.Command) {
        let key: Int32
        switch command {
        case .playPause: key = 16   // NX_KEYTYPE_PLAY
        case .next: key = 17        // NX_KEYTYPE_NEXT
        case .previous: key = 18    // NX_KEYTYPE_PREVIOUS
        }
        DispatchQueue.main.async {
            post(key: key, down: true)
            post(key: key, down: false)
        }
    }

    private static func post(key: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(down ? 0x0a00 : 0x0b00))
        let data1 = Int((key << 16) | (down ? 0x0a00 : 0x0b00))
        guard let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        ) else { return }
        event.cgEvent?.post(tap: .cghidEventTap)
    }
}
