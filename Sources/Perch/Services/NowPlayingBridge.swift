import AppKit

/// What MediaRemote reports, as the helper sends it.
struct BridgeTrack: Equatable {
    var bundleID = ""          // the app playing (for web media, the browser)
    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var elapsed: Double = 0
    var rate: Double = 0
    var timestamp: Double = 0  // when `elapsed` was measured (Unix time)
    var playing = false
    var mediaType = ""

    /// Where playback is now, advancing from the last report while playing.
    var position: Double {
        guard playing, timestamp > 0 else { return elapsed }
        let now = Date().timeIntervalSince1970
        return min(elapsed + (now - timestamp) * max(rate, 1), duration > 0 ? duration : .infinity)
    }
}

/// Runs Perch's Now Playing helper inside the system perl (the one binary macOS still
/// lets read the system-wide Now Playing info) and relays what it reports. Works for
/// every app — Music, Spotify, browsers, podcasts — and controls them too.
final class NowPlayingBridge {
    var onTrack: (BridgeTrack) -> Void = { _ in }
    var onArtwork: (NSImage?) -> Void = { _ in }

    /// True once the helper has reported at least once; until then Perch falls back to
    /// scripting Music and Spotify directly.
    private(set) var isLive = false

    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var restarts: [Date] = []
    private var stopped = false

    static var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: "/usr/bin/perl") && resources != nil
    }

    private static var resources: (script: URL, library: URL)? {
        guard let dir = Bundle.main.resourceURL else { return nil }
        let script = dir.appendingPathComponent("perch-nowplaying.pl")
        let library = dir.appendingPathComponent("libPerchNowPlaying.dylib")
        let fm = FileManager.default
        return fm.fileExists(atPath: script.path) && fm.fileExists(atPath: library.path) ? (script, library) : nil
    }

    func start() {
        stopped = false
        guard process == nil, let res = Self.resources else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [res.script.path, res.library.path]
        let out = Pipe(), inPipe = Pipe()
        p.standardOutput = out
        p.standardInput = inPipe
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // Empty means end of file: the helper has gone. Stop listening, or macOS calls
            // this again at once, forever, and a whole CPU core spins on a dead pipe.
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                try? handle.close()
                return
            }
            DispatchQueue.main.async { self?.consume(data) }
        }
        output = out.fileHandleForReading
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.exited() }
        }
        do {
            try p.run()
            process = p
            input = inPipe.fileHandleForWriting
        } catch {
            NSLog("Perch: Now Playing helper didn't start: \(error.localizedDescription)")
        }
    }

    func stop() {
        stopped = true
        process?.terminate()
        process = nil
        closePipes()
    }

    /// Lets go of the helper's pipes, so nothing keeps listening to a process that's gone.
    private func closePipes() {
        output?.readabilityHandler = nil
        try? output?.close()
        output = nil
        try? input?.close()
        input = nil
        buffer = Data()
    }

    /// play, pause, toggle, next, previous, seek <seconds>, refresh
    func send(_ command: String) {
        guard let input else { return }
        try? input.write(contentsOf: Data((command + "\n").utf8))
    }

    // MARK: -

    private func exited() {
        process = nil
        closePipes()
        guard !stopped else { return }
        // Restart, but give up if it keeps dying (e.g. a future macOS closes the door):
        // the AppleScript fallback still covers Music and Spotify.
        restarts = restarts.filter { $0.timeIntervalSinceNow > -60 } + [Date()]
        if restarts.count <= 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.start() }
        } else {
            isLive = false
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            isLive = true
            var t = BridgeTrack()
            t.bundleID = (obj["parent"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (obj["bundle"] as? String ?? "")
            t.title = obj["title"] as? String ?? ""
            t.artist = obj["artist"] as? String ?? ""
            t.album = obj["album"] as? String ?? ""
            t.duration = obj["duration"] as? Double ?? 0
            t.elapsed = obj["elapsed"] as? Double ?? 0
            t.rate = obj["rate"] as? Double ?? 0
            t.timestamp = obj["timestamp"] as? Double ?? 0
            t.playing = obj["playing"] as? Bool ?? false
            t.mediaType = obj["mediaType"] as? String ?? ""
            onTrack(t)
            if let art = obj["artwork"] as? String, let bytes = Data(base64Encoded: art) {
                onArtwork(NSImage(data: bytes))
            } else if obj["noArtwork"] as? Bool == true {
                onArtwork(nil)
            }
        }
    }
}
