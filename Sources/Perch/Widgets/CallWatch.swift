import AppKit
import Combine
import CoreAudio

// MARK: - Which app is on a call (pure)

/// A call app Perch knows, or a browser standing in for one.
struct CallApp: Equatable {
    let bundleID: String
    let name: String
    var isBrowser = false
}

/// One app's audio process, as Core Audio reports it.
struct AudioProcess: Equatable {
    let bundleID: String?
    let pid: pid_t
    let runningInput: Bool
}

enum CallDetector {
    static let known: [CallApp] = [
        CallApp(bundleID: "us.zoom.xos", name: "Zoom"),
        CallApp(bundleID: "com.microsoft.teams2", name: "Teams"),
        CallApp(bundleID: "com.microsoft.teams", name: "Teams"),
        CallApp(bundleID: "Cisco-Systems.Spark", name: "Webex"),
        CallApp(bundleID: "com.cisco.webexmeetingsapp", name: "Webex"),
        CallApp(bundleID: "com.apple.FaceTime", name: "FaceTime"),
        CallApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
        CallApp(bundleID: "com.hnc.Discord", name: "Discord"),
        CallApp(bundleID: "com.skype.skype", name: "Skype"),
        CallApp(bundleID: "com.whereby.app", name: "Whereby"),
        CallApp(bundleID: "co.around.Around", name: "Around"),
    ]

    /// Browsers count only while a calendar event with a call link is in progress.
    static let browsers: [CallApp] = [
        CallApp(bundleID: "com.apple.Safari", name: "Safari", isBrowser: true),
        CallApp(bundleID: "com.google.Chrome", name: "Chrome", isBrowser: true),
        CallApp(bundleID: "company.thebrowser.Browser", name: "Arc", isBrowser: true),
        CallApp(bundleID: "com.microsoft.edgemac", name: "Edge", isBrowser: true),
        CallApp(bundleID: "org.mozilla.firefox", name: "Firefox", isBrowser: true),
        CallApp(bundleID: "com.brave.Browser", name: "Brave", isBrowser: true),
    ]

    /// Worth listening to: a known call app, a browser, or WebKit's helper (Safari's audio).
    static func isCandidate(_ bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return (known + browsers).contains { matches(id, $0.bundleID) } || matches(id, "com.apple.WebKit")
    }

    /// The process's own id, or a helper of it ("com.google.Chrome.helper").
    private static func matches(_ id: String, _ app: String) -> Bool { id == app || id.hasPrefix(app + ".") }

    /// The call app using the microphone now, if any. Perch itself never counts; a known call app
    /// wins over a browser. Safari's audio comes from WebKit's own processes.
    static func detect(_ procs: [AudioProcess], runningApps: [String], meetingNow: Bool, ownBundle: String) -> CallApp? {
        let live = procs.filter { $0.runningInput }.compactMap { $0.bundleID }.filter { !matches($0, ownBundle) }
        if let app = known.first(where: { app in live.contains { matches($0, app.bundleID) } }) { return app }
        guard meetingNow else { return nil }
        return browsers.first { app in
            live.contains { matches($0, app.bundleID) }
                || (app.bundleID == "com.apple.Safari" && runningApps.contains(app.bundleID) && live.contains { matches($0, "com.apple.WebKit") })
        }
    }

    /// An event with a call link is in progress, from 10 minutes before its start to its end.
    static func meetingNow(_ events: [CalendarService.Item], now: Date) -> Bool {
        events.contains { !$0.isAllDay && $0.meetingURL != nil && now >= $0.start.addingTimeInterval(-600) && now <= $0.end }
    }

    /// The next event starting within 10 minutes, as "Next: Standup in 4 min".
    static func nextLine(_ events: [CalendarService.Item], now: Date) -> String? {
        guard let e = events.filter({ !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= 600 })
            .min(by: { $0.start < $1.start }) else { return nil }
        let mins = max(1, Int((e.start.timeIntervalSince(now) / 60).rounded(.up)))
        return "Next: \(e.title) in \(mins) min"
    }
}

// MARK: - Call controls (pure)

/// Leave shortcuts that have been tried by hand in the real app. Empty on purpose: nothing is
/// listed until someone has checked it, so every app offers "Go to call" for now. Apps to check
/// first: Zoom, Teams, FaceTime, Webex, Slack, Discord.
enum LeaveTable {
    struct Shortcut: Equatable { let key: CGKeyCode; let flags: CGEventFlags }
    static let verified: [String: Shortcut] = [:]
}

enum CallControls {
    /// Mute/Unmute, then Leave (verified app and Accessibility allowed) or Go to call.
    static func actions(app: CallApp, muted: Bool, trusted: Bool,
                        table: [String: LeaveTable.Shortcut] = LeaveTable.verified,
                        mute: @escaping () -> Void, leave: @escaping (LeaveTable.Shortcut) -> Void,
                        goTo: @escaping () -> Void) -> [LiveAction] {
        var list = [LiveAction(id: "mute", title: muted ? "Unmute" : "Mute",
                               symbol: muted ? "mic.fill" : "mic.slash.fill", perform: mute)]
        if trusted, !app.isBrowser, let s = table[app.bundleID] {
            list.append(LiveAction(id: "leave", title: "Leave", symbol: "phone.down.fill", destructive: true, perform: { leave(s) }))
        } else {
            list.append(LiveAction(id: "goto", title: "Go to call", symbol: "arrow.up.forward.app", perform: goTo))
        }
        return list
    }

    static func elapsed(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func activity(app: CallApp, since: Date, now: Date, muted: Bool, next: String?, actions: [LiveAction]) -> LiveActivity {
        var a = LiveActivity(id: "call", kind: .call, title: app.name, symbol: "phone.fill", tint: muted ? .red : .green,
                             progress: nil, value: elapsed(now.timeIntervalSince(since)),
                             detail: [muted ? "Muted" : "Mic on", next].compactMap { $0 }.joined(separator: " · "))
        a.actions = actions
        a.personal = true
        return a
    }
}

// MARK: - The service

/// Offers call controls on the island while a known call app uses the microphone. Event-driven:
/// Core Audio property listeners only, nothing polls. It never reads audio.
final class CallWatch: ObservableObject, WidgetService {
    static let shared = CallWatch()

    struct Session: Equatable { let app: CallApp; let since: Date }

    /// The call in progress, for the tile.
    @Published private(set) var session: Session?
    @Published private(set) var muted = false

    /// Upcoming events (calendar.today), set once at launch.
    var events: () -> [CalendarService.Item] = { [] }

    private let center: ActivityCenter
    private var featureSub: AnyCancellable?
    private(set) var isRunning = false
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var processListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private(set) var inputDevice: AudioObjectID = 0
    /// Tests watch which listeners were really detached.
    var onRemoved: ((AudioObjectID, AudioObjectPropertySelector) -> Void)?
    private var workspaceSubs: [NSObjectProtocol] = []

    init(center: ActivityCenter = .shared) { self.center = center }

    /// Follows the Meeting mode switch. Call once at launch.
    func start(prefs: Preferences = .shared) {
        guard featureSub == nil else { return }
        featureSub = prefs.featureIsOn(.meetingMode).receive(on: DispatchQueue.main).sink { [weak self] on in
            on ? self?.begin() : self?.end()
        }
    }

    // MARK: on / off

    func begin() {
        guard !isRunning, #available(macOS 14.2, *) else { return }
        isRunning = true
        center.register(provider: "call") { [weak self] in self?.activity() }
        listenToSystem()
        listenToInputDevice()
        rescan()
    }

    func end() {
        guard isRunning else { return }
        isRunning = false
        removeAll(&listeners)
        removeAll(&processListeners)
        workspaceSubs.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceSubs = []
        session = nil
        center.unregister(provider: "call")
    }

    // MARK: listeners

    private func removeAll(_ list: inout [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)]) {
        for (id, address, block) in list {
            var a = address
            AudioObjectRemovePropertyListenerBlock(id, &a, .main, block)
            onRemoved?(id, address.mSelector)
        }
        list = []
    }

    private func add(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                     process: Bool = false) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &address) else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.changed() }
        guard AudioObjectAddPropertyListenerBlock(id, &address, .main, block) == noErr else { return }
        if process { processListeners.append((id, address, block)) } else { listeners.append((id, address, block)) }
    }

    private func listenToSystem() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        add(system, kAudioHardwarePropertyDefaultInputDevice)
        add(system, kAudioHardwarePropertyProcessObjectList)
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceSubs.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.rescan() })
        }
    }

    private func listenToInputDevice() {
        guard let id = AudioDevices.defaultDevice(kAudioHardwarePropertyDefaultInputDevice) else { return }
        inputDevice = id
        add(id, kAudioDevicePropertyDeviceIsRunningSomewhere)
        add(id, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeInput)
    }

    /// Really detaches the listeners on one device (dropping them from the list alone would leave
    /// them firing, even after Meeting mode is switched off).
    func removeListeners(on id: AudioObjectID) {
        var mine = listeners.filter { $0.0 == id }
        listeners.removeAll { $0.0 == id }
        removeAll(&mine)
    }

    /// How many Core Audio listeners Perch holds right now. Zero while Meeting mode is off.
    var listenerCount: Int { listeners.count + processListeners.count }

    private func changed() {
        guard isRunning else { return }
        if let id = AudioDevices.defaultDevice(kAudioHardwarePropertyDefaultInputDevice), id != inputDevice {
            // The default microphone changed: listen to the new one.
            removeListeners(on: inputDevice)
            inputDevice = 0
            listenToInputDevice()
        }
        rescan()
    }

    // MARK: reading Core Audio

    /// Every audio process Core Audio lists, with its object id.
    private func audioProcesses() -> [(id: AudioObjectID, process: AudioProcess)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { id in
            (id, AudioProcess(bundleID: bundleID(id), pid: pid(id), runningInput: runningInput(id)))
        }
    }

    private func uint32(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func runningInput(_ id: AudioObjectID) -> Bool { (uint32(id, kAudioProcessPropertyIsRunningInput) ?? 0) != 0 }
    private func pid(_ id: AudioObjectID) -> pid_t { pid_t(uint32(id, kAudioProcessPropertyPID) ?? 0) }

    private func bundleID(_ id: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    /// Reads who is using the microphone and updates the call. Called only on an event.
    func rescan() {
        guard isRunning else { return }
        let found = audioProcesses()
        let procs = found.map(\.process)
        // Listen to the input state of call apps and browsers only, so a call ending in an app that
        // stays open is seen. Listeners change only for processes that appeared or went away.
        let wanted = Set(found.filter { CallDetector.isCandidate($0.process.bundleID) }.map(\.id))
        let have = Set(processListeners.map { $0.0 })
        var gone = processListeners.filter { !wanted.contains($0.0) }
        processListeners.removeAll { !wanted.contains($0.0) }
        removeAll(&gone)
        for id in wanted.subtracting(have) { add(id, kAudioProcessPropertyIsRunningInput, process: true) }
        let now = Date()
        apply(detect: CallDetector.detect(procs, runningApps: NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier),
                                          meetingNow: CallDetector.meetingNow(events(), now: now),
                                          ownBundle: Bundle.main.bundleIdentifier ?? "com.nishant.perch"),
              muted: AudioDevices.micMuted, now: now)
    }

    /// Moves the session to match what was detected. Separate from the reading so tests can drive it.
    func apply(detect app: CallApp?, muted newMuted: Bool, now: Date) {
        var changed = false
        if muted != newMuted { muted = newMuted; changed = true }
        switch (session, app) {
        case (nil, let app?): session = Session(app: app, since: now); changed = true
        case (let s?, let app?) where s.app != app: session = Session(app: app, since: now); changed = true
        case (_?, nil): session = nil; changed = true
        default: break
        }
        if changed { center.providersChanged() }
    }

    // MARK: the island activity

    func activity(now: Date = Date()) -> LiveActivity? {
        guard let s = session else { return nil }
        let actions = CallControls.actions(
            app: s.app, muted: muted, trusted: AXIsProcessTrusted(),
            mute: { [weak self] in
                guard let self else { return }
                AudioDevices.setMicMuted(!self.muted)
                self.muted = AudioDevices.micMuted
                self.center.providersChanged()
            },
            leave: { [app = s.app] shortcut in
                CallWatch.goToCall(app)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { KeyPoster.press(shortcut.key, flags: shortcut.flags) }
            },
            goTo: { [app = s.app] in CallWatch.goToCall(app) })
        return CallControls.activity(app: s.app, since: s.since, now: now, muted: muted,
                                     next: CallDetector.nextLine(events(), now: now), actions: actions)
    }

    static func goToCall(_ app: CallApp) {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first?.activate()
    }
}
