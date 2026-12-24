import SwiftUI

/// The Focus widget: a ring and the time left, with Start / Pause / Stop, and today's blocks.
struct FocusTile: View {
    @ObservedObject private var focus = FocusController.shared
    @ObservedObject private var center = ActivityCenter.shared
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var options = WidgetOptions.shared
    @Environment(\.tileSize) private var tileSize

    private var fit: TileFit { tileSize.map(TileFit.init) ?? .medium }
    private var block: LiveActivity? { center.activities.first { $0.kind == .pomodoro } }
    private var minutes: Int { Int(prefs.pomodoroFocusMinutes.rounded()) }

    var body: some View {
        // The minute tick keeps "today" right across midnight; it only runs while the tile is on screen.
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            VStack(spacing: 6) {
                switch fit {
                case .small: small
                case .medium: medium
                case .large: large
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: sizes

    private var small: some View {
        VStack(spacing: 6) {
            ring(diameter: min(max((tileSize?.height ?? 132) - 60, 36), 80))
            controls(compact: true)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            ring(diameter: min(max((tileSize?.height ?? 132) - 40, 50), 100))
            VStack(alignment: .leading, spacing: 8) {
                Text(headline).islandLabel(.semibold, size: 12).lineLimit(1)
                controls(compact: false)
                Text(todayLine).islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
    }

    private var large: some View {
        VStack(spacing: 10) {
            medium
            HStack(spacing: 5) {
                ForEach(0..<min(max(focus.todayCount, 0), 12), id: \.self) { _ in
                    Circle().fill(IslandColors.red).frame(width: 8, height: 8)
                }
                if focus.todayCount == 0 {
                    Text("No blocks yet today").islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.45))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(todayLine)
            Text(dndLine).islandLabel(.medium, size: 10).foregroundStyle(.primary.opacity(0.55)).lineLimit(2)
                .multilineTextAlignment(.center)
            if focus.offPending { turnOffPill }
        }
        .padding(.horizontal, 12)
    }

    // MARK: parts

    private func ring(diameter: Double) -> some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 6)
            Circle().trim(from: 0, to: block?.progress ?? 0)
                .stroke(IslandColors.red, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(block?.value ?? "\(minutes)m")
                .font(.system(size: max(diameter * 0.24, 11), weight: .semibold))
                .monospacedDigit()
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(block.map { "\($0.title), \($0.value) left" } ?? "No focus block running")
    }

    @ViewBuilder
    private func controls(compact: Bool) -> some View {
        if let block {
            HStack(spacing: 8) {
                pill(block.paused ? "Resume" : "Pause", symbol: block.paused ? "play.fill" : "pause.fill") { focus.pause() }
                if !compact { pill("Stop", symbol: "stop.fill") { focus.stop() } }
            }
        } else {
            pill("Start \(minutes) min focus", symbol: "play.fill") { focus.start() }
        }
    }

    private func pill(_ title: String, symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).islandLabel(.semibold, size: 11).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Capsule().fill(Color.primary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var turnOffPill: some View { pill("Turn Off Do Not Disturb", symbol: "moon.slash") { focus.turnOffDoNotDisturb() } }

    private var headline: String {
        guard let block else { return focus.note ?? "Ready" }
        return block.paused ? "\(block.title) paused" : block.title
    }

    private var todayLine: String {
        let n = focus.todayCount
        return "Today: \(n) block\(n == 1 ? "" : "s") · \(focus.todayMinutes) min"
    }

    private var dndLine: String {
        if let note = focus.note { return note }
        return options.focusUsesDoNotDisturb ? "Do Not Disturb turns on during a block" : "Do Not Disturb stays as it is"
    }
}
