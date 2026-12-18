import SwiftUI

// Widgets in the manner of Apple's own: a tinted title with its symbol, one large
// figure that answers the widget's question, and quiet supporting detail. Every
// figure is live; nothing is decorative.

private enum WidgetTint {
    // Decorative: these follow the skin's palette when one is on.
    static var blue: Color { Skin.widgetPalette?[0] ?? Color(red: 0.24, green: 0.56, blue: 1.0) }
    static var teal: Color { Skin.widgetPalette?[1] ?? Color(red: 0.25, green: 0.78, blue: 0.86) }
    static var indigo: Color { Skin.widgetPalette?[0] ?? Color(red: 0.42, green: 0.45, blue: 1.0) }
    static var pink: Color { Skin.widgetPalette?[2] ?? Color(red: 1.0, green: 0.22, blue: 0.40) }
    /// Upload and other secondary figures.
    static var secondary: Color { Skin.widgetPalette?[2] ?? Color(red: 1.0, green: 0.62, blue: 0.20) }
    // Status: fixed, so normal, warning and critical always mean the same thing.
    static let green = Color(red: 0.30, green: 0.85, blue: 0.39)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.20)
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.0)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
}

/// A widget's title: symbol and name in the widget's colour, as on iPhone.
private struct WidgetTitle: View {
    let symbol: String
    let title: String
    let tint: Color
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(title).font(.system(size: 11, weight: .bold))
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.45))
            }
        }
        .foregroundStyle(tint)
        .lineLimit(1)
    }
}

/// A ring gauge with its value in the middle.
private struct Gauge: View {
    let value: Double
    let tint: Color
    let label: String
    var size: CGFloat = 50

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(tint.opacity(0.22), lineWidth: 5)
                Circle().trim(from: 0, to: min(max(value, 0.005), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: value)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: size * 0.3, weight: .semibold)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(width: size, height: size)
            Text(label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary.opacity(0.55))
        }
    }
}

/// A filled sparkline, scaled to its own peak.
private struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var filled = true
    /// A fixed top (e.g. 1 for percentages); otherwise the line scales to its own peak.
    var ceiling: Double? = nil

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let peak = ceiling ?? max(values.max() ?? 1, 1e-9)
            let step = size.width / CGFloat(values.count - 1)
            var line = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: CGFloat(i) * step, y: size.height - size.height * CGFloat(v / peak) * 0.92 - 1)
                i == 0 ? line.move(to: p) : line.addLine(to: p)
            }
            if filled {
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: 0, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.45), tint.opacity(0.02)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The layout a widget should use at its current size.
private struct Fit: DynamicProperty {
    @Environment(\.tileSize) private var size
    var value: TileFit { size.map(TileFit.init) ?? .medium }
    var height: CGFloat { size?.height ?? 132 }
}

/// Keeps the monitor sampling while this widget is on screen.
private struct Monitored: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear { SystemMonitor.shared.attach() }.onDisappear { SystemMonitor.shared.detach() }
    }
}

// MARK: - System

struct SystemTile: View {
    @ObservedObject private var m = SystemMonitor.shared
    @ObservedObject private var vitals = VitalsMonitor.shared
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var state: IslandState
    private let fit = Fit()

    /// How the Mac is doing, in a word or two, for the title.
    private var verdict: (String, Color) {
        if m.thermal == .serious || m.thermal == .critical { return ("Running hot", WidgetTint.red) }
        if m.memoryPressure == .critical { return ("Memory low", WidgetTint.red) }
        if m.memoryPressure == .warning { return ("Memory tight", WidgetTint.orange) }
        if m.cpu > 0.85 { return ("Working hard", WidgetTint.orange) }
        return ("Running well", WidgetTint.green)
    }

    /// The app doing the most, so a busy graph has a name on it.
    private var busiest: VitalsApp? {
        vitals.apps.filter { !$0.isSystem && $0.cpu >= 0.15 && $0.id != Bundle.main.bundlePath }.max { $0.cpu < $1.cpu }
    }

    private func openVitals() {
        guard let page = prefs.shownPageIndex(containing: .tile(.vitals)) else { return }
        vitals.requestedLens = .cpu
        state.show(page: page)
    }

    var body: some View {
        switch fit.value {
        case .small: small
        case .medium: medium(graph: 18)
        case .large: medium(graph: max(fit.height - 132, 30))
        }
    }

    /// Small: the two gauges, nothing else.
    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetTitle(symbol: "cpu", title: "System", tint: WidgetTint.blue)
            HStack(spacing: 12) {
                Gauge(value: m.cpu, tint: WidgetTint.blue, label: "CPU", size: 44)
                Gauge(value: m.memoryTotal > 0 ? m.memoryUsed / m.memoryTotal : 0, tint: pressureTint, label: "Memory", size: 44)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 4)
        .modifier(Monitored())
    }

    private func medium(graph: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                WidgetTitle(symbol: "cpu", title: "System", tint: WidgetTint.blue)
                Text(verdict.0).font(.system(size: 9.5, weight: .bold)).foregroundStyle(verdict.1)
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(Capsule().fill(verdict.1.opacity(0.16)))
            }
            HStack(alignment: .center, spacing: 14) {
                Gauge(value: m.cpu, tint: WidgetTint.blue, label: "CPU")
                Gauge(value: m.memoryTotal > 0 ? m.memoryUsed / m.memoryTotal : 0, tint: pressureTint, label: "Memory")
                VStack(alignment: .leading, spacing: 6) {
                    row("Memory", SystemMonitor.bytes(m.memoryUsed), sub: "of " + SystemMonitor.bytes(m.memoryTotal))
                    row("Pressure", m.memoryPressure.rawValue, tint: pressureTint)
                    row("Thermal", thermal.0, tint: thermal.1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Sparkline(values: m.cpuHistory, tint: WidgetTint.blue, ceiling: 1).frame(height: graph)
                .overlay(alignment: .topLeading) {
                    Text(busiest.map { "\($0.name) is busiest · \(Int(($0.cpu * 100).rounded()))%" } ?? uptime)
                        .font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.55))
                        .lineLimit(1).offset(y: -1)
                }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: openVitals)
        .help("See which apps use it, in Vitals")
        .padding(.top, 4)
        .modifier(Monitored())
    }

    private var pressureTint: Color {
        switch m.memoryPressure { case .normal: return WidgetTint.green; case .warning: return WidgetTint.yellow; case .critical: return WidgetTint.red }
    }

    private var thermal: (String, Color) {
        switch m.thermal {
        case .nominal: return ("Cool", WidgetTint.green)
        case .fair: return ("Warm", WidgetTint.yellow)
        case .serious: return ("Hot", WidgetTint.orange)
        case .critical: return ("Throttling", WidgetTint.red)
        @unknown default: return ("—", .primary)
        }
    }

    private var uptime: String {
        let s = Int(ProcessInfo.processInfo.systemUptime)
        return s >= 86_400 ? "Up \(s / 86_400)d \(s % 86_400 / 3600)h" : "Up \(s / 3600)h \(s % 3600 / 60)m"
    }

    private func row(_ label: String, _ value: String, sub: String? = nil, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(.system(size: 8, weight: .bold)).tracking(0.4)
                .foregroundStyle(.primary.opacity(0.45))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(tint)
                if let sub { Text(sub).font(.system(size: 9, weight: .medium)).foregroundStyle(.primary.opacity(0.45)) }
            }
            .lineLimit(1)
        }
    }
}

// MARK: - Network

struct NetworkTile: View {
    @ObservedObject private var m = SystemMonitor.shared
    private let fit = Fit()

    var body: some View {
        if fit.value == .small { small } else { full }
    }

    /// Small: down and up, stacked, with a short graph.
    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetTitle(symbol: m.wifi == nil ? "network" : "wifi", title: "Network", tint: WidgetTint.teal)
            figure("arrow.down", SystemMonitor.rate(m.download), WidgetTint.teal, size: 20)
            figure("arrow.up", SystemMonitor.rate(m.upload), WidgetTint.secondary, size: 14)
            Sparkline(values: m.downloadHistory, tint: WidgetTint.teal).frame(maxHeight: .infinity)
        }
        .padding(.top, 4)
        .modifier(Monitored())
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetTitle(symbol: m.wifi == nil ? "network" : "wifi", title: "Network", tint: WidgetTint.teal, trailing: linkLine ?? signalWord)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                figure("arrow.down", SystemMonitor.rate(m.download), WidgetTint.teal)
                figure("arrow.up", SystemMonitor.rate(m.upload), WidgetTint.secondary)
                Spacer(minLength: 0)
            }
            ZStack {
                Sparkline(values: m.downloadHistory, tint: WidgetTint.teal)
                Sparkline(values: m.uploadHistory, tint: WidgetTint.secondary, filled: false).opacity(0.85)
            }
            .frame(height: fit.value == .large ? max(fit.height - 92, 40) : 40)
            if let w = m.wifi {
                HStack(spacing: 6) {
                    SignalBars(bars: w.bars)
                    Text("\(w.band) · \(Int(w.rate)) Mb/s link · \(useFor(w))")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(w.rssi < -70 ? WidgetTint.orange : .primary.opacity(0.55))
                        .lineLimit(1)
                        .help("Signal \(w.rssi) dBm")
                }
            }
        }
        .padding(.top, 4)
        .modifier(Monitored())
    }

    private var linkLine: String? { m.wifi == nil ? "Ethernet" : nil }

    private var signalWord: String? {
        guard let w = m.wifi else { return nil }
        return w.rssi >= -60 ? "Strong signal" : w.rssi >= -70 ? "Good signal" : "Weak signal"
    }

    /// What this connection is good for, which says more than a dBm figure.
    private func useFor(_ w: SystemMonitor.WiFi) -> String {
        w.rssi >= -60 ? "good for video calls" : w.rssi >= -70 ? "fine for most things" : "move closer for calls"
    }

    private func figure(_ symbol: String, _ r: (value: String, unit: String), _ tint: Color, size: CGFloat = 24) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
            Text(r.value).font(.system(size: size, weight: .semibold)).monospacedDigit()
                .contentTransition(.numericText())
            Text(r.unit).font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
        }
        .animation(.easeOut(duration: 0.3), value: r.value)
    }
}

/// Wi-Fi strength in four bars, like the menu bar.
private struct SignalBars: View {
    let bars: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < bars ? Color.primary : Color.primary.opacity(0.22))
                    .frame(width: 3, height: CGFloat(4 + i * 2))
            }
        }
    }
}

// MARK: - Speed Test

struct SpeedTestTile: View {
    @ObservedObject private var test = SpeedTest.shared
    private let fit = Fit()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetTitle(symbol: "speedometer", title: "Speed Test", tint: WidgetTint.green,
                        trailing: test.running ? "Testing…" : test.last.map { $0.date.formatted(.relative(presentation: .named)) })
            if test.running {
                RunningDial().frame(maxWidth: .infinity).frame(height: 70)
            } else if let r = test.last {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(mbps(r.download)).font(.system(size: fit.value == .small ? 26 : (fit.value == .large ? 44 : 34),
                                                         weight: .semibold)).monospacedDigit()
                    Text("Mb/s down").font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                }
                if fit.value != .small {
                    Text(goodFor(r.download)).font(.system(size: 10, weight: .semibold)).foregroundStyle(WidgetTint.green).lineLimit(1)
                }
                if fit.value != .small { HStack(spacing: 12) {
                    detail("arrow.up", mbps(r.upload) + " Mb/s", WidgetTint.secondary)
                    if let rpm = r.rpm { detail("arrow.triangle.2.circlepath", responsiveness(rpm), WidgetTint.green) }
                    else if let ms = r.latency { detail("timer", "\(Int(ms)) ms", WidgetTint.green) }
                } } else {
                    detail("arrow.up", mbps(r.upload) + " up", WidgetTint.secondary)
                }
            } else {
                Text(fit.value == .small ? "How fast?" : "How fast is it, really?").font(.system(size: 14, weight: .semibold))
                if fit.value != .small {
                    Text(test.error ?? "Apple's own test — down, up and responsiveness.")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.primary.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
            Button(action: test.run) {
                Label(test.running ? "Testing" : (test.last == nil ? "Run Test" : "Test Again"), systemImage: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 10).frame(height: 22)
                    .background(Capsule().fill(WidgetTint.green.opacity(0.2)))
                    .foregroundStyle(WidgetTint.green)
                    .contentShape(Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
            .disabled(test.running)
        }
        .padding(.top, 4)
    }

    /// What the speed is good for, in words.
    private func goodFor(_ bits: Double) -> String {
        let m = bits / 1_000_000
        if m >= 100 { return "Fast: 4K streams and big downloads" }
        if m >= 25 { return "Good for HD video calls" }
        if m >= 5 { return "OK for calls and browsing" }
        return "Slow: video calls may break up"
    }

    private func mbps(_ bits: Double) -> String {
        let m = bits / 1_000_000
        return m >= 100 ? String(format: "%.0f", m) : String(format: "%.1f", m)
    }

    /// Apple's responsiveness bands, in round trips per minute.
    private func responsiveness(_ rpm: Int) -> String {
        rpm >= 1000 ? "High · \(rpm) RPM" : rpm >= 300 ? "Medium · \(rpm) RPM" : "Low · \(rpm) RPM"
    }

    private func detail(_ symbol: String, _ text: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
    }
}

/// A sweeping speedometer while the test runs.
private struct RunningDial: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let v = 0.5 + 0.42 * sin(t * 2.1) * cos(t * 0.7)
            ZStack {
                Circle().trim(from: 0.15, to: 0.85).stroke(WidgetTint.green.opacity(0.2), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                Circle().trim(from: 0.15, to: 0.15 + 0.7 * v).stroke(WidgetTint.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
            .rotationEffect(.degrees(90))
            .frame(width: 64, height: 64)
        }
    }
}

// MARK: - Battery Health

struct BatteryHealthTile: View {
    @ObservedObject private var m = SystemMonitor.shared
    @EnvironmentObject var power: PowerModel
    private let fit = Fit()

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            WidgetTitle(symbol: power.isCharging ? "battery.100percent.bolt" : "battery.100percent",
                        title: fit.value == .small ? "Battery" : "Battery Health",
                        tint: WidgetTint.green, trailing: fit.value == .small ? nil : healthWord)
            if let b = m.battery {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(b.health.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                        .font(.system(size: 32, weight: .semibold)).monospacedDigit()
                    Text(fit.value == .small ? "health" : "of its new capacity")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                }
                // Capacity against the 80% Apple counts as healthy.
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule().fill((b.health ?? 1) >= 0.8 ? WidgetTint.green : WidgetTint.orange).frame(width: g.size.width * min(b.health ?? 0, 1))
                        Rectangle().fill(Color.primary.opacity(0.5)).frame(width: 1, height: 8).offset(x: g.size.width * 0.8)
                    }
                }
                .frame(height: 4)
                .help("The mark is 80%, where Apple suggests a service")
                if fit.value == .small {
                    stat("Cycles", b.cycles.map(String.init) ?? "—")
                } else { HStack(spacing: 0) {
                    stat("Cycles", b.cycles.map(String.init) ?? "—")
                    stat("Temp", b.temperature.map { String(format: "%.0f°C", $0) } ?? "—")
                    stat(power.isCharging || power.percentage == 100 ? "Charger" : "Draw",
                         power.isCharging || power.percentage == 100 ? (b.adapterWatts.map { "\($0) W" } ?? "—")
                            : (b.powerDraw.map { String(format: "%.1f W", max($0, 0)) } ?? "—"))
                } }
            } else {
                Text("No battery").font(.system(size: 14, weight: .semibold))
            }
        }
        .padding(.top, 4)
        .modifier(Monitored())
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.system(size: 8, weight: .bold)).tracking(0.4).foregroundStyle(.primary.opacity(0.45))
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var healthWord: String? {
        guard let h = m.battery?.health else { return m.battery?.condition }
        return h >= 0.8 ? "Healthy" : "Service suggested"
    }
}

// MARK: - Storage

struct StorageTile: View {
    @ObservedObject private var m = SystemMonitor.shared
    private let fit = Fit()

    var body: some View {
        let used = m.diskTotal > 0 ? 1 - m.diskFree / m.diskTotal : 0
        VStack(alignment: .leading, spacing: 8) {
            WidgetTitle(symbol: "internaldrive.fill", title: "Storage", tint: WidgetTint.indigo)
            let layout = fit.value == .small ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                             : AnyLayout(HStackLayout(spacing: 14))
            layout {
                ZStack {
                    Circle().stroke(WidgetTint.indigo.opacity(0.22), lineWidth: 7)
                    Circle().trim(from: 0, to: used).stroke(used > 0.9 ? WidgetTint.red : WidgetTint.indigo,
                                                           style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "internaldrive").font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary.opacity(0.7))
                }
                .frame(width: fit.value == .small ? 40 : 58, height: fit.value == .small ? 40 : 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.gb(m.diskFree)).font(.system(size: fit.value == .small ? 18 : 24, weight: .semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text("free of \(Self.gb(m.diskTotal))").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.5))
                    if fit.value != .small {
                        Text(roomLine).font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(m.diskFree < Self.updateRoom ? WidgetTint.orange : WidgetTint.green)
                            .lineLimit(1).padding(.top, 2)
                    }
                }
            }
            if fit.value != .small {
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") { NSWorkspace.shared.open(url) }
                } label: {
                    Label("Manage storage", systemImage: "arrow.up.forward.app")
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(WidgetTint.indigo)
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(WidgetTint.indigo.opacity(0.16)))
                        .contentShape(Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .padding(.top, 4)
        .modifier(Monitored())
    }

    /// About what a macOS update needs free to install.
    static let updateRoom: Double = 25_000_000_000

    private var roomLine: String {
        m.diskFree < VitalsEngine.lowDiskForSwap ? "Almost full: free some space"
            : m.diskFree < Self.updateRoom ? "Updates need about 25 GB" : "Room for updates"
    }

    static func gb(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) }
}

// MARK: - Health

struct HealthTile: View {
    @ObservedObject private var health = HealthSync.shared
    private let fit = Fit()

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            WidgetTitle(symbol: "heart.fill", title: "Activity", tint: WidgetTint.pink,
                        trailing: health.today.map { $0.updated.formatted(date: .omitted, time: .shortened) })
            if let t = health.today, fit.value == .small {
                ActivityRings(values: [ratio(t.move, t.moveGoal ?? 500), ratio(t.exercise, t.exerciseGoal ?? 30), ratio(t.stand, t.standGoal ?? 12)],
                              colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let t = health.today {
                HStack(spacing: 14) {
                    ActivityRings(values: [ratio(t.move, t.moveGoal ?? 500), ratio(t.exercise, t.exerciseGoal ?? 30), ratio(t.stand, t.standGoal ?? 12)],
                                  colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand])
                        .frame(width: 66, height: 66)
                    VStack(alignment: .leading, spacing: 3) {
                        line("MOVE", t.move.map { "\(Int($0))" }, "/\(Int(t.moveGoal ?? 500)) kcal", WatchColors.move)
                        line("EXERCISE", t.exercise.map { "\(Int($0))" }, "/\(Int(t.exerciseGoal ?? 30)) min", WatchColors.exercise)
                        line("STAND", t.stand.map { "\(Int($0))" }, "/\(Int(t.standGoal ?? 12)) hr", WatchColors.stand)
                    }
                }
                HStack(spacing: 12) {
                    if let left = toClose(t) { Text(left).foregroundStyle(WatchColors.move) }
                    if let s = t.steps { Label("\(s.formatted()) steps", systemImage: "figure.walk") }
                    if let h = t.heart { Label("\(h) bpm", systemImage: "heart.fill").foregroundStyle(WidgetTint.pink) }
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.7))
            } else {
                Text(fit.value == .small ? "From iPhone" : "Your rings, from iPhone").font(.system(size: 14, weight: .semibold))
                Text(fit.value == .small ? "Set up in Settings." : "Set it up once in Settings › Live Activities › Health from iPhone.")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.primary.opacity(0.5))
            }
        }
        .padding(.top, 4)
        .onAppear { HealthSync.shared.start() }
    }

    private func ratio(_ v: Double?, _ goal: Double) -> Double { min((v ?? 0) / max(goal, 1), 2) }

    /// What's left to close the Move ring, or that it's closed.
    private func toClose(_ t: HealthSync.Today) -> String? {
        guard let move = t.move else { return nil }
        let left = Int((t.moveGoal ?? 500) - move)
        return left <= 0 ? "Move closed" : "\(left) kcal to close Move"
    }

    private func line(_ label: String, _ value: String?, _ goal: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 8, weight: .bold)).tracking(0.4).foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value ?? "—").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(tint)
                Text(goal).font(.system(size: 9, weight: .semibold)).foregroundStyle(tint.opacity(0.75))
            }
        }
    }
}
