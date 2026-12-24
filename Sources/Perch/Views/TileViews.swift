import SwiftUI
import AppKit

/// Renders any tile at the width the layout reserved for it.
/// How much room a widget has, so it can choose what to show — the way a Home Screen
/// widget has small, medium and large layouts.
enum TileFit: Equatable {
    case small    // narrow: the one figure that matters
    case medium   // the standard layout
    case large    // tall: room for history and detail

    init(_ size: CGSize) {
        if size.width < 200 || size.height < 96 { self = .small }
        else if size.height >= 176 { self = .large }
        else { self = .medium }
    }
}

private struct TileSizeKey: EnvironmentKey { static let defaultValue: CGSize? = nil }
extension EnvironmentValues {
    /// The size a widget is being laid out at (nil: its natural size).
    var tileSize: CGSize? {
        get { self[TileSizeKey.self] }
        set { self[TileSizeKey.self] = newValue }
    }
}

struct TileView: View {
    let tile: Tile
    /// Resized: lay out at this size. Nil: the widget's natural size.
    var size: CGSize? = nil
    @EnvironmentObject var prefs: Preferences

    /// Widgets that rearrange themselves for any size. The rest keep their layout and
    /// scale to fit, so nothing is ever cropped or squashed.
    static func adapts(_ tile: Tile) -> Bool {
        switch tile {
        case .system, .network, .speedTest, .batteryHealth, .storage, .health, .vitals, .mac, .today, .agents,
             .clock, .battery, .rings, .media, .shelf,
             .focus, .meeting, .clipboard: return true
        default: return false
        }
    }

    var body: some View {
        let natural = CGSize(width: IslandLayout.width(of: tile, customs: prefs.customWidgets), height: tile.fixedSize?.height ?? 132)
        if let size, size != natural {
            if Self.adapts(tile) {
                content.frame(width: size.width, height: size.height, alignment: .top)
                    .environment(\.tileSize, size)
            } else {
                let k = min(size.width / natural.width, size.height / natural.height)
                content.frame(width: natural.width, height: natural.height, alignment: .top)
                    .scaleEffect(k)
                    .frame(width: size.width, height: size.height)
            }
        } else {
            content.frame(width: natural.width, height: natural.height, alignment: .top)
        }
    }

    private var content: some View {
        Group {
            switch tile {
            case .media: MediaWidget()
            case .calendar: CalendarWidget()
            case .clock: ClockTile()
            case .battery: BatteryTile()
            case .shelf: ShelfWidget()
            case .rings: RingsTile()
            case .smartStack: SmartStackTile()
            case .system: SystemTile()
            case .network: NetworkTile()
            case .speedTest: SpeedTestTile()
            case .batteryHealth: BatteryHealthTile()
            case .storage: StorageTile()
            case .health: HealthTile()
            case .vitals: VitalsTile()
            case .mac: MacTile()
            case .today: TodayTile()
            case .controls: ControlsPanel()
            case .agents: AgentsTile()
            case .focus: FocusTile()
            case .meeting: MeetingTile()
            case .clipboard: ClipboardTile()
            case .custom(let id):
                if let widget = prefs.customWidgets.first(where: { $0.id == id }) {
                    CustomTile(widget: widget)
                }
            }
        }
    }
}

/// Small grey caption shared by the tiles.
private struct TileHeader: View {
    let symbol: String
    let title: String

    var body: some View {
        Label(title, systemImage: symbol)
            .islandLabel(.semibold, size: 10)
            .foregroundStyle(.primary.opacity(0.45))
            .lineLimit(1)
    }
}

// MARK: - Clock

/// Local time in the Mac's (location-driven) time zone, corrected against Apple's time
/// server. Digital in the Lock Screen's style, or the Clock app's face.
struct ClockTile: View {
    @EnvironmentObject var time: TimeService
    @EnvironmentObject var prefs: Preferences
    /// Show this face instead of the chosen one (Settings previews).
    var faceOverride: ClockFace? = nil
    private var face: ClockFace { faceOverride ?? prefs.clockFace }

    var body: some View {
        let smooth = (face == .analog || face == .solar) && prefs.showSeconds
        TimelineView(.animation(minimumInterval: smooth ? 1.0 / 30 : 1)) { _ in
            let now = time.now
            if face != .digital && face != .analog {
                StandByFace(face: face, date: now, timeZone: time.timeZone, showSeconds: prefs.showSeconds)
            } else if face == .analog {
                HStack(spacing: 12) {
                    AnalogClockFace(date: now, timeZone: time.timeZone, showSeconds: prefs.showSeconds)
                        .frame(width: 80, height: 80)
                        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cityName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(now, format: Date.FormatStyle(timeZone: time.timeZone).weekday(.abbreviated))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IslandColors.red)
                        Text(now, format: Date.FormatStyle(timeZone: time.timeZone).day().month(.abbreviated))
                            .font(.system(size: 12, weight: .semibold))
                        Text(TimeZone.gmtOffsetString(time.timeZone.secondsFromGMT(for: now)))
                            .islandLabel(.medium, size: 9).foregroundStyle(.primary.opacity(0.45))
                        Spacer(minLength: 0)
                        if let sync = time.sync {
                            Text("Apple · \(Self.offsetString(sync.offset))")
                                .islandLabel(.medium, size: 8).foregroundStyle(.primary.opacity(0.45))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(cityName.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.primary.opacity(0.5))
                        Spacer(minLength: 0)
                    }
                    weekdayLine(now)
                    Text(now, format: Date.FormatStyle(date: .omitted, time: prefs.showSeconds ? .standard : .shortened, timeZone: time.timeZone))
                        .font(.system(size: prefs.showSeconds ? 30 : 38, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(zoneLine(at: now))
                        .islandLabel(.medium, size: 9)
                        .foregroundStyle(.primary.opacity(0.45))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    syncLine
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Click to flip through faces, like swiping in StandBy.
        .contentShape(Rectangle())
        .onTapGesture { if faceOverride == nil { withAnimation(.island) { prefs.clockFace = prefs.clockFace.next } } }
        .help("Click for the next clock face")
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Next clock face") { if faceOverride == nil { prefs.clockFace = prefs.clockFace.next } }
    }

    private func weekdayLine(_ now: Date) -> some View {
        HStack(spacing: 4) {
            Text(now, format: Date.FormatStyle(timeZone: time.timeZone).weekday(.wide))
                .foregroundStyle(IslandColors.red)
            Text(now, format: Date.FormatStyle(timeZone: time.timeZone).day().month(.wide))
                .foregroundStyle(.primary.opacity(0.8))
        }
        .font(.system(size: 12, weight: .semibold))
        .lineLimit(1)
    }

    private var cityName: String {
        time.timeZone.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "Local time"
    }

    private func zoneLine(at date: Date) -> String {
        let name = time.timeZone.localizedName(for: time.timeZone.isDaylightSavingTime(for: date) ? .daylightSaving : .standard,
                                              locale: .current) ?? time.timeZone.identifier
        return "\(name) · \(TimeZone.gmtOffsetString(time.timeZone.secondsFromGMT(for: date)))"
    }

    @ViewBuilder
    private var syncLine: some View {
        if let sync = time.sync {
            HStack(spacing: 4) {
                Circle().fill(Color(red: 0.30, green: 0.85, blue: 0.39)).frame(width: 5, height: 5)
                Text("\(sync.server) · \(Self.offsetString(sync.offset))")
                    .islandLabel(.medium, size: 8)
                    .foregroundStyle(.primary.opacity(0.5))
                    .lineLimit(1)
            }
        } else if let error = time.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .islandLabel(.medium, size: 8)
                .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.0))
                .lineLimit(1)
        } else {
            Text("Syncing with \(time.server)…")
                .islandLabel(.medium, size: 8)
                .foregroundStyle(.primary.opacity(0.4))
        }
    }

    static func offsetString(_ offset: TimeInterval) -> String {
        let ms = offset * 1000
        if abs(ms) < 1000 { return String(format: "%+.0f ms", ms) }
        return String(format: "%+.2f s", offset)
    }
}

extension TimeZone {
    /// "GMT+5:30" style.
    static func gmtOffsetString(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "+"
        let h = abs(seconds) / 3600
        let m = abs(seconds) % 3600 / 60
        return m == 0 ? "GMT\(sign)\(h)" : "GMT\(sign)\(h):\(String(format: "%02d", m))"
    }
}

// MARK: - Battery

struct BatteryTile: View {
    @EnvironmentObject var power: PowerModel
    @ObservedObject private var vitals = VitalsMonitor.shared
    @Environment(\.tileSize) private var tileSize

    /// How long it lasts, rather than only where it's plugged.
    private var status: String {
        if !power.hasBattery { return "Power Adapter" }
        if power.isCharging { return power.percentage >= 100 ? "Charged" : "Charging" }
        if let m = vitals.context.minutesLeft, vitals.context.onBattery { return "\(VitalsEngine.format(Double(m) * 60)) left" }
        return "On Battery"
    }

    var body: some View {
        VStack(spacing: 8) {
            BatteryRing(level: Double(power.percentage) / 100, charging: power.isCharging,
                        diameter: min(max((tileSize?.height ?? 132) - 70, 40), 120))
            Text(power.hasBattery ? "\(power.percentage)%" : "AC")
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(status)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(power.isCharging ? IslandColors.green : (power.percentage <= 20 && power.hasBattery ? IslandColors.red : .primary.opacity(0.5)))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Custom

struct CustomTile: View {
    let widget: CustomWidget

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            TileHeader(symbol: widget.symbol, title: widget.name)
            switch widget.kind {
            case .note: NoteBody(text: widget.text)
            case .worldClock: WorldClockBody(zoneID: widget.text)
            case .countdown: CountdownBody(target: widget.date)
            case .launcher: LauncherBody(target: widget.text, symbol: widget.symbol)
            case .script: ScriptBody(command: widget.text, refresh: widget.refresh)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoteBody: View {
    let text: String
    var body: some View {
        Text(text.isEmpty ? "Empty note" : text)
            .islandLabel(.medium, size: 12)
            .foregroundStyle(.primary.opacity(text.isEmpty ? 0.4 : 0.9))
            .fixedSize(horizontal: false, vertical: true)
            .lineLimit(6)
    }
}

private struct WorldClockBody: View {
    let zoneID: String
    @EnvironmentObject var time: TimeService

    var body: some View {
        let zone = TimeZone(identifier: zoneID) ?? .current
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = time.now
            VStack(alignment: .leading, spacing: 3) {
                Text(now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text(now, format: Date.FormatStyle(timeZone: zone).weekday(.abbreviated).day().month(.abbreviated))
                    .islandLabel(.medium, size: 10)
                    .foregroundStyle(.primary.opacity(0.65))
                Text(difference(zone, at: now))
                    .islandLabel(.medium, size: 9)
                    .foregroundStyle(.primary.opacity(0.45))
            }
        }
    }

    private func difference(_ zone: TimeZone, at date: Date) -> String {
        let delta = zone.secondsFromGMT(for: date) - time.timeZone.secondsFromGMT(for: date)
        if delta == 0 { return "Same time as here" }
        let h = abs(delta) / 3600, m = abs(delta) % 3600 / 60
        let span = m == 0 ? "\(h)h" : "\(h)h \(m)m"
        return delta > 0 ? "\(span) ahead" : "\(span) behind"
    }
}

private struct CountdownBody: View {
    let target: Date
    @EnvironmentObject var time: TimeService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = target.timeIntervalSince(time.now)
            VStack(alignment: .leading, spacing: 3) {
                Text(remaining > 0 ? Self.format(remaining) : "Done")
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(target, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                    .islandLabel(.medium, size: 10)
                    .foregroundStyle(.primary.opacity(0.55))
            }
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        let d = s / 86_400, h = s % 86_400 / 3600, m = s % 3600 / 60, sec = s % 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        return String(format: "%02d:%02d:%02d", h, m, sec)
    }
}

private struct LauncherBody: View {
    let target: String
    let symbol: String

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 34, height: 34)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.primary.opacity(0.12)))
                }
                Text(label)
                    .islandLabel(.semibold, size: 11)
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }

    private var url: URL? {
        if target.hasPrefix("/") { return URL(fileURLWithPath: target) }
        return URL(string: target)
    }

    private var icon: NSImage? {
        guard let url, url.isFileURL else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private var label: String {
        guard let url else { return "Set a link or app" }
        if url.isFileURL { return url.deletingPathExtension().lastPathComponent }
        return url.host ?? target
    }

    private func open() {
        if let url { NSWorkspace.shared.open(url) }
    }
}

private struct ScriptBody: View {
    let command: String
    let refresh: Double
    @StateObject private var runner = ScriptRunner()

    var body: some View {
        Text(runner.output.isEmpty ? "Running…" : runner.output)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.primary.opacity(runner.failed ? 0.5 : 0.85))
            .lineLimit(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { runner.start(command: command, every: refresh) }
            .onDisappear { runner.stop() }
            .onChange(of: command) { runner.start(command: command, every: refresh) }
    }
}

/// Runs a user's shell command while its tile is on screen, and keeps the last output.
final class ScriptRunner: ObservableObject {
    @Published private(set) var output = ""
    @Published private(set) var failed = false
    private var timer: Timer?
    private var process: Process?

    func start(command: String, every interval: Double) {
        stop()
        run(command)
        timer = Timer.scheduledTimer(withTimeInterval: max(interval, 2), repeats: true) { [weak self] _ in
            self?.run(command)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        process?.terminate()
        process = nil
    }

    private func run(_ command: String) {
        guard process == nil, !command.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            self.process = process
            // Drain the pipe while it runs so a chatty command can't fill it and stall.
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(decoding: data.prefix(4000), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    self?.output = text.isEmpty ? "(no output)" : text
                    self?.failed = process.terminationStatus != 0
                    if self?.process === process { self?.process = nil }
                }
            }
            // Never let a hung command pile up behind the island.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak process] in
                if process?.isRunning == true { process?.terminate() }
            }
        } catch {
            output = error.localizedDescription
            failed = true
        }
    }
}

// MARK: - StandBy faces

/// The StandBy-inspired faces: Float, Solar, Big and Night.
struct StandByFace: View {
    let face: ClockFace
    let date: Date
    let timeZone: TimeZone
    var showSeconds = false

    private var hour: String { date.formatted(Date.FormatStyle(timeZone: timeZone).hour(.defaultDigits(amPM: .omitted))) }
    private var minute: String { date.formatted(Date.FormatStyle(timeZone: timeZone).minute(.twoDigits)) }

    var body: some View {
        switch face {
        case .float: float
        case .solar: solar
        case .big: big(night: false)
        case .night: big(night: true)
        default: EmptyView()
        }
    }

    /// Puffy, colourful numerals stacked hour over minute.
    private var float: some View {
        VStack(spacing: -22) {
            Text(hour).foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.25), Color(red: 1, green: 0.38, blue: 0.42)],
                                                      startPoint: .top, endPoint: .bottom))
            Text(minute).foregroundStyle(LinearGradient(colors: [Color(red: 0.45, green: 0.78, blue: 1), Color(red: 0.62, green: 0.45, blue: 1)],
                                                        startPoint: .top, endPoint: .bottom))
        }
        .font(.system(size: 64, weight: .black))
        .monospacedDigit()
        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
        .contentTransition(.numericText())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// An analog face lit by a sun that sits at the hour.
    private var solar: some View {
        let a = AnalogClockFace.angles(date, timeZone)
        return GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let r = d / 2
            let sunAngle = Angle.degrees(a.hour.degrees - 90)
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(red: 0.12, green: 0.16, blue: 0.32), Color(red: 0.03, green: 0.04, blue: 0.09)],
                                             center: .center, startRadius: 2, endRadius: r))
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.85, blue: 0.4), Color(red: 1, green: 0.45, blue: 0.15).opacity(0.7), .clear],
                                         center: .center, startRadius: 1, endRadius: r * 0.55))
                    .frame(width: r * 1.1, height: r * 1.1)
                    .offset(x: cos(sunAngle.radians) * r * 0.55, y: sin(sunAngle.radians) * r * 0.55)
                    .blendMode(.screen)
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(Color.white.opacity(i % 3 == 0 ? 0.8 : 0.35))
                        .frame(width: i % 3 == 0 ? 2 : 1.2, height: d * 0.06)
                        .offset(y: -r * 0.86)
                        .rotationEffect(.degrees(Double(i) * 30))
                }
                hand(width: 3, length: r * 0.5, angle: a.hour)
                hand(width: 2, length: r * 0.75, angle: a.minute)
                if showSeconds { hand(width: 1, length: r * 0.82, angle: a.second, color: Color(red: 1, green: 0.6, blue: 0.2)) }
                Circle().fill(Color.white).frame(width: 5, height: 5)
            }
            .frame(width: d, height: d)
            .clipShape(Circle())
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(4)
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Angle, color: Color = .white) -> some View {
        Capsule().fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(angle)
    }

    /// Huge thin digits; Night is the same in dim red, kind to dark rooms.
    private func big(night: Bool) -> some View {
        let tint: Color = night ? Color(red: 1, green: 0.22, blue: 0.16) : .primary
        return VStack(spacing: 0) {
            HStack(spacing: 5) {
                Text(date, format: Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated))
                    .foregroundStyle(night ? tint : Color(red: 1, green: 0.27, blue: 0.23))
                Text(date, format: Date.FormatStyle(timeZone: timeZone).day().month(.abbreviated))
                    .foregroundStyle(tint.opacity(night ? 0.8 : 0.7))
            }
            .font(.system(size: 12, weight: .semibold))
            Text("\(hour):\(minute)")
                .font(.system(size: 64, weight: .ultraLight))
                .monospacedDigit()
                .foregroundStyle(tint.opacity(night ? 0.9 : 1))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
