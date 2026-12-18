import Foundation

// Vitals: which app is eating memory, battery or CPU, for how long, and what closes with it.
// This file is pure logic (no sampling, no UI) so every rule can be unit-tested.

// MARK: - What Vitals measures

/// One app (or one macOS process), with its helpers rolled up into it.
struct VitalsApp: Identifiable, Equatable {
    /// The outermost .app bundle path, or the executable name for a bare process.
    let id: String
    var name: String
    var bundleID: String?
    /// The pid of the app itself (the one to quit); nil for macOS processes.
    var mainPID: pid_t?
    var pids: [pid_t] = []
    var helpers: [Helper] = []
    /// Bytes: physical footprint, the figure Activity Monitor shows as Memory.
    var memory: Double = 0
    /// Cores busy: 1.0 = one core flat out (Activity Monitor's 100%).
    var cpu: Double = 0
    /// Package idle wakeups per second (keep the chip from resting).
    var wakeups: Double = 0
    /// Owned by macOS: explained, never quit.
    var isSystem = false
    /// A regular app with no windows on screen (chat apps that only look closed).
    var windowless = false
    /// The app you're using right now.
    var isFrontmost = false

    struct Helper: Equatable, Hashable {
        let name: String
        var count: Int
        var memory: Double
    }

    /// Estimated watts, from CPU time and wakeups. Apple doesn't publish per-process
    /// power to apps, so this is a model: ~2 W for a core flat out, and a little per wakeup.
    var estimatedWatts: Double { cpu * VitalsEngine.wattsPerCore + wakeups * VitalsEngine.wattsPerWakeup }
}

/// The state of the Mac around the numbers: it decides what counts as a problem.
struct PowerContext: Equatable {
    var onBattery = false
    var hasBattery = false
    var percent = 100
    /// Minutes left on battery (macOS's estimate), when known.
    var minutesLeft: Int?
    /// Whole-Mac draw in watts while discharging, when known.
    var systemWatts: Double?
    var thermal: ProcessInfo.ThermalState = .nominal
    var lowPowerMode = false
    /// 0 normal, 1 elevated, 2 critical.
    var pressure = 0
    var physicalMemory: Double = Double(ProcessInfo.processInfo.physicalMemory)
}

// MARK: - Settings vocabulary

enum VitalsSensitivity: String, CaseIterable, Codable, Identifiable {
    case off, calm, normal, eager
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// The five detectors. Each has its own default, chosen for an ordinary day of
/// browsing, chat, video calls, music and the odd big app; see `defaultSensitivity`.
enum VitalsDetector: String, CaseIterable, Codable, Identifiable {
    case sustained, leak, baseline, sleepBlocker, maintenance
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sustained: return "Sustained hog"
        case .leak: return "Memory leak"
        case .baseline: return "Unusual for that app"
        case .sleepBlocker: return "Sleep blockers"
        case .maintenance: return "Stuck macOS jobs"
        }
    }

    var explanation: String {
        switch self {
        case .sustained: return "An app stays heavy for a long stretch, not a short spike."
        case .leak: return "An app's memory only ever climbs."
        case .baseline: return "An app is far above its own usual size. Learns over a few days."
        case .sleepBlocker: return "On battery, an app you're not using keeps the Mac from sleeping."
        case .maintenance: return "A macOS background job (Photos, Spotlight…) runs on battery, or for hours."
        }
    }

    /// Defaults for a typical person. Most days hold big-but-normal moments (a browser
    /// at 3 GB, a 40-minute video call, Photos analysing after an import), so a detector
    /// is only as eager as its signal is reliable:
    /// - Sustained hog, Normal: the core use; long windows ignore everyday spikes.
    /// - Memory leak, Normal: a steady climb is rarely innocent, but it needs 45 minutes of proof.
    /// - Unusual for that app, Calm: new habits (a big project, many tabs) look "unusual" at first.
    /// - Sleep blockers, Normal: real drain in a bag, but calls and downloads hold the Mac awake on purpose.
    /// - Stuck macOS jobs, Calm: these jobs are usually right to run; only flag them when clearly stuck.
    var defaultSensitivity: VitalsSensitivity {
        switch self {
        case .sustained, .leak, .sleepBlocker: return .normal
        case .baseline, .maintenance: return .calm
        }
    }
}

enum VitalsLens: String, CaseIterable, Codable, Identifiable {
    case energy, memory, cpu
    var id: String { rawValue }
    var title: String { self == .cpu ? "CPU" : rawValue.capitalized }
}

enum VitalsOpensOn: String, CaseIterable, Codable, Identifiable {
    /// Last used: the tab you left it on, kept across closing the island and relaunching.
    case lastUsed, automatic, energy, memory, cpu
    var id: String { rawValue }
    var title: String {
        switch self { case .lastUsed: return "Last used"; case .cpu: return "CPU"; default: return rawValue.capitalized }
    }
    func lens(onBattery: Bool, last: VitalsLens? = nil) -> VitalsLens {
        switch self {
        case .lastUsed: return last ?? (onBattery ? .energy : .memory)
        case .automatic: return onBattery ? .energy : .memory
        case .energy: return .energy
        case .memory: return .memory
        case .cpu: return .cpu
        }
    }
}

/// How often Vitals looks while you're not on its page. Lighter costs less and notices later.
enum VitalsSampling: String, CaseIterable, Codable, Identifiable {
    case lighter, balanced, detailed
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var interval: TimeInterval {
        switch self {
        case .lighter: return 120
        case .balanced: return 60
        case .detailed: return 30
        }
    }
}

/// A rule for one app, set in Settings › Vitals › Apps.
enum VitalsAppRule: String, CaseIterable, Codable, Identifiable {
    case expectedHeavy, watchClosely, allowAwake
    var id: String { rawValue }
    var title: String {
        switch self {
        case .expectedHeavy: return "Expected to be heavy: don't alert"
        case .watchClosely: return "Watch closely: alert sooner"
        case .allowAwake: return "May keep the Mac awake"
        }
    }
}

// MARK: - Thresholds

/// Every number a detector compares against, for one sensitivity. Calm needs more proof
/// (bigger and longer), Eager less.
struct VitalsThresholds: Equatable {
    // Sustained hog
    var cpuCores: Double            // cores busy, on power
    var cpuMinutesPower: Double
    var batteryMinutes: Double      // how long an app must cost over your limit on battery
    var memoryShare: Double         // of physical memory, on power…
    var memoryPressure: Int         // …only once memory pressure reaches this (0 normal, 1 elevated, 2 critical)
    var memoryMinutes: Double
    // Leak
    var leakMBPerHour: Double
    var leakMinutes: Double
    var leakMinMB: Double
    var leakFit: Double             // R² of the climb: 1 = a perfectly straight line
    // Off its baseline
    var baselineFactor: Double
    var baselineMinMB: Double
    var baselineDays: Int
    // Sleep blockers (on battery)
    var sleepMinutes: Double
    // Stuck macOS jobs
    var maintenanceCores: Double
    var maintenanceMinutesBattery: Double
    var maintenanceHoursPower: Double

    static func `for`(_ s: VitalsSensitivity) -> VitalsThresholds {
        switch s {
        case .calm:
            return VitalsThresholds(cpuCores: 1.0, cpuMinutesPower: 40, batteryMinutes: 20, memoryShare: 0.35, memoryPressure: 2, memoryMinutes: 20,
                                    leakMBPerHour: 500, leakMinutes: 90, leakMinMB: 1500, leakFit: 0.9,
                                    baselineFactor: 5, baselineMinMB: 2500, baselineDays: 4,
                                    sleepMinutes: 45,
                                    maintenanceCores: 0.5, maintenanceMinutesBattery: 60, maintenanceHoursPower: 24)
        case .normal, .off:
            return VitalsThresholds(cpuCores: 0.8, cpuMinutesPower: 20, batteryMinutes: 10, memoryShare: 0.25, memoryPressure: 1, memoryMinutes: 15,
                                    leakMBPerHour: 250, leakMinutes: 45, leakMinMB: 800, leakFit: 0.85,
                                    baselineFactor: 3.5, baselineMinMB: 1500, baselineDays: 3,
                                    sleepMinutes: 20,
                                    maintenanceCores: 0.4, maintenanceMinutesBattery: 30, maintenanceHoursPower: 12)
        case .eager:
            return VitalsThresholds(cpuCores: 0.5, cpuMinutesPower: 10, batteryMinutes: 5, memoryShare: 0.15, memoryPressure: 0, memoryMinutes: 10,
                                    leakMBPerHour: 120, leakMinutes: 30, leakMinMB: 400, leakFit: 0.75,
                                    baselineFactor: 2.5, baselineMinMB: 800, baselineDays: 2,
                                    sleepMinutes: 5,
                                    maintenanceCores: 0.25, maintenanceMinutesBattery: 15, maintenanceHoursPower: 4)
        }
    }
}

/// The settings the engine needs, copied out of Preferences so tests can build them.
struct VitalsRules: Equatable {
    var sensitivity: [VitalsDetector: VitalsSensitivity] = Dictionary(uniqueKeysWithValues: VitalsDetector.allCases.map { ($0, $0.defaultSensitivity) })
    /// On battery: alert when one app costs more than this many minutes of battery per hour.
    var batteryCostLimit: Double = 15
    /// On power: alert when one app uses more than this many bytes. Nil: automatic (share of memory + pressure).
    var memoryLimit: Double? = nil
    var warnSleepBlockers = true
    var appRules: [String: VitalsAppRule] = [:]   // keyed by bundle ID, else app name
    var repeatWait: TimeInterval = 3600

    func sensitivity(_ d: VitalsDetector) -> VitalsSensitivity { sensitivity[d] ?? d.defaultSensitivity }
    func rule(for app: VitalsApp) -> VitalsAppRule? { appRules[app.bundleID ?? app.name] ?? appRules[app.name] }
}

// MARK: - History

/// One reading of one app.
struct VitalsPoint: Equatable, Codable {
    let t: Date
    let memory: Double   // bytes
    let cpu: Double      // cores
    let watts: Double    // estimated
}

/// A finding a detector made: what to say, about whom.
struct VitalsFinding: Equatable, Identifiable {
    var id: String { detector.rawValue + ":" + appID }
    let detector: VitalsDetector
    let appID: String
    let appName: String
    let title: String
    let detail: String
    let symbol: String
}

/// A one-off warning about the whole Mac (memory, heat), naming the app behind it when there is one.
struct VitalsAlert: Equatable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let appID: String?
}

/// What happened while the Mac slept.
struct SleepReport: Equatable {
    struct Reason: Equatable { let name: String; let count: Int }
    var wakes = 0
    var awakeSeconds: Double = 0
    var reasons: [Reason] = []
}

/// macOS processes Vitals can name and explain. The rest stay as their process name.
struct SystemProcessInfo: Equatable {
    let name: String
    let owner: String
    let whatItIs: String
    let whyHigh: String
    let tryThis: String
    /// Background work macOS normally saves for when you're plugged in.
    let maintenance: Bool
}

// MARK: - The engine

enum VitalsEngine {
    static let wattsPerCore = 2.0
    static let wattsPerWakeup = 0.0004

    // MARK: grouping

    /// The outermost `.app` in a path: helpers deep inside Chrome.app belong to Chrome.
    static func appBundlePath(forExecutable path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return path.hasSuffix(".app") ? path : nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// "Google Chrome Helper (Renderer)" → "Renderer helper"; keeps other names as they are.
    static func helperLabel(_ processName: String, appName: String) -> String {
        if let open = processName.lastIndex(of: "("), let close = processName.lastIndex(of: ")"), open < close {
            let kind = processName[processName.index(after: open)..<close]
            return "\(kind) helper"
        }
        if processName.localizedCaseInsensitiveContains("helper") && processName.hasPrefix(appName) { return "Helper" }
        return processName
    }

    // MARK: sleep blockers

    /// Which app a power assertion really belongs to. RunningBoard holds them on an app's
    /// behalf with names like `app<application.net.whatsapp.WhatsApp.38012966(501)>…for net.whatsapp.WhatsApp(FinishTask)`.
    /// Returns a bundle ID when the holder is RunningBoard, else nil (the holder pid is the app).
    static func assertionOwnerBundleID(name: String) -> String? {
        if let r = name.range(of: " for ", options: .backwards) {
            let rest = name[r.upperBound...]
            let id = rest.prefix { $0 != "(" && $0 != " " }
            if id.contains(".") { return String(id) }
        }
        if let r = name.range(of: "app<application.") {
            let rest = name[r.upperBound...]
            let id = rest.prefix { $0 != "(" && $0 != ">" }
            // Drop the trailing numeric instance parts: "net.whatsapp.WhatsApp.38012966.38012975".
            let parts = id.split(separator: ".").prefix { !$0.allSatisfy(\.isNumber) }
            if parts.count >= 2 { return parts.joined(separator: ".") }
        }
        return nil
    }

    /// Assertions that keep the Mac from sleeping (not the display ones macOS holds itself).
    static func preventsSleep(type: String) -> Bool {
        ["PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion"].contains(type)
    }

    /// Processes that hold assertions as part of normal macOS life.
    static func isSystemAssertionHolder(_ processName: String) -> Bool {
        ["powerd", "WindowServer", "coreaudiod", "bluetoothd", "sharingd", "kernel_task", "hidd"].contains(processName)
    }

    // MARK: battery cost

    /// Minutes of battery an app costs per hour it keeps running, from its share of the
    /// Mac's draw. Nil when the Mac isn't on battery or its draw is unknown.
    static func costPerHour(appWatts: Double, context: PowerContext) -> Double? {
        guard context.onBattery, let total = context.systemWatts, total > 0.5 else { return nil }
        return 60 * min(appWatts / total, 0.9)
    }

    /// Minutes of battery you'd get back by quitting the app now.
    static func minutesGained(appWatts: Double, context: PowerContext) -> Double? {
        guard context.onBattery, let total = context.systemWatts, total > 0.5, let left = context.minutesLeft, left > 0 else { return nil }
        let remaining = max(total - min(appWatts, total * 0.9), 0.1)
        return Double(left) * (total / remaining - 1)
    }

    // MARK: trends

    /// Least-squares slope (bytes per hour) and fit (R²) of memory over time.
    static func trend(_ points: [VitalsPoint]) -> (bytesPerHour: Double, fit: Double)? {
        guard points.count >= 4, let t0 = points.first?.t else { return nil }
        let xs = points.map { $0.t.timeIntervalSince(t0) / 3600 }
        let ys = points.map(\.memory)
        let n = Double(points.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for i in xs.indices {
            sxy += (xs[i] - mx) * (ys[i] - my)
            sxx += (xs[i] - mx) * (xs[i] - mx)
            syy += (ys[i] - my) * (ys[i] - my)
        }
        guard sxx > 0 else { return nil }
        let slope = sxy / sxx
        let fit = syy > 0 ? (sxy * sxy) / (sxx * syy) : 0
        return (slope, fit)
    }

    /// How long (seconds, up to now) the condition has held without a break, counting back.
    static func heldFor(_ points: [VitalsPoint], now: Date, maxGap: TimeInterval, _ condition: (VitalsPoint) -> Bool) -> TimeInterval {
        var start: Date?
        var next = now
        for p in points.reversed() {
            guard condition(p), next.timeIntervalSince(p.t) <= maxGap else { break }
            start = p.t
            next = p.t
        }
        return start.map { now.timeIntervalSince($0) } ?? 0
    }

    static func median(_ xs: [Double]) -> Double? {
        guard !xs.isEmpty else { return nil }
        let s = xs.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    // MARK: detectors

    /// Everything the detectors see for one app.
    struct Subject {
        var app: VitalsApp
        var history: [VitalsPoint]
        /// Median memory on each of the last few days (bytes), oldest first; today excluded.
        var dailyMedians: [Double] = []
        /// Seconds this app has held a sleep-preventing assertion, if it holds one now.
        var sleepHeld: TimeInterval? = nil
    }

    /// Runs every detector over every app. `maxGap` is the longest pause between samples
    /// that still counts as continuous (a missed sample mustn't reset a long stretch).
    static func evaluate(_ subjects: [Subject], context: PowerContext, rules: VitalsRules, now: Date, maxGap: TimeInterval) -> [VitalsFinding] {
        var out: [VitalsFinding] = []
        for s in subjects {
            let rule = rules.rule(for: s.app)
            for detector in VitalsDetector.allCases {
                let level = rules.sensitivity(detector)
                guard level != .off else { continue }
                if let f = check(detector, s, rule: rule, level: level, context: context, rules: rules, now: now, maxGap: maxGap) {
                    out.append(f)
                }
            }
        }
        return out
    }

    static func check(_ d: VitalsDetector, _ s: Subject, rule: VitalsAppRule?, level: VitalsSensitivity,
                      context: PowerContext, rules: VitalsRules, now: Date, maxGap: TimeInterval) -> VitalsFinding? {
        var th = VitalsThresholds.for(level)
        let app = s.app
        if rule == .watchClosely {   // a suspect: one notch more eager than the detector's setting
            let eager = VitalsThresholds.for(.eager)
            th.memoryShare = min(th.memoryShare, eager.memoryShare); th.memoryPressure = 0
            th.batteryMinutes = eager.batteryMinutes; th.leakMinutes = eager.leakMinutes; th.leakMBPerHour = eager.leakMBPerHour
        }
        func finding(_ title: String, _ detail: String, _ symbol: String) -> VitalsFinding {
            VitalsFinding(detector: d, appID: app.id, appName: app.name, title: title, detail: detail, symbol: symbol)
        }
        switch d {
        case .sustained:
            guard rule != .expectedHeavy, !app.isSystem else { return nil }
            if context.onBattery {
                let limit = rules.batteryCostLimit * (rule == .watchClosely ? 0.5 : 1)
                let held = heldFor(s.history, now: now, maxGap: maxGap) { p in
                    (costPerHour(appWatts: p.watts, context: context) ?? 0) >= limit
                }
                guard held >= th.batteryMinutes * 60, let cost = costPerHour(appWatts: app.estimatedWatts, context: context) else { return nil }
                return finding("\(app.name) is draining your battery", "~\(Int(cost.rounded())) min an hour · \(format(held))", "battery.25")
            }
            let cpuHeld = heldFor(s.history, now: now, maxGap: maxGap) { $0.cpu >= th.cpuCores }
            if cpuHeld >= th.cpuMinutesPower * 60 {
                return finding("\(app.name) is working hard", "\(Int((app.cpu * 100).rounded()))% CPU for \(format(cpuHeld))", "cpu")
            }
            let limit = rules.memoryLimit ?? (context.physicalMemory * th.memoryShare)
            let pressureOK = rules.memoryLimit != nil || rule == .watchClosely || context.pressure >= th.memoryPressure
            let memHeld = heldFor(s.history, now: now, maxGap: maxGap) { $0.memory >= limit }
            if pressureOK, memHeld >= th.memoryMinutes * 60 {
                return finding("\(app.name) is using \(bytes(app.memory))", "above \(bytes(limit)) for \(format(memHeld))", "memorychip")
            }
            return nil

        case .leak:
            guard rule != .expectedHeavy, !app.isSystem, app.memory >= th.leakMinMB * 1_000_000 else { return nil }
            let window = s.history.filter { now.timeIntervalSince($0.t) <= th.leakMinutes * 60 }
            guard let first = window.first, now.timeIntervalSince(first.t) >= th.leakMinutes * 60 * 0.9,
                  let tr = trend(window), tr.bytesPerHour >= th.leakMBPerHour * 1_000_000, tr.fit >= th.leakFit,
                  let last = window.last, last.memory - first.memory >= max(150_000_000, first.memory * 0.1) else { return nil }
            return finding("\(app.name) may be leaking memory", "+\(bytes(tr.bytesPerHour))/h · now \(bytes(app.memory))", "chart.line.uptrend.xyaxis")

        case .baseline:
            guard rule != .expectedHeavy, !app.isSystem, s.dailyMedians.count >= th.baselineDays,
                  let usual = median(s.dailyMedians), usual > 0,
                  app.memory >= th.baselineMinMB * 1_000_000, app.memory >= usual * th.baselineFactor else { return nil }
            // It has to stay up, not just touch the line once.
            let held = heldFor(s.history, now: now, maxGap: maxGap) { $0.memory >= usual * th.baselineFactor }
            guard held >= 10 * 60 else { return nil }
            let k = app.memory / usual
            return finding("\(app.name) is \(String(format: "%.1f", k))× its usual size", "\(bytes(app.memory)) · usually \(bytes(usual))", "gauge.with.dots.needle.67percent")

        case .sleepBlocker:
            guard rules.warnSleepBlockers, context.onBattery, rule != .allowAwake, !app.isFrontmost,
                  let held = s.sleepHeld, held >= th.sleepMinutes * 60 else { return nil }
            return finding("\(app.name) is keeping your Mac awake", "awake \(format(held)) on battery", "moon.zzz")

        case .maintenance:
            guard app.isSystem, let info = systemInfo(app.name), info.maintenance else { return nil }
            let held = heldFor(s.history, now: now, maxGap: maxGap) { $0.cpu >= th.maintenanceCores }
            let limit = context.onBattery ? th.maintenanceMinutesBattery * 60 : th.maintenanceHoursPower * 3600
            guard held >= limit else { return nil }
            let detail = context.onBattery ? "on battery · \(format(held))" : "running \(format(held))"
            return finding("\(info.owner.replacingOccurrences(of: "macOS · ", with: "")) work: \(app.name)", detail, "gearshape.2")
        }
    }

    // MARK: cooldown

    /// Findings that may be said now: each (detector, app) waits `repeatWait` after it was last said.
    static func due(_ findings: [VitalsFinding], lastSaid: [String: Date], repeatWait: TimeInterval, now: Date) -> [VitalsFinding] {
        findings.filter { f in lastSaid[f.id].map { now.timeIntervalSince($0) >= repeatWait } ?? true }
    }

    // MARK: ranking

    /// What each detector's alert says, with long-ish real values: used by the diagnostics
    /// preview and by the test that checks every detail fits beside the camera.
    static func sampleFinding(_ d: VitalsDetector, app: String) -> VitalsFinding {
        let (title, detail, symbol): (String, String, String) = {
            switch d {
            case .sustained: return ("\(app) is draining your battery", "~25 min an hour · \(format(5_400))", "battery.25")
            case .leak: return ("\(app) may be leaking memory", "+\(bytes(650_000_000))/h · now \(bytes(12_400_000_000))", "chart.line.uptrend.xyaxis")
            case .baseline: return ("\(app) is 4.6× its usual size", "\(bytes(11_800_000_000)) · usually \(bytes(2_600_000_000))", "gauge.with.dots.needle.67percent")
            case .sleepBlocker: return ("\(app) is keeping your Mac awake", "awake \(format(5_400)) on battery", "moon.zzz")
            case .maintenance: return ("Photos work: mediaanalysisd", "on battery · \(format(5_400))", "gearshape.2")
            }
        }()
        return VitalsFinding(detector: d, appID: "sample", appName: app, title: title, detail: detail, symbol: symbol)
    }

    static func ranked(_ apps: [VitalsApp], by lens: VitalsLens) -> [VitalsApp] {
        apps.sorted { a, b in
            switch lens {
            case .memory: return a.memory > b.memory
            case .cpu: return a.cpu > b.cpu
            case .energy: return a.estimatedWatts > b.estimatedWatts
            }
        }
    }

    // MARK: memory running out, heat, and the night

    /// Said before macOS's "Your system has run out of application memory": memory pressure is
    /// critical, or elevated with too little disk left for swap to grow into.
    static func memoryWarning(pressure: Int, diskFree: Double, apps: [VitalsApp]) -> VitalsAlert? {
        let lowDisk = diskFree > 0 && diskFree < lowDiskForSwap
        guard pressure >= 2 || (pressure >= 1 && lowDisk) else { return nil }
        let top = apps.filter { !$0.isSystem }.max { $0.memory < $1.memory }
        let detail: String
        if lowDisk {
            detail = "only \(bytes(diskFree)) of disk left"
        } else {
            detail = top.map { "\($0.name) uses \(bytes($0.memory))" } ?? "close what you don't need"
        }
        return VitalsAlert(id: "memory", title: "Memory is running out", detail: detail,
                           symbol: "memorychip", appID: top?.id)
    }

    /// Swap needs room on the startup disk; below this, macOS starts running out of memory.
    static let lowDiskForSwap = 10_000_000_000.0

    /// Said when macOS reports the Mac as hot, naming the app doing the work: the fans and the
    /// slowdown are the symptom, kernel_task is macOS cooling it, the app is the cause.
    static func heatWarning(thermal: ProcessInfo.ThermalState, apps: [VitalsApp]) -> VitalsAlert? {
        guard thermal == .serious || thermal == .critical else { return nil }
        let top = apps.filter { !$0.isSystem && $0.cpu >= 0.5 }.max { $0.cpu < $1.cpu }
        let detail = top.map { "\($0.name) · \(Int(($0.cpu * 100).rounded()))% CPU" } ?? "macOS is cooling it"
        return VitalsAlert(id: "heat", title: "Your Mac is hot", detail: detail,
                           symbol: "thermometer.high", appID: top?.id)
    }

    /// What woke the Mac while it slept, read from the power log (`pmset -g log`) after `since`.
    static func sleepReport(log: String, since: Date) -> SleepReport {
        var report = SleepReport()
        var counts: [String: Int] = [:]
        for line in log.split(separator: "\n") where line.contains(" DarkWake ") && line.contains("due to ") {
            guard line.count > 25, let at = logDate.date(from: String(line.prefix(25))), at >= since else { continue }
            report.wakes += 1
            let due = line.range(of: "due to ").map { String(line[$0.upperBound...]) } ?? ""
            let cause = due.range(of: " Using").map { String(due[..<$0.lowerBound]) } ?? due
            counts[wakeReason(cause), default: 0] += 1
            if let secs = line.range(of: #"(\d+) secs"#, options: .regularExpression) {
                report.awakeSeconds += Double(line[secs].split(separator: " ")[0]) ?? 0
            }
        }
        report.reasons = counts.map { SleepReport.Reason(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
        return report
    }

    /// The power log's wake cause, in words.
    static func wakeReason(_ cause: String) -> String {
        let c = cause.lowercased()
        if c.contains("wifibt") || c.contains("arpt") || c.contains("wlan") || c.contains("bluetooth") { return "Wi-Fi or Bluetooth" }
        if c.contains("rtc/maintenance") { return "network upkeep" }
        if c.contains("rtc/sleepservice") { return "background tasks" }
        if c.contains("usb") { return "USB devices" }
        if c.contains("rtc/") || c.contains("rtc ") { return "scheduled wakes" }
        return "other causes"
    }

    private static let logDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }()

    /// The morning report: what was lost and mostly why (under the camera), how often it woke (beside it).
    static func sleepMessage(lost: Int, hours: Double, report: SleepReport?) -> (title: String, detail: String) {
        let h = "\(Int(hours.rounded())) h"
        guard let report, report.wakes > 0 else { return ("Lost \(lost)% while asleep", h) }
        let detail = "woke \(report.wakes)× in \(h)"
        guard let top = report.reasons.first, top.name != "other causes" else { return ("Lost \(lost)% while asleep", detail) }
        let how = top.count * 2 > report.wakes ? "mostly" : "most often"
        return ("Lost \(lost)% asleep · \(how) \(top.name)", detail)
    }

    // MARK: formatting

    static func bytes(_ b: Double) -> String {
        if b >= 1_000_000_000 { return String(format: "%.1f GB", b / 1_000_000_000) }
        return "\(Int((b / 1_000_000).rounded())) MB"
    }

    static func format(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 1 { return "under a minute" }
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    // MARK: the guide to macOS processes

    static func systemInfo(_ name: String) -> SystemProcessInfo? { guide[name] }

    static let guide: [String: SystemProcessInfo] = {
        let items: [SystemProcessInfo] = [
            .init(name: "WindowServer", owner: "macOS · draws the screen", whatItIs: "Draws every window on every display.",
                  whyHigh: "External displays, many windows, transparency and animation all add work.",
                  tryThis: "Turn on Reduce transparency, or turn off “Displays have separate Spaces”.", maintenance: false),
            .init(name: "kernel_task", owner: "macOS · the kernel", whatItIs: "Holds the CPU back to cool the Mac down.",
                  whyHigh: "Your Mac is warm. It's a symptom of heat, not the cause.",
                  tryThis: "Let it cool, and look for the app that's working hard.", maintenance: false),
            .init(name: "mediaanalysisd", owner: "macOS · Photos", whatItIs: "Scans photos and videos for faces, text and scenes.",
                  whyHigh: "New photos, or a macOS update, gave it a backlog.",
                  tryThis: "Leave the Mac plugged in; it finishes on its own.", maintenance: true),
            .init(name: "photoanalysisd", owner: "macOS · Photos", whatItIs: "Builds Memories and people in Photos.",
                  whyHigh: "New photos were added, or the library was updated.",
                  tryThis: "Leave the Mac plugged in; it finishes on its own.", maintenance: true),
            .init(name: "corespotlightd", owner: "macOS · Spotlight", whatItIs: "Indexes app content so Spotlight can find it.",
                  whyHigh: "A macOS update or many new files started a re-index.",
                  tryThis: "Give it time on power. If it never ends, exclude big folders in Spotlight settings.", maintenance: true),
            .init(name: "mds_stores", owner: "macOS · Spotlight", whatItIs: "Stores the Spotlight index.",
                  whyHigh: "Re-indexing after an update or a big copy.",
                  tryThis: "Give it time on power. If it never ends, exclude big folders in Spotlight settings.", maintenance: true),
            .init(name: "mdworker_shared", owner: "macOS · Spotlight", whatItIs: "Reads files for the Spotlight index.",
                  whyHigh: "Many new or changed files.",
                  tryThis: "It settles once indexing catches up.", maintenance: true),
            .init(name: "backupd", owner: "macOS · Time Machine", whatItIs: "Makes Time Machine backups.",
                  whyHigh: "A backup is running.", tryThis: "Let it finish, or skip this backup from the Time Machine menu.", maintenance: true),
            .init(name: "cloudd", owner: "macOS · iCloud", whatItIs: "Syncs with iCloud.",
                  whyHigh: "Lots of changes are syncing.", tryThis: "It settles when the sync finishes.", maintenance: true),
            .init(name: "bird", owner: "macOS · iCloud Drive", whatItIs: "Syncs iCloud Drive files.",
                  whyHigh: "Files are uploading or downloading.", tryThis: "It settles when the sync finishes.", maintenance: true),
            .init(name: "fileproviderd", owner: "macOS · cloud files", whatItIs: "Syncs files for iCloud Drive and other cloud folders.",
                  whyHigh: "Files are syncing.", tryThis: "It settles when the sync finishes.", maintenance: true),
            .init(name: "softwareupdated", owner: "macOS · Software Update", whatItIs: "Downloads and prepares updates.",
                  whyHigh: "An update is being prepared.", tryThis: "Let it finish while plugged in.", maintenance: true),
            .init(name: "coreaudiod", owner: "macOS · sound", whatItIs: "Plays and records all sound.",
                  whyHigh: "Audio is playing, or an app is using the microphone.", tryThis: "Usually fine. Quit apps you're not listening to.", maintenance: false),
            .init(name: "bluetoothd", owner: "macOS · Bluetooth", whatItIs: "Runs Bluetooth.",
                  whyHigh: "Devices are connecting, or many are nearby.", tryThis: "Disconnect devices you're not using.", maintenance: false),
        ]
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
    }()
}
