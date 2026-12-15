import SwiftUI
import Charts

/// Perch Settings, laid out like System Settings: a sidebar of panes, each a grouped form.
struct SettingsView: View {
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var time: TimeService
    @EnvironmentObject var feedback: FeedbackService
    @EnvironmentObject var usage: UsageStore
    @EnvironmentObject var mediaModel: MediaController
    @EnvironmentObject var activityCenter: ActivityCenter
    @EnvironmentObject var deviceBatteries: DeviceBatteries
    @ObservedObject private var healthSync = HealthSync.shared
    @ObservedObject private var licence = LicenseStore.shared
    @ObservedObject private var updates = UpdateService.shared
    @ObservedObject private var reports = ReportService.shared
    @State private var phoneShortcutStatus: String?

    /// Opens on this pane instead of the default.
    var initialPane: Pane? = nil
    /// Opens with this already typed in the search field (used to check search on screen).
    var initialQuery: String = ""
    var onRequestAccessibility: () -> Void = {}
    var onRestartKeyTap: () -> Void = {}
    var onPreview: () -> Void = {}
    var onEditIsland: () -> Void = {}
    var onEditControls: () -> Void = {}
    var onEditHover: () -> Void = {}
    var onPreviewHover: () -> Void = {}
    var onClearShelf: () -> Void = {}
    var onTryDropZone: () -> Void = {}
    var onEditMoment: (Moment) -> Void = { _ in }
    var onPlayMoment: (Moment) -> Void = { _ in }

    enum Pane: String, CaseIterable, Identifiable {
        case general, appearance, island, live, hover, moments, shelf, gestures, voice, insights, vitals, clock, media, alerts, feedback
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .island: return "Island & Widgets"
            case .hover: return "Hover"
            case .shelf: return "Shelf & Drops"
            case .moments: return "Lock & Unlock"
            case .live: return "Live Activities"
            case .gestures: return "Gestures"
            case .voice: return "Voice & Claude"
            case .insights: return "Insights"
            case .vitals: return "Vitals"
            case .clock: return "Clock"
            case .media: return "Media & HUDs"
            case .alerts: return "Alerts"
            case .feedback: return "Feedback"
            }
        }
        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .appearance: return "paintbrush.fill"
            case .island: return "square.grid.2x2.fill"
            case .hover: return "cursorarrow.motionlines"
            case .shelf: return "tray.full.fill"
            case .moments: return "lock.fill"
            case .live: return "dot.radiowaves.left.and.right"
            case .gestures: return "hand.draw.fill"
            case .voice: return "mic.fill"
            case .insights: return "chart.bar.xaxis"
            case .vitals: return "waveform.path.ecg"
            case .clock: return "clock.fill"
            case .media: return "play.rectangle.fill"
            case .alerts: return "bell.badge.fill"
            case .feedback: return "waveform.circle.fill"
            }
        }
        /// The coloured rounded-square icons System Settings uses.
        var tint: Color {
            switch self {
            case .general: return .gray
            case .appearance: return .indigo
            case .island: return .blue
            case .hover: return .cyan
            case .shelf: return .brown
            case .moments: return .green
            case .live: return .orange
            case .gestures: return .orange
            case .voice: return .purple
            case .insights: return .teal
            case .vitals: return .green
            case .clock: return .black
            case .media: return .pink
            case .alerts: return .red
            case .feedback: return .indigo
            }
        }
    }

    @State private var pane: Pane? = MediaKeyTap.hasAccessibility ? .appearance : .general
    @State private var query = ""
    @State private var accessibilityGranted = MediaKeyTap.hasAccessibility
    @State private var editingWidget: CustomWidget?
    @State private var siriStatus: String?
    @State private var installingShortcut = false

    var body: some View {
        NavigationSplitView {
            Group {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    List(Pane.allCases, selection: $pane) { pane in
                        paneLabel(pane).tag(pane)
                    }
                } else {
                    searchResults
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            Form { detail }
                .formStyle(.grouped)
                .labelStyle(SettingsLabelStyle())
                .navigationTitle(pane?.title ?? "\(Brand.name)")
        }
        .frame(minWidth: 720, minHeight: 560)
        .onAppear {
            accessibilityGranted = MediaKeyTap.hasAccessibility
            if let initialPane { pane = initialPane }
            if !initialQuery.isEmpty { query = initialQuery }
        }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            let now = MediaKeyTap.hasAccessibility
            if now != accessibilityGranted { accessibilityGranted = now }
        }
        .sheet(item: $editingWidget) { widget in
            CustomWidgetEditor(widget: widget) { saved in
                if let i = prefs.customWidgets.firstIndex(where: { $0.id == saved.id }) {
                    prefs.customWidgets[i] = saved
                } else {
                    prefs.customWidgets.append(saved)
                }
                editingWidget = nil
            } onCancel: { editingWidget = nil }
        }
    }

    private func paneLabel(_ pane: Pane) -> some View {
        Label {
            Text(pane.title)
        } icon: {
            Image(systemName: pane.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(pane.tint.gradient))
        }
    }

    /// Matching settings, under the pane each lives in; choosing one opens that pane (P1-20).
    private var searchResults: some View {
        let hits = Self.search(query)
        return List {
            if hits.isEmpty {
                Text("No settings match “\(query)”").foregroundStyle(.secondary)
            }
            ForEach(Pane.allCases.filter { p in hits.contains { $0.pane == p } }) { p in
                Section {
                    ForEach(hits.filter { $0.pane == p }, id: \.label) { hit in
                        Button {
                            pane = p
                            query = ""
                        } label: {
                            Text(hit.label).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    paneLabel(p)
                }
            }
        }
    }

    /// Every word typed must appear in the setting's label or its pane's name.
    static func search(_ query: String) -> [(pane: Pane, label: String)] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let labels = searchIndex.filter { entry in
            let text = (entry.label + " " + entry.pane.title).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        // Panes that cover the words without naming them in a label still turn up, by title.
        let covered = Pane.allCases.filter { pane in
            !labels.contains { $0.pane == pane }
                && words.allSatisfy { (pane.title + " " + pane.keywords).lowercased().contains($0) }
        }
        return labels + covered.map { (pane: $0, label: $0.title) }
    }

    @ViewBuilder
    private var detail: some View {
        switch pane ?? .general {
        case .general: general
        case .appearance: appearance
        case .island: island
        case .hover: hoverPane
        case .shelf: shelfPane
        case .moments: momentsPane
        case .live: livePane
        case .gestures: gestures
        case .voice: voicePane
        case .insights: insightsPane
        case .vitals: vitalsPane
        case .clock: clock
        case .media: media
        case .alerts: alerts
        case .feedback: feedbackPane
        }
    }

    // MARK: General

    @ViewBuilder
    private var general: some View {
        Section {
            HStack(spacing: 14) {
                if let skin = Skin.find(prefs.skinID) {
                    SkinArtIcon(skin: skin, size: 66).frame(width: 54, height: 54)
                } else {
                    PerchMarkIcon(size: 66).frame(width: 54, height: 54)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Brand.name)").font(.title2.bold())
                    Text("Your notch, doing something useful.").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        Section {
            HStack(spacing: 12) {
                Image(systemName: accessibilityGranted ? "checkmark.shield.fill" : "keyboard.badge.exclamationmark")
                    .font(.system(size: 22))
                    .foregroundStyle(accessibilityGranted ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(accessibilityGranted ? "Volume & brightness keys are on" : "Volume & brightness keys need Accessibility")
                        .font(.headline)
                    Text(accessibilityGranted
                         ? "\(Brand.name) draws its own HUD in the island when you press them."
                         : "Turn \(Brand.name) on in Privacy & Security › Accessibility. \(Brand.name) notices the moment you do — no relaunch needed.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !accessibilityGranted {
                Button {
                    onRequestAccessibility()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Open Accessibility Settings", systemImage: "lock.open.fill")
                }
                .buttonStyle(.borderedProminent)
                Text("If \(Brand.name) is already listed and switched on but this still says off, it's a leftover from an older build: select it, click −, then come back and press the button again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Permissions")
        }
        Section {
            HStack(spacing: 12) {
                Image(systemName: updateSymbol.0).font(.system(size: 20)).foregroundStyle(updateSymbol.1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(updateTitle).font(.headline)
                    Text(updateDetail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if case .available = updates.phase {
                    Button("Install Update") { updates.install() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Check Now") { updates.check() }
                        .disabled(updates.phase == .checking || updates.phase == .downloading)
                }
            }
            Toggle("Check for updates automatically", isOn: Binding(get: { updates.automatic }, set: { updates.automatic = $0 }))
        } header: {
            Text("Updates")
        } footer: {
            Footnote("\(Brand.name) looks for a new version about once a day. Updates are signed; \(Brand.name) installs only ones it can verify, using the same installer you used.")
        }
        if !reports.pending.isEmpty {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.bubble.fill").font(.system(size: 20)).foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Brand.name) quit unexpectedly").font(.headline)
                        Text("Sending the report helps fix it. It opens an email you can read before sending.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Not Now") { reports.dismissReports() }
                    Button("Send Report") { reports.sendReports() }.buttonStyle(.borderedProminent)
                }
            } header: {
                Text("Crash report")
            }
        }
        Section {
            ForEach(FeatureHealth.items(nowPlayingLive: mediaModel.nowPlayingLive)) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: item.status == .ok ? "checkmark.circle.fill" : "arrow.uturn.down.circle.fill")
                        .foregroundStyle(item.status == .ok ? .green : .orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name)
                        if case .fallback(let why) = item.status {
                            Text(why).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Feature Health")
        } footer: {
            Footnote("\(Brand.name) uses a few parts of macOS that Apple doesn't officially offer. If an update removes one, that feature falls back as shown here instead of breaking.")
        }
        Section("Behaviour") {
            Toggle("Start \(Brand.name) at login", isOn: $prefs.launchAtLogin)
            Toggle("Show an island on screens without a notch", isOn: $prefs.virtualIslandOnAllScreens)
            Toggle("Haptic feedback", isOn: $prefs.hapticFeedback)
        }
        Section {
            HStack {
                Button("Preview the Island", action: onPreview)
                Button("Show the Welcome Tour") { Onboarding.shared.start(rerun: true) }
                Spacer()
                Button("Quit \(Brand.name)", role: .destructive) { NSApp.terminate(nil) }
            }
        }
    }

    private var updateTitle: String {
        switch updates.phase {
        case .available(let r): return "\(Brand.name) \(r.version) (build \(r.build)) is available"
        case .downloading: return "Downloading the update…"
        case .checking: return "Checking for updates…"
        case .failed: return "Couldn't check for updates"
        default: return "\(Brand.name) \(UpdateService.currentVersion) (build \(UpdateService.currentBuild))"
        }
    }
    private var updateDetail: String {
        switch updates.phase {
        case .available(let r): return r.notes ?? "Install opens the \(Brand.name) installer; \(Brand.name) reopens when it's done."
        case .failed(let message): return message
        case .upToDate: return "You're up to date."
        default:
            if let t = updates.lastChecked { return "Last checked \(t.formatted(date: .omitted, time: .shortened))." }
            return updates.automatic ? "Checks automatically about once a day." : "Automatic checks are off."
        }
    }
    private var updateSymbol: (String, Color) {
        switch updates.phase {
        case .available: return ("arrow.down.circle.fill", .blue)
        case .failed: return ("exclamationmark.triangle.fill", .orange)
        default: return ("checkmark.circle.fill", .green)
        }
    }

    // MARK: Appearance

    @ViewBuilder
    private var appearance: some View {
        Section {
            AppearancePreview()
                .frame(height: 120)
                .listRowInsets(EdgeInsets())
        }
        Section("Material") {
            MaterialPicker()
                .frame(height: 92)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }
        Section {
            SkinPicker()
            Toggle(isOn: $prefs.skinMoments) {
                Text("Skin animations")
                if prefs.motionReduced {
                    Text("Off while Reduce motion is on (Appearance › Motion).")
                }
            }
            .disabled(prefs.motionReduced)
        } header: {
            Text("Skin")
        } footer: {
            Footnote("A skin colours the island in whichever material and appearance you pick: Liquid Glass takes its tint, Solid and Tinted its colours, Clear its rim. Light appearance uses a pale version. Skin animations play a short moment from the skin's world when the island opens or brings news; Reduce Motion turns them off.")
        }
        if prefs.background == .glass || prefs.background == .tinted {
            Section {
                ColorPicker(prefs.background == .glass ? "Glass tint" : "Colour", selection: Binding(
                    get: { Color(hex: prefs.tintHex) },
                    set: { prefs.tintHex = $0.hexString }
                ), supportsOpacity: false)
                if prefs.background == .glass {
                    LabeledContent("Tint strength") {
                        Slider(value: $prefs.glassTint, in: 0...0.9)
                            .frame(maxWidth: 240)
                    }
                }
            }
        }
        Section("Look") {
            Picker("Appearance", selection: $prefs.theme) {
                ForEach(IslandTheme.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            LabeledContent("Corner radius") {
                HStack {
                    Slider(value: $prefs.cornerRadius, in: 6...24)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.cornerRadius))").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
                }
            }
            Toggle("Edge highlight", isOn: $prefs.showBorder)
            Toggle("Shadow when open", isOn: $prefs.showShadow)
        }
        Section("Motion") {
            Picker("Animation", selection: $prefs.motion) {
                ForEach(MotionStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(prefs.motionReduced)
            Toggle(isOn: $prefs.reduceMotion) {
                Text("Reduce motion")
                Text("Every animation becomes a short fade: Animation, hover styles, Unlock and Lock styles, page effects and skin animations.")
            }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                ReducedMotionNote(text: "Reduce Motion is on in System Settings › Accessibility › Display, so animations play as a short fade.")
            }
            Button("Play a Preview", action: onPreview)
        }
    }

    // MARK: Island

    @ViewBuilder
    private var island: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Arrange the island right on your notch").font(.headline)
                    Text("Drag any icon or widget anywhere, drag the corner dot to resize, ⊖ to remove. The island reshapes around what you build, on every screen. Or right-click the island › Edit Island.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button {
                onEditIsland()
            } label: {
                Label("Edit Island", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            Button {
                onEditControls()
            } label: {
                Label("Arrange the Controls panel", systemImage: "switch.2")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
        Section {
            Picker("When the island opens", selection: $prefs.openToLastPage) {
                Text("Show the last page").tag(true)
                Text("Always start on page 1").tag(false)
            }
        } footer: {
            Footnote("Widgets you flip through, like the Smart Stack, always stay on the card you left them on.")
        }
        Section {
            if prefs.customWidgets.isEmpty {
                Text("Notes, world clocks, countdowns, app and link launchers, and shell commands. Once made they appear in the island's edit bar, as a small icon or a full widget.")
                    .foregroundStyle(.secondary)
            }
            ForEach(prefs.customWidgets) { widget in
                HStack {
                    Image(systemName: widget.symbol)
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blue.gradient))
                    VStack(alignment: .leading) {
                        Text(widget.name)
                        Text(widget.kind.title).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Edit") { editingWidget = widget }
                    Button(role: .destructive) {
                        prefs.customWidgets.removeAll { $0.id == widget.id }
                    } label: { Image(systemName: "trash") }
                }
                .buttonStyle(.borderless)
            }
        } header: {
            HStack {
                Text("Your widgets")
                Spacer()
                Menu {
                    ForEach(CustomWidget.Kind.allCases) { kind in
                        Button {
                            editingWidget = CustomWidget(name: kind.title, kind: kind, symbol: kind.defaultSymbol,
                                                         text: kind == .worldClock ? "Europe/London" : "")
                        } label: { Label(kind.title, systemImage: kind.defaultSymbol) }
                    }
                } label: {
                    Label("Build Your Own", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    // MARK: Hover

    @ViewBuilder
    private var hoverPane: some View {
        Section {
            Toggle(isOn: $prefs.expandOnHover) {
                Label("React when the pointer rests on the island", systemImage: "cursorarrow.rays")
            }
            Picker(selection: Binding(
                get: { prefs.action(for: .hover) },
                set: { prefs.gestureMap[GestureKind.hover.rawValue] = $0.rawValue }
            )) {
                ForEach(GestureKind.hover.choices) { action in
                    Label(action.title, systemImage: action.symbol).tag(action)
                }
            } label: {
                Label("Resting the pointer", systemImage: "hand.point.up.left")
            }
            .disabled(!prefs.expandOnHover)
        } header: {
            Text("Behaviour")
        } footer: {
            Footnote("“Swell (peek)” shows the Glance: the Hover layout, or — while music plays — the Hover ♪ layout with the artwork, previous · play · next and a volume slider. Both are arranged in Edit Island. The other choices open the full island or the Controls panel instead.")
        }

        Section {
            if prefs.motionReduced { ReducedMotionNote() }
            StylePicker(selection: $prefs.hoverStyle)
                .disabled(prefs.motionReduced)
            Text(prefs.hoverStyle.blurb).font(.caption).foregroundStyle(.secondary)
            LabeledContent("Speed") {
                Slider(value: Binding(get: { 2.3 - prefs.hoverSpeed }, set: { prefs.hoverSpeed = 2.3 - $0 }), in: 0.3...2) {
                    EmptyView()
                } minimumValueLabel: {
                    Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "hare.fill").foregroundStyle(.secondary)
                }
                .frame(maxWidth: 260)
            }
            .disabled(prefs.hoverStyle == .instant || prefs.motionReduced)
            Button("Play the Hover", systemImage: "play.fill", action: onPreviewHover)
        } header: {
            Text("Animation")
        } footer: {
            Footnote("Every change plays the hover on the island so you can see it straight away.")
        }

        Section {
            LabeledContent("Glance width") {
                HStack {
                    Slider(value: $prefs.glanceWidth, in: EditIslandView.glanceRange)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.glanceWidth)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            }
            Picker("Hover area", selection: $prefs.hoverReach) {
                ForEach(HoverReach.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            LabeledContent("Rest before showing") {
                HStack {
                    Slider(value: $prefs.hoverDelay, in: 0...0.8)
                        .frame(maxWidth: 220)
                    Text(String(format: "%.2fs", prefs.hoverDelay)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            }
            LabeledContent("Stay after leaving") {
                HStack {
                    Slider(value: $prefs.hoverGrace, in: 0...1.5)
                        .frame(maxWidth: 220)
                    Text(String(format: "%.2fs", prefs.hoverGrace)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            }
            Button {
                onEditHover()
            } label: {
                Label("Arrange the Hover layout", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
        } header: {
            Text("Size & timing")
        } footer: {
            Footnote("Hover area: when the island is just the notch, with nothing showing, Near and Wide also count resting just beside or below it; Island only needs the pointer on it. Clicks there still reach the menu bar. In the editor's Hover tab, drag anything onto the Glance area — time, battery, music buttons, widgets — move and resize it, or drag the bar on the Glance's right edge to change its width.")
        }
    }

    // MARK: Live Activities

    @ViewBuilder
    private var livePane: some View {
        Section {
            Toggle("Take over the resting island while something runs", isOn: $prefs.liveActivitiesTakeOver)
            ForEach(LiveActivity.Kind.allCases) { kind in
                Toggle(isOn: Binding(
                    get: { prefs.liveActivityKinds.contains(kind.rawValue) },
                    set: { on in
                        if on { if !prefs.liveActivityKinds.contains(kind.rawValue) { prefs.liveActivityKinds.append(kind.rawValue) } }
                        else { prefs.liveActivityKinds.removeAll { $0 == kind.rawValue } }
                    }
                )) { Label(kind.title, systemImage: kind.symbol) }
            }
        } header: {
            Text("On the island")
        } footer: {
            Footnote("Like the Dynamic Island: what's running shows beside the camera — its progress on the left, its time or amount on the right. Click or rest on it for its controls. Rather place it yourself? Turn off taking over and drag the Live Activity piece anywhere in Edit Island.")
        }

        Section {
            LabeledContent("Focus") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.pomodoroFocusMinutes)) min").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.pomodoroFocusMinutes, in: 5...90, step: 5).labelsHidden()
                }
            }
            LabeledContent("Break") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.pomodoroBreakMinutes)) min").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.pomodoroBreakMinutes, in: 1...30).labelsHidden()
                }
            }
            Toggle("Play a sound when a timer ends", isOn: $prefs.activitySounds)
            HStack {
                Button("5-minute Timer", systemImage: "timer") { activityCenter.startTimer(minutes: 5) }
                Button("Start Pomodoro", systemImage: "brain.head.profile") { activityCenter.startPomodoro() }
            }
        } header: {
            Text("Timers & Pomodoro")
        } footer: {
            Footnote("Start one by voice (“set a timer for 10 minutes”, “start a pomodoro”), from the island's right-click menu, or with the Timer button you can add to Controls in Edit Island.")
        }

        Section {
            Toggle("Charging animation", isOn: $prefs.chargingAnimation)
            Toggle("AirPods and accessories connecting, with their batteries", isOn: $prefs.deviceAnimation)
            // Phones have their own section below.
            let accessories = deviceBatteries.devices.filter { $0.symbol != "iphone" && $0.symbol != "ipad" }
            if !accessories.isEmpty {
                ForEach(accessories) { d in
                    LabeledContent {
                        Text(d.batteries.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: "  "))
                            .monospacedDigit().foregroundStyle(.secondary)
                    } label: {
                        Label(d.name, systemImage: d.symbol)
                    }
                }
            }
        } header: {
            Text("Charging & devices")
        } footer: {
            Footnote("Batteries come straight from AirPods, Beats and Magic keyboards, mice and trackpads. Add the Device batteries piece in Edit Island for a Batteries-widget view on the island.")
        }

        Section {
            LabeledContent("iPhone") {
                if let phone = deviceBatteries.devices.first(where: { $0.symbol == "iphone" || $0.symbol == "ipad" }) {
                    Text("\(phone.batteries.first?.percent ?? 0)% · \(phone.updated.formatted(.relative(presentation: .named)))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not set up").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Add the \(Brand.name) Battery Shortcut", systemImage: "plus.circle") {
                    phoneShortcutStatus = "Preparing…"
                    deviceBatteries.installShortcut { error in
                        phoneShortcutStatus = error ?? "Added — now set up the automation on your iPhone (below)."
                    }
                }
                Spacer()
                Button("Show Folder") {
                    try? FileManager.default.createDirectory(at: DeviceBatteries.inbox, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DeviceBatteries.inbox)
                }
            }
            if let phoneShortcutStatus { Text(phoneShortcutStatus).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("iPhone battery")
        } footer: {
            Footnote("Apple doesn't share the iPhone's battery with Mac apps, so a small shortcut does it: it saves your iPhone's level to iCloud Drive, and \(Brand.name) shows it here and on the island. 1) Click Add — it syncs to your iPhone. 2) On the iPhone: Shortcuts › Automation › New › Battery Level (or Charger) › Run “Perch Battery” › Run Immediately. Apple Watch battery isn't available to shortcuts.")
        }

        Section {
            LabeledContent("Today's activity") {
                if let t = healthSync.today {
                    Text([t.steps.map { "\($0.formatted()) steps" }, t.move.map { "\(Int($0)) kcal" }]
                        .compactMap { $0 }.joined(separator: " · ") + " · " + t.updated.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not set up").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Copy the File Format") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("steps=8421\nmove=412\nmoveGoal=500\nexercise=24\nexerciseGoal=30\nstand=9\nstandGoal=12\nheart=72", forType: .string)
                }
                Spacer()
                Button("Show Folder") {
                    try? FileManager.default.createDirectory(at: DeviceBatteries.inbox, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DeviceBatteries.inbox)
                }
            }
        } header: {
            Text("Health from iPhone")
        } footer: {
            Footnote("Health data stays on your iPhone unless you send it, so the Activity widget gets it from a shortcut you make once. On the iPhone, in Shortcuts: 1) Find Health Samples for Steps, Active Energy, Exercise Minutes and Stand Hours, today. 2) Put the totals in a Text action, one per line: steps=, move=, exercise=, stand= (goals and heart= are optional). 3) Save File to Shortcuts › Perch › health.txt, replacing it. 4) Add an automation that runs it every hour. \(Brand.name) reads only that file, and only today's numbers.")
        }
    }

    // MARK: Lock & Unlock

    @ViewBuilder
    private var momentsPane: some View {
        momentSection(.unlock, enabled: $prefs.idlePresence, style: $prefs.unlockStyle, duration: $prefs.unlockDuration,
                      footer: "Plays the moment you unlock: by default the padlock springs open, then the time and battery cascade in beside the camera.")
        momentSection(.lock, enabled: $prefs.lockMoment, style: $prefs.lockStyle, duration: $prefs.lockDuration,
                      footer: "Plays when you lock from \(Brand.name) — the Lock button, a gesture or “lock the Mac” — and the Mac locks once it finishes. Locking from the keyboard or the Apple menu can't show it yet: the lock screen covers the island first.")
        Section {
            Toggle(isOn: $prefs.showOnLockScreen) {
                Text("Show on Lock Screen")
                Text("Now Playing, charging, AirPods and timers stay on the notch while the Mac is locked.")
            }
            .disabled(!SkyLight.isAvailable)
        } header: {
            Text("Lock Screen")
        } footer: {
            Footnote("Anyone can see a locked Mac, so only what macOS shows there itself appears: no alert text, Shelf, calendar or personal widgets.")
        }
        Section {
            LabeledContent("Animation speed") {
                Slider(value: Binding(get: { 2.3 - prefs.momentSpeed }, set: { prefs.momentSpeed = 2.3 - $0 }), in: 0.3...2) {
                    EmptyView()
                } minimumValueLabel: {
                    Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "hare.fill").foregroundStyle(.secondary)
                }
                .frame(maxWidth: 260)
            }
        } footer: {
            Footnote("Every change here plays that moment on the island so you can see it. Lock previews never lock the Mac.")
        }
    }

    @ViewBuilder
    private func momentSection(_ moment: Moment, enabled: Binding<Bool>, style: Binding<HoverStyle>,
                               duration: Binding<Double>, footer: String) -> some View {
        Section {
            Toggle(isOn: enabled) {
                Label("Play the \(moment.title) animation", systemImage: moment == .unlock ? "lock.open.fill" : "lock.fill")
            }
            if prefs.motionReduced { ReducedMotionNote() }
            Group {
                StylePicker(selection: style)
                    .disabled(prefs.motionReduced)
                LabeledContent("Shows for") {
                    HStack {
                        Slider(value: duration, in: 0.6...6).frame(maxWidth: 220)
                        Text(String(format: "%.1fs", duration.wrappedValue)).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 44)
                    }
                }
                HStack {
                    Button("Arrange the \(moment.title) layout", systemImage: "slider.horizontal.3") { onEditMoment(moment) }
                        .buttonStyle(.borderedProminent)
                    Spacer()
                    Button("Play", systemImage: "play.fill") { onPlayMoment(moment) }
                }
            }
            .disabled(!enabled.wrappedValue)
        } header: {
            Text(moment.title)
        } footer: {
            Footnote(footer)
        }
    }

    // MARK: Shelf

    @ViewBuilder
    private var shelfPane: some View {
        Section {
            Toggle(isOn: $prefs.dropAnywhere) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Drop files anywhere on the island")
                    Text("Drag a file toward the notch and the island opens to catch it, whatever it's showing. No need to open the Shelf page first.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Opens when the file is within") {
                HStack {
                    Slider(value: $prefs.dragCatchDistance, in: 20...400)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.dragCatchDistance)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            }
            .disabled(!prefs.dropAnywhere)
            Toggle("Show the Shelf after dropping", isOn: $prefs.openShelfAfterDrop)
            Toggle(isOn: $prefs.shelfRemoveAfterDrop) {
                Text("Remove items after dragging them out")
                Text("Drop them in a folder, an email or a chat and they leave the Shelf. Dropping back on the island keeps them.")
            }
            LabeledContent("Shelf holds up to") {
                HStack(spacing: 6) {
                    Text("\(prefs.shelfLimit) items").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.shelfLimit, in: 3...40).labelsHidden()
                }
            }
            HStack {
                Button("Show the Drop Target", systemImage: "tray.and.arrow.down", action: onTryDropZone)
                Spacer()
                Button("Clear the Shelf", role: .destructive, action: onClearShelf)
            }
        } header: {
            Text("Dropping")
        } footer: {
Footnote("Click an item to select it, ⌘-click to add more, ⇧-click for a range; drag any selected item to take them all. The island stays open for as long as you're dragging, and the Shelf never closes while a mouse button is held — so dragging files out of it works too. Files from Finder stay where they are — the Shelf just remembers them. Screenshots and images dropped from apps are kept by \(Brand.name) until you remove them.")
        }

        Section {
            Toggle(isOn: $prefs.clipboardHistory) {
                Text("Keep recent copies in the Shelf")
                Text("The Shelf's Clipboard shows what you copied last. Click one to copy it again, or drag it out.")
            }
            LabeledContent("Remember") {
                HStack(spacing: 6) {
                    Text("\(prefs.clipboardLimit) copies").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.clipboardLimit, in: 1...20).labelsHidden()
                }
            }
            .disabled(!prefs.clipboardHistory)
        } header: {
            Text("Clipboard")
        } footer: {
            Footnote("Never passwords: anything a password manager or macOS marks as private, anything copied in a password app, and anything shaped like a password is left out. Copies are kept in memory only and are gone when \(Brand.name) quits.")
        }


        Section {
            LabeledContent("Stay open after the pointer leaves") {
                HStack {
                    Slider(value: $prefs.lingerTime, in: 0.3...6)
                        .frame(maxWidth: 220)
                    Text(String(format: "%.1fs", prefs.lingerTime)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            }
            ForEach(lingerChoices, id: \.token) { choice in
                Toggle(isOn: Binding(
                    get: { prefs.lingerItems.contains(choice.token) },
                    set: { on in
                        if on { if !prefs.lingerItems.contains(choice.token) { prefs.lingerItems.append(choice.token) } }
                        else { prefs.lingerItems.removeAll { $0 == choice.token } }
                    }
                )) {
                    Label(choice.name, systemImage: choice.symbol)
                }
            }
        } header: {
            Text("Keep open longer")
        } footer: {
            Footnote("Pages with these on them don't fold away the moment the pointer slips off — handy for things you work with, like the Shelf or the Controls sliders. Everything else uses the Hover timing.")
        }
    }

    private var lingerChoices: [(token: String, name: String, symbol: String)] {
        var out: [(String, String, String)] = [("controls", "Controls panel", "switch.2")]
        for tile in Tile.builtIns + prefs.customWidgets.map({ Tile.custom($0.id) }) {
            out.append((Item.tile(tile).token,
                        EditIslandView.tileName(tile, customs: prefs.customWidgets),
                        EditIslandView.tileSymbol(tile, customs: prefs.customWidgets)))
        }
        return out.map { (token: $0.0, name: $0.1, symbol: $0.2) }
    }

    // MARK: Gestures

    @ViewBuilder
    private var gestures: some View {
        Section {
            ForEach(GestureKind.allCases) { kind in
                Picker(selection: Binding(
                    get: { prefs.action(for: kind) },
                    set: { prefs.gestureMap[kind.rawValue] = $0.rawValue }
                )) {
                    ForEach(kind.choices) { action in
                        Label(action.title, systemImage: action.symbol).tag(action)
                    }
                } label: {
                    Label(kind.title, systemImage: kind.symbol)
                }
            }
            HStack {
                Spacer()
                Button("Restore Defaults") { prefs.gestureMap = [:] }
            }
        } header: {
            Text("What each gesture does")
        } footer: {
            Footnote("Right-click always opens the island's menu. Click-dragging with a mouse counts as a swipe. Hover only ever does something gentle, so sweeping past the menu bar can't trigger anything.")
        }

        Section {
            Picker(selection: $prefs.optionScrollTarget) {
                ForEach(AdjustTarget.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("⌥ + two-finger scroll adjusts")
            }
            LabeledContent("Swipe sensitivity") {
                VStack(alignment: .trailing, spacing: 2) {
                    Slider(value: $prefs.swipeSensitivity, in: 0...1) {
                        EmptyView()
                    } minimumValueLabel: {
                        Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Image(systemName: "hare.fill").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 260)
                    Text(sensitivityHint).font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Swipes can change page", isOn: $prefs.swipeToChangePage)
            Picker("Next page", selection: $prefs.swipeRightForNext) {
                Text("Swipe right").tag(true)
                Text("Swipe left").tag(false)
            }
            .pickerStyle(.segmented)
            .disabled(!prefs.swipeToChangePage)
            Picker(selection: $prefs.pageEffect) {
                ForEach(PageEffect.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Page effect")
                if prefs.motionReduced {
                    Text("Fade while Reduce motion is on (Appearance › Motion).")
                }
            }
            .disabled(!prefs.swipeToChangePage || prefs.motionReduced)
            Toggle(isOn: $prefs.continuousSwipe) {
                Text("Continuous swipe")
                Text("Keep swiping across the open island to run through every page, with a tick for each.")
            }
            .disabled(!prefs.swipeToChangePage)
            Toggle("Swipe up and down over the island", isOn: $prefs.scrollToOpen)
        } header: {
            Text("Trackpad")
        } footer: {
            Footnote("One swipe is one action, however long it is. Pull down on the island's right end (its last third) for Controls, anywhere else to open the island — like Control Center and notifications on iPhone. Hold ⌥ and scroll over the island to turn it into a dial.")
        }

        Section {
            Toggle("⌃⌥C opens Controls, ⌃⌥I opens the island", isOn: $prefs.controlsHotkey)
        } header: {
            Text("Keyboard")
        } footer: {
            Footnote("Works from any app, on the screen you're using. Then ← → change page (in Controls: volume), ↑ ↓ change brightness in Controls, Space plays or pauses, and Esc closes, without leaving the app you're in. The voice shortcut, ⌃⌥Space, is in Voice & Claude.")
        }
    }

    // MARK: Voice & Claude

    @State private var apiKeyDraft = ""
    @State private var keySaved = ClaudeKey.load() != nil
    @State private var installingCommandShortcut = false

    @ViewBuilder
    private var voicePane: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                VoiceOrb(level: 0.3, active: false, thinking: true).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Talk to \(Brand.name)").font(.headline)
                    Text("Press and hold the island or press ⌃⌥Space, then speak: “volume 40”, “turn on glass”, “next song”, “open Safari”, “what's my battery”, “keep the Mac awake”, “show controls”. \(Brand.name) understands these instantly, offline.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle("⌃⌥Space starts listening", isOn: $prefs.voiceHotkey)
            Toggle("Speak replies aloud", isOn: $prefs.spokenReplies)
            HStack {
                Button {
                    installingCommandShortcut = true
                    feedback.installSiriShortcut(name: "Ask Perch", path: "command") { error in
                        installingCommandShortcut = false
                        siriStatus = error ?? "Shortcuts opened — click Add Shortcut, then say “Hey Siri, Ask Perch”."
                    }
                } label: { Label("Add “Ask Perch” to Siri", systemImage: "plus.circle.fill") }
                .disabled(installingCommandShortcut)
                if installingCommandShortcut { ProgressView().controlSize(.small) }
            }
            if let siriStatus { Text(siriStatus).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Voice")
        }

        Section {
            Toggle("Use Claude for anything \(Brand.name) doesn't understand", isOn: $prefs.claudeEnabled)
            LabeledContent("Claude API key") {
                HStack(spacing: 8) {
                SecureField("", text: $apiKeyDraft,
                            prompt: Text(keySaved ? "Saved in your keychain" : "sk-ant-…"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .labelsHidden()
                Button(keySaved && apiKeyDraft.isEmpty ? "Remove" : "Save") {
                    ClaudeKey.save(apiKeyDraft)
                    keySaved = ClaudeKey.load() != nil
                    apiKeyDraft = ""
                }
                .disabled(!keySaved && apiKeyDraft.isEmpty)
                }
            }
            Picker("Model", selection: $prefs.claudeModel) {
                Text("Claude Opus 5.5").tag("claude-opus-5-5")
                Text("Claude Sonnet 5.5").tag("claude-sonnet-5-5")
                Text("Claude Fable 5.1").tag("claude-fable-5-1")
                Text("Claude Haiku 4.5").tag("claude-haiku-4-5")
            }
            Picker("Effort", selection: $prefs.claudeEffort) {
                Text("Low — quickest replies").tag("low")
                Text("Medium").tag("medium")
                Text("High — most thorough").tag("high")
            }
            .disabled(prefs.claudeModel == "claude-haiku-4-5")
            Toggle("Let Claude run AppleScript and shell commands", isOn: $prefs.claudeAllowScripts)
            if prefs.claudeAllowScripts {
                Label("Every script waits for you to click Allow on the island, and is refused if you don't answer within 30 seconds.", systemImage: "hand.raised.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Claude")
        } footer: {
            Footnote("Requests \(Brand.name) can't handle itself are sent to Anthropic's API with your key, together with what \(Brand.name) can do. Your key is stored in the macOS keychain. Claude can change \(Brand.name)'s settings, adjust volume and brightness, open apps and links, and read the island's status.")
        }
    }

    // MARK: Insights

    @ViewBuilder
    private var insightsPane: some View {
        let apps = Array(usage.appTotals(days: 7).prefix(6))
        let today = usage.appTotals(days: 1).reduce(0) { $0 + $1.minutes }
        let hourly = usage.hourlyMinutes(days: 7)
        let actions = Array(usage.actionCounts(days: 7).prefix(6))

        Section {
            HStack(spacing: 12) {
                statTile("Screen time today", RingsTile.hm(today * 60), "chart.bar.fill")
                statTile("\(Brand.name) actions this week", "\(usage.actionCounts(days: 7).reduce(0) { $0 + $1.count })", "hand.tap.fill")
                statTile("Patterns found", "\(usage.insights.count)", "sparkles")
            }
            .padding(.vertical, 2)
        }

        Section("Learned patterns") {
            if usage.insights.isEmpty {
                Text("\(Brand.name) is still learning. Patterns appear after a few days of normal use.").foregroundStyle(.secondary)
            }
            ForEach(usage.insights) { insight in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: insight.symbol).foregroundStyle(.teal).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(insight.title)
                        Text(insight.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    switch insight.automation {
                    case .eveningBrightness?:
                        Toggle("Do it for me", isOn: $prefs.autoEveningBrightness).toggleStyle(.switch).labelsHidden()
                            .help("Dim the screen to this level in the evening")
                    case .appVolume?:
                        Toggle("Do it for me", isOn: $prefs.autoAppVolume).toggleStyle(.switch).labelsHidden()
                            .help("Set this volume when the app comes to the front")
                    case nil:
                        EmptyView()
                    }
                }
            }
        }

        Section("Most used apps · last 7 days") {
            if apps.isEmpty {
                Text("No app time recorded yet.").foregroundStyle(.secondary)
            } else {
                let longest = max(apps.map(\.minutes).max() ?? 1, 1)
                VStack(spacing: 8) {
                    ForEach(apps, id: \.name) { app in
                        HStack(spacing: 10) {
                            Text(app.name)
                                .lineLimit(1)
                                .frame(width: 120, alignment: .leading)
                            GeometryReader { geo in
                                Capsule()
                                    .fill(Color.accentColor.gradient)
                                    .frame(width: max(4, geo.size.width * app.minutes / longest), height: 10)
                                    .frame(maxHeight: .infinity)
                            }
                            .frame(height: 16)
                            Text(RingsTile.hm(app.minutes * 60))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }

        Section("When you're at your Mac · average minutes per hour") {
            HourlyChart(hourly: hourly)
                .frame(height: 130)
        }

        Section("\(Brand.name) actions · last 7 days") {
            if actions.isEmpty {
                Text("Nothing yet.").foregroundStyle(.secondary)
            }
            ForEach(actions, id: \.action) { row in
                LabeledContent {
                    Text("\(row.count)").monospacedDigit()
                } label: {
                    Label(row.action.title, systemImage: row.action.symbol)
                }
            }
        }

        Section {
            Toggle("Learn from how I use this Mac", isOn: $prefs.learnFromUsage)
            LabeledContent("Daily screen-time goal (Mac Rings)") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.screenTimeGoal)) h").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.screenTimeGoal, in: 1...16).labelsHidden()
                }
            }
            HStack {
                Text("Everything stays on this Mac, in ~/Library/Application Support/Perch/Usage.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear History", role: .destructive) { usage.clear() }
            }
        } header: {
            Text("Privacy")
        }
    }

    private func statTile(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var sensitivityHint: String {
        let distance = Int(140 - 120 * prefs.swipeSensitivity)
        switch prefs.swipeSensitivity {
        case ..<0.3: return "Deliberate — about \(distance) pt of swipe"
        case ..<0.7: return "Balanced — about \(distance) pt of swipe"
        default: return "Light — about \(distance) pt of swipe"
        }
    }

    // MARK: Clock

    @ViewBuilder
    private var clock: some View {
        Section("Time zone") {
            let zone = time.timeZone
            LabeledContent("Zone", value: "\(zone.localizedName(for: .standard, locale: .current) ?? zone.identifier)")
            LabeledContent("Identifier", value: "\(zone.identifier) · \(TimeZone.gmtOffsetString(zone.secondsFromGMT()))")
            Text("macOS sets this from your location when “Set time zone automatically” is on in System Settings › General › Date & Time.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("Apple time") {
            if let sync = time.sync {
                LabeledContent("Server", value: "\(sync.server)\(sync.address.map { " (\($0))" } ?? "")")
                LabeledContent("Mac clock vs Apple", value: ClockTile.offsetString(-sync.offset))
                LabeledContent("Last synced", value: sync.at.formatted(date: .omitted, time: .standard))
            } else if let error = time.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else {
                Label("Syncing with \(time.server)…", systemImage: "clock.arrow.circlepath")
            }
            Button("Sync Now") { time.refresh() }
        }
        Section("Clock face") {
            ClockFacePicker()
                .frame(height: 194)
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        }
        Section {
            Toggle("Show seconds", isOn: $prefs.showSeconds)
        } footer: {
            Footnote("Faces after iPhone StandBy. Click the Clock widget on the island to flip through them.")
        }
    }

    // MARK: Media & HUDs

    @ViewBuilder
    private var media: some View {
        Section("HUDs") {
            Toggle("Replace the volume HUD", isOn: $prefs.replaceVolumeHUD)
            Toggle("Replace the brightness HUD", isOn: $prefs.replaceBrightnessHUD)
            if !BrightnessService.isAvailable {
                Text("Brightness control isn't available on this Mac, so the system HUD stays.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            Picker("Show what's playing from", selection: $prefs.nowPlayingSources) {
                ForEach(NowPlayingSources.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Stay quiet while the player is full screen", isOn: $prefs.hideNowPlayingInFullScreen)
            Toggle("Keep music controls while paused", isOn: $prefs.keepMusicWhenPaused)
            Toggle("Audio visualizer", isOn: $prefs.showVisualizer)
            Picker("Visualizer", selection: $prefs.liveVisualizer) {
                Text("Rhythm — no permission needed").tag(false)
                Text("Real audio — asks once").tag(true)
            }
            .disabled(!prefs.showVisualizer)
            LabeledContent("Right now") {
                Text(nowPlayingStatus).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        } header: {
            Text("Now Playing")
        } footer: {
            Footnote("Works with every app — Music, Spotify, Podcasts, and songs in Safari, Chrome or any browser (YouTube Music, Spotify and Apple Music on the web). Videos stay off the island unless you choose Everything, and nothing appears over a full-screen film. Rhythm draws a beat-locked pattern for each song and needs no permission. Real audio follows the actual sound: macOS asks once for “System Audio Recording Only” (sound, never the screen); it's turned into bar heights on this Mac and never stored or sent.")
        }
    }

    private var nowPlayingStatus: String {
        if let reason = mediaModel.hiddenReason { return "Hidden — \(reason)" }
        if mediaModel.hasTrack {
            return (mediaModel.isPlaying ? "" : "Paused · ") + "\(mediaModel.now.title) · \(mediaModel.now.app)"
        }
        return "Nothing playing"
    }

    // MARK: Alerts

    @ViewBuilder
    private var alerts: some View {
        Section {
            Toggle("Charging and battery warnings", isOn: $prefs.batteryAlerts)
            Toggle("Bluetooth devices connecting", isOn: $prefs.bluetoothAlerts)
            Toggle("Focus mode changes", isOn: $prefs.focusAlerts)
        } header: {
            Text("Show on the island")
        } footer: {
            Footnote("Each appears briefly beside the camera, then folds away. The unlock and lock animations live in Lock & Unlock.")
        }
        Section {
            Toggle("Step aside while an app is full screen", isOn: $prefs.quietInFullScreen)
            Toggle("Step aside while the screen is shared or recorded", isOn: $prefs.quietWhileSharing)
            if prefs.quietInFullScreen {
                ForEach(prefs.quietExceptions, id: \.self) { id in
                    LabeledContent {
                        Button("Remove") { prefs.quietExceptions.removeAll { $0 == id } }
                    } label: {
                        Label(Self.appName(id), systemImage: "macwindow")
                    }
                }
                Button("Keep the Island in an App's Full Screen…") { addQuietException() }
            }
        } header: {
            Text("Quiet")
        } footer: {
            Footnote("While \(Brand.name) steps aside, alerts wait and appear as one summary when you're back. Volume and brightness still show when you change them, and ⌃⌥C still opens Controls.")
        }
    }

    private static func appName(_ bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
    }

    private func addQuietException() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Keep the Island"
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier, !prefs.quietExceptions.contains(id) else { return }
        prefs.quietExceptions.append(id)
    }

    // MARK: Siri & Feedback

    @ViewBuilder
    private var feedbackPane: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "envelope.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Send feedback").font(.headline)
                    Text("Tell us what you expected and what happened. It opens an email with your \(Brand.name) version, macOS and Mac model already filled in.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button("Send Feedback…") { reports.sendFeedback() }.buttonStyle(.borderedProminent)
                Spacer()
                Text(Brand.feedbackEmail).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        #if DEBUG
        Section {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(LinearGradient(colors: [.purple, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tell Claude what to change").font(.headline)
                    Text("Say “Hey Siri, \(FeedbackService.shortcutName)”, then speak. Perch confirms on the island and saves it to an inbox that Claude reads every time you talk to it in this project.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Button {
                    installingShortcut = true
                    siriStatus = nil
                    feedback.installSiriShortcut { error in
                        installingShortcut = false
                        siriStatus = error ?? "Shortcuts opened — click Add Shortcut, then try “Hey Siri, \(FeedbackService.shortcutName)”."
                    }
                } label: {
                    Label("Add to Siri", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(installingShortcut)
                if installingShortcut { ProgressView().controlSize(.small) }
                Spacer()
                Button("Show Inbox") { feedback.revealInbox() }
            }
            if let siriStatus {
                Text(siriStatus).font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Recent") {
            if feedback.recent.isEmpty {
                Text("Nothing yet.").foregroundStyle(.secondary)
            }
            ForEach(feedback.recent.reversed()) { entry in
                HStack(alignment: .top) {
                    Image(systemName: entry.source == "siri" ? "waveform" : "text.bubble")
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    Text(entry.text)
                }
            }
        }
        #endif
    }
}

/// A live sample of the island in the chosen material, over a colourful backdrop so
/// Glass and Clear read properly.
private struct AppearancePreview: View {
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var time: TimeService

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.32, blue: 0.72), Color(red: 0.62, green: 0.25, blue: 0.62), Color(red: 0.98, green: 0.55, blue: 0.30)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color.white.opacity(0.25)).frame(width: 90).offset(x: -60, y: 30).blur(radius: 2)
            Rectangle().fill(Color.black.opacity(0.18)).frame(height: 24)

            let shape = NotchShape(flare: 6, bottomRadius: prefs.cornerRadius)
            ZStack {
                IslandBackgroundView(shape: shape, raised: true)
                HStack(spacing: 10) {
                    CalendarIcon(date: time.now, timeZone: time.timeZone, size: 22)
                    Text(time.now, format: Date.FormatStyle(date: .omitted, time: .shortened, timeZone: time.timeZone))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Spacer()
                    Image(systemName: "play.fill").font(.system(size: 13, weight: .bold))
                    BatteryGlyph(level: 0.8, charging: true, width: 24)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .frame(maxHeight: .infinity, alignment: .top)
                .clearLegibility(prefs.background == .clear)
            }
            .frame(width: 300, height: 44)
            .islandTheme(prefs.theme)
            .environment(\.islandAccent, Skin.find(prefs.skinID)?.accent ?? .blue)
            .fontDesign(Skin.find(prefs.skinID)?.fontDesign ?? .rounded)
            .fontWidth(Skin.find(prefs.skinID)?.fontWidth ?? .standard)
        }
        .clipped()
        .animation(.island, value: prefs.background)
        .animation(.island, value: prefs.theme)
        .animation(.island, value: prefs.tintHex)
    }
}


/// Average minutes at the Mac for each hour of the day; hover a bar for its value.
private struct HourlyChart: View {
    let hourly: [(hour: Int, minutes: Double)]
    @State private var selected: Int?

    var body: some View {
        let chart = Chart {
            ForEach(hourly, id: \.hour) { h in
                BarMark(x: .value("Hour", h.hour), y: .value("Minutes", h.minutes), width: .fixed(11))
                    .foregroundStyle(Color.accentColor.opacity(selected == nil || selected == h.hour ? 1 : 0.45))
                    .cornerRadius(3)
            }
            if let selected, let h = hourly.first(where: { $0.hour == selected }) {
                RuleMark(x: .value("Hour", selected))
                    .foregroundStyle(Color.secondary.opacity(0.0))
                    .annotation(position: .top, alignment: .center) {
                        Text("\(Self.label(selected)) · \(Int(h.minutes)) min")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5).fill(.background).shadow(radius: 1))
                    }
            }
        }
        .chartXScale(domain: -0.5...23.5)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18]) { v in
                AxisValueLabel { Text(Self.label(v.as(Int.self) ?? 0)).font(.caption2).foregroundStyle(Color(nsColor: .secondaryLabelColor)) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(Color(nsColor: .separatorColor))
                AxisValueLabel().font(.caption2).foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
        if #available(macOS 14.0, *) {
            chart.chartXSelection(value: $selected)
        } else {
            chart
        }
    }

    static func label(_ hour: Int) -> String {
        var c = DateComponents(); c.hour = hour
        let d = Calendar.current.date(from: c) ?? Date()
        return d.formatted(.dateTime.hour())
    }
}

/// The animation styles as a row of cards, like System Settings' appearance picker.
struct StylePicker: View {
    @Binding var selection: HoverStyle

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: HoverStyle.allCases.count), spacing: 8) {
            ForEach(HoverStyle.allCases) { style in
                let on = selection == style
                Button { selection = style } label: {
                    VStack(spacing: 6) {
                        Image(systemName: style.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(height: 22)
                        Text(style.title).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(on ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(style.blurb)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A section footnote laid out like System Settings: leading-aligned, wrapping, never cut off.
struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            // In line with the rows' text, not the group's edge.
            .padding(.horizontal, 10)
    }
}

/// Settings rows with icons: every icon in the same-width column, so titles line up.
struct SettingsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
                .frame(width: 20, alignment: .center)
            configuration.title
        }
    }
}

/// The four island materials as preview cards.
private struct MaterialPicker: View {
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: IslandBackground.allCases.count),
                  spacing: 10) {
            ForEach(IslandBackground.allCases) { style in
                card(style)
            }
        }
        .padding(.vertical, 6)
    }

    private func card(_ style: IslandBackground) -> some View {
        let on = prefs.background == style
        return Button {
            withAnimation(.island) { prefs.background = style }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [.blue.opacity(0.7), .purple.opacity(0.7), .orange.opacity(0.6)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    swatch(style)
                        .frame(width: 58, height: 18)
                        .offset(y: -12)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 2.5 : 1))
                Label(style.title, systemImage: style.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.accentColor : .primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func swatch(_ style: IslandBackground) -> some View {
        let shape = NotchShape(flare: 3, bottomRadius: 7)
        switch style {
        case .solid: shape.fill(prefs.theme == .light ? Color(white: 0.97) : .black)
        case .glass: shape.fill(.ultraThinMaterial).overlay(shape.fill(Color(hex: prefs.tintHex).opacity(prefs.glassTint)))
        case .clear: shape.stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        case .tinted: shape.fill(Color(hex: prefs.tintHex))
        }
    }
}

/// The Clock widget's faces, each previewed live.
private struct ClockFacePicker: View {
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(ClockFace.allCases) { face in
                let on = prefs.clockFace == face
                Button { prefs.clockFace = face } label: {
                    VStack(spacing: 6) {
                        ClockTile(faceOverride: face)
                            .frame(width: 200, height: 132)
                            .scaleEffect(0.42)
                            .frame(width: 84, height: 56)
                            .environment(\.colorScheme, .dark)
                            .frame(maxWidth: .infinity)
                            .frame(height: 70)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 2.5 : 1))
                            .allowsHitTesting(false)
                        Text(face.title).font(.caption.weight(on ? .semibold : .regular))
                            .foregroundStyle(on ? Color.accentColor : .primary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Said wherever an animation choice is overridden, so nothing looks selectable but does nothing.
struct ReducedMotionNote: View {
    var text = "Reduce motion is on, so this plays as a short fade. Turn it off in Appearance › Motion to see each style."
    var body: some View {
        Label(text, systemImage: "figure.walk.motion")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
