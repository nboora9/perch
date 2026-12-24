import CoreAudio
import Testing
import Foundation
import Combine
@testable import Perch

/// W-6 Meeting mode (REQ-9, REQ-10). No real audio is read and nothing here touches the microphone.
@MainActor
@Suite("Meeting mode", .serialized)
struct MeetingModeTests {
    private let own = "com.nishant.perch"
    private func proc(_ id: String?, input: Bool = true) -> AudioProcess { AudioProcess(bundleID: id, pid: 1, runningInput: input) }
    private func event(_ title: String, start: Date, mins: Int = 30, link: Bool = true) -> CalendarService.Item {
        CalendarService.Item(id: title, title: title, start: start, end: start.addingTimeInterval(Double(mins) * 60), isAllDay: false,
                             colorHex: "#000000", location: nil, meetingURL: link ? URL(string: "https://zoom.us/j/1") : nil)
    }

    // AC-7: a known call app using the mic is a call; one that is not recording input is not.
    @Test func AC7_knownAppUsingMicIsACall() {
        let r = CallDetector.detect([proc("us.zoom.xos")], runningApps: [], meetingNow: false, ownBundle: own)
        #expect(r?.name == "Zoom")
        #expect(CallDetector.detect([proc("us.zoom.xos", input: false)], runningApps: [], meetingNow: false, ownBundle: own) == nil)
        #expect(CallDetector.detect([proc("com.apple.FaceTime")], runningApps: [], meetingNow: false, ownBundle: own)?.name == "FaceTime")
        #expect(CallDetector.detect([proc("com.microsoft.teams2.helper")], runningApps: [], meetingNow: false, ownBundle: own)?.name == "Teams")
    }

    // AC-7: Perch itself and unknown apps never count.
    @Test func AC7_ownAndUnknownAppsNeverCount() {
        #expect(CallDetector.detect([proc(own)], runningApps: [], meetingNow: true, ownBundle: own) == nil)
        #expect(CallDetector.detect([proc("com.example.recorder"), proc(nil)], runningApps: [], meetingNow: true, ownBundle: own) == nil)
    }

    // AC-7: a browser counts only while a meeting with a link is in progress.
    @Test func AC7_browserNeedsAMeeting() {
        let chrome = [proc("com.google.Chrome.helper")]
        #expect(CallDetector.detect(chrome, runningApps: [], meetingNow: false, ownBundle: own) == nil)
        #expect(CallDetector.detect(chrome, runningApps: [], meetingNow: true, ownBundle: own)?.name == "Chrome")
        let safari = [proc("com.apple.WebKit.WebContent")]
        #expect(CallDetector.detect(safari, runningApps: ["com.apple.Safari"], meetingNow: true, ownBundle: own)?.name == "Safari")
        #expect(CallDetector.detect(safari, runningApps: [], meetingNow: true, ownBundle: own) == nil)
        // A call app beats a browser.
        #expect(CallDetector.detect(chrome + [proc("us.zoom.xos")], runningApps: [], meetingNow: true, ownBundle: own)?.name == "Zoom")
    }

    @Test func AC7_meetingNowWindowIsTenMinutesBeforeToEnd() {
        let now = Date()
        #expect(CallDetector.meetingNow([event("a", start: now.addingTimeInterval(9 * 60))], now: now))
        #expect(!CallDetector.meetingNow([event("a", start: now.addingTimeInterval(11 * 60))], now: now))
        #expect(CallDetector.meetingNow([event("a", start: now.addingTimeInterval(-10 * 60))], now: now))
        #expect(!CallDetector.meetingNow([event("a", start: now.addingTimeInterval(-40 * 60))], now: now))
        #expect(!CallDetector.meetingNow([event("a", start: now, link: false)], now: now))
    }

    @Test func AC7_nextLineOnlyWithinTenMinutes() {
        let now = Date()
        #expect(CallDetector.nextLine([event("Standup", start: now.addingTimeInterval(4 * 60 - 1))], now: now) == "Next: Standup in 4 min")
        #expect(CallDetector.nextLine([event("Later", start: now.addingTimeInterval(30 * 60))], now: now) == nil)
    }

    // AC-7: controls are Mute/Unmute then Go to call; Leave only when verified, trusted, and not a browser.
    @Test func AC7_controlsDefaultToGoToCall() {
        let zoom = CallApp(bundleID: "us.zoom.xos", name: "Zoom")
        let ids = { (a: [LiveAction]) in a.map(\.id) }
        func make(muted: Bool, trusted: Bool, table: [String: LeaveTable.Shortcut], app: CallApp) -> [LiveAction] {
            CallControls.actions(app: app, muted: muted, trusted: trusted, table: table, mute: {}, leave: { _ in }, goTo: {})
        }
        #expect(LeaveTable.verified.isEmpty)
        #expect(ids(make(muted: false, trusted: true, table: LeaveTable.verified, app: zoom)) == ["mute", "goto"])
        #expect(make(muted: true, trusted: true, table: [:], app: zoom).first?.title == "Unmute")
        #expect(make(muted: false, trusted: true, table: [:], app: zoom).first?.title == "Mute")
        let table = ["us.zoom.xos": LeaveTable.Shortcut(key: 13, flags: .maskCommand)]
        #expect(ids(make(muted: false, trusted: true, table: table, app: zoom)) == ["mute", "leave"])
        #expect(ids(make(muted: false, trusted: false, table: table, app: zoom)) == ["mute", "goto"])
        let chrome = CallApp(bundleID: "com.google.Chrome", name: "Chrome", isBrowser: true)
        #expect(ids(make(muted: false, trusted: true, table: ["com.google.Chrome": .init(key: 13, flags: [])], app: chrome)) == ["mute", "goto"])
    }

    // AC-7: controls appear when the call starts and go away when it ends; the activity is personal.
    @Test func AC7_callActivityAppearsAndLeaves() {
        let center = ActivityCenter()
        let watch = CallWatch(center: center)
        center.register(provider: "call") { watch.activity() }
        #expect(center.activities.contains { $0.kind == .call } == false)
        let zoom = CallApp(bundleID: "us.zoom.xos", name: "Zoom")
        let t0 = Date()
        watch.apply(detect: zoom, muted: false, now: t0)
        let call = center.activities.first { $0.kind == .call }
        #expect(call?.title == "Zoom")
        #expect(call?.personal == true)
        #expect(call?.detail?.hasPrefix("Mic on") == true)
        #expect(call?.actions.first?.id == "mute")
        watch.apply(detect: zoom, muted: true, now: t0.addingTimeInterval(5))
        #expect(center.activities.first { $0.kind == .call }?.detail?.hasPrefix("Muted") == true)
        watch.apply(detect: nil, muted: true, now: t0.addingTimeInterval(65))
        #expect(center.activities.contains { $0.kind == .call } == false)
        center.unregister(provider: "call")
    }

    @Test func AC7_elapsedTimeFormat() {
        #expect(CallControls.elapsed(0) == "0:00")
        #expect(CallControls.elapsed(65) == "1:05")
        #expect(CallControls.elapsed(3725) == "1:02:05")
    }

    // AC-1: with the feature off the watcher listens to nothing and offers nothing.
    @Test func AC1_meetingModeOffMeansNotRunning() {
        let watch = CallWatch(center: ActivityCenter())
        #expect(!watch.isRunning)
        watch.end()
        #expect(!watch.isRunning && watch.session == nil)
    }

    // AC-7 (REQ-10): Meeting mode never touches the microphone: no permission request, no audio capture.
    // Source scan of the Meeting mode files, plus the fact that call detection works from process state alone.
    @Test func AC7_meetingModeSourceHasNoMicrophoneAccess() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/Perch/Widgets")
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("TalkingWhileMuted.swift").path))
        let banned = ["AVCaptureDevice", "requestAccess", "AVAudioEngine", "inputNode", "AVAudioRecorder",
                      "AVAudioSession", "SFSpeech", "PermissionGate", "talkingWhileMuted", "TalkingWhileMuted", "NSMicrophoneUsage"]
        for name in ["CallWatch.swift", "MeetingTile.swift"] {
            let text = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
            for word in banned { #expect(!text.contains(word), "\(name) must not mention \(word)") }
        }
    }

    // AC-7 (REQ-10): Meeting mode asks for nothing; the microphone permission is never requested.
    @Test func AC7_noPermissionAskedUnlessUserContinues() {
        var asked = 0
        let gate = PermissionGate(status: { nil }, requester: { _ in asked += 1 })
        #expect(gate.state == .notAsked)
        gate.begin()
        #expect(gate.state == .explaining && asked == 0)
        gate.notNow()
        #expect(asked == 0)
    }
}

@MainActor
@Suite("Meeting mode listeners", .serialized)
struct MeetingModeListenerTests {
    // AC-1 / REQ-2: only call apps, browsers and WebKit are worth listening to.
    @Test func AC1_onlyCallAppsAndBrowsersAreCandidates() {
        #expect(CallDetector.isCandidate("us.zoom.xos"))
        #expect(CallDetector.isCandidate("com.google.Chrome.helper"))
        #expect(CallDetector.isCandidate("com.apple.WebKit.WebContent"))
        #expect(!CallDetector.isCandidate("com.spotify.client"))
        #expect(!CallDetector.isCandidate(nil))
    }

    // AC-1 / REQ-2: leaving the old microphone really detaches its listeners; switching off leaves none.
    @Test func AC1_oldMicrophoneListenersAreReallyRemoved() {
        let watch = CallWatch(center: ActivityCenter())
        var removed: [AudioObjectID] = []
        watch.onRemoved = { id, _ in removed.append(id) }
        watch.begin()
        defer { watch.end() }
        let mic = watch.inputDevice
        guard mic != 0 else { return }   // a Mac with no input device has nothing to detach
        let before = watch.listenerCount
        watch.removeListeners(on: mic)
        #expect(removed.contains(mic))
        #expect(watch.listenerCount < before)
        watch.end()
        #expect(watch.listenerCount == 0)
        #expect(!watch.isRunning)
    }

    // AC-1 / REQ-9: the summary no longer promises "leave", because no app offers it yet.
    @Test func AC1_summaryDoesNotPromiseLeave() {
        #expect(!Feature.meetingMode.summary.lowercased().contains("leave"))
        #expect(LeaveTable.verified.isEmpty)
    }
}
