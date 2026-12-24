import Testing
import Foundation
import AppKit
@testable import Perch

/// A day's history for tests: one reading a minute, oldest first, ending at `now`.
private func history(minutes: Int, now: Date, every step: TimeInterval = 60,
                     _ value: (Int) -> (memory: Double, cpu: Double)) -> [VitalsPoint] {
    let n = Int(Double(minutes) * 60 / step)
    return (0...n).map { i in
        let v = value(i)
        return VitalsPoint(t: now.addingTimeInterval(-Double(n - i) * step), memory: v.memory, cpu: v.cpu,
                           watts: v.cpu * VitalsEngine.wattsPerCore)
    }
}

private func app(_ name: String, memory: Double = 500e6, cpu: Double = 0, system: Bool = false) -> VitalsApp {
    var a = VitalsApp(id: "/Applications/\(name).app", name: name, bundleID: "test.\(name)")
    a.mainPID = 100
    a.memory = memory
    a.cpu = cpu
    a.isSystem = system
    return a
}

private func rules(_ d: VitalsDetector, _ s: VitalsSensitivity) -> VitalsRules {
    var r = VitalsRules()
    for other in VitalsDetector.allCases { r.sensitivity[other] = .off }
    r.sensitivity[d] = s
    return r
}

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let onPower = PowerContext(onBattery: false, hasBattery: true, percent: 80, physicalMemory: 16e9)
private let onBattery = PowerContext(onBattery: true, hasBattery: true, percent: 60, minutesLeft: 240, systemWatts: 8, physicalMemory: 16e9)

@Suite("Vitals: defaults for an ordinary day")
struct VitalsDefaultTests {
    @Test func eachDetectorHasItsOwnDefault() {
        #expect(VitalsDetector.sustained.defaultSensitivity == .normal)
        #expect(VitalsDetector.leak.defaultSensitivity == .normal)
        #expect(VitalsDetector.sleepBlocker.defaultSensitivity == .normal)
        // Noisy signals start calmer: new habits and macOS catch-up work look alarming but usually aren't.
        #expect(VitalsDetector.baseline.defaultSensitivity == .calm)
        #expect(VitalsDetector.maintenance.defaultSensitivity == .calm)
    }

    @Test func calmNeedsMoreProofThanNormalThanEager() {
        let c = VitalsThresholds.for(.calm), n = VitalsThresholds.for(.normal), e = VitalsThresholds.for(.eager)
        for (a, b) in [(c, n), (n, e)] {
            #expect(a.cpuCores > b.cpuCores && a.cpuMinutesPower > b.cpuMinutesPower && a.batteryMinutes > b.batteryMinutes)
            #expect(a.memoryShare > b.memoryShare && a.memoryPressure >= b.memoryPressure && a.memoryMinutes > b.memoryMinutes)
            #expect(a.leakMBPerHour > b.leakMBPerHour && a.leakMinutes > b.leakMinutes && a.leakMinMB > b.leakMinMB && a.leakFit > b.leakFit)
            #expect(a.baselineFactor > b.baselineFactor && a.baselineMinMB > b.baselineMinMB && a.baselineDays >= b.baselineDays)
            #expect(a.sleepMinutes > b.sleepMinutes)
            #expect(a.maintenanceCores > b.maintenanceCores && a.maintenanceMinutesBattery > b.maintenanceMinutesBattery
                    && a.maintenanceHoursPower > b.maintenanceHoursPower)
        }
    }

    /// An ordinary hour: a browser at 3 GB on a 16 GB Mac, a 40-minute call holding the Mac
    /// awake while in use, music, a short CPU spike. With the defaults, none of it is an alert.
    @Test func anOrdinaryHourSaysNothing() {
        var browser = app("Browser", memory: 3e9, cpu: 0.3)
        browser.isFrontmost = true
        let call = app("Calls", memory: 600e6, cpu: 0.25)
        let music = app("Music", memory: 250e6, cpu: 0.05)
        let subjects = [
            VitalsEngine.Subject(app: browser, history: history(minutes: 60, now: now) { i in (3e9, i % 20 < 2 ? 1.5 : 0.3) }),
            VitalsEngine.Subject(app: call, history: history(minutes: 60, now: now) { _ in (600e6, 0.25) }, sleepHeld: 40 * 60),
            VitalsEngine.Subject(app: music, history: history(minutes: 60, now: now) { _ in (250e6, 0.05) }),
        ]
        var context = onPower
        context.pressure = 0
        #expect(VitalsEngine.evaluate(subjects, context: context, rules: VitalsRules(), now: now, maxGap: 150).isEmpty)
    }
}

@Suite("Vitals: grouping and attribution")
struct VitalsGroupingTests {
    @Test func helpersBelongToTheOutermostApp() {
        let p = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(VitalsEngine.appBundlePath(forExecutable: p) == "/Applications/Google Chrome.app")
        #expect(VitalsEngine.appBundlePath(forExecutable: "/usr/libexec/mediaanalysisd") == nil)
    }

    @Test func helperNamesReadLikePeopleSayThem() {
        #expect(VitalsEngine.helperLabel("Google Chrome Helper (Renderer)", appName: "Google Chrome") == "Renderer helper")
        #expect(VitalsEngine.helperLabel("Slack Helper", appName: "Slack") == "Helper")
        #expect(VitalsEngine.helperLabel("crashpad_handler", appName: "Slack") == "crashpad_handler")
    }

    @Test func runningBoardAssertionsNameTheRealApp() {
        let a = "app<application.net.whatsapp.WhatsApp.38012966.38012975(501)>415-16073-84306:Shared Background Assertion 0 for net.whatsapp.WhatsApp(FinishTask)"
        #expect(VitalsEngine.assertionOwnerBundleID(name: a) == "net.whatsapp.WhatsApp")
        #expect(VitalsEngine.assertionOwnerBundleID(name: "app<application.com.example.App.12.34(501)>x") == "com.example.App")
        #expect(VitalsEngine.assertionOwnerBundleID(name: "Powerd - Prevent sleep while display is on") == nil)
        #expect(VitalsEngine.preventsSleep(type: "PreventUserIdleSystemSleep"))
        #expect(!VitalsEngine.preventsSleep(type: "PreventUserIdleDisplaySleep"))
        #expect(VitalsEngine.isSystemAssertionHolder("powerd"))
    }
}

@Suite("Vitals: battery cost")
struct VitalsBatteryTests {
    @Test func costIsTheAppsShareOfTheDrain() {
        // 2 W of an 8 W Mac: a quarter of every hour's battery.
        #expect(VitalsEngine.costPerHour(appWatts: 2, context: onBattery) == 15)
        #expect(VitalsEngine.costPerHour(appWatts: 2, context: onPower) == nil)
    }

    @Test func quittingGivesBackTime() throws {
        // 240 min left at 8 W; without a 2 W app it's 8/6 as long: +80 min.
        let gain = try #require(VitalsEngine.minutesGained(appWatts: 2, context: onBattery))
        #expect(abs(gain - 80) < 0.01)
        var unknown = onBattery
        unknown.systemWatts = nil
        #expect(VitalsEngine.minutesGained(appWatts: 2, context: unknown) == nil)
    }

    @Test func oneAppNeverClaimsTheWholeDrain() throws {
        let cost = try #require(VitalsEngine.costPerHour(appWatts: 50, context: onBattery))
        #expect(cost <= 54)
    }
}

@Suite("Vitals: detectors")
struct VitalsDetectorTests {
    @Test func trendFindsASteadyClimb() throws {
        let h = history(minutes: 60, now: now) { i in (1e9 + Double(i) * 5e6, 0) }   // 5 MB a minute = 300 MB/h
        let t = try #require(VitalsEngine.trend(h))
        #expect(abs(t.bytesPerHour - 300e6) < 1e6)
        #expect(t.fit > 0.99)
    }

    @Test func aMissedSampleDoesntResetAStretchButAGapDoes() {
        var h = history(minutes: 30, now: now) { _ in (1e9, 1.0) }
        h.remove(at: 10)   // one missed reading
        #expect(VitalsEngine.heldFor(h, now: now, maxGap: 150) { $0.cpu >= 0.8 } >= 29 * 60)
        #expect(VitalsEngine.heldFor(h, now: now, maxGap: 30) { $0.cpu >= 0.8 } < 29 * 60)
    }

    @Test func sustainedCPUOnPowerRespectsSensitivity() {
        let s = VitalsEngine.Subject(app: app("Render", cpu: 1.2), history: history(minutes: 25, now: now) { _ in (500e6, 1.2) })
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.sustained, .normal), now: now, maxGap: 150).count == 1)
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.sustained, .calm), now: now, maxGap: 150).isEmpty)
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.sustained, .off), now: now, maxGap: 150).isEmpty)
    }

    @Test func bigMemoryOnlyMattersUnderPressure() {
        let s = VitalsEngine.Subject(app: app("Browser", memory: 5e9), history: history(minutes: 30, now: now) { _ in (5e9, 0.1) })
        var calm = onPower; calm.pressure = 0
        var squeezed = onPower; squeezed.pressure = 1
        #expect(VitalsEngine.evaluate([s], context: calm, rules: rules(.sustained, .normal), now: now, maxGap: 150).isEmpty)
        #expect(VitalsEngine.evaluate([s], context: squeezed, rules: rules(.sustained, .normal), now: now, maxGap: 150).first?.detector == .sustained)
        // A limit you chose yourself applies whatever the pressure.
        var mine = rules(.sustained, .normal); mine.memoryLimit = 4e9
        #expect(VitalsEngine.evaluate([s], context: calm, rules: mine, now: now, maxGap: 150).count == 1)
    }

    @Test func batteryCostOverYourLimitForLongEnough() {
        // 2.4 cores ≈ 4.8 W of 8 W: 36 min an hour, over the 15-minute limit.
        let s = VitalsEngine.Subject(app: app("Game", cpu: 2.4), history: history(minutes: 12, now: now) { _ in (800e6, 2.4) })
        let f = VitalsEngine.evaluate([s], context: onBattery, rules: rules(.sustained, .normal), now: now, maxGap: 150)
        #expect(f.first?.title == "Game is draining your battery")
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: rules(.sustained, .calm), now: now, maxGap: 150).isEmpty)
    }

    @Test func expectedHeavyAppsNeverAlertForSize() {
        let s = VitalsEngine.Subject(app: app("Xcode", cpu: 3), history: history(minutes: 60, now: now) { _ in (6e9, 3) })
        var r = rules(.sustained, .eager); r.appRules["test.Xcode"] = .expectedHeavy
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: r, now: now, maxGap: 150).isEmpty)
    }

    @Test func aSteadyClimbIsALeakAndAPlateauIsNot() {
        let climbing = VitalsEngine.Subject(app: app("Chat", memory: 1.25e9),
                                            history: history(minutes: 50, now: now) { i in (1e9 + Double(i) * 5e6, 0.05) })
        let flat = VitalsEngine.Subject(app: app("Chat", memory: 1.25e9), history: history(minutes: 50, now: now) { _ in (1.25e9, 0.05) })
        #expect(VitalsEngine.evaluate([climbing], context: onPower, rules: rules(.leak, .normal), now: now, maxGap: 150).first?.detector == .leak)
        #expect(VitalsEngine.evaluate([flat], context: onPower, rules: rules(.leak, .normal), now: now, maxGap: 150).isEmpty)
        // Calm wants 90 minutes of proof.
        #expect(VitalsEngine.evaluate([climbing], context: onPower, rules: rules(.leak, .calm), now: now, maxGap: 150).isEmpty)
    }

    @Test func unusualForThatAppNeedsDaysOfLearningAndABigJump() {
        let s = VitalsEngine.Subject(app: app("Notes", memory: 2e9), history: history(minutes: 20, now: now) { _ in (2e9, 0.02) },
                                     dailyMedians: [500e6, 520e6, 480e6])
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.baseline, .normal), now: now, maxGap: 150).first?.detector == .baseline)
        // Calm (the default) waits for 4 days and a 2.5 GB, 5× jump.
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.baseline, .calm), now: now, maxGap: 150).isEmpty)
        var young = s; young.dailyMedians = [500e6]
        #expect(VitalsEngine.evaluate([young], context: onPower, rules: rules(.baseline, .eager), now: now, maxGap: 150).isEmpty)
    }

    @Test func sleepBlockersMatterOnBatteryWhenYouAreNotUsingTheApp() {
        let s = VitalsEngine.Subject(app: app("Downloader"), history: [], sleepHeld: 25 * 60)
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: rules(.sleepBlocker, .normal), now: now, maxGap: 150).count == 1)
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.sleepBlocker, .normal), now: now, maxGap: 150).isEmpty)
        var inUse = s; inUse.app.isFrontmost = true
        #expect(VitalsEngine.evaluate([inUse], context: onBattery, rules: rules(.sleepBlocker, .eager), now: now, maxGap: 150).isEmpty)
        var allowed = rules(.sleepBlocker, .eager); allowed.appRules["test.Downloader"] = .allowAwake
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: allowed, now: now, maxGap: 150).isEmpty)
        var muted = rules(.sleepBlocker, .eager); muted.warnSleepBlockers = false
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: muted, now: now, maxGap: 150).isEmpty)
    }

    @Test func macOSJobsAreSuspiciousOnBatteryAndPatientOnPower() {
        var job = VitalsApp(id: "mediaanalysisd", name: "mediaanalysisd")
        job.cpu = 0.6; job.memory = 300e6; job.isSystem = true
        let s = VitalsEngine.Subject(app: job, history: history(minutes: 35, now: now) { _ in (300e6, 0.6) })
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: rules(.maintenance, .normal), now: now, maxGap: 150).first?.detector == .maintenance)
        #expect(VitalsEngine.evaluate([s], context: onBattery, rules: rules(.maintenance, .calm), now: now, maxGap: 150).isEmpty)
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.maintenance, .eager), now: now, maxGap: 150).isEmpty)
        // macOS processes are never "hogs" to quit.
        #expect(VitalsEngine.evaluate([s], context: onPower, rules: rules(.sustained, .eager), now: now, maxGap: 150).isEmpty)
    }

    @Test func anAlertWaitsBeforeItRepeats() {
        let f = VitalsFinding(detector: .leak, appID: "a", appName: "A", title: "", detail: "", symbol: "")
        #expect(VitalsEngine.due([f], lastSaid: [:], repeatWait: 3600, now: now).count == 1)
        #expect(VitalsEngine.due([f], lastSaid: [f.id: now.addingTimeInterval(-600)], repeatWait: 3600, now: now).isEmpty)
        #expect(VitalsEngine.due([f], lastSaid: [f.id: now.addingTimeInterval(-3700)], repeatWait: 3600, now: now).count == 1)
    }

    @Test func theGuideKnowsTheScaryNames() {
        for name in ["WindowServer", "kernel_task", "mediaanalysisd", "corespotlightd", "mds_stores"] {
            #expect(VitalsEngine.systemInfo(name) != nil)
        }
        #expect(VitalsEngine.systemInfo("WindowServer")?.maintenance == false)
        #expect(VitalsEngine.systemInfo("photoanalysisd")?.maintenance == true)
    }

    /// The detail sits in one wing beside the camera (at most 170 pt); the title gets the
    /// full line underneath. A long app name must not push the detail into "…".
    @Test func everyAlertFitsBesideTheCamera() {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        for d in VitalsDetector.allCases {
            let f = VitalsEngine.sampleFinding(d, app: "Microsoft Teams (work or school)")
            let width = (f.detail as NSString).size(withAttributes: [.font: font]).width * 1.04
            #expect(width <= 170, "\(d): \(f.detail)")
            #expect(Transient.alertIsStacked(title: f.title, detail: f.detail), "\(d) should stack")
            #expect(Transient.stackedTitleWidth(f.title) <= 640, "\(d): \(f.title)")
        }
    }
}

@Suite("Vitals remembers its tab")
struct VitalsLastUsedTests {
    @Test func lastUsedOpensOnThePickedTab() {
        #expect(VitalsOpensOn.lastUsed.lens(onBattery: true, last: .cpu) == .cpu)
        #expect(VitalsOpensOn.lastUsed.lens(onBattery: true, last: nil) == .energy)
        #expect(VitalsOpensOn.lastUsed.lens(onBattery: false, last: nil) == .memory)
        #expect(VitalsOpensOn.energy.lens(onBattery: false, last: .cpu) == .energy)
        #expect(VitalsOpensOn.lastUsed.title == "Last used")
    }
}

@Suite struct DiskSpaceCacheTests {
    @Test func oneReadingServesForAMinute() {
        let now = Date()
        let first = DiskSpace.read(now: now)
        #expect(first.total > 0)
        // Within the minute the cached reading comes back as is.
        let again = DiskSpace.read(now: now.addingTimeInterval(30))
        #expect(again.free == first.free && again.total == first.total)
        #expect(DiskSpace.maxAge == 60)
    }
}
