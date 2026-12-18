import SwiftUI
import AppKit

// MARK: - Parts

/// Draws one part. `interactive: false` is used by the editor, where a press means drag.
struct PartView: View {
    let part: Part
    var interactive = true

    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var calendar: CalendarService
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var time: TimeService
    @EnvironmentObject var controls: ControlsModel
    @EnvironmentObject var bus: ActionBus
    @EnvironmentObject var usage: UsageStore

    var body: some View {
        content
            .frame(width: Item.part(part).baseSize(customs: prefs.customWidgets).width,
                   height: Item.part(part).baseSize(customs: prefs.customWidgets).height)
            .foregroundStyle(.primary)
            .allowsHitTesting(interactive)
    }

    @ViewBuilder
    private var content: some View {
        switch part {
        case .lockGlyph:
            LockGlyph()
        case .liveActivity:
            LiveActivityPart()
        case .agents:
            AgentsPart()
                .contentShape(Rectangle())
                .onTapGesture { if interactive { bus.openAgents() } }
                .help("Open AI Agents")
        case .timerButton:
            TimerButtonPart()
        case .deviceBatteries:
            DeviceBatteriesPart()
        case .trackInfo:
            TrackInfoPart(interactive: interactive)
        case .glance:
            GlanceStrip()
                .padding(.horizontal, 10)
                .allowsHitTesting(interactive)
        case .artwork:
            TrackArtwork(size: 20, radius: 5)
                .onTapGesture { media.openPlayer() }
                    .accessibilityElement()
                    .accessibilityLabel("Open \(media.now.app.isEmpty ? "the player" : media.now.app)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { media.openPlayer() }
                .help("Open \(media.now.app.isEmpty ? "the player" : media.now.app)")
        case .title:
            let title = media.shownTitle.isEmpty ? "Not playing" : media.shownTitle
            if interactive {
                MarqueeText(text: title, font: .system(size: 11, weight: .semibold))
                    .frame(height: 14)
                    .opensPlayer(media, when: media.hasTrack)
            } else {
                // Editor previews stay still: a drag handle shouldn't be scrolling.
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: PartPlugin.info(for: part, customs: prefs.customWidgets).width, alignment: .leading)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
            }
        case .previous:
            control("backward.fill", size: 10, action: media.previous)
        case .playPause:
            control(media.isPlaying ? "pause.fill" : "play.fill", size: 13, action: media.playPause)
                .animation(.islandFast, value: media.isPlaying)
        case .next:
            control("forward.fill", size: 10, action: media.next)
        case .visualizer:
            Visualizer(bars: 5, color: media.accent.map { Color(nsColor: $0) } ?? .primary.opacity(0.85))
                .frame(width: 22, height: 15)
        case .clock:
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: time.timeZone))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        case .date:
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                HStack(spacing: 3) {
                    Text(time.now, format: Date.FormatStyle(timeZone: time.timeZone).weekday(.abbreviated))
                        .foregroundStyle(IslandColors.red)
                    Text(time.now, format: Date.FormatStyle(timeZone: time.timeZone).day().month(.abbreviated))
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            }
        case .battery:
            HStack(spacing: 4) {
                Text(power.hasBattery ? "\(power.percentage)%" : "AC")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                BatteryGlyph(level: Double(power.percentage) / 100, charging: power.isCharging, width: 22)
            }
        case .analogClock:
            TimelineView(.animation(minimumInterval: 1.0 / 15)) { _ in
                AnalogClockFace(date: time.now, timeZone: time.timeZone, showSeconds: prefs.showSeconds, showTicks: false)
                    .frame(width: 20, height: 20)
            }
        case .calendarIcon:
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                CalendarIcon(date: time.now, timeZone: time.timeZone, size: 20)
            }
        case .nextEvent:
            if let event = calendar.events.first {
                HStack(spacing: 5) {
                    Circle().fill(Color(hex: event.colorHex)).frame(width: 6, height: 6)
                    Text(event.title).islandLabel(.semibold, size: 11).lineLimit(1)
                    Spacer(minLength: 0)
                }
            } else {
                Image(systemName: "calendar").font(.system(size: 11, weight: .semibold)).opacity(0.5)
            }
        case .volumeSlider:
            ControlSlider(value: controls.muted ? 0 : controls.volume,
                          symbol: Self.volumeSymbol(controls.volume, muted: controls.muted),
                          interactive: interactive) { controls.setVolume($0) }
                onTapSymbol: { controls.toggleMute() }
        case .brightnessSlider:
            ControlSlider(value: controls.brightness, symbol: controls.brightness < 0.4 ? "sun.min.fill" : "sun.max.fill",
                          interactive: interactive) { controls.setBrightness($0) }
        case .keyboardSlider:
            ControlSlider(value: controls.keyboard, symbol: controls.keyboard < 0.05 ? "light.min" : "light.max",
                          interactive: interactive) { controls.setKeyboard($0) }
        case .muteButton:
            ControlButton(symbol: controls.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", on: controls.muted,
                          help: controls.muted ? "Unmute" : "Mute") { controls.toggleMute() }
        case .awakeButton:
            ControlButton(symbol: "cup.and.saucer.fill", on: controls.awake,
                          help: controls.awake ? "Keep Awake is on" : "Keep Mac awake") { controls.toggleAwake() }
        case .darkModeButton:
            ControlButton(symbol: "circle.lefthalf.filled", on: controls.darkMode, help: "Dark Mode") { controls.toggleDarkMode() }
        case .lockButton:
            ControlButton(symbol: "lock.fill", on: false, help: "Lock Screen") { bus.perform(.lockScreen) }
        case .voiceButton:
            ControlButton(symbol: "waveform", on: false, tint: .purple, help: "Voice command") { bus.perform(.voiceCommand) }
        case .editButton:
            ControlButton(symbol: "slider.horizontal.3", on: false, help: "Edit Island") { bus.perform(.editIsland) }
        case .settingsButton:
            ControlButton(symbol: "gearshape.fill", on: false, help: "\(Brand.name) Settings") { bus.perform(.openSettings) }
        case .macRings:
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                let v = RingValues.now(usage: usage, power: power, goalHours: prefs.screenTimeGoal)
                ActivityRings(values: [v.screen, v.day, v.battery],
                              colors: [WatchColors.move, WatchColors.exercise, WatchColors.stand], lineFraction: 0.14)
                    .frame(width: 21, height: 21)
                    .help("Screen \(RingsTile.hm(v.screen * prefs.screenTimeGoal * 3600)) · Day \(Int(v.day * 100))% · Battery \(power.percentage)%")
            }
        case .batteryGauge:
            CircularComplication(value: Double(power.percentage) / 100, symbol: power.isCharging ? "bolt.fill" : "battery.100",
                                 label: "\(power.percentage)", tint: power.isCharging ? IslandColors.green : (power.percentage <= 20 ? IslandColors.red : .primary))
                .frame(width: 22, height: 22)
        case .volumeGauge:
            CircularComplication(value: controls.muted ? 0 : controls.volume, symbol: Self.volumeSymbol(controls.volume, muted: controls.muted),
                                 label: "\(Int((controls.muted ? 0 : controls.volume) * 100))", tint: .primary)
                .frame(width: 22, height: 22)
                .onAppear { controls.watch() }.onDisappear { controls.unwatch() }
        case .brightnessGauge:
            CircularComplication(value: controls.brightness, symbol: "sun.max.fill",
                                 label: "\(Int(controls.brightness * 100))", tint: .yellow)
                .frame(width: 22, height: 22)
                .onAppear { controls.watch() }.onDisappear { controls.unwatch() }
        case .suggestedApp:
            if let app = usage.suggestion {
                Button { usage.launch(app) } label: {
                    Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                }
                .buttonStyle(ScaleButtonStyle())
                .help("Suggested: \(app.name) — you usually use it around now")
            } else {
                Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).opacity(0.4)
            }
        case .custom(let id):
            if let widget = prefs.customWidgets.first(where: { $0.id == id }) {
                CustomPart(widget: widget)
            }
        }
    }

    static func volumeSymbol(_ v: Double, muted: Bool) -> String {
        if muted || v < 0.01 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffectIfAvailable)
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityLabel(SpokenName.of(symbol))
    }
}

/// A padlock that plays the moment it's part of: springs open on unlock, snaps shut on lock.
private struct LockGlyph: View {
    @EnvironmentObject var state: IslandState
    @State private var open = false

    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 13, weight: .semibold))
            .contentTransition(.symbolEffectIfAvailable)
            .frame(width: 22, height: 22)
            .onAppear {
                switch state.moment {
                case .unlock:
                    open = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { open = true }
                    }
                case .lock:
                    open = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { open = false }
                    }
                case nil:
                    open = false
                }
            }
    }
}

/// Your own widgets, shrunk to fit a wing.
private struct CustomPart: View {
    let widget: CustomWidget
    @EnvironmentObject var time: TimeService
    @StateObject private var runner = ScriptRunner()

    var body: some View {
        switch widget.kind {
        case .launcher:
            Button {
                let target = widget.text
                if let url = target.hasPrefix("/") ? URL(fileURLWithPath: target) : URL(string: target) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                if widget.text.hasPrefix("/") {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: widget.text)).resizable().frame(width: 20, height: 20)
                } else {
                    Image(systemName: widget.symbol).font(.system(size: 12, weight: .semibold))
                }
            }
            .buttonStyle(ScaleButtonStyle())
            .help(widget.name)
        case .note:
            Image(systemName: widget.symbol)
                .font(.system(size: 12, weight: .semibold))
                .help(widget.text.isEmpty ? widget.name : widget.text)
        case .worldClock:
            let zone = TimeZone(identifier: widget.text) ?? .current
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack(spacing: 4) {
                    Text(Self.cityCode(zone))
                        .islandLabel(.semibold, size: 9)
                        .foregroundStyle(.primary.opacity(0.55))
                    Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
                        .islandLabel(.semibold, size: 11)
                        .monospacedDigit()
                }
            }
        case .countdown:
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let left = widget.date.timeIntervalSince(time.now)
                Label(left > 0 ? Self.short(left) : "Done", systemImage: widget.symbol)
                    .islandLabel(.semibold, size: 11)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        case .script:
            Text(runner.output.split(separator: "\n").first.map(String.init) ?? "…")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear { runner.start(command: widget.text, every: widget.refresh) }
                .onDisappear { runner.stop() }
        }
    }

    static func cityCode(_ zone: TimeZone) -> String {
        let city = zone.identifier.split(separator: "/").last.map(String.init) ?? zone.identifier
        return String(city.replacingOccurrences(of: "_", with: "").prefix(3)).uppercased()
    }

    static func short(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        if s >= 86_400 { return "\(s / 86_400)d \(s % 86_400 / 3600)h" }
        if s >= 3600 { return "\(s / 3600)h \(s % 3600 / 60)m" }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension ContentTransition {
    /// Symbol replacement morph on macOS 14+, a plain cross-fade before that.
    static var symbolEffectIfAvailable: ContentTransition {
        if #available(macOS 14.0, *) { return .symbolEffect(.replace) }
        return .opacity
    }
}


// MARK: - Control Center pieces

/// Control Center's slider: a capsule that fills from the left, the symbol riding inside.
/// Drag anywhere on it, scroll over it, or click a point to jump there.
struct ControlSlider: View {
    let value: Double
    let symbol: String
    var interactive = true
    let onChange: (Double) -> Void
    var onTapSymbol: (() -> Void)?

    @EnvironmentObject private var controls: ControlsModel
    @State private var dragging = false

    init(value: Double, symbol: String, interactive: Bool = true,
         onChange: @escaping (Double) -> Void, onTapSymbol: (() -> Void)? = nil) {
        self.value = value; self.symbol = symbol; self.interactive = interactive
        self.onChange = onChange; self.onTapSymbol = onTapSymbol
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .leading) {
                // A plain bar clipped by the track: empty at 0, rounded at every other level.
                Capsule().fill(Color.primary.opacity(0.14))
                Rectangle()
                    .fill(Color.primary.opacity(0.92))
                    .frame(width: w * CGFloat(min(max(value, 0), 1)))
                    .animation(dragging ? nil : .islandFast, value: value)
                    .clipShape(Capsule().size(width: w, height: h))
                Image(systemName: symbol)
                    .font(.system(size: h * 0.48, weight: .semibold))
                    // Dark on the fill once the fill reaches past the symbol, light on the track before.
                    .foregroundStyle(w * value >= h * 0.7 ? AnyShapeStyle(.background) : AnyShapeStyle(Color.primary.opacity(0.8)))
                    .frame(width: h, height: h)
                    .contentTransition(.symbolEffectIfAvailable)
                    .onTapGesture { onTapSymbol?() }
            }
            .scaleEffect(y: dragging ? 1.12 : 1, anchor: .center)
            .animation(.islandFast, value: dragging)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        onChange(Double(min(max(g.location.x / w, 0), 1)))
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .onAppear { controls.watch() }
        .onDisappear { controls.unwatch() }
        .allowsHitTesting(interactive)
        // VoiceOver: one adjustable control ("Volume, 40 percent"); swipe up or down to change.
        .accessibilityElement()
        .accessibilityLabel(SpokenName.of(symbol) == "Mute" || SpokenName.of(symbol) == "Unmute" ? "Volume" : SpokenName.of(symbol))
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            let step = 1.0 / 16
            switch direction {
            case .increment: onChange(min(value + step, 1))
            case .decrement: onChange(max(value - step, 0))
            @unknown default: break
            }
        }
    }
}

/// Control Center's round toggle: dim when off, bright and tinted when on.
struct ControlButton: View {
    let symbol: String
    let on: Bool
    /// Nil: the island's accent (blue, or the skin's).
    var tint: Color? = nil
    @Environment(\.islandAccent) private var accent
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.primary)
                .frame(width: 24, height: 22)
                .background(Circle().fill(on ? AnyShapeStyle((tint ?? accent).gradient) : AnyShapeStyle(Color.primary.opacity(0.14))))
                .contentTransition(.symbolEffectIfAvailable)
                .contentShape(Circle())
        }
        .buttonStyle(ScaleButtonStyle())
        .animation(.islandFast, value: on)
        .help(help)
        .accessibilityLabel(help.isEmpty ? SpokenName.of(symbol) : help)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// Lets any view trigger a Perch action without knowing who carries it out.
final class ActionBus: ObservableObject {
    var perform: (PerchAction) -> Void = { _ in }
    /// Opens Settings at one pane (nil: where it was).
    var openSettings: (SettingsView.Pane?) -> Void = { _ in }
    /// Opens the layout editor on the Controls panel.
    var editControls: () -> Void = {}
    /// The page prompt's Add (or Show) button.
    var addPromptedPage: () -> Void = {}
    /// The Agents page, or the offer to add it.
    var openAgents: () -> Void = {}
}
