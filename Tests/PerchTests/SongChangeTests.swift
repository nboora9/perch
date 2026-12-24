import Testing
import Foundation
import Combine
import AppKit
@testable import Perch

// W-7 T-80: song change. Everything here runs on a virtual clock with made-up songs and
// colour-filled covers. The controller is built with `live: false`, so it never reads or
// controls real media, never scripts a browser or Music/Spotify, and never writes the user's
// history; its log goes to an in-memory tap, not to $TMPDIR/perch-diagnostics.

/// A clock that only moves when the test says so. Work runs in time order.
final class ManualClock {
    private(set) var current = Date()
    private var queue: [(time: Date, seq: Int, work: DispatchWorkItem)] = []
    private var seq = 0
    var clock: MediaClock {
        MediaClock(now: { [unowned self] in self.current },
                   after: { [unowned self] delay, work in
                       self.seq += 1
                       self.queue.append((self.current.addingTimeInterval(delay), self.seq, work))
                   })
    }
    /// Runs everything due up to `target` seconds from now, then sits at `target`.
    func advance(_ seconds: Double) {
        let target = current.addingTimeInterval(seconds)
        while let next = queue.filter({ $0.time <= target }).min(by: { ($0.time, $0.seq) < ($1.time, $1.seq) }) {
            queue.removeAll { $0.seq == next.seq }
            if next.time > current { current = next.time }
            if !next.work.isCancelled { next.work.perform() }
        }
        current = target
    }
}

/// One controller on a virtual clock, with a recorder of what the island would animate.
@MainActor
final class SongRig {
    struct Change: Equatable { var key: String; var back: Bool; var cover: String }
    let time = ManualClock()
    let media: MediaController
    let bundle: String
    private(set) var changes: [Change] = []
    private(set) var artworkLabels: [String] = []      // every published cover, by label
    private(set) var log: [String] = []
    private var covers: [(image: NSImage, label: String)] = []
    private var bag: [AnyCancellable] = []

    init(bundle: String) {
        self.bundle = bundle
        MediaLog.tap = nil
        media = MediaController(live: false, clock: time.clock)
        MediaLog.tap = { [unowned self] in self.log.append($0) }
        media.$artworkKey.dropFirst().sink { [unowned self] key in
            changes.append(Change(key: key, back: media.trackGoesBack, cover: label(of: media.artwork)))
        }.store(in: &bag)
        media.$artwork.dropFirst().sink { [unowned self] in artworkLabels.append(label(of: $0)) }.store(in: &bag)
    }
    deinit { MediaLog.tap = nil }

    func label(of image: NSImage?) -> String {
        guard let image else { return "none" }
        return covers.first { $0.image === image }?.label ?? "?"
    }
    /// A new image each time, as a browser sends one.
    func cover(_ label: String) -> NSImage {
        let color: NSColor = [("A", NSColor.systemRed), ("B", .systemBlue), ("C", .systemGreen)].first { $0.0 == label }?.1 ?? .gray
        let img = NSImage(size: NSSize(width: 64, height: 64))
        img.lockFocus(); color.setFill(); NSRect(x: 0, y: 0, width: 64, height: 64).fill(); img.unlockFocus()
        covers.append((img, label))
        return img
    }
    func track(_ title: String, _ artist: String, _ album: String) -> BridgeTrack {
        BridgeTrack(bundleID: bundle, title: title, artist: artist, album: album, duration: 200, elapsed: 10, rate: 1,
                    timestamp: time.current.timeIntervalSince1970, playing: true)
    }
    func feed(_ title: String, _ artist: String, _ album: String) { media.feedTrack(track(title, artist, album)) }
    func art(_ label: String?) { media.feedArtwork(label.map(cover)) }
    /// Runs timed steps (seconds from now), then waits until `until`.
    func run(_ steps: [(Double, () -> Void)], until: Double) {
        var at = 0.0
        for (t, f) in steps.sorted(by: { $0.0 < $1.0 }) { time.advance(t - at); at = t; f() }
        time.advance(until - at)
    }
    /// Song A with its cover, settled. Clears the record.
    func startWithA() {
        feed("Song A", "Artist A", "Album A"); art("A")
        time.advance(5)
        resetRecord()
    }
    func resetRecord() { changes = []; artworkLabels = []; log = [] }
    var keyLines: [String] { log.filter { $0.hasPrefix("KEY") } }
}

@Suite("Song change", .serialized)
@MainActor
struct SongChangeTests {
    static let webPlayers = ["com.brave.Browser", "com.google.Chrome", "com.apple.Safari",
                             "com.brave.Browser.app.testapp", "com.google.Chrome.app.testapp",
                             "com.apple.Safari.WebApp.testapp"]

    /// A change the way a normal app reports one: details and cover together.
    func plainChange(_ rig: SongRig, back: Bool = false) -> [SongRig.Change] {
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B"); rig.art("B") })], until: 5)
        var out = rig.changes
        rig.resetRecord()
        rig.run([(0, { rig.media.previous(); rig.feed("Song A", "Artist A", "Album A"); rig.art("A") })], until: 5)
        out += rig.changes
        return out
    }

    // MARK: AC-6 (written first, against the code as it was before the web-app fix)

    /// Music and Spotify: details and cover together, back, then a same-album song, as
    /// `replayBrowserChange(musicApp: true)` does. The literal below was recorded before
    /// `isWebPlayer` was added and must not change.
    func musicAppRun(_ bundle: String) -> [SongRig.Change] {
        let rig = SongRig(bundle: bundle)
        rig.run([
            (0, { rig.feed("Song A", "Artist A", "Album A"); rig.art("A") }),
            (3, { rig.feed("Song B", "Artist B", "Album B"); rig.art(nil) }),
            (3.05, { rig.art("B") }),
            (6.95, { rig.media.previous() }),
            (7, { rig.feed("Song A", "Artist A", "Album A"); rig.art(nil) }),
            (7.05, { rig.art("A") }),
            (10, { rig.feed("Song C", "Artist A", "Album A"); rig.art(nil) }),
            (10.05, { rig.art("A") }),
        ], until: 15)
        return rig.changes
    }
    static let musicGolden: [SongRig.Change] = [
        .init(key: "BUNDLE|Album A|Song A", back: false, cover: "A"),
        .init(key: "BUNDLE|Album B|Song B", back: false, cover: "B"),
        .init(key: "BUNDLE|Album A|Song A", back: true, cover: "A"),
        .init(key: "BUNDLE|Album A|Song C", back: false, cover: "A"),
    ]

    @Test(arguments: ["com.apple.Music", "com.spotify.client"])
    func AC6_musicAndSpotifyAreUnchanged(_ bundle: String) {
        let got = musicAppRun(bundle).map { SongRig.Change(key: $0.key.replacingOccurrences(of: bundle, with: "BUNDLE"), back: $0.back, cover: $0.cover) }
        #expect(got == Self.musicGolden)
    }

    // MARK: the predicate

    @Test func isWebPlayerCoversBrowsersAndTheirWebApps() {
        for id in MediaKind.browsers { #expect(MediaKind.isWebPlayer(id), "\(id)") }
        #expect(MediaKind.isWebPlayer("com.brave.Browser.app.mjoklplbddabcmpepnokjaffbmgbkjga"))
        #expect(MediaKind.isWebPlayer("com.google.Chrome.app.abc"))
        #expect(MediaKind.isWebPlayer("com.apple.Safari.WebApp.1234"))
        for id in ["com.apple.Music", "com.spotify.client", "com.brave.BrowserHelper", "com.example.app", ""] {
            #expect(!MediaKind.isWebPlayer(id), "\(id)")
        }
        // Which apps count as music or video is unchanged: a web app is not a listed browser.
        #expect(!MediaKind.browsers.contains("com.brave.Browser.app.abc"))
    }

    // MARK: AC-1, AC-5

    @Test(arguments: SongChangeTests.webPlayers)
    func AC1_oneChangeLikeAMusicApp(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        let browser = plainChange(rig)
        let music = plainChange(SongRig(bundle: "com.apple.Music"))
        #expect(browser.count == 2)
        #expect(browser.map(\.back) == [false, true])                        // the same kind a Music change reports
        #expect(browser.map(\.back) == music.map(\.back))
        #expect(browser.map(\.cover) == music.map(\.cover))
        #expect(browser.map(\.cover) == ["B", "A"])
        // One cover after settling: the shown cover belongs to the shown key.
        #expect(rig.media.artworkOwner == rig.media.artworkKey)
        #expect(rig.label(of: rig.media.artwork) == "A")
    }

    @Test(arguments: SongChangeTests.webPlayers)
    func AC1_aBrowserChangeToBStaysOneCover(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B"); rig.art("B") })], until: 5)
        #expect(rig.changes.count == 1)
        #expect(rig.changes.first?.cover == "B" && rig.changes.first?.back == false)
        #expect(rig.label(of: rig.media.artwork) == "B")
        #expect(rig.media.artworkOwner == rig.media.artworkKey)
        #expect(rig.media.shownTitle == "Song B")
    }

    @Test(arguments: ["com.brave.Browser", "com.brave.Browser.app.testapp"])
    func AC5_everyViewSeesOneChangeWithTheSameKey(_ bundle: String) {
        // Each TrackArtwork swaps once per artworkKey change; two subscribers stand for the
        // compact island and an open Now Playing tile.
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        var compact: [String] = [], tile: [String] = []
        let a = rig.media.$artworkKey.dropFirst().sink { compact.append($0) }
        let b = rig.media.$artworkKey.dropFirst().sink { tile.append($0) }
        rig.run([(0, { rig.feed("Song B", "", ""); rig.art(nil) }),
                 (0.3, { rig.feed("Song B", "Artist B", "Album B") }),
                 (0.8, { rig.art("B") })], until: 6)
        #expect(compact.count == 1 && tile.count == 1)
        #expect(compact == tile)
        _ = (a, b)
    }

    // MARK: AC-2

    @Test(arguments: SongChangeTests.webPlayers)
    func AC2_aStepByStepChangeIsOneChange(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist A", "Album A") }),
                 (0.3, { rig.feed("Song B", "Artist B", "") }),
                 (0.5, { rig.feed("Song B", "Artist B", "Album B") }),
                 (0.8, { rig.art("B") })], until: 8)
        #expect(rig.changes.count == 1)
        #expect(rig.keyLines.count == 1)
        #expect(rig.changes.first?.cover == "B")
    }

    // MARK: AC-3

    @Test(arguments: SongChangeTests.webPlayers)
    func AC3_aLateCoverIsShownWithoutASecondChange(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B") }), (2, { rig.art("B") })], until: 12)
        #expect(rig.changes.count == 1)
        #expect(rig.label(of: rig.media.artwork) == "B")
        #expect(rig.changes.first?.cover == "B")
    }

    @Test(arguments: SongChangeTests.webPlayers)
    func AC3_aMissingCoverShowsThePlaceholderOnce(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B") })], until: 4)
        #expect(rig.changes.count == 1)
        #expect(rig.changes.first?.cover == "none")          // the placeholder
        rig.resetRecord()
        rig.time.advance(10)                                  // nothing further for 10 s
        #expect(rig.changes.isEmpty && rig.artworkLabels.isEmpty)
    }

    @Test(arguments: SongChangeTests.webPlayers)
    func AC3_aCoverAfterThePlaceholderDoesNotAnimateAgain(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B") }), (6, { rig.art("B") })], until: 10)
        #expect(rig.changes.count == 1)                       // the placeholder change only
        #expect(rig.label(of: rig.media.artwork) == "B")      // the cover is shown, quietly
    }

    // MARK: AC-4

    /// How Brave staged a change (see `replayBrowserChange`): the new title with the old
    /// artist, the old cover again, the cover blanked, then the new one.
    func braveChange(_ rig: SongRig) {
        rig.run([
            (0, { rig.feed("Song B", "Artist A", "Album A"); rig.art(nil) }),
            (0.15, { rig.art("A") }),
            (0.6, { rig.feed("Song B", "Artist B", ""); rig.art(nil) }),
            (0.66, { rig.art("B") }),
            (1.25, { rig.feed("Song B", "Artist B", "Album B"); rig.art(nil) }),
            (1.5, { rig.art("B") }),
            (3.45, { rig.art(nil) }),
            (3.65, { rig.art("B") }),
        ], until: 8)
    }

    @Test(arguments: SongChangeTests.webPlayers)
    func AC4_theOldCoverIsNeverAnimatedBackIn(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        braveChange(rig)
        #expect(rig.changes.count == 1)
        #expect(rig.keyLines.count == 1)
        #expect(rig.changes.first?.cover == "B")
        #expect(!rig.artworkLabels.contains("A"))             // the old cover is never published again
        #expect(rig.label(of: rig.media.artwork) == "B")
    }

    @Test(arguments: SongChangeTests.webPlayers)
    func AC4_anOldCoverResentAfterTheChangeIsIgnored(_ bundle: String) {
        let rig = SongRig(bundle: bundle)
        rig.startWithA()
        rig.run([(0, { rig.feed("Song B", "Artist B", "Album B"); rig.art("B") }),
                 (1.5, { rig.art("A") })], until: 8)          // a second after the commit
        #expect(rig.changes.count == 1)
        #expect(rig.label(of: rig.media.artwork) == "B")
        #expect(!rig.artworkLabels.contains("A"))
    }

    // MARK: test safety

    @Test func aTestControllerDoesNotControlMedia() {
        let rig = SongRig(bundle: "com.apple.Music")
        rig.startWithA()
        // Each of these would script Music or press a media key on a live controller.
        rig.media.playPause(); rig.media.next(); rig.media.seek(to: 5); rig.media.openPlayer(); rig.media.resumeLast()
        rig.time.advance(2)
        #expect(rig.media.now.title == "Song A")
        #expect(rig.keyLines.isEmpty)
    }
}
