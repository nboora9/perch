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

    /// A listed browser, or a web app installed from one (it has its own bundle id: the
    /// browser's, then ".app.", then an id; Safari's web apps are com.apple.Safari.WebApp.*).
    /// Decides how a track change is handled, not whether the media shows.
    static func isWebPlayer(_ bundleID: String) -> Bool {
        browsers.contains { bundleID == $0 || bundleID.hasPrefix($0 + ".app.") }
            || bundleID.hasPrefix("com.apple.Safari.WebApp.")
    }

    /// Sites whose media belongs on the island: music and podcasts on the web.
    static let musicSites = ["YouTube Music", "Spotify", "SoundCloud", "Apple Music", "Deezer", "TIDAL", "Bandcamp",
                             "JioSaavn", "Gaana", "Amazon Music", "Pandora", "Wynk", "Audiomack", "Mixcloud", "Qobuz",
                             "Last.fm", "Pocket Casts", "Overcast", "Podcasts"]
    /// Sites that play video: it's on screen already, so it stays off the island.
    static let videoSites = ["YouTube", "Netflix", "Prime Video", "Disney+", "Hotstar", "Hulu", "Twitch", "Vimeo",
                             "Apple TV", "Crunchyroll", "JioCinema", "Peacock", "Paramount+", "Dailymotion", "ZEE5",
                             "SonyLIV", "Plex", "HBO", "Mubi", "Dropout", "Nebula"]

    static func isMusicSite(_ tab: String) -> Bool { musicSites.contains { tab.localizedCaseInsensitiveContains($0) } }
    static func isVideoSite(_ tab: String) -> Bool {
        // "YouTube" alone is video; "YouTube Music" is music.
        let cleaned = tab.replacingOccurrences(of: "YouTube Music", with: "", options: .caseInsensitive)
        return videoSites.contains { cleaned.localizedCaseInsensitiveContains($0) }
    }

    /// Music apps are music; video apps are video. In a browser, the site decides: the tab
    /// playing it (its title holds the track's) says YouTube Music, Spotify, SoundCloud… or
    /// YouTube, Netflix… With no such tab, an album means a song, and a music site open with
    /// no video site open means music. Anything else in a browser is taken for a video.
    static func classify(_ t: BridgeTrack, tabTitles: [String] = []) -> MediaKind {
        if musicApps.contains(t.bundleID) || t.bundleID.lowercased().contains("music") { return .music }
        if browsers.contains(t.bundleID) { return classifyWeb(t, tabTitles: tabTitles) }
        if videoApps.contains(t.bundleID) { return .video }
        let type = t.mediaType.lowercased()
        if type.contains("video") { return .video }
        if type.contains("music") || type.contains("audio") { return .music }
        if !t.album.isEmpty { return .music }
        return t.artist.isEmpty ? .video : .music
    }

    private static func classifyWeb(_ t: BridgeTrack, tabTitles: [String]) -> MediaKind {
        let title = t.title.trimmingCharacters(in: .whitespaces)
        if title.count >= 2 {
            let playing = tabTitles.filter { $0.localizedCaseInsensitiveContains(title) }
            if playing.contains(where: isMusicSite) { return .music }
            if playing.contains(where: isVideoSite) { return .video }
        }
        if !t.album.isEmpty { return .music }
        let music = tabTitles.contains(where: isMusicSite), video = tabTitles.contains(where: isVideoSite)
        if music && !video { return .music }
        return .video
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

/// Where the track-change path gets its time and its delayed work from, so tests can run a
/// whole song change on a virtual clock instead of waiting for real seconds.
struct MediaClock {
    var now: () -> Date
    /// Runs the work after `delay` seconds; 0 means the next main-queue turn.
    var after: (TimeInterval, DispatchWorkItem) -> Void
    static let system = MediaClock(
        now: { Date() },
        after: { delay, work in
            if delay <= 0 { DispatchQueue.main.async(execute: work) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
        })
}

final class MediaController: ObservableObject {
    /// False only in tests: no helper, no polling, no observers, and nothing that controls
    /// media, scripts a browser, checks full screen or writes to disk.
    private let live: Bool
    private let clock: MediaClock
    @Published private(set) var now: NowPlaying = .empty
    @Published private(set) var artwork: NSImage? {
        didSet {
            guard artwork !== oldValue else { return }
            accent = Self.accentColor(of: artwork)
        }
    }
    /// The track `artwork` belongs to. A web player sends covers out of step with the song
    /// (the old one again, then nothing, then the new one), so a cover only counts for the
    /// song it arrived with.
    private(set) var artworkOwner = ""
    /// The cover of the song just left, to recognise it when a web player sends it again.
    private var leftCover: Data?
    private var changeStarted = Date.distantPast
    private var sameCover: NSImage?

    private func clearArtwork() {
        artwork = nil; artworkOwner = ""; lastRawArtwork = nil; sameCover = nil
    }
    /// The title and artist the island shows: they change together with the cover, once the
    /// song has settled, not stage by stage as a web player reports them.
    @Published private(set) var shownTitle = ""
    @Published private(set) var shownArtist = ""
    /// The track change went back (Previous, or the song before this one came back): the
    /// cover swap runs the other way.
    @Published private(set) var trackGoesBack = false
    private var pendingBack = false
    private var previousAt: Date?

    /// Something about the new song changed (its details or its cover): wait for it to go
    /// quiet, then change the cover, title and artist at once — a single animation. Without
    /// a cover of its own after a while, it goes ahead with the placeholder.
    private func settle() {
        guard artworkKey != now.artworkID else { return }
        let browser = MediaKind.isWebPlayer(now.bundleID)
        let waited = clock.now().timeIntervalSince(changeStarted)
        let hasCover = artworkOwner == now.artworkID && artwork != nil
        let delay: Double
        if hasCover { delay = waited > 3 ? 0 : (browser ? 0.45 : 0.1) }
        else { delay = max((browser ? 3.0 : 1.2) - waited, 0.1) }
        artworkWait?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commitTrack() }
        artworkWait = work
        clock.after(delay, work)
    }

    private func commitTrack() {
        guard artworkKey != now.artworkID else { return }
        if artworkOwner != now.artworkID {
            if let same = sameCover { artworkOwner = now.artworkID; artwork = same }   // same album, same cover
            else if artwork != nil { artwork = nil }                                    // no cover: the placeholder
        }
        sameCover = nil
        MediaLog.note("KEY  \(now.artworkID) back=\(pendingBack) art=\(artwork != nil)")
        // The direction first, on its own, so what's leaving takes it too; then the change.
        if trackGoesBack != pendingBack { trackGoesBack = pendingBack }
        let id = now.artworkID
        clock.after(0, DispatchWorkItem { [weak self] in
            guard let self, self.now.artworkID == id else { return }
            self.shownTitle = self.now.title
            self.shownArtist = self.now.artist
            self.artworkKey = id
        })
    }

    /// A cover arrived (or went). Only a new image counts, and never the last song's again.
    private func receive(_ image: NSImage?) {
        guard let image else { return }   // web players blank the cover between sends: keep what's shown
        if MediaKind.isWebPlayer(now.bundleID), artworkKey == now.artworkID, artworkOwner == now.artworkID, artwork != nil,
           let left = leftCover, clock.now().timeIntervalSince(changeStarted) < 6, Self.fingerprint(image) == left {
            MediaLog.note("art  old-again ignored")   // the song already has its own cover
            return
        }
        if artworkKey != now.artworkID, MediaKind.isWebPlayer(now.bundleID),
           let left = leftCover, Self.fingerprint(image) == left {
            sameCover = image   // the old cover again; it's this song's too if nothing else comes
            settle()
            return
        }
        sameCover = nil
        artworkOwner = now.artworkID
        if artwork !== image { artwork = image }
        settle()
    }

    /// A tiny thumbnail of an image, enough to tell one cover from another.
    static func fingerprint(_ image: NSImage) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 32, bitsPerPixel: 32) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 8, height: 8))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return nil }
        // Coarse, so the same cover at another size still matches.
        return Data((0..<256).map { data[$0] / 32 })
    }

    /// Going back: Previous was pressed a moment ago, or the new song is the one played
    /// before the last (`recent[0]` is the song just left).
    static func goesBack(to title: String, artist: String, recent: [LastPlayed], previousPressed: Bool) -> Bool {
        if previousPressed { return true }
        guard recent.count > 1 else { return false }
        return recent[1].title == title
    }
    /// Changes once the new track's cover is in hand (or clearly isn't coming), so the
    /// cover swap animates once, with the real art — not with a blank placeholder first.
    @Published private(set) var artworkKey: String = ""
    private var artworkWait: DispatchWorkItem?
    private var lastRawArtwork: NSImage?
    /// Decorative level bars — macOS exposes no per-app audio tap without a virtual device.
    /// The album art's dominant colour, for tinting the visualizer and glow.
    @Published private(set) var accent: NSColor?

    /// True for a moment after playback pauses, so the music parts can show the change
    /// (pause → play) before stepping aside, instead of vanishing mid-gesture.
    @Published private(set) var pauseLinger = false
    private var lingerWork: DispatchWorkItem?
    static let pauseLingerTime: TimeInterval = 1.4
    /// Web players (YouTube Music in Safari or Brave) pause for a beat while the next song
    /// loads; a short linger would fold the island away between songs.
    static let browserLingerTime: TimeInterval = 3.5
    /// How long a track may go missing before the music is treated as gone. Between songs a
    /// web player briefly reports no title, or a title without its album yet.
    static let trackGapGrace: TimeInterval = 2.5
    private var vanishWork: DispatchWorkItem?

    /// The last thing that played, once it's gone from Now Playing, so the page can offer
    /// to pick it up again instead of showing nothing.
    struct LastPlayed: Codable, Hashable {
        var title: String, artist: String, app: String, bundleID: String, ended: Date
    }
    @Published private(set) var lastPlayed: LastPlayed? = {
        guard let data = UserDefaults.standard.data(forKey: "lastPlayed") else { return nil }
        return try? JSONDecoder().decode(LastPlayed.self, from: data)
    }()
    /// The last few different things played, newest first (kept on disk, titles only).
    @Published private(set) var recent: [LastPlayed] = {
        guard let data = UserDefaults.standard.data(forKey: "recentPlayed") else { return [] }
        return (try? JSONDecoder().decode([LastPlayed].self, from: data)) ?? []
    }()

    private func addRecent(_ track: NowPlaying) {
        guard !track.title.isEmpty else { return }
        let item = LastPlayed(title: track.title, artist: track.artist, app: track.app, bundleID: track.bundleID, ended: Date())
        var list = recent.filter { $0.title != item.title }
        list.insert(item, at: 0)
        recent = Array(list.prefix(6))
        if live, let data = try? JSONEncoder().encode(recent) { UserDefaults.standard.set(data, forKey: "recentPlayed") }
    }

    /// Plays one of the recent tracks: Music finds it in your library; other sources are
    /// brought forward, since they can't be told what to play.
    func play(_ item: LastPlayed) {
        guard live else { return }
        if item.bundleID == "com.apple.Music" {
            let esc = { (s: String) in s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
            let source = """
            tell application id "com.apple.Music"
                set hits to (every track of library playlist 1 whose name is "\(esc(item.title))" and artist is "\(esc(item.artist))")
                if hits is {} then set hits to (every track of library playlist 1 whose name is "\(esc(item.title))")
                if hits is not {} then play item 1 of hits
            end tell
            """
            DispatchQueue.global(qos: .userInitiated).async { NSAppleScript(source: source)?.executeAndReturnError(nil) }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Its cover, while Perch has been running since (not kept on disk).
    @Published private(set) var lastArtwork: NSImage?

    private func remember(_ track: NowPlaying, artwork: NSImage?) {
        guard !track.title.isEmpty else { return }
        let last = LastPlayed(title: track.title, artist: track.artist, app: track.app, bundleID: track.bundleID, ended: Date())
        lastPlayed = last
        lastArtwork = artwork
        if live, let data = try? JSONEncoder().encode(last) { UserDefaults.standard.set(data, forKey: "lastPlayed") }
    }

    /// Plays the last thing again: Music and Spotify are told to play; any other source
    /// (a browser, a video app) is brought forward, since it can't be told what to play.
    func resumeLast() {
        guard live else { return }
        guard let last = lastPlayed else { return }
        let scriptable = ["com.apple.Music", "com.spotify.client"]
        if scriptable.contains(last.bundleID) {
            DispatchQueue.global(qos: .userInitiated).async {
                NSAppleScript(source: "tell application id \"\(last.bundleID)\" to play")?.executeAndReturnError(nil)
            }
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: last.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openLastApp() {
        guard live else { return }
        guard let id = lastPlayed?.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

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
    fileprivate var raw: BridgeTrack?
    fileprivate var rawArtwork: NSImage?
    #if DEBUG
    fileprivate var replaying = false
    fileprivate var heldRaw: BridgeTrack?
    fileprivate var heldArtwork: NSImage?
    #endif
    /// Why something playing isn't on the island right now, for Settings to explain.
    @Published private(set) var hiddenReason: String?
    /// The last thing heard playing, filtered or not — shown in Settings.
    @Published private(set) var detectedSource: String = ""

    init(live: Bool = true, clock: MediaClock = .system) {
        self.live = live
        self.clock = clock
        if !live { recent = []; lastPlayed = nil }   // a test never reads the user's history
        bridge.onTrack = { [weak self] t in
            #if DEBUG
            if self?.replaying == true { self?.heldRaw = t; return }
            #endif
            MediaLog.note("raw  title=\(t.title) | artist=\(t.artist) | album=\(t.album) | playing=\(t.playing) | \(t.bundleID)")
            self?.raw = t; self?.republish()
        }
        bridge.onArtwork = { [weak self] image in
            #if DEBUG
            if self?.replaying == true { self?.heldArtwork = image; return }
            #endif
            MediaLog.note("art  \(image.map { "\(Int($0.size.width))px \(ObjectIdentifier($0).hashValue % 10000)" } ?? "nil")")
            self?.rawArtwork = image; self?.republish()
        }
        guard live else { return }
        start()
        // Going full screen (or leaving it) changes nothing the player reports: look again.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.republish() }
            }
        }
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
        guard live else { return }
        Task { await refresh() }
    }

    func refresh() async {
        guard live else { return }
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
            if snapshot.title.isEmpty, !self.now.title.isEmpty { self.remember(self.now, artwork: self.artwork) }
            if snapshot != self.now { self.apply(snapshot) }
            if needsArtwork {
                self.lastArtworkID = snapshot.artworkID
                if snapshot.title.isEmpty { self.artwork = nil } else { self.receive(finalImage) }
            }
        }
    }

    /// Taps the audio only while something plays and the visualizer is on.
    func updateSpectrum() { if live { AudioLevels.shared.update() } }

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
        if snapshot.sameState(as: now), abs(snapshot.position - now.currentPosition(at: clock.now())) < 2 { return }
        let wasPlaying = now.isPlaying
        let oldArtwork = now.artworkID
        if snapshot.title.isEmpty != now.title.isEmpty { MediaLog.note(snapshot.title.isEmpty ? "now  EMPTY" : "now  \(snapshot.title)") }
        // A web player sends the new title with the old artist for a moment: the title says
        // when it's another song.
        if !now.title.isEmpty, snapshot.title != now.title { addRecent(now) }
        let detailsChanged = snapshot.title != now.title || snapshot.artist != now.artist || snapshot.album != now.album
        now = snapshot
        if snapshot.title.isEmpty { shownTitle = ""; shownArtist = "" }
        else if shownTitle.isEmpty || snapshot.artworkID == artworkKey { shownTitle = snapshot.title; shownArtist = snapshot.artist }
        if live, wasPlaying != snapshot.isPlaying { AudioLevels.shared.playing = snapshot.isPlaying }
        if snapshot.artworkID != oldArtwork {
            if live { AudioLevels.shared.trackSeed = snapshot.artworkID }
            MediaLog.note("id   \(oldArtwork) -> \(snapshot.artworkID)")
            pendingBack = Self.goesBack(to: snapshot.title, artist: snapshot.artist, recent: recent,
                                        previousPressed: previousAt.map { clock.now().timeIntervalSince($0) < 4 } ?? false)
            previousAt = nil
            leftCover = artwork.flatMap(Self.fingerprint)
            changeStarted = clock.now()
            settle()
        } else if detailsChanged {
            settle()   // still settling: wait for it to go quiet
        }
        if wasPlaying && !snapshot.isPlaying && !snapshot.title.isEmpty {
            lingerWork?.cancel()
            pauseLinger = true
            let work = DispatchWorkItem { [weak self] in self?.pauseLinger = false }
            lingerWork = work
            let linger = MediaKind.isWebPlayer(snapshot.bundleID) ? Self.browserLingerTime : Self.pauseLingerTime
            clock.after(linger, work)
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
            vanish { [weak self] in
                guard let self else { return }
                self.remember(self.now, artwork: self.artwork); self.apply(.empty); self.clearArtwork()
            }
            return
        }
        let prefs = Preferences.shared
        // A test never asks a browser for its tabs (AppleScript).
        var kind = MediaKind.classify(t, tabTitles: live && MediaKind.browsers.contains(t.bundleID) ? BrowserTabTitles.titles(of: t.bundleID, track: t.title) : [])
        if !live { kind = .music }   // made-up songs aren't in any tab
        #if DEBUG
        if replaying { kind = .music }   // made-up songs aren't in any tab
        #endif
        let appName = Self.appName(t.bundleID)
        detectedSource = "\(appName) · \(kind == .music ? "music" : "video")"
        var reason: String?
        if !live {
            // A test shows every song: the user's "which sources show" setting doesn't apply.
        } else if prefs.nowPlayingSources == .musicApps && MediaKind.browsers.contains(t.bundleID) {
            reason = "\(appName) is a browser"
        } else if prefs.nowPlayingSources != .everything && kind == .video {
            reason = "\(appName) is playing a video"
        } else if live && prefs.hideNowPlayingInFullScreen && Self.isFullScreen(t.bundleID) {
            reason = "\(appName) is full screen"
        }
        if reason != hiddenReason { MediaLog.note("hide \(reason ?? "-") kind=\(kind)") }
        hiddenReason = reason
        if reason != nil {
            vanish { [weak self] in self?.apply(.empty); self?.clearArtwork() }
            return
        }
        vanishWork?.cancel(); vanishWork = nil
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
        // A browser fills the album in after the title: the title alone names the song there.
        next.artworkID = MediaKind.isWebPlayer(t.bundleID) ? "\(t.bundleID)|\(t.title)" : "\(t.bundleID)|\(t.album)|\(t.title)"
        if next != now { apply(next) }
        if rawArtwork !== lastRawArtwork { lastRawArtwork = rawArtwork; receive(rawArtwork) }
    }

    /// Clears what's showing, after a short grace: if a track turns up in the meantime (the
    /// next song), the island goes straight to it with the track-change animation instead of
    /// folding away and opening again.
    private func vanish(_ clear: @escaping () -> Void) {
        guard now != .empty else { return }
        guard vanishWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.vanishWork = nil; clear() }
        vanishWork = work
        clock.after(Self.trackGapGrace, work)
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

    /// The source app is in front and full screen: its window says so (Accessibility), or it
    /// covers a whole screen (below the notch on a Mac with one, where full screen stops).
    static func isFullScreen(_ bundleID: String) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundleID else { return false }
        if AXIsProcessTrusted() {
            let app = AXUIElementCreateApplication(front.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.25)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success, let value,
               CFGetTypeID(value) == AXUIElementGetTypeID() {
                var full: CFTypeRef?
                if AXUIElementCopyAttributeValue(value as! AXUIElement, "AXFullScreen" as CFString, &full) == .success,
                   (full as? Bool) == true { return true }
            }
        }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { return false }
            return NSScreen.screens.contains { coversScreen(width: width, height: height, screen: $0.frame.size, notch: $0.safeAreaInsets.top) }
        }
    }

    static func coversScreen(width: CGFloat, height: CGFloat, screen: CGSize, notch: CGFloat) -> Bool {
        abs(width - screen.width) < 1 && height >= screen.height - notch - 1 && height <= screen.height + 1
    }

    // MARK: transport

    func playPause() {
        guard live else { return }
        // Flip the button at once; the next poll confirms what the player really did.
        var optimistic = now
        if !optimistic.title.isEmpty {
            optimistic.isPlaying.toggle()
            apply(optimistic)
        }
        command(.playPause)
    }
    func next() { command(.next) }
    func previous() { previousAt = clock.now(); command(.previous) }

    private func command(_ command: AppleScriptRunner.Command) {
        guard live else { return }   // a test never controls media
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
        guard live else { return }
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
        guard live else { return }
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

#if DEBUG
/// Debug builds only: what the helper would send, fed by hand (tests build the controller
/// with `live: false`, so nothing real is read or controlled).
extension MediaController {
    func feedTrack(_ t: BridgeTrack?) {
        MediaLog.note("raw  title=\(t?.title ?? "-") | artist=\(t?.artist ?? "-") | album=\(t?.album ?? "-") | \(t?.bundleID ?? "-")")
        raw = t; republish()
    }
    func feedArtwork(_ image: NSImage?) {
        MediaLog.note("art  \(image == nil ? "nil" : "image")")
        rawArtwork = image; republish()
    }
}

/// Debug builds only: replays a web player's track change exactly as Brave reported one
/// (new title with the old artist, the old cover again, the cover blanked and re-sent), with
/// made-up songs, so the island's track change can be checked without touching real playback.
extension MediaController {
    static var replayState: (raw: BridgeTrack?, art: NSImage?)?

    func replayBrowserChange(musicApp: Bool = false) {
        replaying = true
        heldRaw = raw; heldArtwork = rawArtwork
        let bundle = musicApp ? "com.apple.Music" : "com.brave.Browser"
        func cover(_ color: NSColor, _ label: String) -> NSImage {
            let img = NSImage(size: NSSize(width: 120, height: 120))
            img.lockFocus(); color.setFill(); NSRect(x: 0, y: 0, width: 120, height: 120).fill()
            (label as NSString).draw(at: NSPoint(x: 50, y: 50), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: NSColor.white])
            img.unlockFocus(); return img
        }
        let a = (t: "Replay Song A", ar: "Artist A", al: "Album A", c: NSColor.systemRed, l: "A")
        let b = (t: "Replay Song B", ar: "Artist B", al: "Album B", c: NSColor.systemBlue, l: "B")
        func track(_ t: String, _ ar: String, _ al: String) -> BridgeTrack {
            BridgeTrack(bundleID: bundle, title: t, artist: ar, album: al, duration: 200, elapsed: 10, rate: 1,
                        timestamp: Date().timeIntervalSince1970, playing: true)
        }
        var steps: [(Double, () -> Void)] = []
        func at(_ t: Double, _ f: @escaping () -> Void) { steps.append((t, f)) }
        func feed(_ tr: BridgeTrack) { raw = tr; MediaLog.note("raw* \(tr.title) | \(tr.artist) | \(tr.album)"); republish() }
        func art(_ i: NSImage?) { rawArtwork = i; MediaLog.note("art* \(i == nil ? "nil" : "image")"); republish() }
        // A change from `from` to `to`, staged the way Brave staged one.
        func change(_ t0: Double, from: (t: String, ar: String, al: String, c: NSColor, l: String),
                    to: (t: String, ar: String, al: String, c: NSColor, l: String), back: Bool) {
            if back { at(t0 - 0.05) { [weak self] in self?.previousAt = Date() } }
            at(t0) { feed(track(to.t, from.ar, from.al)); art(nil) }
            at(t0 + 0.15) { art(cover(from.c, from.l)) }                   // the old cover again
            at(t0 + 0.6) { feed(track(to.t, to.ar, "")); art(nil) }
            at(t0 + 0.66) { art(cover(to.c, to.l)) }
            at(t0 + 1.25) { feed(track(to.t, to.ar, to.al)); art(nil) }
            at(t0 + 1.5) { art(cover(to.c, to.l)) }
            at(t0 + 3.45) { art(nil) }
            at(t0 + 3.65) { art(cover(to.c, to.l)) }
        }
        if musicApp {
            // The Music app: details and cover together. Then back, then a song from the same album.
            at(0) { feed(track(a.t, a.ar, a.al)); art(cover(a.c, a.l)) }
            at(3) { feed(track(b.t, b.ar, b.al)); art(nil) }
            at(3.05) { art(cover(b.c, b.l)) }
            at(6.95) { [weak self] in self?.previousAt = Date() }
            at(7) { feed(track(a.t, a.ar, a.al)); art(nil) }
            at(7.05) { art(cover(a.c, a.l)) }
            at(10) { feed(track("Replay Song C", a.ar, a.al)); art(nil) }
            at(10.05) { art(cover(a.c, a.l)) }
        } else {
            at(0) { feed(track(a.t, a.ar, a.al)); art(cover(a.c, a.l)) }
            change(3, from: a, to: b, back: false)
            change(9, from: b, to: a, back: true)
        }
        at(14) { [weak self] in
            guard let self else { return }
            self.replaying = false
            self.raw = self.heldRaw; self.rawArtwork = self.heldArtwork
            MediaLog.note("replay done")
            self.republish()
        }
        for (t, f) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
    }
}
#endif
