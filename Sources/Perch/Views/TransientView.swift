import SwiftUI

/// Volume and brightness HUDs, plus system alerts (battery, Bluetooth, focus).
/// Laid out as two side panels around the physical notch.
struct TransientView: View {
    let transient: Transient
    /// Inside an open island there's one row to work with: never stack.
    var singleLine = false
    @EnvironmentObject var state: IslandState

    /// Alerts, charging and devices run their content outward from the camera; the
    /// level HUDs centre theirs.
    private var isAlert: Bool {
        switch transient.kind {
        case .volume, .brightness: return false
        default: return true
        }
    }
    /// Space kept between a wing's content and the camera.
    private let cameraGap: CGFloat = 8

    /// Two wings of exactly equal width either side of the camera. Level HUDs centre
    /// their icon and bar in them, so both sides read as one balanced shape; alerts
    /// run their words outward from the camera.
    private var stacked: (title: String, symbol: String, detail: String, tint: Transient.TintColor)? {
        if !singleLine, case .alert(let symbol, let title, let detail, let tint) = transient.kind,
           Transient.alertIsStacked(title: title, detail: detail) {
            return (title, symbol, detail ?? "", tint)
        }
        return nil
    }

    var body: some View {
        if let s = stacked {
            // Icon and status beside the camera, the name centred underneath it.
            VStack(spacing: 2) {
                GeometryReader { geo in
                    let wing = max((geo.size.width - state.notchSize.width) / 2 - cameraGap, 0)
                    HStack(spacing: 0) {
                        icon(s.symbol, tint: s.tint).frame(width: wing, alignment: .leading)
                        Spacer(minLength: 0)
                        Text(s.detail).islandLabel(.semibold, size: 11).foregroundStyle(color(for: s.tint)).lineLimit(1)
                            .frame(width: wing, alignment: .trailing)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .frame(height: max(state.notchSize.height, 32))
                Text(s.title)
                    .islandLabel(.semibold, size: 12)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                    .frame(height: Transient.stackedLine)
            }
        } else {
            wings
        }
    }

    private var wings: some View {
        GeometryReader { geo in
            let wing = max((geo.size.width - state.notchSize.width) / 2 - cameraGap, 0)
            HStack(spacing: 0) {
                leading
                    .frame(width: wing, alignment: isAlert ? .leading : .center)
                Spacer(minLength: 0)
                trailing(width: wing)
                    .frame(width: wing, alignment: isAlert ? .trailing : .center)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: max(state.notchSize.height, 36))
    }

    @ViewBuilder
    private var leading: some View {
        switch transient.kind {
        case .volume(_, let muted):
            icon(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", tint: .neutral)
        case .brightness:
            icon("sun.max.fill", tint: .neutral)
        case .alert(let symbol, let title, _, let tint):
            HStack(spacing: 7) {
                icon(symbol, tint: tint)
                Text(title)
                    .islandLabel(.semibold, size: 11)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        case .charging(let percent, _):
            HStack(spacing: 8) {
                FillingBattery(level: Double(percent) / 100)
                Text("Charging").islandLabel(.semibold, size: 11).foregroundStyle(.primary).lineLimit(1)
            }
        case .device(let name, let symbol, _):
            HStack(spacing: 7) {
                ConnectingGlyph(symbol: symbol)
                Text(name).islandLabel(.semibold, size: 11).foregroundStyle(.primary).lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func trailing(width: CGFloat) -> some View {
        switch transient.kind {
        case .volume(let level, let muted):
            LevelBar(value: muted ? 0 : level, width: min(76, width - 16))
        case .brightness(let level):
            LevelBar(value: level, width: min(76, width - 16))
        case .charging(let percent, let minutes):
            HStack(spacing: 4) {
                Text("\(percent)%").islandLabel(.semibold, size: 12).foregroundStyle(color(for: .green)).monospacedDigit()
                if let m = minutes, m > 0, percent < 100 {
                    Text("· full in \(m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m")")
                        .islandLabel(.medium, size: 11).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                }
            }
        case .device(_, _, let batteries):
            HStack(spacing: 8) {
                ForEach(batteries, id: \.self) { b in MiniBatteryRing(battery: b) }
            }
        case .alert(_, _, let detail, let tint):
            if let detail {
                Text(detail)
                    .islandLabel(.semibold, size: 11)
                    .foregroundStyle(color(for: tint))
                    .lineLimit(1)
            } else {
                EmptyView()
            }
        }
    }

    private func icon(_ symbol: String, tint: Transient.TintColor) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color(for: tint))
            .frame(width: 20, height: 20)
            .transition(.scale.combined(with: .opacity))
    }

    private func color(for tint: Transient.TintColor) -> Color {
        switch tint {
        case .neutral: return .primary
        case .green: return Color(red: 0.30, green: 0.85, blue: 0.39)
        case .yellow: return Color(red: 1.0, green: 0.80, blue: 0.0)
        case .red: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .blue: return Color(red: 0.20, green: 0.60, blue: 1.0)
        }
    }
}

struct LevelBar: View {
    let value: Double
    var width: CGFloat = 76

    var body: some View {
        GeometryReader { geo in
            // The fill is a plain bar clipped by the track, so 0 is truly empty and every
            // other level still has rounded ends (as in Control Center).
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.20))
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: geo.size.width * CGFloat(min(max(value, 0), 1)))
            }
            .clipShape(Capsule())
        }
        .frame(width: max(width, 20), height: 5)
        .animation(.islandFast, value: value)
    }
}

/// Small observable wrapper so SwiftUI can show live battery state.
final class PowerModel: ObservableObject {
    @Published var percentage: Int = 100
    @Published var isCharging: Bool = false
    @Published var hasBattery: Bool = false

    var symbol: String {
        guard hasBattery else { return "powerplug" }
        if isCharging { return "battery.100.bolt" }
        switch percentage {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    func update(from snapshot: PowerService.Snapshot) {
        percentage = snapshot.percentage
        isCharging = snapshot.isCharging || snapshot.isPluggedIn
        hasBattery = snapshot.hasBattery
    }
}

/// The charging animation: the battery fills up to its level, then the bolt pops in.
private struct FillingBattery: View {
    let level: Double
    @State private var shown: Double = 0
    @State private var bolt = false

    var body: some View {
        BatteryGlyph(level: shown, charging: bolt, width: 26)
            .onAppear {
                withAnimation(.easeOut(duration: 0.9)) { shown = level }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { bolt = true }
                }
            }
    }
}

/// A device arriving: its icon pops in with a little bounce.
private struct ConnectingGlyph: View {
    let symbol: String
    @State private var arrived = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 20, height: 20)
            .scaleEffect(arrived ? 1 : 0.3)
            .opacity(arrived ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { arrived = true } }
    }
}

/// One battery as a small ring with its level — AirPods get one per earbud and the case.
struct MiniBatteryRing: View {
    let battery: DeviceBattery
    @State private var shown: Double = 0

    private var tint: Color {
        battery.percent <= 20 ? Color(red: 1, green: 0.27, blue: 0.23) : Color(red: 0.30, green: 0.85, blue: 0.39)
    }

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle().stroke(tint.opacity(0.25), lineWidth: 2.4)
                Circle().trim(from: 0, to: shown).stroke(tint, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(battery.label).font(.system(size: 7, weight: .bold)).foregroundStyle(.primary.opacity(0.8))
            }
            .frame(width: 18, height: 18)
            Text("\(battery.percent)").islandLabel(.semibold, size: 10).foregroundStyle(.primary).monospacedDigit()
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { shown = Double(battery.percent) / 100 } }
    }
}
