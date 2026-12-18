import Testing
import Foundation
@testable import Perch

@Suite("Vitals warnings and the morning report")
struct VitalsWarningsTests {
    private func app(_ name: String, memory: Double = 0, cpu: Double = 0, system: Bool = false) -> VitalsApp {
        var a = VitalsApp(id: "/Applications/\(name).app", name: name)
        a.memory = memory; a.cpu = cpu; a.isSystem = system
        return a
    }

    // MARK: memory

    @Test func memoryWarnsWhenPressureIsCritical() throws {
        let apps = [app("Chrome", memory: 6.2e9), app("Slack", memory: 2e9), app("WindowServer", memory: 9e9, system: true)]
        let alert = try #require(VitalsEngine.memoryWarning(pressure: 2, diskFree: 200e9, apps: apps))
        #expect(alert.title == "Memory is running out")
        #expect(alert.detail == "Chrome uses 6.2 GB")   // macOS's own processes are never the one named
        #expect(alert.appID == "/Applications/Chrome.app")
    }

    @Test func elevatedPressureWarnsOnlyWhenSwapHasNoRoom() {
        let apps = [app("Chrome", memory: 6e9)]
        #expect(VitalsEngine.memoryWarning(pressure: 1, diskFree: 200e9, apps: apps) == nil)
        let tight = VitalsEngine.memoryWarning(pressure: 1, diskFree: 6e9, apps: apps)
        #expect(tight?.detail == "only 6.0 GB of disk left")
        #expect(tight?.appID == "/Applications/Chrome.app")
    }

    @Test func normalPressureNeverWarns() {
        #expect(VitalsEngine.memoryWarning(pressure: 0, diskFree: 1e9, apps: [app("Chrome", memory: 30e9)]) == nil)
    }

    // MARK: heat

    @Test func heatNamesTheAppDoingTheWork() throws {
        let apps = [app("Xcode", cpu: 1.4), app("Safari", cpu: 0.2), app("kernel_task", cpu: 3, system: true)]
        let alert = try #require(VitalsEngine.heatWarning(thermal: .serious, apps: apps))
        #expect(alert.detail == "Xcode · 140% CPU")
        #expect(alert.appID == "/Applications/Xcode.app")
    }

    @Test func heatWithoutABusyAppBlamesNoOne() throws {
        let alert = try #require(VitalsEngine.heatWarning(thermal: .critical, apps: [app("Safari", cpu: 0.3)]))
        #expect(alert.appID == nil)
        #expect(alert.detail == "macOS is cooling it")
    }

    @Test func aWarmMacIsNotHot() {
        #expect(VitalsEngine.heatWarning(thermal: .fair, apps: [app("Xcode", cpu: 4)]) == nil)
        #expect(VitalsEngine.heatWarning(thermal: .nominal, apps: [app("Xcode", cpu: 4)]) == nil)
    }

    // MARK: the night (lines copied from a real `pmset -g log`)

    private let log = """
    2026-12-16 23:34:16 +0530 Sleep               	Entering Sleep state due to 'Clamshell Sleep':TCPKeepAlive=active Using Batt (Charge:31%) 595 secs
    2026-12-16 23:44:11 +0530 DarkWake            	DarkWake from Deep Idle [CDNP] : due to NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/Maintenance Using BATT (Charge:31%) 6 secs
    2026-12-16 23:44:17 +0530 Sleep               	Entering Sleep state due to 'Maintenance Sleep':TCPKeepAlive=active Using Batt (Charge:30%) 231 secs
    2026-12-16 23:48:08 +0530 DarkWake            	DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/ Using BATT (Charge:30%) 6 secs
    2026-12-16 23:58:08 +0530 DarkWake            	DarkWake from Deep Idle [CDNP] : due to smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/ Using BATT (Charge:30%) 9 secs
    2026-12-17 00:03:21 +0530 DarkWake            	DarkWake from Deep Idle [CDNP] : due to NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/SleepService Using BATT (Charge:30%) 30 secs
    2026-12-17 00:17:07 +0530 Wake                	Wake from Deep Idle [CDNVA] : due to smc.sysState.Wake(0x70070000) lid SMC.OutboxNotEmpty RTP.multi-touch/HID Activity Using BATT (Charge:30%)
    """

    private func date(_ s: String) -> Date {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f.date(from: s)!
    }

    @Test func sleepReportCountsDarkWakesAndWhy() {
        let report = VitalsEngine.sleepReport(log: log, since: date("2026-12-16 23:34:16 +0530"))
        #expect(report.wakes == 4)   // the lid opening is you, not a dark wake
        #expect(report.awakeSeconds == 51)
        #expect(report.reasons.first == .init(name: "Wi-Fi or Bluetooth", count: 2))
        #expect(Set(report.reasons.map(\.name)) == ["Wi-Fi or Bluetooth", "network upkeep", "background tasks"])
    }

    @Test func sleepReportIgnoresEarlierNights() {
        let report = VitalsEngine.sleepReport(log: log, since: date("2026-12-17 00:00:00 +0530"))
        #expect(report.wakes == 1)
        #expect(report.reasons == [.init(name: "background tasks", count: 1)])
    }

    @Test func morningReportReadsNaturally() {
        let report = VitalsEngine.sleepReport(log: log, since: date("2026-12-16 23:34:16 +0530"))
        let m = VitalsEngine.sleepMessage(lost: 14, hours: 7.6, report: report)
        #expect(m.title == "Lost 14% asleep · most often Wi-Fi or Bluetooth")
        #expect(m.detail == "woke 4× in 8 h")
        let mostly = SleepReport(wakes: 63, reasons: [.init(name: "Wi-Fi or Bluetooth", count: 41)])
        #expect(VitalsEngine.sleepMessage(lost: 9, hours: 8, report: mostly).title == "Lost 9% asleep · mostly Wi-Fi or Bluetooth")
        #expect(VitalsEngine.sleepMessage(lost: 9, hours: 8, report: nil) == ("Lost 9% while asleep", "8 h"))
        #expect(VitalsEngine.sleepMessage(lost: 9, hours: 8, report: SleepReport(wakes: 5)) == ("Lost 9% while asleep", "woke 5× in 8 h"))
    }

    @Test func wakeCausesInWords() {
        #expect(VitalsEngine.wakeReason("NUB.SPMI0.SW3 nub-spmi0.0x02 rtc/Maintenance") == "network upkeep")
        #expect(VitalsEngine.wakeReason("smc.sysState.Wake(0x70070000) wifibt SMC.OutboxNotEmpty/") == "Wi-Fi or Bluetooth")
        #expect(VitalsEngine.wakeReason("XHC1 usb") == "USB devices")
        #expect(VitalsEngine.wakeReason("something new") == "other causes")
    }

    // MARK: clickable alerts

    @Test func anActionableAlertSaysItOpensAndKeepsItsWords() {
        let t = Transient.actionable(symbol: "memorychip", title: "Memory is running out", detail: "Chrome uses 6.2 GB",
                                     tint: .red, target: .vitals(app: "/Applications/Chrome.app"), duration: 5)
        guard case .alert(_, let title, _, _) = t.kind else { Issue.record("not an alert"); return }
        #expect(title == "Memory is running out ›")
        #expect(t.target == .vitals(app: "/Applications/Chrome.app"))
        #expect(Transient(kind: .alert(symbol: "x", title: "Plain", detail: nil, tint: .neutral)).target == nil)
    }
}
