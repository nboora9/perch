import Testing
@testable import Perch

@Suite("Now Playing: music or video")
struct MediaKindTests {
    func track(_ bundle: String, artist: String = "", album: String = "", type: String = "") -> BridgeTrack {
        BridgeTrack(bundleID: bundle, title: "Something", artist: artist, album: album, mediaType: type)
    }

    @Test func musicAppsAreMusic() {
        #expect(MediaKind.classify(track("com.spotify.client")) == .music)
        #expect(MediaKind.classify(track("com.apple.Music")) == .music)
        #expect(MediaKind.classify(track("com.example.SomeMusicPlayer")) == .music)
    }

    @Test func videoAppsAreVideo() {
        #expect(MediaKind.classify(track("com.apple.TV", artist: "Someone", album: "Season 1")) == .video)
        #expect(MediaKind.classify(track("org.videolan.vlc")) == .video)
    }

    @Test func aSongInABrowserHasAnAlbum() {
        // YouTube Music, Spotify and Apple Music on the web all report one.
        #expect(MediaKind.classify(track("com.google.Chrome", artist: "Artist", album: "Album")) == .music)
    }

    @Test func aBrowserVideoIsVideoEvenWithAChannelName() {
        #expect(MediaKind.classify(track("com.apple.Safari", artist: "Some Channel")) == .video)
    }

    @Test func theReportedMediaTypeWins() {
        #expect(MediaKind.classify(track("com.apple.Safari", album: "x", type: "video")) == .video)
        #expect(MediaKind.classify(track("com.unknown.app", type: "MRMediaTypeMusic")) == .music)
    }

    @Test func unknownAppsFallBackOnTheArtist() {
        #expect(MediaKind.classify(track("com.unknown.app", artist: "Artist")) == .music)
        #expect(MediaKind.classify(track("com.unknown.app")) == .video)
    }

    @Test func pausedPositionIsWhereItStopped() {
        var t = track("com.apple.Music")
        t.elapsed = 42; t.duration = 200; t.playing = false; t.timestamp = 1
        #expect(t.position == 42)
    }
}
