import SwiftUI
import Charts

/// Perch Settings, laid out like System Settings: a grouped sidebar of panes, each a grouped form.
/// Every setting has exactly one home; where another pane needs it, that pane links here instead.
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
    @State private var phoneShortcutStatus: String?

    /// Opens on this pane instead of the last one used.
    var initialPane: Pane? = nil
    /// Opens with this already typed in the search field (used to check search on screen).
    var initialQuery: String = ""
    /// Opens scrolled to this setting, lit up as if search had jumped there.
    var initialAnchor: String? = nil
    var onRequestAccessibility: () -> Void = {}
    var onRestartKeyTap: () -> Void = {}
    var onPreview: () -> Void = {}
    var onEditIsland: () -> Void = {}
    /// Whether a welcome pack can be undone; UserDefaults isn't observable, so this is refreshed on appear and after apply/undo.
    @State private var canUndoPack = WelcomePacks.canUndo
    var onEditControls: () -> Void = {}
    var onEditHover: () -> Void = {}
    var onPreviewHover: () -> Void = {}
    var onClearShelf: () -> Void = {}
    var onTryDropZone: () -> Void = {}
    var onEditMoment: (Moment) -> Void = { _ in }
    var onPlayMoment: (Moment) -> Void = { _ in }
    var onSendFeedback: () -> Void = {}

    /// The sidebar's four groups, in the order people need them.
    enum PaneGroup: String, CaseIterable {
        case essentials, island, features, you
        var title: String? {
            switch self {
            case .essentials: return nil
            case .island: return "Island"
            case .features: return "Features"
            case .you: return "You"
            }
        }
        var panes: [Pane] { Pane.allCases.filter { $0.group == self } }
    }

    enum Pane: String, CaseIterable, Identifiable {
        case general, features, addons, appearance, motion
        case layout, pointer, alerts
        case live, media, shelf, vitals, agents, voice, phone
        case insights, privacy, about
        var id: String { rawValue }

        var group: PaneGroup {
            switch self {
            case .general, .features, .addons, .appearance, .motion: return .essentials
            case .layout, .pointer, .alerts: return .island
            case .live, .media, .shelf, .vitals, .agents, .voice, .phone: return .features
            case .insights, .privacy, .about: return .you
            }
        }
        var title: String {
            switch self {
            case .general: return "General"
            case .features: return "Features"
            case .addons: return "Add-ons"
            case .appearance: return "Appearance"
            case .motion: return "Motion"
            case .layout: return "Layout"
            case .pointer: return "Pointer & Gestures"
            case .alerts: return "Alerts & Quiet"
            case .live: return "Live Activities"
            case .media: return "Media"
            case .shelf: return "Shelf & Clipboard"
            case .vitals: return "Vitals"
            case .agents: return "AI Agents"
            case .voice: return "Voice & Claude"
            case .phone: return "iPhone & Health"
            case .insights: return "Insights"
            case .privacy: return "Privacy & Data"
            case .about: return "About & Help"
            }
        }
        /// One sentence under the pane's name: what lives here.
        var subtitle: String {
            switch self {
            case .general: return "Startup, keyboard shortcuts and updates."
            case .features: return "Switch \(Brand.name)'s tools on or off, and choose which may interrupt you."
            case .addons: return "Small tools for things that are easy on Windows. All off until you want them."
            case .appearance: return "The island's material, skin, colours and clock face."
            case .motion: return "How the island moves: hover, unlock, lock and page changes."
            case .layout: return "What sits on the island, page by page, and how long it stays open."
            case .pointer: return "When the island opens under the pointer, and what your trackpad does there."
            case .alerts: return "What may interrupt you on the island, and when \(Brand.name) steps aside."
            case .live: return "Timers, recordings and downloads beside the camera while they run."
            case .media: return "Now Playing, the visualizer, and the volume and brightness HUDs."
            case .shelf: return "Drop files on the notch to keep them close, and recent copies."
            case .vitals: return "Which apps cost memory, battery and CPU, and when to tell you."
            case .agents: return "Know when Claude Code or Codex is done or needs you."
            case .voice: return "Talk to \(Brand.name), and let Claude handle what it doesn't understand."
            case .phone: return "Your iPhone's battery and Health rings on the island."
            case .insights: return "How you use your Mac, and the patterns \(Brand.name) has learned."
            case .privacy: return "Everything \(Brand.name) keeps stays on this Mac. Here is all of it."
            case .about: return "Version, diagnostics, feedback and quitting."
            }
        }
        var symbol: String {
            switch self {
            case .general: return "gearshape.fill"
            case .features: return "star.square.on.square.fill"
            case .addons: return "puzzlepiece.extension.fill"
            case .appearance: return "paintbrush.fill"
            case .motion: return "sparkles"
            case .layout: return "square.grid.2x2.fill"
            case .pointer: return "hand.point.up.left.fill"
            case .alerts: return "bell.badge.fill"
            case .live: return "dot.radiowaves.left.and.right"
            case .media: return "play.rectangle.fill"
            case .shelf: return "tray.full.fill"
            case .vitals: return "waveform.path.ecg"
            case .agents: return "wand.and.stars"
            case .voice: return "mic.fill"
            case .phone: return "iphone"
            case .insights: return "chart.bar.xaxis"
            case .privacy: return "hand.raised.fill"
            case .about: return "questionmark.circle.fill"
            }
        }
        /// The coloured rounded-square icons System Settings uses; no two panes share one.
        var tint: Color {
            switch self {
            case .general: return Color(hex: "8E8E93")
            case .features: return Color(hex: "FF6482")
            case .addons: return Color(hex: "FFCC00")
            case .appearance: return Color(hex: "5E5CE6")
            case .motion: return Color(hex: "FF375F")
            case .layout: return Color(hex: "0A84FF")
            case .pointer: return Color(hex: "40C8E0")
            case .alerts: return Color(hex: "FF453A")
            case .live: return Color(hex: "FF9F0A")
            case .media: return Color(hex: "E6A700")
            case .shelf: return Color(hex: "AC8E68")
            case .vitals: return Color(hex: "30D158")
            case .agents: return Color(hex: "D97757")
            case .voice: return Color(hex: "BF5AF2")
            case .phone: return Color(hex: "48C2B8")
            case .insights: return Color(hex: "30B0C7")
            case .privacy: return Color(hex: "3A5CCC")
            case .about: return Color(hex: "636366")
            }
        }
    }

    @AppStorage("settingsLastPane") private var lastPane = Pane.general.rawValue
    @AppStorage(ScreenTimeStyle.key) private var screenTimeStyle: ScreenTimeStyle = .summary
    @State private var pane: Pane? = nil
    @State private var query = ""
    @State private var accessibilityGranted = MediaKeyTap.hasAccessibility
    @State private var editingWidget: CustomWidget?
    @State private var siriStatus: String?
    @State private var installingShortcut = false
    @State private var confirmClearUsage = false
    @State private var confirmClearVitals = false
    @State private var confirmResetAppTypes = false
    @State private var confirmClearShelf = false
    @State private var confirmClearPins = false
    /// The row search last jumped to; it stays lit briefly so the eye finds it.
    @State private var target: String?
    @State private var jumps = 0

    var body: some View {
        NavigationSplitView {
            SwiftUI.Group {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    List(selection: $pane) {
                        ForEach(PaneGroup.allCases, id: \.self) { group in
                            if let title = group.title {
                                Section(title) { ForEach(group.panes) { paneLabel($0).tag($0) } }
                            } else {
                                Section { ForEach(group.panes) { paneLabel($0).tag($0) } }
                            }
                        }
                    }
                } else {
                    searchResults
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            ScrollViewReader { proxy in
                Form {
                    PaneHeader(pane: pane ?? .general)
                    detail
                }
                .formStyle(.grouped)
                .labelStyle(SettingsLabelStyle())
                .environment(\.settingsTarget, target)
                .onChange(of: jumps) { _, _ in
                    guard let target else { return }
                    withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: .center) }
                }
            }
            .navigationTitle(pane?.title ?? "\(Brand.name)")
        }
        .frame(minWidth: 720, minHeight: 560)
        .onAppear {
            accessibilityGranted = MediaKeyTap.hasAccessibility
            canUndoPack = WelcomePacks.canUndo
            // Reopen where people left off (Apple HIG); a missing permission takes priority.
            pane = initialPane ?? (accessibilityGranted ? Pane(rawValue: lastPane) ?? .general : .general)
            if !initialQuery.isEmpty { query = initialQuery }
            if let initialAnchor { jump(to: initialAnchor) }
        }
        .onChange(of: pane) { _, new in if let new, initialPane == nil { lastPane = new.rawValue } }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            let now = MediaKeyTap.hasAccessibility
            if now != accessibilityGranted { accessibilityGranted = now }
            // A pack applied elsewhere (the tour re-run) while Settings is open.
            let undo = WelcomePacks.canUndo
            if undo != canUndoPack { canUndoPack = undo }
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
            PaneIcon(pane: pane, size: 22)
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
                            if let anchor = hit.anchor { jump(to: anchor) }
                        } label: {
                            Text(hit.label).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(hit.label)
                    }
                } header: {
                    paneLabel(p)
                }
            }
        }
    }

    /// Scrolls to a setting once its pane has drawn, and lights it up for a moment.
    private func jump(to anchor: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            target = anchor
            jumps += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                if target == anchor { target = nil }
            }
        }
    }

    /// Every word typed must appear in the setting's label, its extra keywords or its pane's name.
    static func search(_ query: String) -> [(pane: Pane, label: String, anchor: String?)] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let labels = searchIndex.filter { entry in
            let text = (entry.label + " " + entry.pane.title + " " + (labelKeywords[entry.label] ?? "")).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        // Panes that cover the words without naming them in a label still turn up, by title.
        let covered = Pane.allCases.filter { pane in
            !labels.contains { $0.pane == pane }
                && words.allSatisfy { (pane.title + " " + pane.keywords).lowercased().contains($0) }
        }
        return labels + covered.map { (pane: $0, label: $0.title, anchor: nil) }
    }

    @ViewBuilder
    private var detail: some View {
        switch pane ?? .general {
        case .general: generalPane
        case .features: featuresPane
        case .addons: addonsPane
        case .appearance: appearancePane
        case .motion: motionPane
        case .layout: layoutPane
        case .pointer: pointerPane
        case .alerts: alertsPane
        case .live: livePane
        case .media: mediaPane
        case .shelf: shelfPane
        case .vitals: vitalsPane
        case .agents: agentsPane
        case .voice: voicePane
        case .phone: phonePane
        case .insights: insightsPane
        case .privacy: privacyPane
        case .about: aboutPane
        }
    }

    /// "Change in X" — the one link that replaces a second copy of a setting.
    private func goTo(_ target: Pane, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text).foregroundStyle(.secondary)
            Button(target.title) { pane = target }.buttonStyle(.link)
            Spacer()
        }
        .font(.callout)
    }

    // MARK: General

    @ViewBuilder
    private var generalPane: some View {
        if !accessibilityGranted {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "keyboard.badge.exclamationmark").font(.system(size: 22)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Volume & brightness keys need Accessibility").font(.headline)
                        Text("Turn \(Brand.name) on in Privacy & Security › Accessibility. \(Brand.name) notices the moment you do — no relaunch needed.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button {
                    onRequestAccessibility()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Open Accessibility Settings", systemImage: "lock.open.fill")
                }
                .buttonStyle(.borderedProminent)
                .setting("Open Accessibility Settings")
                Text("If \(Brand.name) is already listed and switched on but this still says off, it's a leftover from an older build: select it, click −, then come back and press the button again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Permissions")
            }
        }
        Section("Startup") {
            Toggle(isOn: $prefs.launchAtLogin) {
                HStack(spacing: 6) {
                    Text("Start \(Brand.name) at login")
                    if !prefs.launchAtLogin { RecommendedBadge() }
                }
                Text(prefs.launchAtLogin ? "The island is there as soon as you log in." : "Off until you choose, because macOS expects apps to ask first.")
            }
            .setting("Start \(Brand.name) at login")
            Toggle("Show an island on screens without a notch", isOn: $prefs.virtualIslandOnAllScreens)
            .setting("Show an island on screens without a notch")
            Toggle(isOn: $prefs.hapticFeedback) {
                Text("Haptic feedback")
                Text("A light tap on the trackpad when the island snaps or turns a page.")
            }
            .setting("Haptic feedback")
        }
        Section {
            Toggle("⌃⌥Space starts listening", isOn: $prefs.voiceHotkey)
            .setting("⌃⌥Space starts listening")
            Toggle("⌃⌥C opens Controls, ⌃⌥I opens the island", isOn: $prefs.controlsHotkey)
            .setting("⌃⌥C opens Controls, ⌃⌥I opens the island")
        } header: {
            Text("Keyboard shortcuts")
        } footer: {
            Footnote("They work from any app, on the screen you're using. Then ← → change page (in Controls: volume), ↑ ↓ change brightness, Space plays or pauses, and Esc closes.")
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
            .setting("Check Now")
            Toggle("Check for updates automatically", isOn: Binding(get: { updates.automatic }, set: { updates.automatic = $0 }))
            .setting("Check for updates automatically")
        } header: {
            Text("Updates")
        } footer: {
            Footnote("Updates are signed; \(Brand.name) installs only ones it can verify.")
        }
        Section {
            HStack {
                Button("Preview the Island", action: onPreview)
                .setting("Preview the Island")
                Button("Show the Welcome Tour") { Onboarding.shared.start(rerun: true) }
                .setting("Show the Welcome Tour")
                Spacer()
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
    private var appearancePane: some View {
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
        } header: {
            Text("Skin")
        } footer: {
            Footnote("A skin colours the island in whichever material you pick. Its animations are in Motion.")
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
                    .setting("Tint strength")
                }
            }
        }
        Section("Look") {
            Picker("Appearance", selection: $prefs.theme) {
                ForEach(IslandTheme.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .setting("Appearance")
            LabeledContent("Corner radius") {
                HStack {
                    Slider(value: $prefs.cornerRadius, in: 6...24)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.cornerRadius)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 40)
                }
            }
            .setting("Corner radius")
            Toggle("Edge highlight", isOn: $prefs.showBorder)
            .setting("Edge highlight")
            Toggle("Shadow when open", isOn: $prefs.showShadow)
            .setting("Shadow when open")
        }
        Section("Clock face") {
            ClockFacePicker()
                .frame(height: 194)
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            Toggle("Show seconds", isOn: $prefs.showSeconds)
            .setting("Show seconds")
        }
    }

    // MARK: Motion

    @ViewBuilder
    private var motionPane: some View {
        Section {
            Toggle(isOn: $prefs.reduceMotion) {
                Text("Reduce motion")
                Text("Every animation becomes a short fade.")
            }
            .setting("Reduce motion")
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                ReducedMotionNote(text: "Reduce Motion is on in System Settings › Accessibility › Display, so animations play as a short fade.")
            }
            Picker(selection: $prefs.motion) {
                ForEach(MotionStyle.allCases) { Text($0.title).tag($0) }
            } label: { InfoLabel("Feel") }
            .pickerStyle(.segmented)
            .disabled(prefs.motionReduced)
            .setting("Feel")
            Toggle("Skin animations", isOn: $prefs.skinMoments)
                .disabled(prefs.motionReduced)
            .setting("Skin animations")
            Button("Play a Preview", systemImage: "play.fill", action: onPreview)
            .setting("Play a Preview")
        } header: {
            Text("Everywhere")
        } footer: {
            if prefs.motionReduced {
                Footnote("While motion is reduced, the styles below are kept but play as fades.")
            }
        }

        Section {
            StylePicker(selection: $prefs.hoverStyle)
                .disabled(prefs.motionReduced)
            Text(prefs.hoverStyle.blurb).font(.caption).foregroundStyle(.secondary)
            LabeledContent {
                Slider(value: Binding(get: { 2.3 - prefs.hoverSpeed }, set: { prefs.hoverSpeed = 2.3 - $0 }), in: 0.3...2) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("Calm").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("Snappy").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 280)
            } label: { InfoLabel("Hover speed") }
            .disabled(prefs.hoverStyle == .instant || prefs.motionReduced)
            .setting("Hover speed")
            Button("Play the Hover", systemImage: "play.fill", action: onPreviewHover)
            .setting("Play the Hover")
        } header: {
            Text("When the pointer arrives")
        } footer: {
            Footnote("When it opens, and for how long it waits, is in Pointer & Gestures.")
        }

        momentSection(.unlock, enabled: $prefs.idlePresence, style: $prefs.unlockStyle, duration: $prefs.unlockDuration,
                      footer: "Plays the moment you unlock: the padlock springs open, then the time and battery cascade in beside the camera.")
        momentSection(.lock, enabled: $prefs.lockMoment, style: $prefs.lockStyle, duration: $prefs.lockDuration,
                      footer: "Plays when you lock from \(Brand.name) (the Lock button, a gesture or “lock the Mac”). Locking from the keyboard or the Apple menu can't show it: the lock screen covers the island first.")
        Section {
            LabeledContent("Unlock and lock speed") {
                Slider(value: Binding(get: { 2.3 - prefs.momentSpeed }, set: { prefs.momentSpeed = 2.3 - $0 }), in: 0.3...2) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("Calm").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("Snappy").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 280)
            }
            .setting("Unlock and lock speed")
            Picker("Page change", selection: $prefs.pageEffect) {
                ForEach(PageEffect.allCases) { Text($0.title).tag($0) }
            }
            .disabled(!prefs.swipeToChangePage || prefs.motionReduced)
            .setting("Page change")
        } header: {
            Text("Timing and pages")
        } footer: {
            Footnote("Every change here plays on the island so you can see it. Lock previews never lock the Mac. Their layouts are arranged in Layout.")
        }

        Section {
            RestoreRecommended(pane: "Motion", changes: prefs.motionChanges) { prefs.restoreMotionDefaults() }
        }
    }

    @ViewBuilder
    private func momentSection(_ moment: Moment, enabled: Binding<Bool>, style: Binding<HoverStyle>,
                               duration: Binding<Double>, footer: String) -> some View {
        Section {
            Toggle(isOn: enabled) {
                Label("Play the \(moment.title) animation", systemImage: moment == .unlock ? "lock.open.fill" : "lock.fill")
            }
            SwiftUI.Group {
                StylePicker(selection: style)
                    .disabled(prefs.motionReduced)
                LabeledContent("Shows for") {
                    HStack {
                        Slider(value: duration, in: 0.6...6).frame(maxWidth: 220)
                        Text(String(format: "%.1f s", duration.wrappedValue)).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 44)
                    }
                }
                HStack {
                    Spacer()
                    Button("Play", systemImage: "play.fill") { onPlayMoment(moment) }
                }
            }
            .disabled(!enabled.wrappedValue)
        } header: {
            Text(moment == .unlock ? "When you unlock" : "When you lock")
        } footer: {
            Footnote(footer)
        }
    }

    // MARK: Layout

    @ViewBuilder
    private var layoutPane: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Arrange the island right on your notch").font(.headline)
                    Text("Drag any icon or widget anywhere, drag the corner dot to resize, ⊖ to remove. Or right-click the island › Edit Island.")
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
            .setting("Edit Island")
        }
        Section {
            WelcomePackList(onEditIsland: onEditIsland, onApplied: { canUndoPack = WelcomePacks.canUndo })
        } header: {
            Text("Choose a Welcome Pack")
        }
        .setting("Choose a Welcome Pack")
        if canUndoPack {
            Section {
                Button("Put Back the Layout from Before") {
                    WelcomePacks.undo()
                    canUndoPack = WelcomePacks.canUndo
                }
                .setting("Put Back the Layout from Before")
            } footer: {
                Footnote("Undoes the last welcome pack, from the tour or here, with every page as you had it.")
            }
        }
        Section("Other layouts") {
            LabeledContent("Controls panel") { Button("Arrange…", action: onEditControls) }
            .setting("Controls panel")
            LabeledContent("Controls style") {
                let modules = prefs.design.controls.contains(.tile(.controls))
                Button(modules ? "Use the Classic Controls" : "Use the Modules") {
                    if modules {
                        let before = UserDefaults.standard.data(forKey: "controlsBeforeModules")
                            .flatMap { try? JSONDecoder().decode(IslandCanvas.self, from: $0) }
                        prefs.design.controls = before ?? CanvasGeometry.classicControls()
                    } else {
                        if let data = try? JSONEncoder().encode(prefs.design.controls) {
                            UserDefaults.standard.set(data, forKey: "controlsBeforeModules")
                        }
                        prefs.design.controls = CanvasGeometry.defaultControls()
                    }
                }
            }
            .setting("Controls style")
            LabeledContent("Hover glance") { Button("Arrange…", action: onEditHover) }
            .setting("Hover glance")
            LabeledContent("Unlock moment") { Button("Arrange…") { onEditMoment(.unlock) } }
            .setting("Unlock moment")
            LabeledContent("Lock moment") { Button("Arrange…") { onEditMoment(.lock) } }
            .setting("Lock moment")
            LabeledContent {
                HStack {
                    Slider(value: $prefs.glanceWidth, in: EditIslandView.glanceRange)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.glanceWidth)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            } label: { InfoLabel("Glance width") }
            .setting("Glance width")
        }
        Section {
            Picker(selection: $prefs.openToLastPage) {
                Text("Show the last page").tag(true)
                Text("Always start on page 1").tag(false)
            } label: { InfoLabel("When the island opens") }
            .setting("When the island opens")
            LabeledContent {
                HStack {
                    Slider(value: $prefs.lingerTime, in: 0.3...6)
                        .frame(maxWidth: 220)
                    Text(String(format: "%.1f s", prefs.lingerTime)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            } label: { InfoLabel("Stay open after the pointer leaves") }
            .setting("Stay open after the pointer leaves")
        } header: {
            Text("Opening and closing")
        } footer: {
            Footnote("Widgets you flip through, like the Smart Stack, always stay on the card you left them on. The stay-open time applies to pages with the items below on them.")
        }
        Section {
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
            Text("Keep open longer for")
        } footer: {
            Footnote("Pages with these on them don't fold away the moment the pointer slips off — handy for things you work with, like the Shelf or the Controls sliders.")
        }
        Section {
            if prefs.customWidgets.isEmpty {
                Text("Notes, world clocks, countdowns, app and link launchers, and shell commands. Once made they appear in the island's edit bar.")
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
                    .accessibilityLabel("Delete \(widget.name)")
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
                .setting("Build Your Own")
            }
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

    // MARK: Pointer & Gestures

    @ViewBuilder
    private var pointerPane: some View {
        Section {
            Toggle("Open when the pointer rests on the island", isOn: $prefs.expandOnHover)
            .setting("Open when the pointer rests on the island")
            SwiftUI.Group {
                Picker(selection: Binding(
                    get: { prefs.action(for: .hover) },
                    set: { prefs.gestureMap[GestureKind.hover.rawValue] = $0.rawValue }
                )) {
                    ForEach(GestureKind.hover.choices) { action in
                        Label(action.title, systemImage: action.symbol).tag(action)
                    }
                } label: { InfoLabel("Resting the pointer shows") }
                .setting("Resting the pointer shows")
                Picker(selection: $prefs.hoverReach) {
                    ForEach(HoverReach.allCases) { Text($0.title).tag($0) }
                } label: { InfoLabel("Hover area") }
                .pickerStyle(.segmented)
                .setting("Hover area")
                LabeledContent {
                    HStack {
                        Slider(value: $prefs.hoverDelay, in: 0...0.8)
                            .frame(maxWidth: 220)
                        Text(String(format: "%.2f s", prefs.hoverDelay)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                    }
                } label: { InfoLabel("Rest before opening") }
                .setting("Rest before opening")
                LabeledContent {
                    HStack {
                        Slider(value: $prefs.hoverGrace, in: 0...1.5)
                            .frame(maxWidth: 220)
                        Text(String(format: "%.2f s", prefs.hoverGrace)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                    }
                } label: { InfoLabel("Stay after leaving") }
                .setting("Stay after leaving")
            }
            .disabled(!prefs.expandOnHover)
        } header: {
            Text("Hover")
        } footer: {
            Footnote("Clicks beside the notch always reach the menu bar.")
        }

        Section {
            ForEach(GestureKind.allCases.filter { $0 != .hover }) { kind in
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
        } header: {
            Text("What each gesture does")
        } footer: {
            Footnote("Right-click always opens the island's menu. Click-dragging with a mouse counts as a swipe.")
        }

        Section {
            Toggle("Swipes can change page", isOn: $prefs.swipeToChangePage)
            .setting("Swipes can change page")
            Picker("Next page", selection: $prefs.swipeRightForNext) {
                Text("Swipe right").tag(true)
                Text("Swipe left").tag(false)
            }
            .pickerStyle(.segmented)
            .disabled(!prefs.swipeToChangePage)
            .setting("Next page")
            Toggle(isOn: $prefs.continuousSwipe) {
                InfoLabel("Continuous swipe")
                Text("Keep swiping across the open island to run through every page.")
            }
            .disabled(!prefs.swipeToChangePage)
            .setting("Continuous swipe")
            LabeledContent {
                VStack(alignment: .trailing, spacing: 2) {
                    Slider(value: $prefs.swipeSensitivity, in: 0...1) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Deliberate").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("Light").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 280)
                    Text(sensitivityHint).font(.caption).foregroundStyle(.secondary)
                }
            } label: { InfoLabel("Swipe sensitivity") }
            .setting("Swipe sensitivity")
            Toggle("Swipe up and down over the island", isOn: $prefs.scrollToOpen)
            .setting("Swipe up and down over the island")
            Picker(selection: $prefs.optionScrollTarget) {
                ForEach(AdjustTarget.allCases) { Text($0.title).tag($0) }
            } label: { InfoLabel("⌥ + two-finger scroll adjusts") }
            .setting("⌥ + two-finger scroll adjusts")
        } header: {
            Text("Trackpad")
        } footer: {
            Footnote("Pull down on the island's right end for Controls, anywhere else to open it. Page animations are in Motion; keyboard shortcuts in General.")
        }

        Section {
            RestoreRecommended(pane: "Pointer & Gestures", changes: prefs.pointerChanges) { prefs.restorePointerDefaults() }
        }
    }

    private var sensitivityHint: String {
        let distance = Int(140 - 120 * prefs.swipeSensitivity)
        switch prefs.swipeSensitivity {
        case ..<0.3: return "Deliberate — about \(distance) pt of swipe"
        case ..<0.7: return "Balanced — about \(distance) pt of swipe"
        default: return "Light — about \(distance) pt of swipe"
        }
    }

    // MARK: Alerts & Quiet

    @ViewBuilder
    private var alertsPane: some View {
        Section {
            Toggle("Charging and battery warnings", isOn: $prefs.batteryAlerts)
            .setting("Charging and battery warnings")
            Toggle("Charging animation", isOn: $prefs.chargingAnimation)
            .setting("Charging animation")
            Toggle("AirPods and accessories connecting, with their batteries", isOn: $prefs.deviceAnimation)
            .setting("AirPods and accessories connecting, with their batteries")
            Toggle("Other Bluetooth devices connecting", isOn: $prefs.bluetoothAlerts)
            .setting("Other Bluetooth devices connecting")
            Toggle("Focus mode changes", isOn: $prefs.focusAlerts)
            .setting("Focus mode changes")
            let accessories = deviceBatteries.devices.filter { $0.symbol != "iphone" && $0.symbol != "ipad" }
            ForEach(accessories) { d in
                LabeledContent {
                    Text(d.batteries.map { ($0.label.isEmpty ? "" : $0.label + " ") + "\($0.percent)%" }.joined(separator: "  "))
                        .monospacedDigit().foregroundStyle(.secondary)
                } label: {
                    Label(d.name, systemImage: d.symbol)
                }
            }
        } header: {
            Text("Show on the island")
        } footer: {
            Footnote("Each appears briefly beside the camera, then folds away. Batteries come straight from AirPods, Beats and Magic accessories.")
        }
        Section {
            Toggle("Step aside while an app is full screen", isOn: $prefs.quietInFullScreen)
            .setting("Step aside while an app is full screen")
            Toggle("Step aside while the screen is shared or recorded", isOn: $prefs.quietWhileSharing)
            .setting("Step aside while the screen is shared or recorded")
            if prefs.quietInFullScreen {
                ForEach(prefs.quietExceptions, id: \.self) { id in
                    LabeledContent {
                        Button("Remove") { prefs.quietExceptions.removeAll { $0 == id } }
                    } label: {
                        Label(Self.appName(id), systemImage: "macwindow")
                    }
                }
                Button("Keep the Island in an App's Full Screen…") { addQuietException() }
                .setting("Keep the Island in an App's Full Screen…")
            }
        } header: {
            Text("Step aside")
        } footer: {
            Footnote("While \(Brand.name) steps aside, alerts wait and appear as one summary when you're back. Volume and brightness still show when you change them, and ⌃⌥C still opens Controls.")
        }
        Section {
            Toggle(isOn: $prefs.showOnLockScreen) {
                Text("Show on the Lock Screen")
                Text("Now Playing, charging, AirPods and timers stay on the notch while the Mac is locked.")
            }
            .disabled(!SkyLight.isAvailable)
            .setting("Show on the Lock Screen")
        } header: {
            Text("Lock Screen")
        } footer: {
            Footnote("Anyone can see a locked Mac, so only what macOS shows there itself appears: no alert text, Shelf, calendar or personal widgets.")
        }
        Section {
            goTo(.vitals, "Alerts about apps using memory, battery or CPU are in")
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

    // MARK: Live Activities

    @ViewBuilder
    private var livePane: some View {
        Section {
            Toggle(isOn: $prefs.liveActivitiesTakeOver) { InfoLabel("Take over the resting island while something runs") }
            .setting("Take over the resting island while something runs")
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
            Footnote("Its progress shows left of the camera, its time on the right.")
        }

        Section {
            LabeledContent("Focus") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.pomodoroFocusMinutes)) min").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.pomodoroFocusMinutes, in: 5...90, step: 5).labelsHidden()
                }
            }
            .setting("Focus")
            LabeledContent("Break") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.pomodoroBreakMinutes)) min").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.pomodoroBreakMinutes, in: 1...30).labelsHidden()
                }
            }
            .setting("Break")
            Toggle("Play a sound when a timer ends", isOn: $prefs.activitySounds)
            .setting("Play a sound when a timer ends")
            HStack {
                Button("5-minute Timer", systemImage: "timer") { activityCenter.startTimer(minutes: 5) }
                .setting("5-minute Timer")
                Button("Start Pomodoro", systemImage: "brain.head.profile") { activityCenter.startPomodoro() }
                .setting("Start Pomodoro")
            }
        } header: {
            Text("Timers & Pomodoro")
        } footer: {
            Footnote("Start one by voice (“set a timer for 10 minutes”, “start a pomodoro”) or from the island's right-click menu.")
        }
    }

    // MARK: Media

    @ViewBuilder
    private var mediaPane: some View {
        Section {
            Picker("Show what's playing from", selection: $prefs.nowPlayingSources) {
                ForEach(NowPlayingSources.allCases) { Text($0.title).tag($0) }
            }
            .setting("Show what's playing from")
            Toggle("Hide Now Playing while the player is full screen", isOn: $prefs.hideNowPlayingInFullScreen)
            .setting("Hide Now Playing while the player is full screen")
            Toggle("Keep music controls while paused", isOn: $prefs.keepMusicWhenPaused)
            .setting("Keep music controls while paused")
            LabeledContent("Right now") {
                Text(nowPlayingStatus).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .setting("Right now")
        } header: {
            Text("Now Playing")
        } footer: {
            Footnote("Music, also in browsers: YouTube Music, Spotify, SoundCloud and other music sites show; YouTube, Netflix and other videos don't. Everything adds videos. Full screen hides any of them while you watch.")
        }
        Section {
            Toggle("Audio visualizer", isOn: $prefs.showVisualizer)
            .setting("Audio visualizer")
            Picker(selection: $prefs.liveVisualizer) {
                Text("Rhythm — no permission needed").tag(false)
                Text("Real audio — asks once").tag(true)
            } label: { InfoLabel("Visualizer source") }
            .disabled(!prefs.showVisualizer)
            .setting("Visualizer source")
        } header: {
            Text("Visualizer")
        } footer: {
            Footnote("Real audio hears sound only, never the screen, and nothing is stored or sent.")
        }
        Section {
            Toggle("Replace the volume HUD", isOn: $prefs.replaceVolumeHUD)
            .setting("Replace the volume HUD")
            Toggle("Replace the brightness HUD", isOn: $prefs.replaceBrightnessHUD)
            .setting("Replace the brightness HUD")
            if !BrightnessService.isAvailable {
                Text("Brightness control isn't available on this Mac, so the system HUD stays.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Volume and brightness")
        }
    }

    private var nowPlayingStatus: String {
        if let reason = mediaModel.hiddenReason { return "Hidden — \(reason)" }
        if mediaModel.hasTrack {
            return (mediaModel.isPlaying ? "" : "Paused · ") + "\(mediaModel.now.title) · \(mediaModel.now.app)"
        }
        return "Nothing playing"
    }

    // MARK: Shelf & Clipboard

    @ViewBuilder
    private var shelfPane: some View {
        Section {
            Toggle(isOn: $prefs.dropAnywhere) {
                Text("Drop files anywhere on the island")
                Text("Drag a file toward the notch and the island opens to catch it, whatever it's showing.")
            }
            .setting("Drop files anywhere on the island")
            LabeledContent {
                HStack {
                    Slider(value: $prefs.dragCatchDistance, in: 20...400)
                        .frame(maxWidth: 220)
                    Text("\(Int(prefs.dragCatchDistance)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 52)
                }
            } label: { InfoLabel("Opens when the file is within") }
            .disabled(!prefs.dropAnywhere)
            .setting("Opens when the file is within")
            Toggle("Show the Shelf after dropping", isOn: $prefs.openShelfAfterDrop)
            .setting("Show the Shelf after dropping")
            Toggle(isOn: $prefs.shelfRemoveAfterDrop) {
                Text("Remove items after dragging them out")
                Text("Drop them in a folder, an email or a chat and they leave the Shelf.")
            }
            .setting("Remove items after dragging them out")
            LabeledContent("Shelf holds up to") {
                HStack(spacing: 6) {
                    Text("\(prefs.shelfLimit) items").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.shelfLimit, in: 3...40).labelsHidden()
                }
            }
            .setting("Shelf holds up to")
            HStack {
                Button("Show the Drop Target", systemImage: "tray.and.arrow.down", action: onTryDropZone)
                .setting("Show the Drop Target")
                Spacer()
            }
        } header: {
            Text("Shelf")
        } footer: {
            Footnote("Click to select, ⌘-click to add more, ⇧-click for a range, then drag any of them to take them all. Files from Finder stay where they are; the Shelf just remembers them. Right-click a picture for Copy Text in Image, read on this Mac.")
        }

        Section {
            Toggle(isOn: $prefs.clipboardHistory) {
                Text("Keep recent copies in the Shelf")
                Text("Click one to copy it again, or drag it out.")
            }
            .setting("Keep recent copies in the Shelf")
            LabeledContent("Remember") {
                HStack(spacing: 6) {
                    Text("\(prefs.clipboardLimit) copies").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.clipboardLimit, in: 1...20).labelsHidden()
                }
            }
            .disabled(!prefs.clipboardHistory)
            .setting("Remember")
        } header: {
            Text("Clipboard")
        } footer: {
            Footnote("Never passwords. Recent copies stay in memory only; copies you pin are saved on this Mac until you unpin them. What's kept, and clearing it, is in Privacy & Data.")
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
                    Text("Press and hold the island or press ⌃⌥Space, then speak: “volume 40”, “next song”, “open Safari”, “what's my battery”. \(Brand.name) understands these instantly, offline.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle("Speak replies aloud", isOn: $prefs.spokenReplies)
            .setting("Speak replies aloud")
            HStack {
                Button {
                    installingCommandShortcut = true
                    feedback.installSiriShortcut(name: "Ask Perch", path: "command") { error in
                        installingCommandShortcut = false
                        siriStatus = error ?? "Shortcuts opened — click Add Shortcut, then say “Hey Siri, Ask Perch”."
                    }
                } label: { Label("Add “Ask Perch” to Siri", systemImage: "plus.circle.fill") }
                .disabled(installingCommandShortcut)
                .setting("Add “Ask Perch” to Siri")
                if installingCommandShortcut { ProgressView().controlSize(.small) }
            }
            if let siriStatus { Text(siriStatus).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Voice")
        } footer: {
            Footnote("The ⌃⌥Space shortcut is in General.")
        }

        Section {
            Toggle("Use Claude for anything \(Brand.name) doesn't understand", isOn: $prefs.claudeEnabled)
            .setting("Use Claude for anything \(Brand.name) doesn't understand")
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
            .setting("Claude API key")
            Picker("Model", selection: $prefs.claudeModel) {
                Text("Claude Opus 5.5").tag("claude-opus-5-5")
                Text("Claude Sonnet 5.5").tag("claude-sonnet-5-5")
                Text("Claude Fable 5.1").tag("claude-fable-5-1")
                Text("Claude Haiku 4.5").tag("claude-haiku-4-5")
            }
            .setting("Model")
            Picker("Effort", selection: $prefs.claudeEffort) {
                Text("Low — quickest replies").tag("low")
                Text("Medium").tag("medium")
                Text("High — most thorough").tag("high")
            }
            .disabled(prefs.claudeModel == "claude-haiku-4-5")
            .setting("Effort")
            Toggle("Let Claude run AppleScript and shell commands", isOn: $prefs.claudeAllowScripts)
            .setting("Let Claude run AppleScript and shell commands")
            if prefs.claudeAllowScripts {
                Label("Every script waits for you to click Allow on the island, and is refused if you don't answer within 30 seconds.", systemImage: "hand.raised.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Claude")
        } footer: {
            Footnote("Requests \(Brand.name) can't handle itself are sent to Anthropic's API with your key, which is stored in the macOS keychain. Claude can change \(Brand.name)'s settings, adjust volume and brightness, open apps and links, and read the island's status.")
        }
    }

    // MARK: iPhone & Health

    @ViewBuilder
    private var phonePane: some View {
        Section {
            LabeledContent("iPhone") {
                if let phone = deviceBatteries.devices.first(where: { $0.symbol == "iphone" || $0.symbol == "ipad" }) {
                    Text("\(phone.batteries.first?.percent ?? 0)% · \(phone.updated.formatted(.relative(presentation: .named)))")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not set up").foregroundStyle(.secondary)
                }
            }
            .setting("iPhone")
            HStack {
                Button("Add the \(Brand.name) Battery Shortcut", systemImage: "plus.circle") {
                    phoneShortcutStatus = "Preparing…"
                    deviceBatteries.installShortcut { error in
                        phoneShortcutStatus = error ?? "Added — now set up the automation on your iPhone (below)."
                    }
                }
                .setting("Add the \(Brand.name) Battery Shortcut")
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
            Footnote("Apple doesn't share the iPhone's battery with Mac apps, so a small shortcut saves it to iCloud Drive. 1) Click Add — it syncs to your iPhone. 2) On the iPhone: Shortcuts › Automation › New › Battery Level (or Charger) › Run “Perch Battery” › Run Immediately.")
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
            .setting("Today's activity")
            HStack {
                Button("Copy the File Format") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("steps=8421\nmove=412\nmoveGoal=500\nexercise=24\nexerciseGoal=30\nstand=9\nstandGoal=12\nheart=72", forType: .string)
                }
                .setting("Copy the File Format")
                Spacer()
                Button("Show Folder") {
                    try? FileManager.default.createDirectory(at: DeviceBatteries.inbox, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(DeviceBatteries.inbox)
                }
            }
        } header: {
            Text("Health from iPhone")
        } footer: {
            Footnote("Health data stays on your iPhone unless you send it. In Shortcuts on the iPhone: 1) Find Health Samples for Steps, Active Energy, Exercise Minutes and Stand Hours, today. 2) Put the totals in a Text action, one per line: steps=, move=, exercise=, stand=. 3) Save File to Shortcuts › Perch › health.txt, replacing it. 4) Run it every hour with an automation.")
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
            LabeledContent("Daily screen-time goal (Mac Rings)") {
                HStack(spacing: 6) {
                    Text("\(Int(prefs.screenTimeGoal)) h").monospacedDigit().foregroundStyle(.secondary)
                    Stepper("", value: $prefs.screenTimeGoal, in: 1...16).labelsHidden()
                }
            }
            .setting("Daily screen-time goal (Mac Rings)")
            Picker("Screen Time widget", selection: $screenTimeStyle) {
                ForEach(ScreenTimeStyle.allCases) { Text($0.title).tag($0) }
            }
            .setting("Screen Time widget")
        }

        let appTypeIDs = AppTypes.settingsApps(usage.appUsage, overrides: prefs.appTypeOverrides)
        Section {
            if appTypeIDs.isEmpty {
                Text("No app time recorded yet.").foregroundStyle(.secondary)
                    .setting("Change an app's type")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    InfoLabel("Change an app's type")
                    ForEach(appTypeIDs, id: \.self) { id in
                        appTypeRow(id)
                    }
                }
                .padding(.vertical, 4)
                .setting("Change an app's type")
            }
            Button("Reset All App Types to Automatic…") { confirmResetAppTypes = true }
                .disabled(prefs.appTypeOverrides.isEmpty)
                .setting("Reset All App Types to Automatic…")
        } header: {
            Text("App types")
        } footer: {
            Footnote(SettingsHelp.appTypesFootnote)
        }
        .confirmationDialog("Reset all app types?", isPresented: $confirmResetAppTypes) {
            Button(role: .destructive) { prefs.resetAppTypes() } label: { Text("Reset All") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every app goes back to its automatic type. Recorded time is kept.")
        }

        Section {
            if usage.insights.isEmpty {
                Text(prefs.learnFromUsage ? "\(Brand.name) is still learning. Patterns appear after a few days of normal use."
                                          : "Learning is off.").foregroundStyle(.secondary)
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
        } header: {
            Text("Learned patterns")
        } footer: {
            Footnote("Learning, and clearing what's been learned, are in Privacy & Data.")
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
    }

    // MARK: App types (Screen Time)

    private func appTypeRow(_ id: String) -> some View {
        let auto = AppTypeLookup.shared.automatic(id)
        let autoTitle = AppTypeText.automaticTitle(auto)
        let choice = Binding<AppType?>(
            get: { prefs.appTypeOverrides[id].flatMap(AppType.init(rawValue:)) },
            set: { prefs.setAppType($0, for: id) })
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let name = url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? id
        return HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
            }
            Picker(name, selection: choice) {
                Text(autoTitle).tag(AppType?.none)
                Divider()
                ForEach(AppType.allCases) { Text($0.title).tag(AppType?.some($0)) }
            }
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

    // MARK: Privacy & Data

    @ViewBuilder
    private var privacyPane: some View {
        Section {
            LabeledContent {
                Button("Clear…") { confirmClearUsage = true }
            } label: {
                Text("Usage patterns")
                Text("App time and \(Brand.name) actions, for Insights and suggestions")
            }
            .setting("Usage patterns")
            LabeledContent {
                HStack(spacing: 8) {
                    Picker("Keep Vitals history for", selection: $prefs.vitalsHistoryDays) {
                        ForEach([1, 3, 7, 14, 30], id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Button("Clear…") { confirmClearVitals = true }
                }
            } label: {
                Text("Vitals history")
                Text("Each app's memory, CPU and battery readings, so Vitals knows what's usual")
            }
            .setting("Vitals history")
            LabeledContent {
                Text(prefs.clipboardHistory ? "Last \(prefs.clipboardLimit)" : "Off").foregroundStyle(.secondary)
            } label: {
                Text("Clipboard copies")
                Text("Recent copies are forgotten when \(Brand.name) quits, and copies from password apps, and anything that looks like a password, are never kept. Pinned copies are saved on this Mac until you unpin them")
            }
            .setting("Clipboard copies")
            LabeledContent {
                Button("Clear Pins…") { confirmClearPins = true }
            } label: {
                Text("Pinned copies")
                Text("Saved on this Mac, in \(Brand.name)'s Application Support folder (Application Support/\(Brand.name)/Pinned). Switching clipboard history off keeps them")
            }
            .setting("Pinned copies")
            LabeledContent {
                Text("14 days").foregroundStyle(.secondary)
            } label: {
                Text("Focus blocks")
                Text("When each one finished, kept for 14 days")
            }
            .setting("Focus blocks")
            LabeledContent {
                Button("Clear…") { confirmClearShelf = true }
            } label: {
                Text("Shelf")
                Text("Links to files you dropped, and screenshots kept until you remove them")
            }
            .setting("Shelf")
            LabeledContent {
                Text(keySaved ? "In your keychain" : "None").foregroundStyle(.secondary)
            } label: {
                Text("Claude API key")
                Text("Change or remove it in Voice & Claude")
            }
            .setting("Claude API key")
        } header: {
            Text("What \(Brand.name) keeps")
        } footer: {
            Footnote("Nothing here leaves this Mac. Claude, when you turn it on, sends only the request you make.")
        }
        Section("Learning") {
            Toggle(isOn: $prefs.learnFromUsage) {
                Text("Learn from how I use this Mac")
                Text("Finds patterns for Insights and suggestions.")
            }
            .setting("Learn from how I use this Mac")
        }
        .confirmationDialog("Clear usage history?", isPresented: $confirmClearUsage) {
            Button("Clear History", role: .destructive) { usage.clear() }
            .setting("Clear History")
        } message: {
            Text("Insights and learned patterns start again from today.")
        }
        .confirmationDialog("Clear pinned copies?", isPresented: $confirmClearPins) {
            Button("Clear Pins", role: .destructive) { ClipboardStore.shared.clearPins() }
        } message: {
            Text("Every pinned copy is removed from this Mac. Recent copies are not affected.")
        }
        .confirmationDialog("Clear the Shelf?", isPresented: $confirmClearShelf) {
            Button("Clear the Shelf", role: .destructive, action: onClearShelf)
            .setting("Clear the Shelf")
        } message: {
            Text("Everything on the Shelf is removed. Files from Finder stay where they are.")
        }
        .confirmationDialog("Clear Vitals history?", isPresented: $confirmClearVitals) {
            Button("Clear History", role: .destructive) { VitalsMonitor.shared.clearHistory() }
        } message: {
            Text("Vitals forgets every app's usual size and starts learning again.")
        }
    }

    // MARK: About & Help

    @ViewBuilder
    private var aboutPane: some View {
        Section {
            HStack(spacing: 14) {
                if let skin = Skin.find(prefs.skinID) {
                    SkinArtIcon(skin: skin, size: 66).frame(width: 54, height: 54)
                } else {
                    PerchMarkIcon(size: 66).frame(width: 54, height: 54)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Brand.name) \(UpdateService.currentVersion) (build \(UpdateService.currentBuild))").font(.title3.bold())
                    Text("Your notch, doing something useful.").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        Section {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "envelope.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Send feedback").font(.headline)
                    Text("Report a bug, glitch or idea. You see everything first, and nothing is sent until you press Send.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Send feedback…") { onSendFeedback() }.buttonStyle(.borderedProminent)
                .setting("Send feedback…")
            }
        } header: {
            Text("Feedback")
        }
        Section {
            HStack(spacing: 12) {
                Image(systemName: accessibilityGranted ? "checkmark.shield.fill" : "keyboard.badge.exclamationmark")
                    .foregroundStyle(accessibilityGranted ? .green : .orange)
                Text(accessibilityGranted ? "Accessibility: volume and brightness keys are on" : "Accessibility is off — see General")
            }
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
        Section {
            let zone = time.timeZone
            LabeledContent("Time zone", value: "\(zone.localizedName(for: .standard, locale: .current) ?? zone.identifier) · \(TimeZone.gmtOffsetString(zone.secondsFromGMT()))")
            .setting("Time zone")
            if let sync = time.sync {
                LabeledContent("Server", value: "\(sync.server)\(sync.address.map { " (\($0))" } ?? "")")
                .setting("Server")
                LabeledContent("Mac clock vs Apple", value: ClockTile.offsetString(-sync.offset))
                .setting("Mac clock vs Apple")
                LabeledContent("Last synced", value: sync.at.formatted(date: .omitted, time: .standard))
                .setting("Last synced")
            } else if let error = time.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else {
                Label("Syncing with \(time.server)…", systemImage: "clock.arrow.circlepath")
            }
            Button("Sync Now") { time.refresh() }
            .setting("Sync Now")
        } header: {
            Text("Apple time")
        } footer: {
            Footnote("The Clock widget checks the Mac's clock against Apple's time servers. macOS sets the time zone from your location when “Set time zone automatically” is on.")
        }
        #if DEBUG
        Section {
            HStack {
                Button {
                    installingShortcut = true
                    siriStatus = nil
                    feedback.installSiriShortcut { error in
                        installingShortcut = false
                        siriStatus = error ?? "Shortcuts opened — click Add Shortcut, then try “Hey Siri, \(FeedbackService.shortcutName)”."
                    }
                } label: {
                    Label("Add “\(FeedbackService.shortcutName)” to Siri", systemImage: "plus.circle.fill")
                }
                .disabled(installingShortcut)
                Spacer()
                Button("Show Inbox") { feedback.revealInbox() }
                .setting("Show Inbox")
            }
            ForEach(feedback.recent.reversed()) { entry in
                Text(entry.text).foregroundStyle(.secondary)
            }
        } header: {
            Text("Tell Claude what to change (Debug builds)")
        }
        #endif
        Section {
            HStack {
                Spacer()
                Button("Quit \(Brand.name)", role: .destructive) { NSApp.terminate(nil) }
                .setting("Quit \(Brand.name)")
            }
        }
    }
}

/// Icon, name and one sentence at the top of every pane, so you always know where you are.
struct PaneHeader: View {
    let pane: SettingsView.Pane
    var body: some View {
        Section {
            HStack(spacing: 12) {
                PaneIcon(pane: pane, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pane.title).font(.system(size: 17, weight: .semibold))
                    Text(pane.subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        }
    }
}

struct PaneIcon: View {
    let pane: SettingsView.Pane
    let size: CGFloat
    var body: some View {
        Image(systemName: pane.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(pane.tint.gradient))
            .accessibilityHidden(true)
    }
}

/// Shown only where the default differs from what we recommend, because Perch must ask first.
struct RecommendedBadge: View {
    var body: some View {
        Text("Recommended")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
            .foregroundStyle(Color.accentColor)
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
    var text = "Reduce motion is on, so this plays as a short fade. Turn it off in Motion to see each style."
    var body: some View {
        Label(text, systemImage: "figure.walk.motion")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
