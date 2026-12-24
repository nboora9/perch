import AppKit
import Darwin
import IOKit.ps
import IOKit.pwr_mgt

/// The sampler's two reuse caches, with the clock and the readers passed in so tests need no real `ps`.
struct VitalsProcessCaches {
    typealias SystemProcess = (pid: pid_t, name: String, cpu: Double, memory: Double)
    private var list: [SystemProcess] = []
    private var listAt = Date.distantPast
    private(set) var paths: [pid_t: (start: UInt64, path: String)] = [:]

    mutating func systemList(now: Date, maxAge: TimeInterval, read: () -> [SystemProcess]) -> [SystemProcess] {
        if now.timeIntervalSince(listAt) > maxAge {
            list = read()
            listAt = now
        }
        return list
    }

    mutating func path(pid: pid_t, start: UInt64, read: (pid_t) -> String) -> String {
        if let known = paths[pid], known.start == start { return known.path }
        let p = read(pid)
        paths[pid] = (start, p)
        return p
    }

    mutating func dropEnded(seen: Set<pid_t>) {
        for p in paths.keys where !seen.contains(p) { paths[p] = nil }
    }
}

/// Samples every process, groups helpers under their app, keeps a day of history,
/// learns each app's usual size, and runs the detectors (`VitalsEngine`).
///
/// Cost rules (P1-25, Perch rests at ≤ 0.5% CPU):
/// - every 5 s only while the Vitals page is on screen (`attach`);
/// - otherwise every 30 s–2 min, per Settings › Vitals, slower on battery;
/// - power source, sleep and wake arrive as notifications, never by polling;
/// - the costlier extras (system processes via `ps`, the window list) only while the page is open.
final class VitalsMonitor: ObservableObject {
    static let shared = VitalsMonitor()

    @Published private(set) var apps: [VitalsApp] = []
    @Published private(set) var context = PowerContext()
    @Published private(set) var swapUsed: Double = 0
    @Published private(set) var diskFree: Double = 0
    @Published private(set) var findings: [VitalsFinding] = []
    /// Apps holding the Mac awake right now: name → seconds held.
    @Published private(set) var sleepBlockers: [(name: String, seconds: TimeInterval)] = []
    @Published private(set) var lastSample: Date?
    /// Asks the Vitals page to show a lens or an app (diagnostics, and future alert taps).
    @Published var requestedLens: VitalsLens?
    @Published var requestedApp: String?

    /// A finding worth saying on the island (the controller decides whether now is a good time).
    var onFinding: ((VitalsFinding) -> Void)?
    /// The Mac woke from a long sleep that cost battery (morning report).
    var onOvernight: ((_ lostPercent: Int, _ hours: Double, _ report: SleepReport?) -> Void)?
    /// Memory is running out, or the Mac is hot: said once per episode.
    var onAlert: ((VitalsAlert) -> Void)?
    private var memoryWarned = false
    private var heatWarned = false
    /// The battery passed the Low Power Mode threshold (Settings › Vitals) with Low Power Mode off.
    var onLowPower: ((_ percent: Int, _ biggestDrain: String?) -> Void)?
    private var suggestedLowPower = false

    private let prefs = Preferences.shared
    private let queue = DispatchQueue(label: "perch.vitals", qos: .utility)
    private var timer: Timer?
    private var viewers = 0
    private var running = false

    // Sampler state (touched only on `queue`).
    private var lastCPU: [pid_t: (time: UInt64, wakeups: UInt64, at: TimeInterval)] = [:]
    /// macOS's own processes, from `ps`. Launching `ps` on every 5-second sample was most of
    /// what the open Vitals page cost, so the list is refreshed every 15 seconds; apps you run
    /// are still read on every sample. Touched only on `queue`.
    static let systemListMaxAge: TimeInterval = 14
    /// The system-process list and each process's path (keyed by pid, checked against its start
    /// time: a reused pid is a new process). A path never changes, and looking up hundreds every
    /// sample added up.
    private var caches = VitalsProcessCaches()
    /// Bundle ids of apps that aren't running as apps (helpers, system services): read from
    /// disk once each.
    private var bundleIDs: [String: String?] = [:]
    private var history: [String: [VitalsPoint]] = [:]
    private var lastSeen: [String: Date] = [:]
    private var sleepSince: [String: Date] = [:]
    private var timebase: Double = {
        var tb = mach_timebase_info(); mach_timebase_info(&tb)
        return Double(tb.numer) / Double(tb.denom)
    }()

    // Main-thread state.
    private var lastSaid: [String: Date] = [:]
    private var baselines = VitalsBaselines.load()
    private var sleepStarted: (at: Date, percent: Int, onBattery: Bool, darkWakes: Int?)?

    // MARK: lifecycle

    func start() {
        guard !running else { return }
        running = true
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        // Heat arrives as an event too: check at once instead of waiting for the next sample.
        NotificationCenter.default.addObserver(self, selector: #selector(thermalChanged),
                                               name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        reschedule()
        sampleSoon()
    }

    /// A Vitals view is on screen: sample every 5 s while it is.
    func attach() {
        viewers += 1
        if viewers == 1 { reschedule(); sampleSoon() }
    }

    func detach() {
        viewers = max(viewers - 1, 0)
        if viewers == 0 { reschedule() }
    }

    /// The power source changed (from PowerService): switch profiles at once.
    func powerChanged() {
        reschedule()
        sampleSoon()
    }

    var interval: TimeInterval {
        if viewers > 0 { return 5 }
        // Switched off in Settings › Features: a slow check keeps battery estimates alive, nothing more.
        if !prefs.isOn(.vitals) { return 300 }
        return (context.onBattery ? prefs.vitalsSamplingBattery : prefs.vitalsSamplingPower).interval
    }

    func reschedule() {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sampleSoon() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Samples off the main thread, then publishes and runs the detectors.
    func sampleSoon(completion: (() -> Void)? = nil) {
        let detailed = viewers > 0
        let rules = prefs.vitalsRules
        let historyDays = prefs.vitalsHistoryDays
        let gap = interval * 2.5 + 10
        queue.async { [weak self] in
            guard let self else { return }
            let ctx = Self.readContext()
            let (apps, blockers) = self.sample(detailed: detailed, context: ctx)
            let swap = Self.swapUsed()
            let disk = Self.diskFree()
            DispatchQueue.main.async {
                self.context = ctx
                self.apps = apps
                self.sleepBlockers = blockers
                self.swapUsed = swap
                self.diskFree = disk
                self.lastSample = Date()
                self.learn(apps, keepDays: historyDays)
                self.detect(rules: rules, gap: gap)
                self.checkLowPower()
                self.checkMemoryAndHeat()
                completion?()
            }
        }
    }

    // MARK: detection

    private func detect(rules: VitalsRules, gap: TimeInterval) {
        let now = Date()
        let all_history = queue.sync { history }
        let subjects: [VitalsEngine.Subject] = apps.map { app in
            VitalsEngine.Subject(app: app, history: all_history[app.id] ?? [],
                                 dailyMedians: baselines.dailyMedians(for: app.id, today: now),
                                 sleepHeld: sleepBlockers.first { $0.name == app.name }?.seconds)
        }
        let all = VitalsEngine.evaluate(subjects, context: context, rules: rules, now: now, maxGap: gap)
        findings = all
        for f in VitalsEngine.due(all, lastSaid: lastSaid, repeatWait: rules.repeatWait, now: now) {
            lastSaid[f.id] = now
            onFinding?(f)
        }
    }

    private func checkLowPower() {
        let threshold = prefs.vitalsLowPowerBelow
        guard context.onBattery else { suggestedLowPower = false; return }
        guard threshold > 0, !context.lowPowerMode, context.percent <= threshold, !suggestedLowPower else { return }
        // At 20% and 10% the low-battery moment already suggests it; don't say it twice.
        if threshold <= 20, prefs.vitalsMomentLowBattery, prefs.batteryAlerts { suggestedLowPower = true; return }
        suggestedLowPower = true
        onLowPower?(context.percent, batterySummary(top: 1)?.names.first)
    }

    /// Each warning is said once, then not again until the condition has cleared.
    private func checkMemoryAndHeat() {
        let mine = Bundle.main.bundlePath
        let others = apps.filter { $0.id != mine }
        if let alert = VitalsEngine.memoryWarning(pressure: context.pressure, diskFree: diskFree, apps: others) {
            if !memoryWarned, prefs.vitalsWarnMemory { onAlert?(alert) }
            memoryWarned = true
        } else if context.pressure == 0 {
            memoryWarned = false
        }
        if let alert = VitalsEngine.heatWarning(thermal: context.thermal, apps: others) {
            if !heatWarned, prefs.vitalsWarnHeat { onAlert?(alert) }
            heatWarned = true
        } else if context.thermal == .nominal || context.thermal == .fair {
            heatWarned = false
        }
    }

    @objc private func thermalChanged() {
        DispatchQueue.main.async { self.sampleSoon() }
    }

    /// Daily medians for "unusual for that app". Saved now and then, never more than a day's worth per app per day.
    private func learn(_ apps: [VitalsApp], keepDays: Int) {
        baselines.record(apps.filter { !$0.isSystem && $0.memory > 50_000_000 }, at: Date(), keepDays: keepDays)
    }

    func clearHistory() {
        queue.async { self.history = [:]; self.lastSeen = [:] }
        baselines = VitalsBaselines()
        baselines.save(force: true)
        lastSaid = [:]
    }

    /// A day of readings for one app (for its detail view).
    func history(for appID: String) -> [VitalsPoint] { queue.sync { history[appID] ?? [] } }

    func usualMemory(for appID: String) -> Double? {
        VitalsEngine.median(baselines.dailyMedians(for: appID, today: Date()))
    }

    // MARK: sampling (on `queue`)

    private func sample(detailed: Bool, context: PowerContext) -> ([VitalsApp], [(name: String, seconds: TimeInterval)]) {
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let me = getuid()
        let running = Dictionary(NSWorkspace.shared.runningApplications.compactMap { a -> (String, NSRunningApplication)? in
            guard let path = a.bundleURL?.path else { return nil }
            return (path, a)
        }, uniquingKeysWith: { a, _ in a })
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var groups: [String: VitalsApp] = [:]
        var helperMap: [String: [String: VitalsApp.Helper]] = [:]
        var seenPIDs = Set<pid_t>()

        for pid in Self.allPIDs() {
            var ri = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard ok == 0 else { continue }   // other users' and root processes: see `systemProcesses`
            seenPIDs.insert(pid)
            let path = caches.path(pid: pid, start: ri.ri_proc_start_abstime, read: Self.path(of:))
            guard !path.isEmpty else { continue }
            let cpuTime = ri.ri_user_time + ri.ri_system_time
            let wake = ri.ri_pkg_idle_wkups + ri.ri_interrupt_wkups
            var cores = 0.0, wakeups = 0.0
            if let last = lastCPU[pid], uptime > last.at {
                let dt = uptime - last.at
                cores = Double(cpuTime &- last.time) * timebase / 1e9 / dt
                wakeups = Double(wake &- last.wakeups) / dt
                if cores < 0 || cores > 64 { cores = 0 }
                if wakeups < 0 || wakeups > 1e6 { wakeups = 0 }
            }
            lastCPU[pid] = (cpuTime, wake, uptime)
            let memory = Double(ri.ri_phys_footprint)
            let exe = (path as NSString).lastPathComponent

            let key: String
            var app: VitalsApp
            if let bundle = VitalsEngine.appBundlePath(forExecutable: path) {
                key = bundle
                let ns = running[bundle]
                app = groups[key] ?? VitalsApp(id: key, name: ns?.localizedName ?? ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension,
                                               bundleID: ns?.bundleIdentifier ?? bundleID(of: bundle))
                if let ns, ns.processIdentifier == pid { app.mainPID = pid }
                app.isSystem = bundle.hasPrefix("/System/") && ns == nil
                if !(ns?.processIdentifier == pid) {
                    let label = VitalsEngine.helperLabel(exe, appName: app.name)
                    var h = helperMap[key, default: [:]][label] ?? .init(name: label, count: 0, memory: 0)
                    h.count += 1; h.memory += memory
                    helperMap[key, default: [:]][label] = h
                }
            } else {
                key = exe
                app = groups[key] ?? VitalsApp(id: key, name: exe)
                app.isSystem = path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.hasPrefix("/Library/Apple/")
            }
            app.pids.append(pid)
            app.memory += memory
            app.cpu += cores
            app.wakeups += wakeups
            if let main = app.mainPID, main == frontPID { app.isFrontmost = true }
            groups[key] = app
        }
        for p in lastCPU.keys where !seenPIDs.contains(p) { lastCPU[p] = nil }
        caches.dropEnded(seen: seenPIDs)

        // macOS's own processes (root-owned): `ps` can read them. Only while the page is open.
        if detailed {
            let systemList = caches.systemList(now: Date(), maxAge: Self.systemListMaxAge, read: Self.systemProcesses)
            for sys in systemList where !seenPIDs.contains(sys.pid) && (sys.cpu >= 0.02 || sys.memory > 200_000_000) {
                var app = groups[sys.name] ?? VitalsApp(id: sys.name, name: sys.name)
                app.isSystem = true
                app.pids.append(sys.pid)
                app.cpu += sys.cpu
                app.memory += sys.memory
                groups[sys.name] = app
            }
        }

        // Regular apps with no window at all: on any Space or display, minimised included
        // (only while the page is open: the window list isn't free).
        var withWindows = Set<pid_t>()
        if detailed, let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
                let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
                guard (b["Width"] ?? 0) >= 80, (b["Height"] ?? 0) >= 60 else { continue }   // not a tooltip or a 1-pt helper
                if let p = w[kCGWindowOwnerPID as String] as? Int { withWindows.insert(pid_t(p)) }
            }
        }
        for (key, var app) in groups {
            app.helpers = (helperMap[key] ?? [:]).values.sorted { $0.memory > $1.memory }
            if detailed, let main = app.mainPID, let ns = NSRunningApplication(processIdentifier: main),
               ns.activationPolicy == .regular, !withWindows.contains(main), !app.isFrontmost {
                app.windowless = true
            }
            groups[key] = app
        }

        // History: one point per app per sample, a day long; forget apps gone for an hour.
        for app in groups.values where app.memory > 30_000_000 || app.cpu > 0.02 || history[app.id] != nil {
            var h = history[app.id] ?? []
            h.append(VitalsPoint(t: now, memory: app.memory, cpu: app.cpu, watts: app.estimatedWatts))
            if let first = h.first, now.timeIntervalSince(first.t) > 86_400 { h.removeAll { now.timeIntervalSince($0.t) > 86_400 } }
            // Page-open bursts at 5 s would bloat a day of history: keep one point per 30 s.
            if h.count >= 2, h[h.count - 1].t.timeIntervalSince(h[h.count - 2].t) < 30 { h.remove(at: h.count - 2) }
            history[app.id] = h
            lastSeen[app.id] = now
        }
        for (id, seen) in lastSeen where now.timeIntervalSince(seen) > 3600 { history[id] = nil; lastSeen[id] = nil }

        // Sleep blockers.
        let blockers = sleepAssertions(apps: Array(groups.values), now: now)
        return (Array(groups.values).filter { $0.memory > 5_000_000 || $0.cpu > 0.005 }, blockers)
    }

    /// Apps holding the Mac awake, with how long they've held it.
    private func sleepAssertions(apps: [VitalsApp], now: Date) -> [(name: String, seconds: TimeInterval)] {
        var holders: [String: String] = [:]   // key → display name
        var dict: Unmanaged<CFDictionary>?
        if IOPMCopyAssertionsByProcess(&dict) == kIOReturnSuccess, let d = dict?.takeRetainedValue() as? [NSNumber: [[String: Any]]] {
            for (pid, list) in d {
                let exe = (Self.path(of: pid.int32Value) as NSString).lastPathComponent
                for a in list {
                    guard let type = a["AssertType"] as? String, VitalsEngine.preventsSleep(type: type) else { continue }
                    let name = a["AssertName"] as? String ?? ""
                    if let bundleID = VitalsEngine.assertionOwnerBundleID(name: name) {
                        // RunningBoard's short "FinishTask" grants are apps tidying up; not worth naming.
                        guard !name.contains("FinishTask") else { continue }
                        let display = apps.first { $0.bundleID == bundleID }?.name
                            ?? NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName ?? bundleID
                        holders[bundleID] = display
                    } else if !VitalsEngine.isSystemAssertionHolder(exe), exe != "runningboardd" {
                        let display = apps.first { $0.pids.contains(pid.int32Value) }?.name ?? exe
                        holders[display] = display
                    }
                }
            }
        }
        for key in holders.keys where sleepSince[key] == nil { sleepSince[key] = now }
        for key in sleepSince.keys where holders[key] == nil { sleepSince[key] = nil }
        return holders.map { (name: $0.value, seconds: now.timeIntervalSince(sleepSince[$0.key] ?? now)) }
            .sorted { $0.seconds > $1.seconds }
    }

    #if DEBUG
    /// What one sample costs Perch itself, measured on this Mac: CPU time and energy for a run of
    /// background samples and of page-open samples, plus reading the power log once.
    func measureCost(samples n: Int = 20, done: @escaping (String) -> Void) {
        let ctx = context
        queue.async {
            func usage() -> (cpu: Double, energy: Double) {
                var ri = rusage_info_v4()
                _ = withUnsafeMutablePointer(to: &ri) {
                    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
                }
                return (Double(ri.ri_user_time + ri.ri_system_time) * self.timebase / 1e6, Double(ri.ri_billed_energy) / 1e6)
            }
            func run(_ label: String, _ body: () -> Void) -> (ms: Double, mJ: Double) {
                let a = usage(); body(); let b = usage()
                return ((b.cpu - a.cpu) / Double(n), (b.energy - a.energy) / Double(n))
            }
            let background = run("background") { for _ in 0..<n { _ = Self.readContext(); _ = self.sample(detailed: false, context: ctx); _ = Self.swapUsed(); _ = Self.diskFree() } }
            let detailed = run("detailed") { for _ in 0..<n { _ = Self.readContext(); _ = self.sample(detailed: true, context: ctx); _ = Self.swapUsed(); _ = Self.diskFree() } }
            let a = usage(); _ = Self.powerLog().map { VitalsEngine.sleepReport(log: $0, since: Date().addingTimeInterval(-36_000)) }; let b = usage()
            var out = "samples=\(n)\n"
            out += String(format: "background_ms_per_sample=%.2f mJ=%.1f\n", background.ms, background.mJ)
            out += String(format: "detailed_ms_per_sample=%.2f mJ=%.1f\n", detailed.ms, detailed.mJ)
            out += String(format: "powerlog_ms=%.0f (child process pmset not counted)\n", b.cpu - a.cpu)
            for (name, every) in [("lighter", 120.0), ("balanced", 60.0), ("detailed", 30.0)] {
                out += String(format: "cpu_percent_%@=%.4f\n", name, background.ms / (every * 1000) * 100)
            }
            out += String(format: "cpu_percent_page_open_5s=%.3f\n", detailed.ms / 5000 * 100)
            DispatchQueue.main.async { done(out) }
        }
    }
    #endif

    // MARK: actions

    enum QuitResult { case quit, refused, notRunning }

    /// A normal quit: the app gets to ask about unsaved work.
    @discardableResult
    func quit(_ app: VitalsApp, force: Bool = false) -> QuitResult {
        guard !app.isSystem, let pid = app.mainPID, let ns = NSRunningApplication(processIdentifier: pid) else { return .notRunning }
        let ok = force ? ns.forceTerminate() : ns.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.sampleSoon() }
        return ok ? .quit : .refused
    }

    /// Quit, then open it again once it has gone (clears a leak, keeps you working).
    func restart(_ app: VitalsApp, done: ((Bool) -> Void)? = nil) {
        guard !app.isSystem, let pid = app.mainPID, let ns = NSRunningApplication(processIdentifier: pid),
              let url = ns.bundleURL else { done?(false); return }
        guard ns.terminate() else { done?(false); return }
        var tries = 0
        func check() {
            tries += 1
            if ns.isTerminated {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    DispatchQueue.main.async { done?(error == nil) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.sampleSoon() }
            } else if tries < 40 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
            } else {
                done?(false)   // it asked about unsaved work, or refused: leave it with the user
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
    }

    // MARK: summaries for moments

    /// The apps costing the most battery, and the minutes you'd get back by quitting them.
    func batterySummary(top n: Int = 3) -> (names: [String], minutes: Double)? {
        let costly = VitalsEngine.ranked(apps.filter { !$0.isSystem && $0.mainPID != nil }, by: .energy)
            .prefix(n).filter { $0.estimatedWatts >= 0.3 }
        guard !costly.isEmpty else { return nil }
        let watts = costly.map(\.estimatedWatts).reduce(0, +)
        let minutes = VitalsEngine.minutesGained(appWatts: watts, context: context) ?? 0
        return (costly.map(\.name), minutes)
    }

    // MARK: sleep and wake

    @objc private func willSleep() {
        let s = Self.readContext()
        sleepStarted = (Date(), s.percent, s.onBattery, Self.darkWakeCount())
    }

    @objc private func didWake() {
        guard let start = sleepStarted else { return }
        sleepStarted = nil
        let hours = Date().timeIntervalSince(start.at) / 3600
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            let now = Self.readContext()
            let lost = start.percent - now.percent
            self.sampleSoon()
            guard start.onBattery, hours >= 3, lost >= 3 else { return }
            // Why it woke: read the power log once, only for a night worth reporting (it's ~2 s of CPU).
            self.queue.async {
                var report = Self.powerLog().map { VitalsEngine.sleepReport(log: $0, since: start.at) }
                if report == nil || report?.wakes == 0,
                   let count = Self.darkWakeCount().flatMap({ w in start.darkWakes.map { w - $0 } }), count > 0 {
                    report = SleepReport(wakes: count)
                }
                DispatchQueue.main.async { self.onOvernight?(lost, hours, report) }
            }
        }
    }

    // MARK: readers

    static func readContext() -> PowerContext {
        var c = PowerContext()
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for item in list {
                guard let d = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
                      d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                c.hasBattery = true
                let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, max = d[kIOPSMaxCapacityKey] as? Int ?? 100
                c.percent = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
                c.onBattery = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue
                if let m = d[kIOPSTimeToEmptyKey] as? Int, m > 0 { c.minutesLeft = m }
            }
        }
        if c.onBattery { c.systemWatts = batteryWatts() }
        c.thermal = ProcessInfo.processInfo.thermalState
        c.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        var level: Int32 = 0
        var len = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0) == 0 {
            c.pressure = level >= 4 ? 2 : level >= 2 ? 1 : 0
        }
        return c
    }

    /// The Mac's draw while discharging (amps × volts from the battery gauge).
    private static func batteryWatts() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func prop(_ k: String) -> Int? { IORegistryEntryCreateCFProperty(service, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int }
        guard let amps = prop("InstantAmperage") ?? prop("Amperage"), let volts = prop("Voltage") else { return nil }
        let w = -Double(Int16(truncatingIfNeeded: amps)) * Double(volts) / 1_000_000
        return w > 0 ? w : nil
    }

    private func bundleID(of bundle: String) -> String? {
        if let known = bundleIDs[bundle] { return known }
        let id = Bundle(path: bundle)?.bundleIdentifier
        bundleIDs[bundle] = id
        return id
    }

    private static func swapUsed() -> Double {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? Double(usage.xsu_used) : 0
    }

    private static func diskFree() -> Double { DiskSpace.read().free }

    static func allPIDs() -> [pid_t] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var buf = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = proc_listallpids(&buf, Int32(buf.count * MemoryLayout<pid_t>.size))
        return buf.prefix(Int(max(got, 0))).filter { $0 > 0 }
    }

    static func path(of pid: pid_t) -> String {
        var b = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &b, UInt32(b.count)) > 0 ? String(cString: b) : ""
    }

    /// Root and other users' processes, through `ps` (setuid, so it can read them; we can't).
    private static func systemProcesses() -> [(pid: pid_t, name: String, cpu: Double, memory: Double)] {
        let out = run("/bin/ps", ["-axo", "pid=,%cpu=,rss=,comm="]) ?? ""
        var result: [(pid_t, String, Double, Double)] = []
        for line in out.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = pid_t(f[0]),
                  let cpu = Double(f[1]), let rss = Double(f[2]) else { continue }
            let name = pid == 0 ? "kernel_task" : (String(f[3]) as NSString).lastPathComponent
            result.append((pid, name, cpu / 100, rss * 1024))
        }
        return result.map { (pid: $0.0, name: $0.1, cpu: $0.2, memory: $0.3) }
    }

    /// Dark wakes so far (`pmset -g stats`), to count how often the Mac woke while asleep.
    static func darkWakeCount() -> Int? {
        guard let out = run("/usr/bin/pmset", ["-g", "stats"]) else { return nil }
        for line in out.split(separator: "\n") where line.hasPrefix("Dark Wake Count:") {
            return Int(line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "")
        }
        return nil
    }

    /// macOS's power log: every sleep, wake and why. Read only for a morning report.
    static func powerLog() -> String? { run("/usr/bin/pmset", ["-g", "log"]) }

    private static func run(_ tool: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        try? pipe.fileHandleForReading.close()
        return String(data: data, encoding: .utf8)
    }
}

/// Each app's daily median memory, kept on this Mac only (Application Support), for
/// "unusual for that app". A few numbers per app per day; older days are dropped.
struct VitalsBaselines: Codable {
    /// app id → day (yyyy-MM-dd) → today's readings (MB, capped) or a finished median.
    var days: [String: [String: [Double]]] = [:]
    private var savedAt: Date?

    enum CodingKeys: String, CodingKey { case days }

    static var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Perch", isDirectory: true).appendingPathComponent("vitals-baselines.json")
    }

    static func load() -> VitalsBaselines {
        guard let url, let data = try? Data(contentsOf: url),
              let b = try? JSONDecoder().decode(VitalsBaselines.self, from: data) else { return VitalsBaselines() }
        return b
    }

    static func dayKey(_ date: Date) -> String { UsageStore.dayKey(date) }

    mutating func record(_ apps: [VitalsApp], at now: Date, keepDays: Int) {
        let today = Self.dayKey(now)
        for app in apps {
            var list = days[app.id, default: [:]][today] ?? []
            if list.count < 96 { list.append((app.memory / 1_000_000).rounded()) }   // ≤ 96 readings a day
            days[app.id, default: [:]][today] = list
        }
        let cutoff = Self.dayKey(now.addingTimeInterval(-Double(max(keepDays, 1)) * 86_400))
        for (id, perDay) in days {
            let kept = perDay.filter { $0.key >= cutoff }
            days[id] = kept.isEmpty ? nil : kept
        }
        save()
    }

    /// Median memory (bytes) for each past day, oldest first; today isn't over, so it's left out.
    func dailyMedians(for id: String, today now: Date) -> [Double] {
        let today = Self.dayKey(now)
        return (days[id] ?? [:]).filter { $0.key != today }.sorted { $0.key < $1.key }
            .compactMap { VitalsEngine.median($0.value).map { $0 * 1_000_000 } }
    }

    mutating func save(force: Bool = false) {
        if !force, let savedAt, Date().timeIntervalSince(savedAt) < 900 { return }
        savedAt = Date()
        guard let url = Self.url else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: url, options: .atomic) }
    }
}
