import SwiftUI
import AppKit

/// What the Mac is busy with, which decides the Controls panel's modules.
enum ControlContext: Equatable {
    /// The mic or camera is in use: a call, a recording.
    case call
    /// On battery and at 20% or less.
    case lowBattery
    /// Something is playing.
    case music
    case normal

    static func decide(call: Bool, onBattery: Bool, percent: Int, playing: Bool) -> ControlContext {
        if call { return .call }
        if onBattery && percent <= 20 { return .lowBattery }
        if playing { return .music }
        return .normal
    }
}

/// Live state the Controls panel reads that nothing else in Perch keeps: the sound output,
/// the microphone and camera, and the Focus. Polled only while the panel is on screen.
final class ControlCenterState: ObservableObject {
    static let shared = ControlCenterState()

    @Published private(set) var output: AudioDevices.Output?
    /// Bluetooth headphones and speakers connected now, playing or not.
    @Published private(set) var bluetoothOutputs: [AudioDevices.Output] = []
    @Published private(set) var micInUse = false
    @Published private(set) var micMuted = false
    @Published private(set) var cameraInUse = false
    @Published private(set) var focus: String?
    @Published private(set) var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private let focusService = FocusService()
    private var watchers = 0
    private var timer: Timer?

    func watch() {
        watchers += 1
        guard timer == nil else { return }
        focusService.onChange = { [weak self] f in self?.focus = f }
        focusService.start()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func unwatch() {
        watchers = max(watchers - 1, 0)
        guard watchers == 0 else { return }
        timer?.invalidate(); timer = nil
        focusService.stop()
    }

    func refresh() {
        let all = AudioDevices.outputs
        let o = AudioDevices.currentOutput
        if o != output { output = o }
        let bt = all.filter(\.isBluetooth)
        if bt != bluetoothOutputs { bluetoothOutputs = bt }
        let inUse = AudioDevices.micInUse
        if inUse != micInUse { micInUse = inUse }
        let muted = AudioDevices.micMuted
        if muted != micMuted { micMuted = muted }
        let cam = AudioDevices.cameraInUse
        if cam != cameraInUse { cameraInUse = cam }
        if focusService.currentFocus != focus { focus = focusService.currentFocus }
        let lp = ProcessInfo.processInfo.isLowPowerModeEnabled
        if lp != lowPower { lowPower = lp }
    }

    func toggleMic() {
        AudioDevices.setMicMuted(!micMuted)
        micMuted = AudioDevices.micMuted
    }

    func use(_ output: AudioDevices.Output) {
        AudioDevices.use(output)
        refresh()
    }
}

/// The Controls panel, in modules: four tiles that follow what you're doing (a call, low
/// battery, music, or the everyday Wi-Fi, Bluetooth, Focus and battery), a row of quick
/// actions, and Display, Sound and Keyboard sliders. Edit sits small in the corner.
struct ControlsPanel: View {
    static let size = CGSize(width: 560, height: 166)

    @EnvironmentObject var controls: ControlsModel
    @EnvironmentObject var bus: ActionBus
    @EnvironmentObject var power: PowerModel
    @EnvironmentObject var media: MediaController
    @EnvironmentObject var activity: ActivityCenter
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var center = ControlCenterState.shared
    @ObservedObject private var m = SystemMonitor.shared
    @ObservedObject private var devices = DeviceBatteries.shared
    @ObservedObject private var vitals = VitalsMonitor.shared

    private var context: ControlContext {
        ControlContext.decide(call: center.micInUse || center.cameraInUse,
                              onBattery: power.hasBattery && !power.isCharging, percent: power.percentage,
                              playing: !media.now.title.isEmpty && media.now.isPlaying)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                modules.animation(.islandFast, value: context)
                actions
            }
            .frame(width: 318, alignment: .leading)
            sliders
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .onAppear { center.watch(); m.attach(); DeviceBatteries.shared.start() }
        .onDisappear { center.unwatch(); m.detach() }
    }

    // MARK: modules

    @ViewBuilder private var modules: some View {
        let grid = [GridItem(.fixed(155), spacing: 8), GridItem(.fixed(155), spacing: 8)]
        switch context {
        case .music:
            VStack(spacing: 8) {
                nowPlaying
                HStack(spacing: 8) { bluetooth; focus }
            }
        case .call:
            LazyVGrid(columns: grid, spacing: 8) { microphone; camera; bluetooth; focus }
        case .lowBattery:
            LazyVGrid(columns: grid, spacing: 8) { battery; lowPowerMode; bluetooth; wifi }
        case .normal:
            LazyVGrid(columns: grid, spacing: 8) { wifi; bluetooth; focus; battery }
        }
    }

    private var wifi: some View {
        let w = m.wifi
        return ModuleTile(symbol: w == nil ? "wifi.slash" : "wifi", tint: PKTint.blue, on: w != nil,
                          title: "Wi-Fi",
                          detail: w.map { "\($0.band) · \(Int($0.rate)) Mbps" } ?? "Not connected",
                          help: "Open Wi-Fi settings") {
            Self.openSettings("com.apple.wifi-settings-extension")
        }
    }

    /// The Bluetooth audio device playing now (name, battery); click to choose where sound plays.
    private var bluetooth: some View {
        let out = center.output
        let bt = out?.isBluetooth == true ? out : nil
        let battery = bt.flatMap { o in devices.devices.first { $0.name == o.name }?.batteries.map(\.percent).min() }
        let others = center.bluetoothOutputs
        let detail: String = {
            if bt != nil { return battery.map { "Playing · \($0)%" } ?? "Playing" }
            if others.count == 1 { return "\(others[0].name) · not playing" }
            if others.count > 1 { return "\(others.count) devices · not playing" }
            return "No headphones connected"
        }()
        return ModuleTile(symbol: bt?.symbol ?? "headphones", tint: PKTint.blue, on: bt != nil,
                          title: bt?.name ?? "Bluetooth", detail: detail,
                          help: "Choose where sound plays") { outputMenu() }
    }

    private var focus: some View {
        ModuleTile(symbol: center.focus == nil ? "moon" : "moon.fill", tint: PKTint.purple, on: center.focus != nil,
                   title: center.focus ?? "Focus", detail: center.focus == nil ? "Off" : "On",
                   help: "Open Focus settings") {
            Self.openSettings("com.apple.Focus-Settings.extension")
        }
    }

    private var battery: some View {
        let pct = power.percentage
        let low = !power.isCharging && pct <= 20
        let detail: String = {
            if !power.hasBattery { return "On power" }
            if power.isCharging { return pct >= 100 ? "Charged" : "Charging" }
            if let left = vitals.context.minutesLeft, vitals.context.onBattery { return "\(VitalsEngine.format(Double(left) * 60)) left" }
            return "On battery"
        }()
        return ModuleTile(symbol: power.symbol, tint: low ? PKTint.red : PKTint.green, on: power.hasBattery,
                          title: power.hasBattery ? "\(pct)%" : "Battery", detail: detail,
                          help: "Open Battery settings") {
            Self.openSettings("com.apple.Battery-Settings.extension")
        }
    }

    private var lowPowerMode: some View {
        ModuleTile(symbol: "leaf.fill", tint: PKTint.yellow, on: center.lowPower,
                   title: "Low Power", detail: center.lowPower ? "On" : "Turn on in Battery",
                   help: "Low Power Mode lives in Battery settings") {
            Self.openSettings("com.apple.Battery-Settings.extension")
        }
    }

    private var microphone: some View {
        ModuleTile(symbol: center.micMuted ? "mic.slash.fill" : "mic.fill", tint: center.micMuted ? PKTint.red : PKTint.green,
                   on: true, title: "Microphone",
                   detail: center.micMuted ? "Muted" : center.micInUse ? "Live" : "On",
                   help: center.micMuted ? "Unmute the microphone" : "Mute the microphone") {
            center.toggleMic()
        }
    }

    private var camera: some View {
        ModuleTile(symbol: center.cameraInUse ? "video.fill" : "video.slash", tint: PKTint.green, on: center.cameraInUse,
                   title: "Camera", detail: center.cameraInUse ? "In use" : "Off",
                   help: "Which apps use the camera: Privacy & Security") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private var nowPlaying: some View {
        HStack(spacing: 10) {
            ArtworkView(image: media.artwork, size: 36, radius: 8).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(media.shownTitle).font(.system(size: 11.5, weight: .bold)).lineLimit(1)
                Text(media.shownArtist.isEmpty ? media.now.app : media.shownArtist)
                    .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                mediaButton("backward.fill", "Previous") { media.previous() }
                mediaButton(media.now.isPlaying ? "pause.fill" : "play.fill", media.now.isPlaying ? "Pause" : "Play") { media.playPause() }
                mediaButton("forward.fill", "Next") { media.next() }
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 318, height: 50)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.08)))
    }

    private func mediaButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
        .help(help)
    }

    // MARK: quick actions

    private var actions: some View {
        HStack(alignment: .top, spacing: 8) {
            action("cup.and.saucer.fill", controls.awake ? "Awake" : "Stay awake", on: controls.awake, tint: PKTint.blue,
                   help: controls.awake ? "Keep Awake is on: click to let the Mac sleep" : "Keep the Mac awake") { controls.toggleAwake() }
            action("circle.lefthalf.filled", "Dark", on: controls.darkMode, tint: .indigo, help: "Dark Mode") { controls.toggleDarkMode() }
            action("waveform", "Voice", on: false, tint: PKTint.purple, help: "Speak a command") { bus.perform(.voiceCommand) }
            action("timer", activity.hasTimer || activity.hasPomodoro ? "Timer on" : "Timer",
                   on: activity.hasTimer || activity.hasPomodoro, tint: .orange, help: "Start a timer or a Pomodoro") { timerMenu() }
            action("lock.fill", "Lock", on: false, tint: PKTint.grey, help: "Lock the screen") { bus.perform(.lockScreen) }
        }
    }

    private func action(_ symbol: String, _ name: String, on: Bool, tint: Color, help: String,
                        _ run: @escaping () -> Void) -> some View {
        Button(action: run) { ActionDot(symbol: symbol, name: name, on: on, tint: tint) }
            .buttonStyle(ScaleButtonStyle())
            .help(help)
    }

    // MARK: sliders

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 7) {
            if controls.brightnessAvailable {
                labelled("Display", controls.brightness) {
                    ControlSlider(value: controls.brightness, symbol: controls.brightness < 0.4 ? "sun.min.fill" : "sun.max.fill") {
                        controls.setBrightness($0)
                    }
                }
            }
            labelled(context == .call ? "Call volume" : "Sound", controls.muted ? 0 : controls.volume,
                     device: center.output?.name) {
                ControlSlider(value: controls.muted ? 0 : controls.volume,
                              symbol: PartView.volumeSymbol(controls.volume, muted: controls.muted)) {
                    controls.setVolume($0)
                } onTapSymbol: { controls.toggleMute() }
            }
            if controls.keyboardAvailable {
                labelled("Keyboard", controls.keyboard) {
                    ControlSlider(value: controls.keyboard, symbol: controls.keyboard < 0.05 ? "light.min" : "light.max") {
                        controls.setKeyboard($0)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                cornerButton("gearshape", "Settings") { bus.perform(.openSettings) }
                cornerButton("slider.horizontal.3", "Edit") { bus.editControls() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func labelled<S: View>(_ title: String, _ value: Double, device: String? = nil,
                                   @ViewBuilder slider: () -> S) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title.uppercased()).font(.system(size: 8.5, weight: .bold)).tracking(0.3)
                    .foregroundStyle(.primary.opacity(0.5))
                if let device {
                    Button { outputMenu() } label: {
                        HStack(spacing: 2) {
                            Text(device).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 6.5, weight: .bold))
                        }
                        .font(.system(size: 8.5, weight: .semibold)).foregroundStyle(PKTint.blue)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Choose where sound plays")
                }
                Spacer(minLength: 4)
                Text("\(Int((min(max(value, 0), 1) * 100).rounded()))%")
                    .font(.system(size: 9, weight: .semibold)).monospacedDigit().foregroundStyle(.primary.opacity(0.55))
            }
            slider().frame(height: 20)
        }
    }

    /// The small Edit and Settings in the corner, out of the row of controls.
    private func cornerButton(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
                Text(title).font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.primary.opacity(0.55))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
        .help(title == "Edit" ? "Edit the Controls panel" : "Open Perch Settings")
    }

    // MARK: menus

    private func outputMenu() {
        let outputs = AudioDevices.outputs
        var items: [PopMenu.Item] = outputs.map { o in
            .init((o.id == center.output?.id ? "✓ " : "    ") + o.name) { center.use(o) }
        }
        items.append(.separator)
        items.append(.init("Bluetooth Settings…") { Self.openSettings("com.apple.BluetoothSettings") })
        items.append(.init("Sound Settings…") { Self.openSettings("com.apple.Sound-Settings.extension") })
        PopMenu.show(items)
    }

    private func timerMenu() {
        var items: [PopMenu.Item] = [5, 10, 15, 25, 45, 60].map { m in .init("\(m) minutes") { activity.startTimer(minutes: Double(m)) } }
        items.append(.separator)
        items.append(.init("Pomodoro · \(Int(prefs.pomodoroFocusMinutes)) / \(Int(prefs.pomodoroBreakMinutes))") { activity.startPomodoro() })
        if activity.hasTimer { items.append(.separator); items.append(.init("Stop Timer") { activity.cancelTimer() }) }
        if activity.hasPomodoro { items.append(.init("End Pomodoro") { activity.stopPomodoro() }) }
        PopMenu.show(items)
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }
}

/// One module: a tinted round symbol, a name and a line of state. Clicking does the
/// module's one thing (toggle, choose, or open its settings).
struct ModuleTile: View {
    let symbol: String
    let tint: Color
    let on: Bool
    let title: String
    let detail: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? Color.white : Color.primary.opacity(0.8))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.14))))
                    .contentTransition(.symbolEffectIfAvailable)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 11, weight: .bold)).lineLimit(1)
                    Text(detail).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.primary.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle())
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}
