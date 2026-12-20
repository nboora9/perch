import Testing
import Foundation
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

    func web(_ title: String, artist: String = "", album: String = "", browser: String = "com.apple.Safari") -> BridgeTrack {
        BridgeTrack(bundleID: browser, title: title, artist: artist, album: album)
    }

    /// The tab playing it decides: YouTube Music is music, YouTube and Netflix are video.
    @Test func theSiteDecidesInABrowser() {
        let song = web("Blinding Lights", artist: "The Weeknd")
        #expect(MediaKind.classify(song, tabTitles: ["Blinding Lights - YouTube Music"]) == .music)
        #expect(MediaKind.classify(song, tabTitles: ["(3) Blinding Lights - YouTube"]) == .video)
        let talk = web("How CPUs Work", artist: "Some Channel")
        #expect(MediaKind.classify(talk, tabTitles: ["How CPUs Work - YouTube", "YouTube Music"]) == .video)
        #expect(MediaKind.classify(web("Stranger Things"), tabTitles: ["Netflix"]) == .video)
    }

    /// A song played as a music video on YouTube Music has no album: the open site still says music.
    @Test func aMusicSiteWithNoVideoSiteIsMusic() {
        for browser in ["com.apple.Safari", "com.brave.Browser", "com.google.Chrome", "company.thebrowser.Browser"] {
            #expect(MediaKind.classify(web("Song", artist: "Artist", browser: browser), tabTitles: ["YouTube Music"]) == .music, "\(browser)")
            #expect(MediaKind.classify(web("Song", browser: browser), tabTitles: ["Spotify – Web Player"]) == .music, "\(browser)")
        }
    }

    /// With no tab to go by: an album means a song; anything else in a browser is a video.
    @Test func withoutTabsTheAlbumDecides() {
        #expect(MediaKind.classify(web("Song", artist: "A", album: "Album")) == .music)
        #expect(MediaKind.classify(web("A video", artist: "Channel")) == .video)
        #expect(MediaKind.classify(web("Show")) == .video)
    }

    @Test func theThreeChoicesKeepTheSavedOne() {
        #expect(NowPlayingSources(rawValue: "music") == .music)
        #expect(NowPlayingSources.allCases == [.musicApps, .music, .everything])
    }

    @Test func theReportedMediaTypeWinsOutsideBrowsers() {
        #expect(MediaKind.classify(track("com.unknown.app", album: "x", type: "video")) == .video)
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

@Suite("Track changes and full screen")
struct TrackChangeTests {
    typealias LP = MediaController.LastPlayed
    func lp(_ t: String) -> LP { LP(title: t, artist: "A", app: "Music", bundleID: "x", ended: Date()) }

    @Test func previousRunsTheSwapBackwards() {
        let recent = [lp("Just left"), lp("Before that")]
        #expect(MediaController.goesBack(to: "Before that", artist: "A", recent: recent, previousPressed: false))
        #expect(!MediaController.goesBack(to: "Something new", artist: "A", recent: recent, previousPressed: false))
        #expect(MediaController.goesBack(to: "Something new", artist: "A", recent: recent, previousPressed: true))
    }

    /// On a Mac with a notch, a full-screen window stops below the notch.
    @Test func fullScreenBelowTheNotchCounts() {
        let screen = CGSize(width: 1470, height: 956)
        #expect(MediaController.coversScreen(width: 1470, height: 956, screen: screen, notch: 0))
        #expect(MediaController.coversScreen(width: 1470, height: 924, screen: screen, notch: 32))
        #expect(!MediaController.coversScreen(width: 1470, height: 900, screen: screen, notch: 32))
        #expect(!MediaController.coversScreen(width: 1200, height: 924, screen: screen, notch: 32))
    }
}

@Suite struct BrowserTabCacheTests {
    @Test func aMatchingTabHoldsAMinute() {
        #expect(BrowserTabTitles.freshFor(matched: true, songAge: 0) == 60)
    }
    @Test func noMatchRetriesFastOnlyRightAfterTheSongChanges() {
        #expect(BrowserTabTitles.freshFor(matched: false, songAge: 2) == 1)
        #expect(BrowserTabTitles.freshFor(matched: false, songAge: 10) == 30)
    }
}
