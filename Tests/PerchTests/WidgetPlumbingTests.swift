import Testing
import Foundation
import Combine
@testable import Perch

/// W-6 shared plumbing: features, tiles, call activities, Pomodoro events, shield, permission gate.
@MainActor
@Suite("Better widgets: plumbing", .serialized, .scratch)
struct WidgetPlumbingTests {
    private let widgetFeatures: [Feature] = [.focus, .meetingMode, .clipboard]

    // AC-1: each widget is a feature with a title, summary and cost, owning its tile.
    @Test func AC1_eachWidgetIsAFeatureOwningItsTile() {
        let pairs: [(Feature, Tile)] = [(.focus, .focus), (.meetingMode, .meeting), (.clipboard, .clipboard)]
        for (f, t) in pairs {
            #expect(!f.title.isEmpty && !f.summary.isEmpty && !f.cost.isEmpty && !f.symbol.isEmpty)
            #expect(f.tiles == [t])
            #expect(Feature.owning(.tile(t)) == f)
            #expect(Tile.builtIns.contains(t))
            #expect(!f.canAlert && !f.comingSoon)
        }
        #expect(Feature.vitals.tiles == [.vitals])
        #expect(Feature.meetings.tiles.isEmpty)
        #expect(Feature.owning(.tile(.calendar)) == nil)
    }

    // AC-1: with the feature off, its widget is unavailable; on, available.
    @Test func AC1_switchingAFeatureOffMakesItsTileUnavailable() {
        let prefs = Preferences.shared
        let saved = (prefs.featuresOff, prefs.clipboardHistory)
        defer { prefs.featuresOff = saved.0; prefs.clipboardHistory = saved.1 }
        prefs.featuresOff = []
        prefs.clipboardHistory = true
        for f in widgetFeatures where f.isSupported {
            prefs.setOn(f, false)
            #expect(!prefs.isOn(f))
            #expect(!prefs.isAvailable(.tile(f.tiles[0])))
            prefs.setOn(f, true)
            #expect(prefs.isOn(f))
            #expect(prefs.isAvailable(.tile(f.tiles[0])))
        }
    }

    // AC-1: Clipboard has one switch, shared with Settings > Shelf.
    @Test func AC1_clipboardFeatureIsTheClipboardHistoryPreference() {
        let prefs = Preferences.shared
        let saved = prefs.clipboardHistory
        defer { prefs.clipboardHistory = saved }
        prefs.clipboardHistory = false
        #expect(!prefs.isOn(.clipboard))
        prefs.setOn(.clipboard, true)
        #expect(prefs.clipboardHistory && prefs.isOn(.clipboard))
        prefs.clipboardHistory = false
        #expect(!prefs.isOn(.clipboard))
    }

    // AC-1: Meeting mode needs 14.2; unsupported means off.
    @Test func AC1_unsupportedFeatureIsNeverOn() {
        #expect(Feature.focus.isSupported && Feature.clipboard.isSupported)
        let ok = ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 14, minorVersion: 2, patchVersion: 0))
        #expect(Feature.meetingMode.isSupported == ok)
        if !ok { #expect(!Preferences.shared.isOn(.meetingMode)) }
    }

    // AC-1: a service starts and stops itself from the publisher.
    @Test func AC1_featureIsOnPublisherFollowsTheSwitch() {
        let prefs = Preferences.shared
        let saved = (prefs.featuresOff, prefs.clipboardHistory)
        defer { prefs.featuresOff = saved.0; prefs.clipboardHistory = saved.1 }
        prefs.featuresOff = []
        prefs.clipboardHistory = true
        var focus: [Bool] = [], clip: [Bool] = []
        let a = prefs.featureIsOn(.focus).sink { focus.append($0) }
        let b = prefs.featureIsOn(.clipboard).sink { clip.append($0) }
        prefs.setOn(.focus, false)
        prefs.setOn(.focus, true)
        prefs.setOn(.clipboard, false)
        #expect(focus == [true, false, true])
        #expect(clip == [true, false])
        a.cancel(); b.cancel()
    }

    @Test func tilesRoundTripAndHaveWidths() {
        for t in [Tile.focus, .meeting, .clipboard] {
            #expect(Tile(token: t.token) == t)
            #expect(TileView.adapts(t))
            #expect(!EditIslandView.tileName(t, customs: []).isEmpty)
        }
        #expect(IslandLayout.width(of: .focus, customs: []) == 230)
        #expect(IslandLayout.width(of: .meeting, customs: []) == 300)
        #expect(IslandLayout.width(of: .clipboard, customs: []) == 300)
        #expect(Tile.focus.fixedSize == nil)
    }

    // AC-5: personal content is hidden only while sharing.
    @Test func AC5_shieldHidesOnlyWhileSharing() {
        #expect(PersonalShield.hides(.sharing))
        #expect(!PersonalShield.hides(nil))
        #expect(!PersonalShield.hides(.fullScreen))
        #expect(PersonalShield.text == "Hidden while you share your screen")
    }

    // MARK: permission gate (AC-4)

    private final class Counter { var asks = 0; var granted: Bool? = nil; var answer = true }

    private func gate(_ c: Counter) -> PermissionGate {
        PermissionGate(status: { c.granted }, requester: { done in c.asks += 1; c.granted = c.answer; done(c.answer) })
    }

    @Test func AC4_creatingTheGateNeverAsksTheSystem() {
        let c = Counter()
        let g = gate(c)
        #expect(g.state == .notAsked && c.asks == 0)
        g.refresh()
        #expect(c.asks == 0)
    }

    @Test func AC4_explainsBeforeAnySystemRequest() {
        let c = Counter()
        let g = gate(c)
        g.begin()
        #expect(g.state == .explaining && c.asks == 0)
        g.notNow()
        #expect(g.state == .notAsked && c.asks == 0)
        g.begin()
        g.continueTapped()
        #expect(c.asks == 1 && g.state == .granted)
    }

    @Test func AC4_continueDoesNothingWithoutTheExplanation() {
        let c = Counter()
        let g = gate(c)
        g.continueTapped()
        #expect(c.asks == 0 && g.state == .notAsked)
    }

    @Test func AC4_deniedStaysDeniedAndNeverAsksAgain() {
        let c = Counter()
        c.answer = false
        let g = gate(c)
        g.begin(); g.continueTapped()
        #expect(g.state == .denied && c.asks == 1)
        g.begin(); g.continueTapped()
        #expect(g.state == .denied && c.asks == 1)
    }

    @Test func AC4_alreadyGrantedSkipsTheExplanation() {
        let c = Counter()
        c.granted = true
        let g = gate(c)
        g.begin()
        #expect(g.state == .granted && c.asks == 0)
    }

    // MARK: call activities and providers (AC-7 plumbing)

    @Test func callKindIsAboveTimerBelowRecordingAndOutOfTheLiveList() {
        #expect(LiveActivity.Kind.call.priority == 90)
        #expect(LiveActivity.Kind.call.title == "Calls" && LiveActivity.Kind.call.symbol == "phone.fill")
        #expect(LiveActivity.Kind.call.priority > LiveActivity.Kind.timer.priority)
        #expect(LiveActivity.Kind.call.priority < LiveActivity.Kind.recording.priority)
        #expect(!LiveActivity.Kind.allCases.contains(.call))
        #expect(LiveActivity.Kind.allCases.count == 5)
    }

    private func call(_ title: String = "Zoom", actionIDs: [String] = []) -> LiveActivity {
        LiveActivity(id: "call", kind: .call, title: title, symbol: "phone.fill", tint: .green, progress: nil,
                     value: "0:10", detail: "Mic on", paused: false,
                     actions: actionIDs.map { LiveAction(id: $0, title: $0, symbol: "mic.fill", perform: {}) }, personal: true)
    }

    @Test func providerActivityAppearsAndLeavesOnUnregister() {
        let center = ActivityCenter()
        defer { center.stop() }
        center.register(provider: "call") { self.call() }
        #expect(center.activities.contains { $0.kind == .call })
        #expect(center.top?.kind == .call)
        #expect(center.top?.personal == true)
        center.unregister(provider: "call")
        #expect(!center.activities.contains { $0.kind == .call })
    }

    @Test func providerReturningNilShowsNothingAndChangesFollowProvidersChanged() {
        let center = ActivityCenter()
        defer { center.stop() }
        var on = false
        center.register(provider: "call") { on ? self.call() : nil }
        #expect(!center.activities.contains { $0.kind == .call })
        on = true
        center.providersChanged()
        #expect(center.activities.contains { $0.kind == .call })
        center.unregister(provider: "call")
    }

    @Test func callOutranksATimerButIgnoresTheLiveList() {
        let prefs = Preferences.shared
        let saved = prefs.liveActivityKinds
        defer { prefs.liveActivityKinds = saved }
        prefs.liveActivityKinds = []
        let center = ActivityCenter()
        defer { center.stop() }
        center.register(provider: "call") { self.call() }
        #expect(center.top?.kind == .call)
        prefs.liveActivityKinds = LiveActivity.Kind.allCases.map(\.rawValue)
        center.startTimer(minutes: 5)
        #expect(center.top?.kind == .call && center.others == 1)
        center.cancelTimer()
        center.unregister(provider: "call")
    }

    @Test func activityEqualityUsesActionIDsOnly() {
        #expect(call(actionIDs: ["mute"]) == call(actionIDs: ["mute"]))
        #expect(call(actionIDs: ["mute"]) != call(actionIDs: ["mute", "leave"]))
        #expect(call("A") != call("B"))
    }

    // MARK: Pomodoro events

    @Test func pomodoroEventsFollowStartSkipAndStop() {
        let center = ActivityCenter()
        defer { center.stop() }
        var events: [PomodoroEvent] = []
        let sub = center.pomodoroEvents.sink { events.append($0) }
        center.startPomodoro()
        center.skipPomodoroPhase()      // focus ended early: no completion
        center.skipPomodoroPhase()      // break skipped: next focus round
        center.stopPomodoro()
        center.stopPomodoro()           // nothing running: no event
        #expect(events == [.focusStarted(round: 1), .stopped(duringFocus: true),
                           .focusStarted(round: 2), .stopped(duringFocus: true)])
        sub.cancel()
    }

    @Test func pomodoroStopDuringBreakIsNotDuringFocus() {
        let center = ActivityCenter()
        defer { center.stop() }
        var events: [PomodoroEvent] = []
        let sub = center.pomodoroEvents.sink { events.append($0) }
        center.startPomodoro()
        center.skipPomodoroPhase()
        center.stopPomodoro()
        #expect(events.last == .stopped(duringFocus: false))
        sub.cancel()
    }

    @Test func pomodoroCompletionIsSentWhenTheBlockRunsOut() {
        let prefs = Preferences.shared
        let saved = prefs.pomodoroFocusMinutes
        defer { prefs.pomodoroFocusMinutes = saved }
        prefs.pomodoroFocusMinutes = 0.005   // 0.3 s
        let center = ActivityCenter()
        defer { center.stop() }
        var events: [PomodoroEvent] = []
        let sub = center.pomodoroEvents.sink { events.append($0) }
        center.startPomodoro()
        let end = Date().addingTimeInterval(3)
        while Date() < end, !events.contains(where: { if case .focusCompleted = $0 { return true } else { return false } }) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        center.stopPomodoro()
        #expect(events.first == .focusStarted(round: 1))
        #expect(events.contains(.focusCompleted(round: 1, minutes: 0)))
        sub.cancel()
    }

    // MARK: options

    @Test func optionsStartWithTheDocumentedDefaults() {
        let suite = Scratch.defaults("app.perch.test.widgetoptions")
        suite.removePersistentDomain(forName: Scratch.domain("app.perch.test.widgetoptions"))
        let o = WidgetOptions(defaults: suite)
        #expect(!o.focusUsesDoNotDisturb)
        #expect(o.focusShortcutOn == "Perch Do Not Disturb On" && o.focusShortcutOff == "Perch Do Not Disturb Off")
        #expect(o.clipboardExcludedApps.isEmpty)
        o.clipboardExcludedApps = ["com.apple.TextEdit"]
        let again = WidgetOptions(defaults: suite)
        #expect(again.clipboardExcludedApps == ["com.apple.TextEdit"])
        suite.removePersistentDomain(forName: Scratch.domain("app.perch.test.widgetoptions"))
    }

    // Decision 7: off for existing installs, on for new ones.
    @Test func upgradersStartOffAndNewInstallsStartOn() {
        let prefs = Preferences.shared
        let saved = prefs.featuresOff
        defer { prefs.featuresOff = saved }
        func run(existing: Bool, features: [Feature] = WidgetOptions.featuresOffForUpgraders) -> [String] {
            let name = "app.perch.test.widgetdefaults"
            let suite = Scratch.defaults(name)
            suite.removePersistentDomain(forName: Scratch.domain(name))
            defer { suite.removePersistentDomain(forName: Scratch.domain(name)) }
            prefs.featuresOff = []
            WidgetOptions(defaults: suite).applyDefaults(to: prefs, isExistingInstall: existing, features: features)
            return prefs.featuresOff
        }
        #expect(run(existing: true).sorted() == WidgetOptions.featuresOffForUpgraders.map(\.rawValue).sorted())
        #expect(run(existing: false).isEmpty)
        #expect(WidgetOptions.featuresOffForUpgraders.contains(.focus) && WidgetOptions.featuresOffForUpgraders.contains(.meetingMode))
        #expect(!WidgetOptions.featuresOffForUpgraders.contains(.clipboard))
    }

    @Test func defaultsApplyOnlyOnceSoLaterChoicesStick() {
        let name = "app.perch.test.widgetdefaults2"
        let suite = Scratch.defaults(name)
        suite.removePersistentDomain(forName: Scratch.domain(name))
        defer { suite.removePersistentDomain(forName: Scratch.domain(name)) }
        let prefs = Preferences.shared
        let saved = prefs.featuresOff
        defer { prefs.featuresOff = saved }
        prefs.featuresOff = []
        let o = WidgetOptions(defaults: suite)
        o.applyDefaults(to: prefs, isExistingInstall: true, features: [.focus])
        #expect(prefs.featuresOff == [Feature.focus.rawValue])
        prefs.setOn(.focus, true)
        o.applyDefaults(to: prefs, isExistingInstall: true, features: [.focus])
        #expect(prefs.isOn(.focus))
    }

    @Test func existingInstallIsDetectedFromSavedLayout() {
        let name = "app.perch.test.widgetinstall"
        let suite = Scratch.defaults(name)
        suite.removePersistentDomain(forName: Scratch.domain(name))
        defer { suite.removePersistentDomain(forName: Scratch.domain(name)) }
        #expect(!WidgetOptions.isExistingInstall(defaults: suite))
        suite.set(true, forKey: "hasLaunchedBefore")
        #expect(WidgetOptions.isExistingInstall(defaults: suite))
    }

    // Decision 7: Preferences saves "layout", "design" and its migration flags while it is being
    // created, before any launch code runs. A new install must still be seen as new.
    @Test func freshInstallIsNotMistakenForUpgradeAfterPreferencesSaved() {
        let name = "app.perch.test.widgetfresh"
        let suite = Scratch.defaults(name)
        suite.removePersistentDomain(forName: Scratch.domain(name))
        defer { suite.removePersistentDomain(forName: Scratch.domain(name)) }
        for key in ["layout", "design", "pagesRefreshed1", "vitalsPageAdded", "screenTimePage1"] { suite.set(Data(), forKey: key) }
        #expect(!WidgetOptions.isExistingInstall(defaults: suite))
        let prefs = Preferences.shared
        let saved = prefs.featuresOff
        defer { prefs.featuresOff = saved }
        prefs.featuresOff = []
        WidgetOptions(defaults: suite).applyDefaults(to: prefs, isExistingInstall: WidgetOptions.isExistingInstall(defaults: suite))
        #expect(prefs.featuresOff.isEmpty, "a new install gets every widget on")
        // main.swift writes hasLaunchedBefore only after the first launch: from then on it is an upgrade.
        suite.set(true, forKey: "hasLaunchedBefore")
        #expect(WidgetOptions.isExistingInstall(defaults: suite))
    }
}
