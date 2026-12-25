import Foundation
import Combine

/// Runs the user's own Shortcuts, nothing else. Tests use a fake; no code here runs one on its own.
protocol ShortcutRunner {
    func exists(_ name: String) -> Bool
    func run(_ name: String) -> Bool
}

/// `/usr/bin/shortcuts list` and `run`. Blocking: call it off the main thread.
struct SystemShortcutRunner: ShortcutRunner {
    /// A shortcut that hasn't finished by then is stopped and counted as failed.
    static let timeLimit: TimeInterval = 15

    /// Runs a program and waits at most `timeout` seconds; on timeout the process is stopped and the result is a failure.
    static func execute(_ path: String, _ args: [String], timeout: TimeInterval) -> (ok: Bool, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var data = Data()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let chunk = h.availableData
            lock.lock(); data.append(chunk); lock.unlock()
        }
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { pipe.fileHandleForReading.readabilityHandler = nil; return (false, "") }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            pipe.fileHandleForReading.readabilityHandler = nil
            return (false, "")
        }
        // Whatever is left in the pipe after the process ended.
        let rest = pipe.fileHandleForReading.readDataToEndOfFile()
        pipe.fileHandleForReading.readabilityHandler = nil
        lock.lock(); data.append(rest); let out = data; lock.unlock()
        return (p.terminationStatus == 0, String(decoding: out, as: UTF8.self))
    }

    private func shortcuts(_ args: [String]) -> (ok: Bool, out: String) {
        Self.execute("/usr/bin/shortcuts", args, timeout: Self.timeLimit)
    }

    func exists(_ name: String) -> Bool {
        let r = shortcuts(["list"])
        return r.ok && r.out.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == name }
    }

    func run(_ name: String) -> Bool { shortcuts(["run", name]).ok }
}

/// When focus blocks finished: dates and minutes, kept 14 days. Counting is pure.
struct FocusLog {
    struct Entry: Equatable { var date: Date; var minutes: Int }

    static let keepDays = 14

    static func count(_ log: [Entry], on day: Date, calendar: Calendar) -> Int {
        log.filter { calendar.isDate($0.date, inSameDayAs: day) }.count
    }

    static func minutes(_ log: [Entry], on day: Date, calendar: Calendar) -> Int {
        log.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
    }

    static func pruned(_ log: [Entry], now: Date, calendar: Calendar) -> [Entry] {
        guard let cutoff = calendar.date(byAdding: .day, value: -keepDays, to: calendar.startOfDay(for: now)) else { return log }
        return log.filter { $0.date >= cutoff }
    }
}

/// Focus: start, pause and stop a block on the island, count today's blocks, and (if chosen)
/// turn Do Not Disturb on for the block through the user's own Shortcut. It turns it off again
/// only when Perch turned it on. It reacts to the Pomodoro's events only while the feature is on.
final class FocusController: ObservableObject, WidgetService {
    static let shared = FocusController()

    /// Today's finished blocks, newest last.
    @Published private(set) var log: [FocusLog.Entry] = []
    /// A short line the tile can show ("Do Not Disturb shortcut not found").
    @Published private(set) var note: String?
    /// The block ended but Perch couldn't confirm Do Not Disturb is still its own to turn off.
    @Published private(set) var offPending = false

    private let center: ActivityCenter
    private let options: WidgetOptions
    private let defaults: UserDefaults
    private let runner: ShortcutRunner
    private let focusNow: () -> String?
    private let readable: () -> Bool
    private let background: (@escaping () -> Void) -> Void
    private let featureOn: AnyPublisher<Bool, Never>
    private let calendar: Calendar
    private var featureWatch: AnyCancellable?
    private var eventWatch: AnyCancellable?
    /// The On shortcut is still running (main thread only), and the group a quit waits on.
    private var turningOn = false
    private let onRunning = DispatchGroup()
    /// The block ended while the On shortcut was still running: turn Do Not Disturb off once it is done.
    private var offWhenOnDone = false
    /// The Off shortcut is running (main thread only): a block that starts now waits for it, so On never overlaps Off.
    private var offRunning = false
    /// A block started while Off was running: run On once Off is done, if that block is still going.
    private var startWhenOffDone = false
    /// A block is running right now (set by the events, main thread only).
    private var blockRunning = false
    /// How long quitting waits for each of the two shortcut steps, at most (so up to about twice this).
    var quitWait: TimeInterval = 3

    private(set) var isRunning = false

    /// Saved before the On shortcut runs, cleared when it finishes. If it is still there at launch,
    /// Perch quit while On was running, so Do Not Disturb may be on and Perch must turn it off.
    private(set) var dndTurningOn: Bool {
        get { defaults.bool(forKey: "dndTurningOn") }
        set { defaults.set(newValue, forKey: "dndTurningOn") }
    }

    /// True while Do Not Disturb is on because Perch turned it on. Survives a restart.
    private(set) var dndTurnedOnByPerch: Bool {
        get { defaults.bool(forKey: "dndTurnedOnByPerch") }
        set { defaults.set(newValue, forKey: "dndTurnedOnByPerch") }
    }

    init(center: ActivityCenter = .shared,
         options: WidgetOptions = .shared,
         defaults: UserDefaults = .standard,
         runner: ShortcutRunner = SystemShortcutRunner(),
         focusNow: @escaping () -> String? = FocusService.current,
         readable: @escaping () -> Bool = { FocusService.isReadable },
         background: @escaping (@escaping () -> Void) -> Void = { work in DispatchQueue.global(qos: .utility).async(execute: work) },
         featureOn: AnyPublisher<Bool, Never> = Preferences.shared.featureIsOn(.focus),
         calendar: Calendar = .current) {
        self.center = center
        self.options = options
        self.defaults = defaults
        self.runner = runner
        self.focusNow = focusNow
        self.readable = readable
        self.background = background
        self.featureOn = featureOn
        self.calendar = calendar
    }

    // MARK: lifecycle

    /// Starts following the Focus feature switch. No timers or listeners exist while it is off.
    func watch() {
        guard featureWatch == nil else { return }
        featureWatch = featureOn.sink { [weak self] on in
            on ? self?.activate() : self?.deactivate()
        }
    }

    private func activate() {
        guard !isRunning else { return }
        isRunning = true
        loadLog()
        eventWatch = center.pomodoroEvents.sink { [weak self] in self?.handle($0) }
        // Perch was closed in the middle of a block it had turned Do Not Disturb on for.
        // A leftover "turning on" marker counts as "Perch turned it on" (it quit while On was running).
        if dndTurningOn && !turningOn { dndTurnedOnByPerch = true; dndTurningOn = false }
        if dndTurnedOnByPerch && !center.hasPomodoro { finishDND() }
    }

    private func deactivate() {
        guard isRunning else { return }
        eventWatch = nil
        isRunning = false
        // An Off that never finishes must not block the next block's On after the feature comes back.
        offRunning = false
        startWhenOffDone = false
        blockRunning = false
        if dndTurnedOnByPerch || turningOn { finishDND() }
        note = nil
    }

    /// Quit: give Do Not Disturb back if Perch turned it on. The Off shortcut runs now and the
    /// quit waits for it (up to about 6 s in the worst case, two waits): a queued job would die with the process.
    func cleanUp() {
        // The On shortcut may still be running: let it finish (bounded) so Off comes after it.
        if turningOn { _ = onRunning.wait(timeout: .now() + quitWait) }
        guard dndTurnedOnByPerch else { return }
        if !readable() { return }   // can't see Focus state: the pill is not available at quit; next launch offers it
        let name = options.focusShortcutOff
        let runner = self.runner
        let done = DispatchSemaphore(value: 0)
        var ok = false
        DispatchQueue.global(qos: .userInitiated).async {
            ok = runner.exists(name) && runner.run(name)
            done.signal()
        }
        if done.wait(timeout: .now() + quitWait) == .success, ok { dndTurnedOnByPerch = false }
    }

    // MARK: what the tile and menus call

    func start() {
        guard isRunning, !center.hasPomodoro else { return }
        note = nil
        center.startPomodoro()
    }

    func pause() { if center.hasPomodoro { center.togglePomodoroPause() } }

    func stop() { center.stopPomodoro() }

    /// "Turn Off Do Not Disturb" pill: the user asked for it.
    func turnOffDoNotDisturb() {
        guard dndTurnedOnByPerch else { offPending = false; return }
        runOff()
    }

    // MARK: events

    func handle(_ event: PomodoroEvent) {
        guard isRunning else { return }
        switch event {
        case .focusStarted:
            blockRunning = true
            startDND()
        case .focusCompleted(_, let minutes):
            blockRunning = false
            record(minutes: minutes)
            finishDND()
        case .stopped:
            // A block skipped or stopped early is not a completion: nothing is logged.
            blockRunning = false
            finishDND()
        }
    }

    // MARK: log

    var todayCount: Int { FocusLog.count(log, on: Date(), calendar: calendar) }
    var todayMinutes: Int { FocusLog.minutes(log, on: Date(), calendar: calendar) }

    private func loadLog() {
        let raw = defaults.array(forKey: "focusLog") as? [[String: Double]] ?? []
        let entries = raw.compactMap { r -> FocusLog.Entry? in
            guard let t = r["t"], let m = r["m"] else { return nil }
            return FocusLog.Entry(date: Date(timeIntervalSince1970: t), minutes: Int(m))
        }
        log = FocusLog.pruned(entries, now: Date(), calendar: calendar)
    }

    private func record(minutes: Int) {
        log = FocusLog.pruned(log + [FocusLog.Entry(date: Date(), minutes: minutes)], now: Date(), calendar: calendar)
        defaults.set(log.map { ["t": $0.date.timeIntervalSince1970, "m": Double($0.minutes)] }, forKey: "focusLog")
    }

    // MARK: Do Not Disturb

    private func startDND() {
        guard options.focusUsesDoNotDisturb else { return }
        // The previous block's On shortcut is still running: this block just keeps it. Checked first:
        // the On may already have recorded "Perch turned it on" while its completion is still queued.
        if turningOn { offWhenOnDone = false; return }
        // The previous block's Off is still running: wait for it, then turn On again (never overlap).
        if offRunning { startWhenOffDone = true; return }
        guard !dndTurnedOnByPerch else { return }
        // A Focus the user already has on is theirs: leave it alone.
        if readable(), focusNow() != nil { return }
        let name = options.focusShortcutOn
        turningOn = true
        offWhenOnDone = false
        dndTurningOn = true
        onRunning.enter()
        background { [weak self] in
            guard let self else { return }
            var ok = false
            let found = self.runner.exists(name)
            if found { ok = self.runner.run(name) }
            // Recorded here (not on the main thread) so a quit that is waiting sees it.
            if ok { self.dndTurnedOnByPerch = true }
            self.dndTurningOn = false
            self.onRunning.leave()
            self.post {
                self.turningOn = false
                if !found { self.note = "Do Not Disturb shortcut not found" }
                else if !ok { self.note = "Couldn't turn on Do Not Disturb" }
                // The block ended before the On shortcut finished: turn it off now.
                if self.offWhenOnDone { self.offWhenOnDone = false; self.finishDND() }
            }
        }
    }

    /// The block is over (finished, stopped, skipped, feature switched off, app quitting).
    private func finishDND() {
        startWhenOffDone = false
        if turningOn { offWhenOnDone = true; return }
        if offRunning { return }
        guard dndTurnedOnByPerch else { return }
        // If Perch can't see Focus state, it doesn't turn it off by itself: it offers a pill.
        if readable() { runOff() } else { offPending = true }
    }

    private func runOff() {
        guard !offRunning else { return }
        offRunning = true
        let name = options.focusShortcutOff
        background { [weak self] in
            guard let self else { return }
            let ok = self.runner.exists(name) && self.runner.run(name)
            self.post {
                self.offRunning = false
                if ok { self.dndTurnedOnByPerch = false; self.offPending = false }
                else { self.offPending = true; self.note = "Couldn't turn off Do Not Disturb" }
                // A new block started while Off ran: turn On for it now.
                if self.startWhenOffDone {
                    self.startWhenOffDone = false
                    if self.blockRunning { self.startDND() }
                }
            }
        }
    }

    /// Back on the main thread (immediately when already there, so tests stay synchronous).
    private func post(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}
