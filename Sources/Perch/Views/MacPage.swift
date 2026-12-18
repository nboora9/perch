import SwiftUI

/// "Your Mac": System and Network as one page that says, first, whether anything is
/// wrong, then four rows in words. Processor and Memory open Vitals on the app behind them.
struct MacTile: View {
    static let size = CGSize(width: 440, height: 168)

    @ObservedObject private var m = SystemMonitor.shared
    @ObservedObject private var vitals = VitalsMonitor.shared
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var state: IslandState
    @ObservedObject private var net = NetworkUsage.shared
    /// The tab you left it on, kept across closing the island and relaunching.
    @AppStorage("macPageTab") private var tab: Tab = .overview

    enum Tab: String, Hashable { case overview, network }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            let v = verdict
            PageHeader(symbol: v.symbol, tint: v.tint, title: v.title, detail: v.detail,
                       detailTint: v.alert ? v.tint : .primary.opacity(0.5)) {
                PageTabs(items: [Tab.overview, .network], title: { $0 == .overview ? "Overview" : "Network" }, selection: $tab)
            }
            if tab == .overview {
                VStack(spacing: 4) {
                    row(processor, opens: .cpu)
                    row(memory, opens: .memory)
                    row(disk, opens: nil)
                    row(network, opens: nil)
                }
            } else {
                networkApps
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .onAppear { m.attach() }
        .onDisappear { m.detach() }
    }

    // MARK: verdict

    private struct Verdict { let symbol: String; let tint: Color; let title: String; let detail: String; let alert: Bool }

    private var verdict: Verdict {
        let cool = m.thermal == .nominal ? "Cool" : m.thermal == .fair ? "Warm" : "Hot"
        let memoryWord = m.memoryPressure == .normal ? "memory normal" : "memory \(m.memoryPressure.rawValue.lowercased())"
        let calm = "\(cool) · \(memoryWord) · up \(PageFormat.uptime(ProcessInfo.processInfo.systemUptime))"
        if m.thermal == .serious || m.thermal == .critical {
            return Verdict(symbol: "thermometer.high", tint: PKTint.red, title: "Your Mac is hot",
                           detail: topCPU.map { "\($0.name) is working hardest" } ?? "macOS is slowing things down to cool it", alert: true)
        }
        if m.memoryPressure == .critical {
            return Verdict(symbol: "memorychip", tint: PKTint.red, title: "Memory is running out",
                           detail: topMemory.map { "\($0.name) uses \(VitalsEngine.bytes($0.memory))" } ?? "Quit an app you aren't using", alert: true)
        }
        if m.diskTotal > 0, m.diskFree < VitalsEngine.lowDiskForSwap {
            return Verdict(symbol: "internaldrive", tint: PKTint.orange, title: "Disk is almost full",
                           detail: "\(VitalsEngine.bytes(m.diskFree)) left · updates and swap need room", alert: true)
        }
        if m.memoryPressure == .warning {
            return Verdict(symbol: "memorychip", tint: PKTint.orange, title: "Memory is tight", detail: calm, alert: false)
        }
        if m.cpu > 0.85 {
            return Verdict(symbol: "cpu", tint: PKTint.orange, title: "Your Mac is busy",
                           detail: topCPU.map { "\($0.name) is working hardest" } ?? calm, alert: true)
        }
        return Verdict(symbol: "checkmark.circle.fill", tint: PKTint.green, title: "Your Mac is running well", detail: calm, alert: false)
    }

    // MARK: rows

    private struct Line {
        let symbol: String, tint: Color, title: String, subtitle: String
        var subtitleTint: Color = .primary.opacity(0.5)
        let share: Double, barTint: Color, value: String
    }

    private var processor: Line {
        let pct = Int((m.cpu * 100).rounded())
        let busy = pct >= 85 ? "Very busy" : pct >= 50 ? "Busy" : "\(pct)% busy"
        let who = topCPU.map { " · \($0.name) uses most" } ?? ""
        return Line(symbol: "cpu", tint: PKTint.blue, title: "Processor", subtitle: busy + who,
                    share: m.cpu, barTint: pct >= 85 ? PKTint.orange : PKTint.blue, value: "\(pct)%")
    }

    private var memory: Line {
        let pressure: String
        switch m.memoryPressure {
        case .normal: pressure = "Normal pressure"
        case .warning: pressure = "Elevated pressure"
        case .critical: pressure = "Critical pressure"
        }
        let swap = vitals.swapUsed >= 500_000_000 ? " · \(VitalsEngine.bytes(vitals.swapUsed)) swap" : ""
        let tint: Color = m.memoryPressure == .normal ? PKTint.green : m.memoryPressure == .warning ? PKTint.orange : PKTint.red
        return Line(symbol: "memorychip", tint: PKTint.green, title: "Memory", subtitle: pressure + swap,
                    subtitleTint: m.memoryPressure == .normal ? .primary.opacity(0.5) : tint,
                    share: m.memoryTotal > 0 ? m.memoryUsed / m.memoryTotal : 0, barTint: tint,
                    value: VitalsEngine.bytes(m.memoryUsed))
    }

    private var disk: Line {
        let used = m.diskTotal > 0 ? 1 - m.diskFree / m.diskTotal : 0
        let low = m.diskTotal > 0 && m.diskFree < VitalsEngine.lowDiskForSwap
        let words = low ? "Almost full: updates and swap need room"
            : used > 0.85 ? "Getting full" : "Plenty of room for updates and swap"
        return Line(symbol: "internaldrive.fill", tint: PKTint.grey, title: "Disk", subtitle: words,
                    subtitleTint: low ? PKTint.orange : .primary.opacity(0.5),
                    share: used, barTint: low ? PKTint.orange : PKTint.grey, value: "\(VitalsEngine.bytes(m.diskFree)) free")
    }

    private var network: Line {
        let down = SystemMonitor.rate(m.download), up = SystemMonitor.rate(m.upload)
        // Both directions in the larger one's unit, so the pair always fits: "↓ 1.8 ↑ 0.4 Mb/s".
        let big = SystemMonitor.rate(max(m.download, m.upload))
        let scale: Double = big.unit == "Gb/s" ? 1e9 : big.unit == "Mb/s" ? 1e6 : 1e3
        func inUnit(_ r: Double, _ v: String) -> String {
            SystemMonitor.rate(r).unit == big.unit ? v : String(format: "%.1f", r * 8 / scale)
        }
        let value = "↓ \(inUnit(m.download, down.value)) ↑ \(inUnit(m.upload, up.value)) \(big.unit)"
        guard let w = m.wifi else {
            return Line(symbol: "network", tint: PKTint.teal, title: "Network", subtitle: "Wired, or Wi-Fi is off",
                        share: 0, barTint: PKTint.teal, value: value)
        }
        let quality = w.rssi >= -60 ? "Strong signal · good for video calls"
            : w.rssi >= -70 ? "Good signal" : "Weak signal · calls may stutter"
        return Line(symbol: "wifi", tint: PKTint.teal, title: "Wi-Fi · \(w.band)", subtitle: quality,
                    subtitleTint: w.rssi < -70 ? PKTint.orange : .primary.opacity(0.5),
                    share: Double(w.bars) / 4, barTint: w.rssi < -70 ? PKTint.orange : PKTint.teal, value: value)
    }

    @ViewBuilder
    private func row(_ l: Line, opens lens: VitalsLens?) -> some View {
        let content = PageRow(icon: { PageIcon(symbol: l.symbol, tint: l.tint) }, title: l.title, subtitle: l.subtitle,
                              subtitleTint: l.subtitleTint, share: l.share, barTint: l.barTint, value: l.value, valueWidth: 104)
        if let lens, let page = prefs.shownPageIndex(containing: .tile(.vitals)) {
            Button {
                vitals.requestedLens = lens
                state.show(page: page)
            } label: { content }
            .buttonStyle(.plain)
            .accessibilityHint("Shows which apps use it, in Vitals")
            .help("See which apps use it, in Vitals")
        } else {
            content
        }
    }

    // MARK: network

    @ViewBuilder
    private var networkApps: some View {
        let top = Array(net.apps.prefix(4))
        Group {
            if !net.sampled {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }.frame(maxHeight: .infinity)
            } else if top.isEmpty {
                PageEmpty(symbol: "network", title: "Nothing is using the network right now",
                          detail: m.wifi.map { "Wi-Fi \($0.band) · \(Int($0.rate)) Mb/s link · \($0.rssi) dBm" })
            } else {
                VStack(spacing: 4) {
                    ForEach(top) { app in
                        let peak = max(top.first.map { $0.down + $0.up } ?? 1, 1)
                        PageRow(icon: { appIcon(app) }, title: app.name,
                                subtitle: words(app), share: (app.down + app.up) / peak, barTint: PKTint.teal,
                                value: rate(app), valueWidth: 104)
                    }
                }
            }
        }
        .onAppear { net.attach() }
        .onDisappear { net.detach() }
    }

    private func words(_ a: NetworkUsage.App) -> String {
        if a.up > a.down * 2 && a.up > 200_000 { return "Uploading" }
        if a.down > 2_000_000 { return "Downloading" }
        if a.down > 200_000 { return "Streaming or loading" }
        return "A little traffic"
    }

    private func rate(_ a: NetworkUsage.App) -> String {
        let d = SystemMonitor.rate(a.down), u = SystemMonitor.rate(a.up)
        return a.up > a.down ? "↑ \(u.value) \(u.unit)" : "↓ \(d.value) \(d.unit)"
    }

    @ViewBuilder
    private func appIcon(_ a: NetworkUsage.App) -> some View {
        if a.id.hasSuffix(".app") {
            Image(nsImage: NSWorkspace.shared.icon(forFile: a.id)).resizable().interpolation(.high).frame(width: 22, height: 22)
        } else {
            PageIcon(symbol: "gearshape.2.fill", tint: PKTint.grey)
        }
    }

    // MARK: who

    private var others: [VitalsApp] {
        vitals.apps.filter { !$0.isSystem && $0.id != Bundle.main.bundlePath }
    }
    private var topCPU: VitalsApp? { others.filter { $0.cpu >= 0.15 }.max { $0.cpu < $1.cpu } }
    private var topMemory: VitalsApp? { others.max { $0.memory < $1.memory } }
}
