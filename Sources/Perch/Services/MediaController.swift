import AppKit
import CoreImage
import Combine

/// One "now playing" snapshot, whatever app it came from.
struct NowPlaying: Equatable {
    var app: String = ""          // "Music" or "Spotify"
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var duration: Double = 0
    var position: Double = 0
    var isPlaying: Bool = false
    var artworkID: String = ""    // app+album+title, so art only reloads when it changes
    var bundleID: String = ""     // the app it's coming from
    var kind: MediaKind = .music
    /// When `position` was true.
    var positionDate = Date()

    static let empty = NowPlaying()

    /// Where playback is at `date`, counting on from the last report while playing.
    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return position }
        return min(position + date.timeIntervalSince(positionDate), duration > 0 ? duration : .infinity)
    }

    /// Everything but the position — what views care about.
    func sameState(as o: NowPlaying) -> Bool {
        app == o.app && title == o.title && artist == o.artist && album == o.album && duration == o.duration
            && isPlaying == o.isPlaying && artworkID == o.artworkID && bundleID == o.bundleID && kind == o.kind
    }
}

/// What's playing, as far as the island is concerned: songs and spoken audio belong on
/// it; videos usually don't — they're on screen already.
enum MediaKind: String {
    case music, video

    static let musicApps: Set<String> = [
        "com.apple.Music", "com.spotify.client", "com.apple.podcasts", "com.apple.iBooksX", "com.apple.Audiobooks",
        "com.tidal.desktop", "com.deezer.deezer-desktop", "com.amazon.music", "com.pandora.desktop",
        "com.coppertino.Vox", "com.soundcloud.desktop", "com.overcast.Overcast", "fm.last.Scrobbler",
    ]
    static let videoApps: Set<String> = [
        "com.apple.TV", "com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc",
        "com.netflix.Netflix", "com.firecore.infuse", "com.apple.FaceTime",
    ]
    static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.brave.Browser",
        "company.thebrowser.Browser", "com.microsoft.edgemac", "org.mozilla.firefox", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "com.kagi.kagimacOS",
    ]

    /// Music apps are music; video apps are video. In a browser, a song carries an album
    /// (YouTube Music, Spotify and Apple Music on the web all set one); a video — YouTube,
    /// Netflix — carries at most a channel name.
    static func classify(_ t: BridgeTrack) -> MediaKind {
        if musicApps.contains(t.bundleID) || t.bundleID.lowercased().contains("music") { return .music }
        if videoApps.contains(t.bundleID) { return .video }
        let type = t.mediaType.lowercased()
        if type.contains("video") { return .video }
        if type.contains("music") || type.contains("audio") { return .music }
        if !t.album.isEmpty { return .music }
        if browsers.contains(t.bundleID) { return .video }
        return t.artist.isEmpty ? .video : .music
    }
}

/// Polls whichever player is actually running and exposes playback controls.
///
/// Apple locked the private MediaRemote framework down in recent macOS releases, so the
/// dependable route is scripting the players directly. Music and Spotify are supported
/// out of the box; anything else still gets control through synthesized media keys.
// Its state is only touched on the main queue (polls hop back with DispatchQueue.main), so
// handing `self` to those hops is safe.
extension MediaController: @unchecked Sendable {}

final class MediaController: ObservableObject {
    @Published private(set) var now: NowPlaying = .empty
    @Published private(set) var artwork: NSImage? {
        didSet {
            guard artwork !== oldValue else { return }
            accent = Self.accentColor(of: artwork)
            if artwork != nil, artworkKey != now.artworkID { artworkKey = now.artworkID }
        }
    }
    /// Changes once the new track's cover is in hand (or clearly isn't coming), so the
    /// cover swap animates once, with the real art — not with a blank placeholder first.
    @Published private(set) var artworkKey: String = ""
    private var artworkWait: DispatchWorkItem?
    /// Decorative level bars — macOS exposes no per-app audio tap without a virtual device.
    /// The album art's dominant colour, for tinting the visualizer and glow.
    @Published private(set) var accent: NSColor?

    /// True for a moment after playback pauses, so the music parts can show the change
    /// (pause → play) before stepping aside, instead of vanishing mid-gesture.
    @Published private(set) var pauseLinger = false
    private var lingerWork: DispatchWorkItem?
    static let pauseLingerTime: TimeInterval = 1.4

    var isPlaying: Bool { now.isPlaying }
    var hasTrack: Bool { !now.title.isEmpty }

    private var pollTimer: Timer?
    private let scripts = AppleScriptRunner()
    private var lastArtworkID = ""

    /// System-wide Now Playing (every app); AppleScript is the fallback.
    private let bridge = NowPlayingBridge()
    /// Whether the every-app Now Playing helper is reporting (Feature Health).
    var nowPlayingLive: Bool { bridge.isLive }
    /// The latest report from the helper, before Perch's music/full-screen filter.
    private var raw: BridgeTrack?
    private var rawArtwork: NSImage?
    /// Why something playing isn't on the island right now, for Settings to explain.
    @Published private(set) var hiddenReason: String?
    /// The last thing heard playing, filtered or not — shown in Settings.
    @Published private(set) var detectedSource: String = ""

    init() {
        bridge.onTrack = { [weak self] t in self?.raw = t; self?.republish() }
        bridge.onArtwork = { [weak self] image in self?.rawArtwork = image; self?.republish() }
        start()
    }

    func start() {
        if NowPlayingBridge.isAvailable { bridge.start() }
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshAsync()
        }
        refreshAsync()
    }

    func stop() {
        bridge.stop()
        pollTimer?.invalidate(); pollTimer = nil
    }

    // MARK: polling

    func refreshAsync() {
        Task { await refresh() }
    }

    func refresh() async {
        // With the helper running, there's nothing to poll — just keep the seek bar
        // moving and re-check the full-screen rule.
        if bridge.isLive {
            // The helper pushes every change itself; the tick only moves the seek bar, so
            // there's nothing to do while nothing is playing.
            await MainActor.run { if self.raw?.playing == true { self.republish() } }
            return
        }
        let snapshot = await scripts.currentTrack()
        let needsArtwork = snapshot.artworkID != lastArtworkID
        var image: NSImage?
        if needsArtwork && !snapshot.title.isEmpty {
            image = await scripts.artwork(for: snapshot)
        }
        let finalImage = image
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if snapshot != self.now { self.apply(snapshot) }
            if needsArtwork {
                self.lastArtworkID = snapshot.artworkID
                self.artwork = snapshot.title.isEmpty ? nil : finalImage
            }
        }
    }

    /// Taps the audio only while something plays and the visualizer is on.
    func updateSpectrum() { AudioLevels.shared.update() }

    /// The artwork's dominant colour, brightened enough to read on the dark island.
    static func accentColor(of image: NSImage?) -> NSColor? {
        guard let image, let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff) else { return nil }
        let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)])
        guard let out = filter?.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(out, toBitmap: &px, rowBytes: 4,
                                                                  bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        let c = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        guard let hsb = c.usingColorSpace(.deviceRGB) else { return c }
        return NSColor(hue: hsb.hueComponent, saturation: min(hsb.saturationComponent * 1.4 + 0.15, 0.9),
                       brightness: max(hsb.brightnessComponent, 0.85), alpha: 1)
    }

    /// Takes a new snapshot, starting the pause linger when playback has just stopped.
    private func apply(_ snapshot: NowPlaying) {
        // Only the playback position moved, and by about as much as time did: nothing
        // anyone can see has changed (the seek bar works out the position itself), so
        // don't wake every view on the island.
        if snapshot.sameState(as: now), abs(snapshot.position - now.currentPosition(at: Date())) < 2 { return }
        let wasPlaying = now.isPlaying
        let oldArtwork = now.artworkID
        now = snapshot
        if wasPlaying != snapshot.isPlaying { AudioLevels.shared.playing = snapshot.isPlaying }
        if snapshot.artworkID != oldArtwork {
            AudioLevels.shared.trackSeed = snapshot.artworkID
            artworkWait?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.artworkKey != self.now.artworkID else { return }
                self.artworkKey = self.now.artworkID   // no cover for this one: show the placeholder
            }
            artworkWait = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        }
        if wasPlaying && !snapshot.isPlaying && !snapshot.title.isEmpty {
            lingerWork?.cancel()
            pauseLinger = true
            let work = DispatchWorkItem { [weak self] in self?.pauseLinger = false }
            lingerWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.pauseLingerTime, execute: work)
        } else if snapshot.isPlaying {
            lingerWork?.cancel()
            pauseLinger = false
        }
    }

    // MARK: system-wide Now Playing

    /// Re-applies the licence and Settings to what's playing now (after either changes).
    func refreshGating() { republish() }

    /// Turns the helper's raw report into what the island shows, applying Settings ›
    /// Media: music only (or everything), and nothing over a full-screen player.
    private func republish() {
        guard let t = raw, !t.title.isEmpty else {
            hiddenReason = nil
            if now != .empty { apply(.empty); artwork = nil }
            return
        }
        let prefs = Preferences.shared
        let kind = MediaKind.classify(t)
        let appName = Self.appName(t.bundleID)
        detectedSource = "\(appName) · \(kind == .music ? "music" : "video")"
        var reason: String?
        if prefs.nowPlayingSources == .music && kind == .video {
            reason = "\(appName) is playing a video"
        } else if prefs.hideNowPlayingInFullScreen && Self.isFullScreen(t.bundleID) {
            reason = "\(appName) is full screen"
        }
        hiddenReason = reason
        if reason != nil {
            if now != .empty { apply(.empty); artwork = nil }
            return
        }
        var next = NowPlaying()
        next.app = appName
        next.bundleID = t.bundleID
        next.title = t.title
        next.artist = t.artist
        next.album = t.album
        next.duration = t.duration
        next.position = t.position
        next.isPlaying = t.playing
        next.kind = kind
        next.artworkID = "\(t.bundleID)|\(t.album)|\(t.title)"
        if next != now { apply(next) }
        if artwork !== rawArtwork { artwork = rawArtwork }
    }

    private static var appNames: [String: String] = [:]

    /// An app's display name, looked up once per app (it was asked every second while playing).
    static func appName(_ bundleID: String) -> String {
        if let known = appNames[bundleID] { return known }
        let name: String
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        } else {
            name = bundleID.components(separatedBy: ".").last?.capitalized ?? bundleID
        }
        appNames[bundleID] = name
        return name
    }

    /// The source app is in front and one of its windows covers a whole screen.
    static func isFullScreen(_ bundleID: String) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundleID else { return false }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map(\.frame.size)
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { return false }
            return screens.contains { abs($0.width - width) < 1 && abs($0.height - height) < 1 }
        }
    }

    // MARK: transport

    func playPause() {
        // Flip the button at once; the next poll confirms what the player really did.
        var optimistic = now
        if !optimistic.title.isEmpty {
            optimistic.isPlaying.toggle()
            apply(optimistic)
        }
        command(.playPause)
    }
    func next() { command(.next) }
    func previous() { command(.previous) }

    private func command(_ command: AppleScriptRunner.Command) {
        if bridge.isLive {
            switch command {
            case .playPause: bridge.send("toggle")
            case .next: bridge.send("next")
            case .previous: bridge.send("previous")
            }
            return
        }
        let app = now.app
        Task {
            await scripts.command(command, app: app)
            try? await Task.sleep(nanoseconds: 250_000_000)
            await refresh()
        }
    }

    func seek(to seconds: Double) {
        if bridge.isLive { bridge.send("seek \(seconds)"); return }
        let app = now.app
        Task {
            await scripts.seek(to: seconds, app: app)
            await refresh()
        }
    }

    /// Optimistic local scrub so the seek bar doesn't wait a whole poll to catch up.
    func nudgePosition(_ seconds: Double) {
        now.position = min(max(0, seconds), now.duration)
        now.positionDate = Date()
    }

    /// Takes you to where the song is playing: the app, or in a browser the tab playing it.
    func openPlayer() {
        guard !now.app.isEmpty else { return }
        let bundle = !now.bundleID.isEmpty ? now.bundleID : (now.app == "Spotify" ? "com.spotify.client" : "com.apple.Music")
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        if BrowserTabs.canReveal(bundle) {
            // The script brings the browser forward itself, tab found or not.
            BrowserTabs.reveal(title: now.title, in: bundle)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// "Spotify", "Brave Browser": where a click on the song takes you.
    var playerName: String { now.app.isEmpty ? "the player" : now.app }
}
