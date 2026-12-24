import SwiftUI

extension Transient.TintColor {
    var color: Color {
        switch self {
        case .neutral: return .primary
        case .green: return Color(red: 0.30, green: 0.85, blue: 0.39)
        case .yellow: return Color(red: 1.0, green: 0.80, blue: 0.0)
        case .red: return Color(red: 1.0, green: 0.27, blue: 0.23)
        case .blue: return Color(red: 0.20, green: 0.60, blue: 1.0)
        }
    }
}

/// An activity's icon inside its progress ring — the Dynamic Island's compact leading view.
struct ActivityGlyph: View {
    let activity: LiveActivity
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            if let p = activity.progress {
                Circle().stroke(activity.tint.color.opacity(0.25), lineWidth: 2.2)
                Circle().trim(from: 0, to: p)
                    .stroke(activity.tint.color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.9), value: p)
            }
            if activity.kind == .recording {
                RecordingDot()
            } else {
                Image(systemName: activity.symbol)
                    .font(.system(size: size * (activity.progress == nil ? 0.72 : 0.48), weight: .bold))
                    .foregroundStyle(activity.tint.color)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A red dot that breathes, as macOS shows while recording.
private struct RecordingDot: View {
    @State private var on = false
    var body: some View {
        Circle().fill(Transient.TintColor.red.color)
            .frame(width: 10, height: 10)
            .opacity(on ? 1 : 0.35)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { on = true } }
    }
}

/// The resting island while an activity runs: glyph on the left wing, live value on the
/// right — sized to fit, outer edges pinned, like every compact layout in Perch.
struct ActivityCompactView: View {
    let activity: LiveActivity
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var center: ActivityCenter
    private var hidden: Bool { activity.personal && PersonalShield.hides(state.quiet) }

    var body: some View {
        GeometryReader { geo in
            let wing = max((geo.size.width - state.notchSize.width) / 2 - 8, 0)
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    ActivityGlyph(activity: activity)
                    if center.others > 0 {
                        Text("+\(center.others)").islandLabel(.bold, size: 9).foregroundStyle(.primary.opacity(0.55))
                    }
                }
                .frame(width: wing, alignment: .center)
                Spacer(minLength: 0)
                Group {
                    if hidden {
                        Image(systemName: "lock.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.5))
                            .accessibilityLabel(PersonalShield.text)
                    } else {
                        Text(activity.value)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(activity.paused ? Color.primary.opacity(0.5) : activity.tint.color)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                    }
                }
                .frame(width: wing, alignment: .center)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: max(state.notchSize.height, 32))
        .animation(.islandFast, value: activity.value)
    }
}

/// The activity opened up: what it is, how far along, and its controls.
struct ActivityDetailView: View {
    let activity: LiveActivity
    @EnvironmentObject var state: IslandState
    @EnvironmentObject var center: ActivityCenter
    private var hidden: Bool { activity.personal && PersonalShield.hides(state.quiet) }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: max(state.notchSize.height, 32))
            HStack(spacing: 14) {
                ActivityGlyph(activity: activity, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hidden ? PersonalShield.text : activity.title)
                        .islandLabel(.semibold, size: 13).lineLimit(1).truncationMode(.middle)
                    Text(hidden ? activity.kind.title : (activity.detail ?? activity.kind.title))
                        .islandLabel(.medium, size: 11).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 6)
                if hidden {
                    Image(systemName: "lock.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(.primary.opacity(0.5))
                } else {
                    Text(activity.value)
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .foregroundStyle(activity.tint.color)
                        .contentTransition(.numericText())
                }
            }
            .padding(.top, 8)
            HStack(spacing: 10) {
                controls
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 22)
        .foregroundStyle(.primary)
        .animation(.islandFast, value: activity.value)
    }

    @ViewBuilder
    private var controls: some View {
        // Buttons an activity brings with it (a call's Mute and Leave), for any kind.
        ForEach(hidden ? [] : activity.actions) { a in
            pill(a.title, a.symbol, destructive: a.destructive) { a.perform() }
        }
        switch activity.kind {
        case .call:
            EmptyView()
        case .timer:
            pill("+1 min", "plus") { center.addMinute() }
            pill(activity.paused ? "Resume" : "Pause", activity.paused ? "play.fill" : "pause.fill") { center.toggleTimerPause() }
            pill("Stop", "xmark", destructive: true) { center.cancelTimer(); close() }
        case .pomodoro:
            pill("Skip", "forward.end.fill") { center.skipPomodoroPhase() }
            pill(activity.paused ? "Resume" : "Pause", activity.paused ? "play.fill" : "pause.fill") { center.togglePomodoroPause() }
            pill("End", "xmark", destructive: true) { center.stopPomodoro(); close() }
        case .recording:
            pill("Stop Recording", "stop.fill", destructive: true) { ScreenRecordingWatch.stop(); close() }
        case .download:
            pill("Show in Finder", "folder") {
                NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
            }
        case .airdrop:
            pill("Show in Finder", "folder") {
                let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent(activity.title)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    private func close() { withAnimation(.island) { state.mode = .collapsed } }

    private func pill(_ title: String, _ symbol: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .islandLabel(.semibold, size: 11)
                .foregroundStyle(destructive ? Transient.TintColor.red.color : Color.primary)
                .padding(.horizontal, 12).frame(height: 28)
                .background(Capsule().fill(Color.primary.opacity(destructive ? 0.10 : 0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}

/// The Live Activity as a part you place yourself on any canvas.
struct LiveActivityPart: View {
    @EnvironmentObject var center: ActivityCenter
    var body: some View {
        if let a = center.top {
            HStack(spacing: 6) {
                ActivityGlyph(activity: a, size: 18)
                Text(a.value).font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(a.tint.color).lineLimit(1)
            }
        } else {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.4))
        }
    }
}

/// Start a timer or a Pomodoro from the Controls panel.
struct TimerButtonPart: View {
    @EnvironmentObject var center: ActivityCenter
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        Menu {
            ForEach([1, 3, 5, 10, 15, 25, 45, 60], id: \.self) { m in
                Button("\(m) minute\(m == 1 ? "" : "s")") { center.startTimer(minutes: Double(m)) }
            }
            Divider()
            Button("Pomodoro · \(Int(prefs.pomodoroFocusMinutes)) / \(Int(prefs.pomodoroBreakMinutes))") { center.startPomodoro() }
            if center.hasTimer { Divider(); Button("Stop Timer") { center.cancelTimer() } }
            if center.hasPomodoro { Button("End Pomodoro") { center.stopPomodoro() } }
        } label: {
            Image(systemName: "timer")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(center.hasTimer || center.hasPomodoro ? Color.white : Color.primary)
                .frame(width: 24, height: 22)
                .background(Circle().fill(center.hasTimer || center.hasPomodoro ? AnyShapeStyle(Color.orange.gradient)
                                                                                 : AnyShapeStyle(Color.primary.opacity(0.14))))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Start a timer or a Pomodoro")
    }
}

/// Like the Batteries widget: the Mac, plus every device Perch knows the level of.
struct DeviceBatteriesPart: View {
    @EnvironmentObject var devices: DeviceBatteries
    @EnvironmentObject var power: PowerModel
    var body: some View {
        HStack(spacing: 8) {
            ring(symbol: "laptopcomputer", percent: power.percentage, charging: power.isCharging)
            ForEach(devices.devices.prefix(3)) { d in
                ring(symbol: d.symbol, percent: d.batteries.map(\.percent).min() ?? 0, charging: false)
                    .help("\(d.name): " + d.batteries.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: ", "))
            }
        }
    }

    private func ring(symbol: String, percent: Int, charging: Bool) -> some View {
        let tint: Color = charging ? Color(red: 0.30, green: 0.85, blue: 0.39)
            : (percent <= 20 ? Color(red: 1, green: 0.27, blue: 0.23) : Color(red: 0.30, green: 0.85, blue: 0.39))
        return ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: 2)
            Circle().trim(from: 0, to: Double(percent) / 100).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: symbol).font(.system(size: 8, weight: .semibold)).foregroundStyle(.primary)
        }
        .frame(width: 20, height: 20)
    }
}

// MARK: - Track change

/// Album art that changes like a record being swapped: the old cover slides off to the
/// right and blurs away, the new one sweeps in from the left and swings into place —
/// hanging from its top edge on a pendulum spring until it settles.
struct TrackArtwork: View {
    var size: CGFloat
    var radius: CGFloat
    @EnvironmentObject var media: MediaController
    @State private var shown: NSImage?
    @State private var key = ""
    /// Going back a track: everything runs the other way.
    @State private var back = false

    var body: some View {
        ZStack {
            ArtworkView(image: shown, size: size, radius: radius)
                .id(key)
                .transition(.asymmetric(insertion: .modifier(active: SwingIn(progress: 0, size: size, back: back),
                                                             identity: SwingIn(progress: 1, size: size, back: back)),
                                        removal: .modifier(active: SlideAway(progress: 1, size: size, back: back),
                                                           identity: SlideAway(progress: 0, size: size, back: back))))
        }
        .frame(width: size, height: size)
        .onAppear { shown = media.artwork; key = media.artworkKey }
        .onChange(of: media.artworkKey) { _, newKey in
            // The direction first, so the cover leaving takes it too; then the swap.
            back = media.trackGoesBack
            MediaLog.note("ANIM size=\(Int(size)) key=\(newKey) back=\(back)")
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.52)) {
                    shown = media.artwork
                    key = newKey
                }
            }
        }
        .onChange(of: media.artwork) { _, image in
            // A sharper copy of this song's cover: swap it in quietly. (A cover for a song
            // that hasn't settled yet waits for the swap.)
            if media.artworkKey == key, media.artworkOwner == key, image != nil { shown = image }
        }
    }
}

/// Next: in from the left. Back: in from the right, swinging the other way.
private struct SwingIn: ViewModifier {
    let progress: CGFloat
    let size: CGFloat
    var back = false
    func body(content: Content) -> some View {
        let d: CGFloat = back ? -1 : 1
        content
            .offset(x: (1 - progress) * -size * 1.3 * d)
            .rotationEffect(.degrees(Double(1 - progress) * -24 * Double(d)), anchor: .top)
            .opacity(Double(min(1, progress * 1.6)))
    }
}

/// Next: off to the right. Back: off to the left.
private struct SlideAway: ViewModifier {
    let progress: CGFloat
    let size: CGFloat
    var back = false
    func body(content: Content) -> some View {
        content
            .offset(x: progress * size * 1.1 * (back ? -1 : 1))
            .scaleEffect(1 - progress * 0.25)
            .blur(radius: progress * 6)
            .opacity(Double(1 - progress))
    }
}

extension View {
    /// Click the song (its title and artist) to go to where it's playing: the app, or the
    /// browser tab. Artwork already does this; now the words do too.
    func opensPlayer(_ media: MediaController, when enabled: Bool = true) -> some View {
        self.contentShape(Rectangle())
            .onTapGesture { if enabled { media.openPlayer() } }
            .help(enabled ? "Open \(media.playerName)" : "")
            .accessibilityAddTraits(enabled ? .isButton : [])
            .accessibilityHint(enabled ? "Opens \(media.playerName)" : "")
    }
}

/// Title and artist, pushed in from the left on a track change, centred.
struct TrackInfoPart: View {
    var interactive = true
    @EnvironmentObject var media: MediaController

    var body: some View {
        VStack(spacing: 1) {
            Group {
                if interactive {
                    MarqueeText(text: media.shownTitle.isEmpty ? "Not playing" : media.shownTitle,
                                font: .system(size: 12, weight: .semibold), alignment: .center)
                        .frame(height: 15)
                } else {
                    Text(media.shownTitle.isEmpty ? "Song title" : media.shownTitle)
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                }
            }
            Text(media.shownArtist.isEmpty ? media.now.app : media.shownArtist)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.primary.opacity(0.55))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .id(media.shownTitle)
        // Next: in from the left, out to the right; going back, the other way round.
        .transition(.asymmetric(insertion: .move(edge: media.trackGoesBack ? .trailing : .leading).combined(with: .opacity),
                                removal: .move(edge: media.trackGoesBack ? .leading : .trailing).combined(with: .opacity)))
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: media.shownTitle)
        .clipped()
        .opensPlayer(media, when: interactive && media.hasTrack)
    }
}
