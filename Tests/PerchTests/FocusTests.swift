import Testing
import Foundation
import Combine
@testable import Perch

/// Fake Shortcuts: records names, never runs anything.
private final class FakeRunner: ShortcutRunner {
    var known: Set<String> = ["On", "Off"]
    var ran: [String] = []
    func exists(_ name: String) -> Bool { known.contains(name) }
    func run(_ name: String) -> Bool { ran.append(name); return true }
}

@MainActor
@Suite("Focus widget", .serialized)
struct FocusTests {
    private func rig(dnd: Bool = true, focusOn: String? = nil, readable: Bool = true)
        -> (FocusController, ActivityCenter, FakeRunner, UserDefaults) {
        let suite = "focus-test-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        let o = WidgetOptions(defaults: d)
        o.focusUsesDoNotDisturb = dnd
        o.focusShortcutOn = "On"
        o.focusShortcutOff = "Off"
        let runner = FakeRunner()
        let center = ActivityCenter()
        let c = FocusController(center: center, options: o, defaults: d, runner: runner,
                                focusNow: { focusOn }, readable: { readable },
                                background: { $0() }, featureOn: Just(true).eraseToAnyPublisher())
        c.watch()
        // featureOn delivers on the main queue
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return (c, center, runner, d)
    }

    // AC-6: today's count counts only today and resets at midnight.
    @Test func AC6_countResetsAtMidnight() {
        let cal = Calendar(identifier: .gregorian)
        let day = cal.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 23, minute: 50))!
        let after = cal.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 0, minute: 5))!
        let log = [FocusLog.Entry(date: day, minutes: 25), FocusLog.Entry(date: day.addingTimeInterval(-600), minutes: 25)]
        #expect(FocusLog.count(log, on: day, calendar: cal) == 2)
        #expect(FocusLog.minutes(log, on: day, calendar: cal) == 50)
        #expect(FocusLog.count(log, on: after, calendar: cal) == 0)
    }

    // AC-6: the log keeps 14 days.
    @Test func AC6_logPrunedToFourteenDays() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(year: 2026, month: 5, day: 20, hour: 12))!
        let old = FocusLog.Entry(date: now.addingTimeInterval(-20 * 86400), minutes: 25)
        let recent = FocusLog.Entry(date: now.addingTimeInterval(-3 * 86400), minutes: 25)
        #expect(FocusLog.pruned([old, recent], now: now, calendar: cal) == [recent])
    }

    // AC-6: a completed block is counted and Do Not Disturb goes on then off.
    @Test func AC6_completionCountsAndTurnsDNDOffWhenPerchTurnedItOn() {
        let (c, center, runner, _) = rig()
        center.pomodoroEvents.send(.focusStarted(round: 1))
        #expect(runner.ran == ["On"])
        #expect(c.dndTurnedOnByPerch)
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(c.todayCount == 1)
        #expect(c.todayMinutes == 25)
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-6 / REQ-8: a Focus the user already had on is never touched.
    @Test func AC6_existingFocusIsLeftAlone() {
        let (c, center, runner, _) = rig(focusOn: "Work")
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(runner.ran.isEmpty)
        #expect(!c.dndTurnedOnByPerch)
        #expect(c.todayCount == 1)
    }

    // AC-6: with the option off, no shortcut runs.
    @Test func AC6_optionOffRunsNothing() {
        let (c, center, runner, _) = rig(dnd: false)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        #expect(runner.ran.isEmpty)
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-6: stopping or skipping early is not a completion, and still turns DND off.
    @Test func AC6_stoppedBlockIsNotCountedButDNDGoesOff() {
        let (c, center, runner, _) = rig()
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        #expect(c.todayCount == 0)
        #expect(runner.ran == ["On", "Off"])
    }

    // REQ-8: Off never runs if Perch did not turn it on.
    @Test func AC6_offNeverRunsWithoutPerchHavingTurnedItOn() {
        let (_, center, runner, _) = rig(focusOn: "Work")
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(!runner.ran.contains("Off"))
    }

    // REQ-8: if Focus state can't be read, Perch doesn't turn DND off by itself; it offers a pill.
    @Test func AC6_unreadableFocusOffersPillInsteadOfAutoOff() {
        let (c, center, runner, _) = rig(readable: false)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        #expect(runner.ran == ["On"])
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(runner.ran == ["On"])
        #expect(c.offPending)
        c.turnOffDoNotDisturb()
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.offPending && !c.dndTurnedOnByPerch)
    }

    // A missing shortcut: the block still runs; a plain note shows.
    @Test func AC6_missingShortcutLeavesNote() {
        let (c, center, runner, _) = rig()
        runner.known = []
        center.pomodoroEvents.send(.focusStarted(round: 1))
        #expect(runner.ran.isEmpty)
        #expect(!c.dndTurnedOnByPerch)
        #expect(c.note == "Do Not Disturb shortcut not found")
    }

    // AC-6: leaving a block (Perch quitting) gives DND back if Perch turned it on.
    @Test func AC6_cleanUpTurnsOffOnlyOwnDND() {
        let (c, center, runner, _) = rig()
        c.cleanUp()
        #expect(runner.ran.isEmpty)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        c.cleanUp()
        #expect(runner.ran == ["On", "Off"])
    }

    // AC-2: with the feature off nothing listens.
    @Test func AC2_featureOffMeansNoListening() {
        let subject = CurrentValueSubject<Bool, Never>(false)
        let d = UserDefaults(suiteName: "focus-test-\(UUID().uuidString)")!
        let o = WidgetOptions(defaults: d)
        o.focusUsesDoNotDisturb = true
        let runner = FakeRunner()
        let center = ActivityCenter()
        let c = FocusController(center: center, options: o, defaults: d, runner: runner, focusNow: { nil },
                                readable: { true }, background: { $0() }, featureOn: subject.eraseToAnyPublisher())
        c.watch()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(!c.isRunning)
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(c.todayCount == 0)
        subject.send(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(c.isRunning)
        subject.send(false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(!c.isRunning)
    }

    // The log survives a restart.
    @Test func AC6_logPersists() {
        let (c, center, _, d) = rig(dnd: false)
        center.pomodoroEvents.send(.focusCompleted(round: 1, minutes: 25))
        #expect(c.todayCount == 1)
        let again = FocusController(center: ActivityCenter(), options: WidgetOptions(defaults: d), defaults: d,
                                    runner: FakeRunner(), focusNow: { nil }, readable: { true },
                                    background: { $0() }, featureOn: Just(true).eraseToAnyPublisher())
        again.watch()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(again.todayCount == 1)
    }

    // The real ActivityCenter: a skipped block emits stopped(duringFocus: true), not a completion.
    @Test func AC6_skippedBlockEmitsStoppedNotCompleted() {
        let center = ActivityCenter()
        var events: [PomodoroEvent] = []
        let sub = center.pomodoroEvents.sink { events.append($0) }
        center.startPomodoro()
        center.skipPomodoroPhase()
        center.stopPomodoro()
        sub.cancel()
        #expect(events.first == .focusStarted(round: 1))
        #expect(events[1] == .stopped(duringFocus: true))
        #expect(!events.contains { if case .focusCompleted = $0 { return true } else { return false } })
    }
}

/// A runner whose On shortcut can be held back, to test a block that stops before it finished.
private final class SlowRunner: ShortcutRunner {
    var ran: [String] = []
    func exists(_ name: String) -> Bool { true }
    func run(_ name: String) -> Bool { ran.append(name); return true }
}

@MainActor
@Suite("Focus Do Not Disturb never left on", .serialized)
struct FocusDNDSafetyTests {
    private func make(runner: ShortcutRunner, held: Box? = nil, offMain: Bool = false) -> (FocusController, ActivityCenter, UserDefaults) {
        let d = UserDefaults(suiteName: "focus-dnd-\(UUID().uuidString)")!
        let o = WidgetOptions(defaults: d)
        o.focusUsesDoNotDisturb = true
        o.focusShortcutOn = "On"
        o.focusShortcutOff = "Off"
        let center = ActivityCenter()
        let c = FocusController(center: center, options: o, defaults: d, runner: runner, focusNow: { nil }, readable: { true },
                                background: { work in
                                    if offMain { DispatchQueue.global().async(execute: work) }
                                    else if let held { held.jobs.append(work) } else { work() } },
                                featureOn: Just(true).eraseToAnyPublisher())
        c.watch()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return (c, center, d)
    }
    final class Box { var jobs: [() -> Void] = [] }

    // AC-8 / REQ-8: quitting during a block runs the Off shortcut before cleanUp returns.
    @Test func AC8_quitRunsOffShortcutSynchronously() {
        let runner = SlowRunner()
        let (c, center, _) = make(runner: runner)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        #expect(c.dndTurnedOnByPerch)
        c.cleanUp()
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-8: quitting with nothing of Perch's turned on runs nothing.
    @Test func AC8_quitWithoutDNDRunsNothing() {
        let runner = SlowRunner()
        let (c, _, _) = make(runner: runner)
        c.cleanUp()
        #expect(runner.ran.isEmpty)
    }

    // AC-8: a block stopped before the On shortcut finished: Off runs once On is done.
    @Test func AC8_stopBeforeOnFinishedTurnsOffAfterwards() {
        let runner = SlowRunner()
        let held = Box()
        let (c, center, _) = make(runner: runner, held: held)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        #expect(runner.ran.isEmpty)               // On has not run, Off must not run before it
        #expect(held.jobs.count == 1)
        held.jobs.removeFirst()()                 // On finishes (and the Off follows)
        #expect(runner.ran.first == "On")
        // The Off is queued behind On: run it.
        while !held.jobs.isEmpty { held.jobs.removeFirst()() }
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-8 / S12: start, stop, start, stop while the first On is still running ends with Off, never wrong.
    @Test func AC8_startStopStartStopWhileOnRunning() {
        let runner = SlowRunner()
        let held = Box()
        let (c, center, _) = make(runner: runner, held: held)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        center.pomodoroEvents.send(.focusStarted(round: 1))     // second block: no second On, no pending Off
        #expect(held.jobs.count == 1)
        held.jobs.removeFirst()()                                // the first On finishes
        #expect(runner.ran == ["On"])                            // Off did not run during the second block
        #expect(c.dndTurnedOnByPerch)
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        while !held.jobs.isEmpty { held.jobs.removeFirst()() }
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-8 / S12: a block starts while the previous block's Off is still running: On waits for Off, never overlaps it.
    @Test func AC8_startWhileOffRunningWaitsThenTurnsOn() {
        let runner = SlowRunner()
        let held = Box()
        let (c, center, _) = make(runner: runner, held: held)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        held.jobs.removeFirst()()                                // On done
        center.pomodoroEvents.send(.stopped(duringFocus: true))  // Off queued, not yet run
        #expect(held.jobs.count == 1)
        center.pomodoroEvents.send(.focusStarted(round: 1))      // second block while Off is in flight
        #expect(held.jobs.count == 1)                            // no second shortcut launched yet
        held.jobs.removeFirst()()                                // Off finishes; On follows
        #expect(runner.ran == ["On", "Off"])
        while !held.jobs.isEmpty { held.jobs.removeFirst()() }
        #expect(runner.ran == ["On", "Off", "On"])
        #expect(c.dndTurnedOnByPerch)                            // the running block has Do Not Disturb on
    }

    // AC-8 / S12: a block that starts and ends while Off is running does not turn On afterwards.
    @Test func AC8_startThenStopWhileOffRunningStaysOff() {
        let runner = SlowRunner()
        let held = Box()
        let (c, center, _) = make(runner: runner, held: held)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        held.jobs.removeFirst()()
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        center.pomodoroEvents.send(.focusStarted(round: 1))
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        while !held.jobs.isEmpty { held.jobs.removeFirst()() }
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-8 / S12: a shortcut that never finishes is stopped at the time limit and counted as failed (no real Shortcuts).
    @Test func AC8_runnerTimeoutStopsHungProcess() {
        let started = Date()
        let r = SystemShortcutRunner.execute("/bin/sleep", ["30"], timeout: 0.5)
        #expect(!r.ok)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(SystemShortcutRunner.timeLimit <= 20)
    }

    // AC-8 / S12: an Off that never completes must not block the next block's On once the feature comes back.
    @Test func AC8_featureOffClearsHungOff() {
        let subject = CurrentValueSubject<Bool, Never>(true)
        let d = UserDefaults(suiteName: "focus-hung-\(UUID().uuidString)")!
        let o = WidgetOptions(defaults: d)
        o.focusUsesDoNotDisturb = true
        o.focusShortcutOn = "On"
        o.focusShortcutOff = "Off"
        let runner = SlowRunner()
        let held = Box()
        let center = ActivityCenter()
        let c = FocusController(center: center, options: o, defaults: d, runner: runner, focusNow: { nil }, readable: { true },
                                background: { work in held.jobs.append(work) }, featureOn: subject.eraseToAnyPublisher())
        c.watch()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        center.pomodoroEvents.send(.focusStarted(round: 1))
        held.jobs.removeFirst()()                                // On done
        center.pomodoroEvents.send(.stopped(duringFocus: true))  // Off queued and never run (hung)
        held.jobs.removeAll()
        subject.send(false); RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        subject.send(true); RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        center.pomodoroEvents.send(.focusStarted(round: 1))
        // Perch still owns Do Not Disturb from before; the new block must not be stuck behind the dead Off.
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        #expect(held.jobs.count == 1)                            // an Off was launched again
        while !held.jobs.isEmpty { held.jobs.removeFirst()() }
        #expect(runner.ran == ["On", "Off"])
        #expect(!c.dndTurnedOnByPerch)
    }

    // AC-8 / S12 window: On has finished and recorded success, its completion is still queued; start, stop, start
    // in that gap must not turn Do Not Disturb off during the second block.
    @Test func AC8_startStopStartInsideOnCompletionGap() {
        let runner = SlowRunner()
        let (c, center, _) = make(runner: runner, held: nil, offMain: true)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        let deadline = Date().addingTimeInterval(3)
        while !c.dndTurnedOnByPerch && Date() < deadline { usleep(1000) }   // main thread blocked: completion cannot run yet
        #expect(c.dndTurnedOnByPerch)
        center.pomodoroEvents.send(.stopped(duringFocus: true))
        center.pomodoroEvents.send(.focusStarted(round: 1))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        #expect(runner.ran == ["On"])
        #expect(c.dndTurnedOnByPerch)
    }

    // AC-8 / S15: the "turning on" marker is saved before On runs and cleared when it ends.
    @Test func AC8_turningOnMarkerSavedThenCleared() {
        let runner = SlowRunner()
        let held = Box()
        let (c, center, _) = make(runner: runner, held: held)
        center.pomodoroEvents.send(.focusStarted(round: 1))
        #expect(c.dndTurningOn)                                  // saved before the shortcut runs
        held.jobs.removeFirst()()
        #expect(!c.dndTurningOn && c.dndTurnedOnByPerch)
    }

    // AC-8 / S15: Perch quit while On was running; the next launch counts that as "Perch turned it on" and runs Off.
    @Test func AC8_leftoverMarkerAtLaunchRunsOff() {
        let d = UserDefaults(suiteName: "focus-marker-\(UUID().uuidString)")!
        d.set(true, forKey: "dndTurningOn")
        let o = WidgetOptions(defaults: d)
        o.focusUsesDoNotDisturb = true
        o.focusShortcutOn = "On"
        o.focusShortcutOff = "Off"
        let runner = SlowRunner()
        let c = FocusController(center: ActivityCenter(), options: o, defaults: d, runner: runner, focusNow: { nil }, readable: { true },
                                background: { $0() }, featureOn: Just(true).eraseToAnyPublisher())
        c.watch()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(runner.ran == ["Off"])
        #expect(!c.dndTurnedOnByPerch && !c.dndTurningOn)
    }

    // AC-3 / S11: the probe's focus:start never leaves the Do Not Disturb option on.
    @Test func AC3_probeFocusStartTurnsDoNotDisturbOptionOff() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/PerchTests/FocusTests.swift", with: "Sources/Perch/Widgets/WidgetTestHooks.swift"), encoding: .utf8)
        #expect(src.contains("WidgetOptions.shared.focusUsesDoNotDisturb = false"))
    }
}
