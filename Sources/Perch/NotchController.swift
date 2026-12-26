import AppKit
import SwiftUI
import Combine

/// Owns the window, the services, and the wiring between them. Main thread only.
final class NotchController: NSObject {

    private let prefs = Preferences.shared
    private let media = MediaController()
    private let calendar = CalendarService()
    private let shelf = ShelfStore()
    private let activities = ActivityCenter.shared
    private let quietWatch = QuietWatch()
    private let power = PowerModel()
    private let time = TimeService()
    private let feedback = FeedbackService()
    private let controls = ControlsModel()
    private let bus = ActionBus()
    private let usage = UsageStore.shared
    private let voice = VoiceService.shared
    private var voiceIsland: Island?
    private var hotkeyMonitors: [Any] = []
    private var magnifyMonitor: Any?
    private var pinchAccum: CGFloat = 0
    private var pinchSpent = false
    private var feedbackWindow: NSWindow?
    private var sendFeedbackWindow: NSWindow?
    private var sendFeedbackModel: SendFeedbackModel?
    private let feedbackDelivery = FeedbackDelivery()

    private let keyTap = MediaKeyTap()
    private let powerService = PowerService()
    private let deviceService = DeviceService()
    private let focusService = FocusService()

    /// One island per display: the real notch, plus a virtual pill on every other screen.
    private var islands: [Island] = []
    private var scrollMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalMouseMonitor: Any?
    private var settingsWindow: NSWindow?
    private var batteryTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    // MARK: lifecycle

    func start() {
        PerchLog.shared.start()
        feedbackDelivery.sweepLeftovers()
        feedbackDelivery.onLateOutcome = { [weak self] outcome in
            switch outcome {
            case .saved(_, let note):
                // The window is gone, so its "Copy address" button is too: copy the address now.
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Brand.feedbackEmail, forType: .string)
                self?.present(Transient(kind: .alert(symbol: "tray.and.arrow.down.fill", title: "Report saved to Downloads",
                                                     detail: note + " The address is copied.", tint: .yellow), duration: 10))
            case .failed(let message):
                self?.present(Transient(kind: .alert(symbol: "exclamationmark.triangle.fill", title: "Report not sent",
                                                     detail: message, tint: .red), duration: 8))
            case .emailOpened: break
            }
        }
        buildIslands()
        startServices()
        observeSystem()
        observePreferences()
        installScrollMonitor()
        installClickThroughMonitor()
        installFileDragMonitor()
        observeLockedCapabilities()
        observeUpdates()
        quietWatch.onChange = { [weak self] in self?.applyQuiet() }
        quietWatch.onTick = { [weak self] in
            guard let self else { return }
            // Catches a missed unlock signal (at most a few seconds late), whatever the sharing setting.
            if ClickThrough.needsLockReconcile(isScreenLocked: self.isScreenLocked,
                                               lockShown: self.islands.contains { $0.lock?.isShown == true }) { self.reconcileLock() }
        }
        quietWatch.start()
        ClipboardStore.shared.start()
        startAgents()
        applyQuiet()
        offerCrashReport()
        #if DEBUG
        installDiagnostics()
        #endif
        #if ENERGY_PROBE
        installEnergyProbe()
        #endif
    }

    func stop() {
        FocusController.shared.cleanUp()
        PerchLog.shared.flushAtQuit()
        feedbackDelivery.removeSessionWork()
        AgentCenter.shared.stop()
        quietWatch.stop()
        keyTap.stop()
        powerService.stop()
        deviceService.stop()
        focusService.stop()
        calendar.stop()
        time.stop()
        usage.stop()
        activities.stop()
        media.stop()
        batteryTimer?.invalidate()
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
    }

    // MARK: window

    private func buildIslands() {
        islands.forEach { $0.window.orderOut(nil); $0.lock?.window.orderOut(nil) }
        islands = NSScreen.screens.compactMap { screen in
            let geometry = NotchGeometry.notchSize(for: screen, prefs: prefs)
            guard geometry.physical || prefs.virtualIslandOnAllScreens else { return nil }
            return makeIsland(on: screen, geometry: geometry)
        }
    }

    private func makeIsland(on screen: NSScreen, geometry: (size: CGSize, physical: Bool)) -> Island {
        let state = IslandState()
        state.notchSize = geometry.size
        state.hasPhysicalNotch = geometry.physical
        PerchLog.shared.watch(state)

        weak var island: Island?
        let root = NotchRootView(
            onSizeChange: { [weak self] size in island?.updateHitRegion(size: size); self?.updateClickThrough() },
            onOpenSettings: { [weak self] in self?.showSettings() },
            onGesture: { [weak self] gesture in self?.gesture(gesture, on: island) }
        )
        .environmentObject(state)
        .environmentObject(prefs)
        .environmentObject(media)
        .environmentObject(calendar)
        .environmentObject(shelf)
        .environmentObject(ClipboardStore.shared)
        .environmentObject(power)
        .environmentObject(time)
        .environmentObject(controls)
        .environmentObject(bus)
        .environmentObject(usage)
        .environmentObject(activities)
        .environmentObject(DeviceBatteries.shared)
        .environmentObject(voice)

        let host = HitTestHostingView<AnyView>(rootView: AnyView(root))
        host.autoresizingMask = [.width, .height]
        let window = NotchWindow(screen: screen, content: host)
        let made = Island(screen: screen, state: state, window: window, host: host)
        island = made
        state.pointerInside = { [weak made, weak self] in
            guard let made else { return false }
            let p = made.window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let peek = made.state.mode == .peek
            // A Glance opened from near the island stays while the pointer is still near it.
            let near = peek && made.nearOpened && self.map { made.nearZone($0.prefs.hoverReach.margin).contains(p) } == true
            return ClickThrough.pointerCountsInside(p, interactive: made.host.interactiveFrame, inNearZone: near,
                                                    windowSize: made.window.frame.size, notch: made.state.notchSize,
                                                    hoverOpenedGlance: peek && made.hoverOpened, span: made.hoverSpan)
        }
        state.screenWidth = screen.frame.width
        made.updateHitRegion(size: state.size(prefs: prefs, live: liveContext, isDropTarget: false))
        window.orderFrontRegardless()
        if SkyLight.isAvailable {
            made.lock = LockIsland(screen: screen, state: state) { [self] view in
                AnyView(view.environmentObject(state).environmentObject(prefs).environmentObject(media)
                    .environmentObject(calendar).environmentObject(power).environmentObject(activities)
                    .environmentObject(bus).environmentObject(controls))
            }
            made.lock?.onRegionChange = { [weak self] in self?.updateClickThrough() }
            if state.screenLocked || isScreenLocked, SessionLock.isLocked() { made.lock?.show(prefs.showOnLockScreen) }
        }
        return made
    }

    private var liveContext: LiveContext {
        LiveContext.current(prefs: prefs, media: media, calendar: calendar)
    }

    /// The island on the screen the pointer is on — where HUDs and alerts should appear.
    /// Diagnostics previews go to the built-in display, wherever the mouse is.
    private var diagnosticsUsesBuiltIn = false

    private var activeIsland: Island? {
        if diagnosticsUsesBuiltIn, let built = islands.first(where: { $0.state.hasPhysicalNotch }) { return built }
        let mouse = NSEvent.mouseLocation
        return islands.first { $0.screen.frame.contains(mouse) }
            ?? islands.first { $0.state.hasPhysicalNotch }
            ?? islands.first
    }

    private func present(_ transient: Transient) {
        activeIsland?.state.present(transient)
    }

    /// Steps each island aside, or brings it back, and on the way back sums up what waited.
    private func applyQuiet() {
        for island in islands {
            let quiet = quietWatch.quiet(for: island.screen)
            let state = island.state
            guard quiet != state.quiet else { continue }
            let was = state.quiet
            withAnimation(.island) {
                state.quiet = quiet
                state.summoned = false
                if quiet != nil, !state.editing { state.mode = .collapsed }
            }
            if quiet == nil, let was, !state.held.isEmpty {
                let summary = QuietWatch.summary(of: state.held, reason: was)
                state.held = []
                if let summary { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { state.present(summary) } }
            }
        }
        updateClickThrough()
    }

    /// Perch crashed last time: say so once, a little after launch. Sending is a click away
    /// in the menu bar and Settings; nothing is sent by itself.
    private func offerCrashReport() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard ReportService.shared.scan() else { return }
            let title = ReportService.shared.offeredCrash ? "\(Brand.name) quit unexpectedly" : "\(Brand.name) stopped responding"
            self?.present(.actionable(symbol: "exclamationmark.bubble.fill", title: title,
                                      detail: "Click to send a report", tint: .yellow, target: .sendFeedback, duration: 6))
        }
    }

    /// A newer Perch was found: say so once, quietly. Installing is in the menu bar and Settings.
    private func observeUpdates() {
        NotificationCenter.default.addObserver(forName: .perchUpdateAvailable, object: nil, queue: .main) { [weak self] _ in
            guard case .available(let r) = UpdateService.shared.phase else { return }
            self?.present(Transient(kind: .alert(symbol: "arrow.down.circle.fill", title: "\(Brand.name) update",
                                                 detail: r.version, tint: .blue), duration: 4))
        }
    }

    /// Something locked was tried: one quiet line on the island, then it goes (no modal).
    private func observeLockedCapabilities() {
        NotificationCenter.default.addObserver(forName: .perchCapabilityLocked, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.object as? String, let capability = Capability(rawValue: raw) else { return }
            self?.present(Transient(kind: .alert(symbol: "lock.fill", title: capability.title, detail: "Part of \(Brand.name)",
                                                 tint: .neutral), duration: 2.4))
        }
    }

    // MARK: settings feedback

    private var lastSettings: [String: (label: String, value: String)] = [:]
    private var settingsWork: DispatchWorkItem?

    /// Every user-visible setting, as label + readable value, so a change can be named.
    private func settingsSnapshot() -> [String: (label: String, value: String)] {
        func onOff(_ b: Bool) -> String { b ? "On" : "Off" }
        var out: [String: (String, String)] = [
            "background": ("Look", prefs.background.title),
            "theme": ("Appearance", prefs.theme.title),
            "tint": ("Tint", prefs.tintHex),
            "glassTint": ("Tint strength", "\(Int(prefs.glassTint * 100))%"),
            "radius": ("Corner radius", "\(Int(prefs.cornerRadius))"),
            "border": ("Edge highlight", onOff(prefs.showBorder)),
            "shadow": ("Shadow", onOff(prefs.showShadow)),
            "motion": ("Animation", prefs.motion.title),
            "reduceMotion": ("Reduce motion", onOff(prefs.reduceMotion)),
            "haptics": ("Haptics", onOff(prefs.hapticFeedback)),
            "hover": ("Hover", onOff(prefs.expandOnHover)),
            "hoverDelay": ("Hover delay", String(format: "%.2fs", prefs.hoverDelay)),
            "hoverStyle": ("Hover animation", prefs.hoverStyle.title),
            "hoverSpeed": ("Hover speed", String(format: "%.1f×", 1 / prefs.hoverSpeed)),
            "hoverGrace": ("Hover stays", String(format: "%.2fs", prefs.hoverGrace)),
            "glanceWidth": ("Glance width", "\(Int(prefs.glanceWidth)) pt"),
            "sensitivity": ("Swipe sensitivity", "\(Int(prefs.swipeSensitivity * 100))%"),
            "swipePages": ("Swipe pages", onOff(prefs.swipeToChangePage)),
            "scrollOpen": ("Swipe open/close", onOff(prefs.scrollToOpen)),
            "optionScroll": ("⌥ scroll", prefs.optionScrollTarget.title),
            "music": ("Music while paused", onOff(prefs.keepMusicWhenPaused)),
            "visualizer": ("Visualizer", onOff(prefs.showVisualizer)),
            "seconds": ("Seconds", onOff(prefs.showSeconds)),
            "analog": ("Clock face", onOff(prefs.analogClock)),
            "volumeHUD": ("Volume HUD", onOff(prefs.replaceVolumeHUD)),
            "brightnessHUD": ("Brightness HUD", onOff(prefs.replaceBrightnessHUD)),
            "batteryAlerts": ("Battery alerts", onOff(prefs.batteryAlerts)),
            "bluetoothAlerts": ("Bluetooth alerts", onOff(prefs.bluetoothAlerts)),
            "focusAlerts": ("Focus alerts", onOff(prefs.focusAlerts)),
            "idle": ("Unlock animation", onOff(prefs.idlePresence)),
            "lockMoment": ("Lock animation", onOff(prefs.lockMoment)),
            "unlockStyle": ("Unlock style", prefs.unlockStyle.title),
            "lockStyle": ("Lock style", prefs.lockStyle.title),
            "unlockDuration": ("Unlock shows for", String(format: "%.1fs", prefs.unlockDuration)),
            "lockDuration": ("Lock shows for", String(format: "%.1fs", prefs.lockDuration)),
            "momentSpeed": ("Moment speed", String(format: "%.1f×", 1 / prefs.momentSpeed)),
            "virtual": ("Islands on all screens", onOff(prefs.virtualIslandOnAllScreens)),
            "login": ("Start at login", onOff(prefs.launchAtLogin)),
            "hotkey": ("⌃⌥Space", onOff(prefs.voiceHotkey)),
            "controlsHotkey": ("⌃⌥C for Controls", onOff(prefs.controlsHotkey)),
            "spoken": ("Spoken replies", onOff(prefs.spokenReplies)),
            "claude": ("Claude", onOff(prefs.claudeEnabled)),
            "scripts": ("Claude scripts", onOff(prefs.claudeAllowScripts)),
            "learn": ("Learning", onOff(prefs.learnFromUsage)),
            "autoBright": ("Evening dimming", onOff(prefs.autoEveningBrightness)),
            "autoVolume": ("App volumes", onOff(prefs.autoAppVolume)),
            "dropAnywhere": ("Drop anywhere", onOff(prefs.dropAnywhere)),
            "catch": ("Catch distance", "\(Int(prefs.dragCatchDistance)) pt"),
            "openShelf": ("Open Shelf after drop", onOff(prefs.openShelfAfterDrop)),
            "shelfLimit": ("Shelf holds", "\(prefs.shelfLimit) items"),
            "linger": ("Stays open", String(format: "%.1fs", prefs.lingerTime)),
            "lingerItems": ("Keep open longer", "\(prefs.lingerItems.count) chosen"),
            "goal": ("Screen goal", "\(Int(prefs.screenTimeGoal)) h"),
        ]
        for g in GestureKind.allCases {
            out["gesture." + g.rawValue] = (g.title, prefs.action(for: g).title)
        }
        return out
    }

    /// Shows each settings change on the island, in the new look, so it's visible the
    /// moment it happens. Appearance changes also open the island briefly to show it off.
    private func announceSettingsChanges() {
        let now = settingsSnapshot()
        defer { lastSettings = now }
        guard !lastSettings.isEmpty else { return }
        let changed = now.filter { lastSettings[$0.key]?.value != $0.value.value }
        guard let (key, entry) = changed.first else { return }
        let appearanceKeys: Set<String> = ["background", "theme", "tint", "glassTint", "radius", "border", "shadow", "motion"]
        let island = settingsIsland
        // Lock and unlock settings are confirmed by playing that moment (without locking).
        let momentKeys: [String: Moment] = ["idle": .unlock, "unlockStyle": .unlock, "unlockDuration": .unlock,
                                             "lockMoment": .lock, "lockStyle": .lock, "lockDuration": .lock, "momentSpeed": .unlock]
        if changed.count == 1, let moment = momentKeys[key], entry.value != "Off" {
            if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            if island?.state.editing != true { playMoment(moment) }
            return
        }
        // Hover settings are best confirmed by doing it: play the hover itself.
        if changed.count == 1, ["hoverStyle", "hoverSpeed", "glanceWidth", "hoverGrace"].contains(key) {
            if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            if island?.state.editing != true { previewHover(on: island) }
            return
        }
        let isOn = entry.value == "On"
        let isOff = entry.value == "Off"
        let symbol = appearanceKeys.contains(key) ? "paintbrush.fill"
            : key.hasPrefix("gesture.") ? "hand.draw.fill"
            : isOff ? "circle" : "checkmark.circle.fill"
        let title = changed.count > 1 ? "\(changed.count) settings" : entry.label
        island?.state.present(Transient(kind: .alert(
            symbol: symbol, title: title, detail: changed.count > 1 ? "Updated" : entry.value,
            tint: isOff ? .neutral : (isOn ? .green : .blue)
        ), duration: 1.8))
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        if appearanceKeys.contains(key), let state = island?.state, state.mode == .collapsed {
            // Show the new look on a real surface for a moment, then fold away.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
                withAnimation(.island) { state.mode = .peek }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    if state.mode == .peek { withAnimation(.island) { state.mode = .collapsed } }
                }
            }
        }
    }

    /// The island on the screen Settings is open on — that's where you're looking.
    private var settingsIsland: Island? {
        if let window = settingsWindow, window.isVisible, let screen = window.screen,
           let island = islands.first(where: { $0.screen == screen }) {
            return island
        }
        return activeIsland
    }

    private func observePreferences() {
        lastSettings = settingsSnapshot()
        prefs.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                // objectWillChange fires before the value lands; read it a beat later,
                // and coalesce a slider's stream of changes into one announcement.
                self?.settingsWork?.cancel()
                let work = DispatchWorkItem { self?.announceSettingsChanges(); self?.media.updateSpectrum() }
                self?.settingsWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
            }
            .store(in: &cancellables)

        prefs.$virtualIslandOnAllScreens
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.buildIslands() }
            .store(in: &cancellables)

        prefs.$design
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.islands.forEach { $0.state.clampPage(prefs: self.prefs) }
            }
            .store(in: &cancellables)
    }

    private func rebuildForScreenChange() {
        buildIslands()
        reconcileLock()
    }

    // MARK: services

    private func startServices() {
        // First, before anything is saved: tells an upgrade from a new install (once per install).
        WidgetOptions.shared.applyDefaults(to: Preferences.shared, isExistingInstall: WidgetOptions.isExistingInstall())
        usage.start()
        activities.onFinish = { [weak self] activity, message in self?.activityFinished(activity, message) }
        activities.start()
        DeviceBatteries.shared.onPhoneUpdate = { [weak self] phone in
            guard let self, self.prefs.deviceAnimation else { return }
            self.present(Transient(kind: .device(name: phone.name, symbol: phone.symbol, batteries: phone.batteries), duration: 3))
        }
        DeviceBatteries.shared.start()
        HealthSync.shared.start()
        bus.openSettings = { [weak self] pane in self?.showSettings(pane: pane) }
        bus.addPromptedPage = { [weak self] in self?.addPromptedPage() }
        bus.openAgents = { [weak self] in
            guard let self, let state = self.activeIsland?.state else { return }
            self.openAgents(state)
        }
        bus.editControls = { [weak self] in self?.editIsland(page: IslandState.controlsPage) }
        bus.perform = { [weak self] action in
            guard let self else { return }
            self.perform(action, on: self.activeIsland, source: "control")
        }
        voice.run = { [weak self] command in self?.execute(command) ?? "" }
        voice.onActiveChange = { [weak self] active in
            guard let self else { return }
            if active {
                if self.voiceIsland == nil { self.voiceIsland = self.activeIsland }
                if self.voiceIsland?.state.showsVoice == false {
                    withAnimation(.island) { self.voiceIsland?.state.showsVoice = true }
                }
            } else {
                withAnimation(.island) { self.voiceIsland?.state.showsVoice = false }
                self.voiceIsland = nil
            }
        }
        Jarvis.shared.run = { [weak self] command in self?.execute(command) ?? "" }
        Jarvis.shared.status = { [weak self] in self?.statusSnapshot() ?? [:] }
        installHotkey()
        installPinchMonitor()
        // Add-ons run only when switched on.
        AddOnCenter.shared.notify = { [weak self] title, detail in
            self?.present(Transient(kind: .alert(symbol: "exclamationmark.triangle.fill", title: title, detail: detail, tint: .yellow), duration: 3))
        }
        AddOnCenter.shared.start()
        feedback.onReceive = { [weak self] entry in
            self?.present(Transient(kind: .alert(
                symbol: "bubble.left.and.text.bubble.right.fill",
                title: "Sent to Claude",
                detail: entry.source == "siri" ? "via Siri" : "Thanks",
                tint: .blue
            ), duration: 2.4))
        }
        calendar.start()
        // Better widgets: each follows its own feature switch and does nothing while it is off.
        FocusController.shared.watch()
        CallWatch.shared.events = { [weak self] in self?.calendar.today ?? [] }
        CallWatch.shared.start()
        time.start()

        powerService.onEvent = { [weak self] event in
            DispatchQueue.main.async { self?.handlePower(event) }
        }
        powerService.start()
        power.update(from: powerService.read())
        startVitals()

        deviceService.onConnect = { [weak self] device in
            guard let self, self.prefs.bluetoothAlerts else { return }
            if self.prefs.deviceAnimation, !device.batteries.isEmpty {
                // AirPods-style: the device pops in, each battery fills to its level.
                self.present(Transient(kind: .device(name: device.name, symbol: device.symbol, batteries: device.batteries),
                                       duration: 3.2))
            } else {
                self.present(Transient(kind: .alert(
                    symbol: device.symbol, title: device.name, detail: "Connected", tint: .blue
                )))
            }
        }
        deviceService.onDisconnect = { [weak self] device in
            guard let self, self.prefs.bluetoothAlerts else { return }
            self.present(Transient(kind: .alert(
                symbol: device.symbol, title: device.name, detail: "Disconnected", tint: .neutral
            )))
        }
        deviceService.start()

        focusService.onChange = { [weak self] focus in
            guard let self, self.prefs.focusAlerts else { return }
            self.present(Transient(kind: .alert(
                symbol: FocusService.symbol(for: focus),
                title: focus ?? "Focus",
                detail: focus == nil ? "Off" : "On",
                tint: focus == nil ? .neutral : .blue
            )))
        }
        focusService.start()

        keyTap.onKey = { [weak self] key, modifiers, isRepeat in
            self?.handleMediaKey(key, modifiers: modifiers, isRepeat: isRepeat) ?? false
        }
        keyTap.start()
        watchForAccessibility()

        // Keeps the battery readout in the idle view current.
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.power.update(from: self.powerService.read())
            self.checkMeetings()
        }
        // Switching Vitals off slows its background checks right away.
        prefs.$featuresOff.dropFirst().receive(on: RunLoop.main)
            .sink { _ in VitalsMonitor.shared.reschedule() }
            .store(in: &cancellables)
    }

    /// Meetings already announced, so each is said once.
    private var announcedMeetings = Set<String>()

    /// A call with a Join link starting within two minutes opens the notch, when Meetings
    /// is Important. Clicking it joins.
    private func checkMeetings() {
        guard prefs.isImportant(.meetings), focusService.currentFocus == nil else { return }
        let now = Date()
        guard let e = calendar.events.first(where: {
            $0.joinURL != nil && !$0.isAllDay && !announcedMeetings.contains($0.id)
                && $0.start.timeIntervalSince(now) <= 120 && $0.start.timeIntervalSince(now) > -60
        }), let url = e.joinURL else { return }
        announcedMeetings.insert(e.id)
        let starts = e.start > now ? PageFormat.until(e.start, now: now) : "now"
        present(.actionable(symbol: "video.fill", title: "Join \(e.title)", detail: starts, tint: .green,
                            target: .open(url), duration: 8))
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    }

    /// A timer ran out, a Pomodoro phase changed, a download or AirDrop landed.
    private func activityFinished(_ activity: LiveActivity, _ message: String) {
        let island = activeIsland ?? islandUnderPointer ?? islands.first
        island?.state.present(Transient(kind: .alert(symbol: activity.kind == .timer ? "bell.fill" : activity.symbol,
                                                     title: message.components(separatedBy: " · ").first ?? message,
                                                     detail: message.components(separatedBy: " · ").dropFirst().first ?? activity.detail,
                                                     tint: activity.tint), duration: activity.kind == .timer ? 4 : 2.6))
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        if prefs.activitySounds, [.timer, .pomodoro].contains(activity.kind) { NSSound(named: "Glass")?.play() }
    }

    private func handlePower(_ event: PowerService.Event) {
        power.update(from: powerService.snapshot)
        switch event {
        case .pluggedIn, .unplugged: VitalsMonitor.shared.powerChanged()
        default: break
        }
        if case .pluggedIn(let s) = event, prefs.vitalsMomentCharger { watchCharger(from: s) }
        guard prefs.batteryAlerts else { return }
        if vitalsPowerMoment(event) { return }
        switch event {
        case .pluggedIn(let s):
            if prefs.chargingAnimation {
                // The time to full needs a moment to be estimated after plugging in.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                    guard let self else { return }
                    let now = self.powerService.read()
                    self.present(Transient(kind: .charging(percent: now.percentage,
                                                           minutesToFull: now.timeToFullMinutes > 0 ? now.timeToFullMinutes : nil),
                                           duration: 3))
                }
            } else {
                present(Transient(kind: .alert(
                    symbol: "battery.100.bolt", title: "Charging", detail: "\(s.percentage)%", tint: .green
                )))
            }
        case .unplugged(let s):
            present(Transient(kind: .alert(
                symbol: "battery.50", title: "On battery", detail: "\(s.percentage)%", tint: .neutral
            )))
        case .fullyCharged:
            present(Transient(kind: .alert(
                symbol: "battery.100.bolt", title: "Fully charged", detail: "100%", tint: .green
            )))
        case .low(let s):
            present(Transient(kind: .alert(
                symbol: "battery.25", title: "Low battery", detail: "\(s.percentage)%", tint: .yellow
            ), duration: 3))
        case .critical(let s):
            present(Transient(kind: .alert(
                symbol: "battery.0", title: "Battery critical", detail: "\(s.percentage)%", tint: .red
            ), duration: 4))
        }
    }

    // MARK: Vitals

    private func startVitals() {
        let vitals = VitalsMonitor.shared
        vitals.onFinding = { [weak self] finding in self?.sayVitals(finding) }
        vitals.onLowPower = { [weak self] percent, biggest in
            guard let self, self.prefs.isImportant(.vitals) else { return }
            self.present(self.vitalsAlert(symbol: "leaf.fill", title: "Low Power Mode would help",
                                          detail: biggest.map { "\(percent)% · \($0) uses most" } ?? "\(percent)% left",
                                          tint: .yellow, app: nil, duration: 4))
        }
        vitals.onOvernight = { [weak self] lost, hours, report in
            guard let self, self.prefs.vitalsMomentMorning, self.prefs.isImportant(.vitals) else { return }
            let message = VitalsEngine.sleepMessage(lost: lost, hours: hours, report: report)
            self.present(Transient(kind: .alert(symbol: "moon.zzz.fill", title: message.title,
                                                detail: message.detail, tint: .yellow), duration: 5))
        }
        vitals.onAlert = { [weak self] alert in
            guard let self, self.prefs.isImportant(.vitals) else { return }
            // Same manners as the detectors: quiet during a Focus.
            if self.focusService.currentFocus != nil { return }
            self.present(self.vitalsAlert(symbol: alert.symbol, title: alert.title, detail: alert.detail,
                                          tint: alert.id == "memory" ? .red : .yellow, app: alert.appID, duration: 5))
            if self.prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
        }
        vitals.start()
    }

    /// A detector fired. Quiet during a Focus (unless the battery is nearly out); full screen and
    /// screen sharing already hold alerts back until they end.
    private func sayVitals(_ finding: VitalsFinding) {
        guard prefs.isImportant(.vitals) else { return }
        let urgent = finding.detector == .sleepBlocker && VitalsMonitor.shared.context.onBattery && VitalsMonitor.shared.context.percent <= 10
        if focusService.currentFocus != nil && !urgent { return }
        present(vitalsAlert(symbol: finding.symbol, title: finding.title, detail: finding.detail, tint: .yellow,
                            app: finding.appID, duration: 5))
        if prefs.hapticFeedback { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
    }

    /// A Vitals alert you can click to see the app (or the page) and act on it. Without a Vitals
    /// page on the island it's a plain alert: there'd be nowhere to go.
    func vitalsAlert(symbol: String, title: String, detail: String?, tint: Transient.TintColor,
                     app: String?, duration: TimeInterval) -> Transient {
        guard prefs.shownPageIndex(containing: .tile(.vitals)) != nil else {
            return Transient(kind: .alert(symbol: symbol, title: title, detail: detail, tint: tint), duration: duration)
        }
        return .actionable(symbol: symbol, title: title, detail: detail, tint: tint,
                           target: .vitals(app: app), duration: duration)
    }

    // MARK: AI agents

    /// The Agents page, or the offer to add it.
    private func openAgents(_ state: IslandState) { goToPage(.agents, on: state) }

    /// The page a quick view leads to, if it has one.
    private func pageDestination(_ state: IslandState) -> Tile? {
        switch state.mode {
        case .agents:
            return .agents
        case .activity:
            switch ActivityCenter.shared.top?.kind {
            case .timer, .pomodoro: return .today
            case .download, .airdrop: return .shelf
            case .recording, .call, nil: return nil
            }
        case .peek:
            return state.musicGlance(prefs: prefs, live: liveContext) != nil ? .media : nil
        default:
            return nil
        }
    }

    /// Opens the page holding `tile`. Not on the island (or hidden): asks, right there, whether
    /// to add it.
    func goToPage(_ tile: Tile, on state: IslandState) {
        state.dismissAgentCard()
        if let index = prefs.shownPageIndex(containing: .tile(tile)) {
            showPage(index)
            return
        }
        let hidden = prefs.design.pageIndex(containing: .tile(tile)) != nil
        state.showPagePrompt(PagePrompt(tile: tile, name: EditIslandView.tileName(tile, customs: prefs.customWidgets),
                                        symbol: EditIslandView.tileSymbol(tile, customs: prefs.customWidgets), hidden: hidden))
    }

    /// The prompt's Add: the page goes at the end (or a hidden one comes back), and opens.
    private func addPromptedPage() {
        guard let state = activeIsland?.state, let prompt = state.pagePrompt else { return }
        if let feature = Feature.owning(.tile(prompt.tile)), !prefs.isOn(feature) { prefs.setOn(feature, true) }
        if let i = prefs.design.pageIndex(containing: .tile(prompt.tile)) {
            prefs.design.pages[i].hidden = nil
        } else {
            prefs.design.addPage(CanvasGeometry.fullPage(prompt.tile))
        }
        state.dismissPagePrompt()
        if let index = prefs.shownPageIndex(containing: .tile(prompt.tile)) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.showPage(index) }
        }
    }

    private func startAgents() {
        // The Agents page arrived after people had their pages: add it once, at the end.
        // Removing it afterwards is respected.
        if !UserDefaults.standard.bool(forKey: "agentsPageAdded") {
            UserDefaults.standard.set(true, forKey: "agentsPageAdded")
            if prefs.isOn(.agents), prefs.design.pageIndex(containing: .tile(.agents)) == nil {
                prefs.design.addPage(CanvasGeometry.fullPage(.agents))
            }
        }
        let center = AgentCenter.shared
        center.onCard = { [weak self] card in self?.showAgentCard(card) }
        center.onApprovalGone = { [weak self] id in self?.islands.forEach { $0.state.dismissAgentCard(id) } }
        center.onWaitCleared = { [weak self] key in self?.islands.forEach { $0.state.dismissAgentCard(session: key) } }
        center.onDecisionCleared = { [weak self] key in self?.islands.forEach { $0.state.dismissDecisionCard(session: key) } }
        center.start()
    }

    /// An agent finished or needs you. The card opens only when it's worth it: the feature is
    /// Important, you aren't already looking at the agent's app, and you aren't in Focus, a call,
    /// full screen or sharing your screen. Otherwise the count on the island says it quietly.
    private func showAgentCard(_ card: AgentCard) {
        let center = AgentCenter.shared
        guard prefs.isOn(.agents), let state = activeIsland?.state else { return }
        let ctx = AgentCardGate.Context(
            agentsOn: true, showDone: prefs.agentsShowDone, resultsOn: prefs.agentsResultNotices,
            important: prefs.isImportant(.agents),
            watched: card.kind != .approval && center.isWatched(card.session),
            editing: state.editing || state.showsVoice,
            focus: focusService.currentFocus != nil,
            call: AudioDevices.micInUse || AudioDevices.cameraInUse,
            quiet: state.quiet != nil, panelOpen: state.isOpenPanel)
        switch AgentCardGate.decide(card, ctx) {
        case .hide(let reason):
            if reason != "off" { AgentLog.note("card hidden reason=\(reason) kind=\(AgentCardGate.word(card.kind))") }
            if reason == "app-in-front" {
                center.markSeen(card.session.id)
                if card.halts { center.holdWhileWatched(card.session.id) }
            }
            return
        case .line:
            AgentLog.note("card hidden reason=panel-open kind=\(AgentCardGate.word(card.kind))")
            // Don't cover what's open: a line along the top instead; the card waits in the list.
            let tool = card.session.tool.name
            var title = "\(tool) needs you", detail = card.session.project, symbol = "hand.raised.fill"
            var tint: Transient.TintColor = .yellow
            switch card.kind {
            case .done: title = "\(tool) finished"; symbol = "checkmark.circle.fill"; tint = .green
            case .failed: title = "\(tool) stopped"; tint = .red
            case .result(let k):
                // Fixed words only: the notice's title and text stay on the card and in the list.
                title = AgentCardView.resultLead(k); symbol = AgentCardView.resultSymbol(k)
                tint = k == .success ? .green : k == .failed ? .red : .yellow
                detail = card.session.project.isEmpty ? "Script" : card.session.project
            default: break
            }
            state.present(Transient(kind: .alert(symbol: symbol, title: title, detail: detail, tint: tint), duration: 3))
            return
        case .show: break
        }
        state.showAgentCard(card)
    }

    /// Clicking an alert goes where it points; true when it did.
    @discardableResult
    func openTarget(of island: Island?) -> Bool {
        guard let state = (island ?? activeIsland)?.state, let target = state.transient?.target else { return false }
        switch target {
        case .vitals(let app):
            guard let index = prefs.shownPageIndex(containing: .tile(.vitals)) else { return false }
            withAnimation(.island) { state.transient = nil }
            showPage(index)
            // The page picks this up as it appears (a published value is delivered on subscribe).
            if let app { VitalsMonitor.shared.requestedApp = app }
        case .open(let url):
            withAnimation(.island) { state.transient = nil }
            NSWorkspace.shared.open(url)
        case .sendFeedback:
            withAnimation(.island) { state.transient = nil }
            showSendFeedback(fromCrash: true)
        }
        return true
    }

    /// Unplugging and low battery say what's costing you, instead of only the percentage.
    /// Returns true when it said something (so the plain battery alert is skipped).
    private func vitalsPowerMoment(_ event: PowerService.Event) -> Bool {
        let vitals = VitalsMonitor.shared
        // Not Important: the plain battery alert instead.
        guard prefs.isImportant(.vitals) else { return false }
        switch event {
        case .unplugged(let s) where prefs.vitalsMomentUnplug:
            vitals.sampleSoon { [weak self] in
                guard let self else { return }
                if let sum = vitals.batterySummary(), sum.minutes >= 5 {
                    // Stacked: the percentage beside the camera, what's costing you underneath.
                    self.present(self.vitalsAlert(symbol: "battery.75",
                                                  title: "\(sum.names.prefix(2).joined(separator: " and ")) cost ~\(Int(sum.minutes.rounded())) min an hour",
                                                  detail: "\(s.percentage)%", tint: .yellow, app: nil, duration: 4.5))
                } else {
                    self.present(Transient(kind: .alert(symbol: "battery.75", title: "On battery", detail: "\(s.percentage)%", tint: .neutral)))
                }
            }
            return true
        case .low(let s) where prefs.vitalsMomentLowBattery, .critical(let s) where prefs.vitalsMomentLowBattery:
            let critical: Bool = { if case .critical = event { return true }; return false }()
            let biggest = vitals.batterySummary(top: 1)?.names.first
            let lpm = !vitals.context.lowPowerMode && prefs.vitalsLowPowerBelow > 0 ? " · try Low Power Mode" : ""
            let label = critical ? "Battery critical" : "Low battery"
            // Stacked: the percentage beside the camera, the biggest drain underneath.
            present(vitalsAlert(symbol: critical ? "battery.0" : "battery.25",
                                title: biggest.map { "\(label) · \($0) uses the most\(lpm)" } ?? label,
                                detail: "\(s.percentage)%",
                                tint: critical ? .red : .yellow, app: nil, duration: 4.5))
            return true
        default:
            return false
        }
    }

    /// Three minutes after plugging in, a battery that's still falling means the charger
    /// is too weak for what the Mac is doing (a phone charger, a long cable, a hub).
    private func watchCharger(from start: PowerService.Snapshot) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
            guard let self else { return }
            let now = self.powerService.read()
            guard now.isPluggedIn, !now.isCharging, now.percentage < start.percentage, now.percentage < 95 else { return }
            let watts = SystemMonitor.shared.battery?.adapterWatts.map { "\($0) W charger" } ?? "This charger"
            self.present(Transient(kind: .alert(symbol: "powerplug.fill", title: "Charger can't keep up",
                                                detail: "\(watts) · battery still falling", tint: .yellow), duration: 4))
        }
    }

    // MARK: media keys

    private func handleMediaKey(_ key: MediaKeyTap.Key, modifiers: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
        let fineStep = modifiers.contains(.option) && modifiers.contains(.shift)
        let step = fineStep ? 1.0 / 64.0 : 1.0 / 16.0

        switch key {
        case .soundUp, .soundDown, .mute:
            guard prefs.replaceVolumeHUD else { return false }
            if key == .mute {
                VolumeService.toggleMute()
            } else {
                let current = VolumeService.volume
                VolumeService.setVolume(key == .soundUp ? current + step : current - step)
            }
            present(Transient(kind: .volume(VolumeService.volume, muted: VolumeService.isMuted), duration: 1.4))
            usage.recordLevel("volume", VolumeService.volume, source: "key")
            return true

        case .brightnessUp, .brightnessDown:
            guard prefs.replaceBrightnessHUD, BrightnessService.isAvailable else { return false }
            let current = BrightnessService.brightness
            BrightnessService.setBrightness(key == .brightnessUp ? current + step : current - step)
            present(Transient(kind: .brightness(BrightnessService.brightness), duration: 1.4))
            usage.recordLevel("brightness", BrightnessService.brightness, source: "key")
            return true

        case .play, .next, .previous:
            // Let the key reach the player, then catch the island up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.media.refreshAsync()
            }
            return false
        }
    }

    // MARK: system observation

    /// Between macOS's lock and unlock signals.
    private var isScreenLocked = false
    /// What CGSession said at the last signal; click-through reads this, never CGSession per mouse move.
    private var sessionLocked = false

    /// Checks the real lock state. If the Mac is not locked, no lock-screen copy may stay up
    /// (it would take every click in the top 420 pt); then re-runs click-through.
    private func reconcileLock() {
        let locked = SessionLock.isLocked()
        isScreenLocked = locked
        sessionLocked = locked
        if !locked {
            for island in islands where island.state.screenLocked || island.lock?.isShown == true {
                island.state.screenLocked = false
                island.state.moment = nil
                island.lock?.show(false)
            }
        }
        updateClickThrough()
    }

    private func observeSystem() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.rebuildForScreenChange()
        }

        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.isScreenLocked = true
            self.sessionLocked = true
            self.islands.forEach { $0.state.screenLocked = true; $0.lock?.show(self.prefs.showOnLockScreen) }
            self.updateClickThrough()
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.isScreenLocked = false
            self.sessionLocked = false
            self.islands.forEach { $0.state.screenLocked = false; $0.state.moment = nil; $0.lock?.show(false) }
            self.updateClickThrough()
            // Wait for the lock screen to clear, then play the Unlock moment.
            if self.prefs.idlePresence {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.playMoment(.unlock) }
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.media.start()
            self.power.update(from: self.powerService.read())
            self.reconcileLock()
        }
        for name in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reconcileLock()
            }
        }
    }

    /// Two-finger scroll over the notch flips between widgets (horizontal) and
    /// opens or closes the island (vertical).
    private func installScrollMonitor() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let island = self.islands.first(where: { $0.window === event.window }),
                  !island.state.editing else { return event }
            return self.handleScroll(event, on: island) ? nil : event
        }
    }

    /// Two-finger swipes, one page per gesture. Movement adds up until it passes the
    /// threshold the sensitivity slider sets, then the gesture is spent until the fingers
    /// lift — so a long swipe or its momentum never skips several pages.
    private var scrollAccum = CGSize.zero
    private var scrollSpent = false
    /// Turning pages continuously in this gesture (Settings › Gestures › Continuous swipe).
    private var scrollPaging = false

    private func handleScroll(_ event: NSEvent, on island: Island) -> Bool {
        if event.phase == .began || (event.phase == [] && event.momentumPhase == []) && !event.hasPreciseScrollingDeltas {
            scrollAccum = .zero
            scrollSpent = false
            scrollPaging = false
        }
        // Momentum after a swipe never triggers anything on its own.
        if event.momentumPhase != [] { return true }

        scrollAccum.width += event.scrollingDeltaX
        scrollAccum.height += event.scrollingDeltaY
        defer {
            if event.phase == .ended || event.phase == .cancelled {
                scrollAccum = .zero
                scrollSpent = false
                scrollPaging = false
            }
        }
        guard !scrollSpent else { return true }

        // ⌥ + two-finger scroll: a continuous dial for volume, brightness or keyboard light.
        if event.modifierFlags.contains(.option), prefs.optionScrollTarget != .none {
            let raw = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8
            let fingersUp = event.isDirectionInvertedFromDevice ? raw < 0 : raw > 0
            let delta = Double(abs(raw)) / 600 * (fingersUp ? 1 : -1)
            controls.adjust(prefs.optionScrollTarget, by: delta)
            showLevelHUD(for: prefs.optionScrollTarget)
            scrollAccum = .zero
            return true
        }

        let sensitivity = prefs.swipeSensitivity
        let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 140 - 120 * sensitivity : 1
        let dx = scrollAccum.width, dy = scrollAccum.height
        let inverted = event.isDirectionInvertedFromDevice
        var gesture: GestureKind?
        if scrollPaging || (abs(dx) > abs(dy) * 1.2 && abs(dx) > threshold) {
            guard abs(dx) > threshold else { return true }
            let fingersLeft = inverted ? dx < 0 : dx > 0
            gesture = fingersLeft ? .swipeLeft : .swipeRight
            // The new page follows the fingers: it comes in from the side they moved away from.
            island.state.swipeEdge = fingersLeft ? .trailing : .leading
            let pages = [.nextPage, .previousPage].contains(prefs.action(for: gesture!))
            if !prefs.swipeToChangePage, pages { return false }
            // Continuous: the same swipe keeps turning pages, one per stretch of travel, each
            // with its haptic tick; the remainder carries over. Momentum never turns a page.
            if pages, prefs.continuousSwipe, island.state.mode == .expanded {
                let step = max(threshold, 70)
                scrollAccum.width -= dx > 0 ? step : -step
                scrollAccum.height = 0
                scrollPaging = true
                self.gesture(gesture!, on: island)
                island.state.swipeEdge = nil
                return true
            }
        } else if abs(dy) > abs(dx) * 1.2, abs(dy) > threshold * 0.7 {
            guard prefs.scrollToOpen else { return false }
            let fingersDown = inverted ? dy > 0 : dy < 0
            // Pulling down on the island's right end is Control Center, as on iPhone.
            let local = island.window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let frame = island.host.interactiveFrame.insetBy(dx: 4, dy: 0)
            let onRight = CanvasGeometry.pullsControls(atX: local.x - frame.minX, islandWidth: frame.width)
            gesture = fingersDown ? (onRight ? .swipeDownRight : .swipeDown) : .swipeUp
        }
        guard let gesture else { return true }
        scrollSpent = true
        self.gesture(gesture, on: island)
        island.state.swipeEdge = nil
        return true
    }

    /// Pinch on the island: open it out, or pinch it closed. One action per pinch.
    private func installPinchMonitor() {
        magnifyMonitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self] event in
            guard let self, let island = self.islands.first(where: { $0.window === event.window }),
                  !island.state.editing else { return event }
            if event.phase == .began { self.pinchAccum = 0; self.pinchSpent = false }
            self.pinchAccum += event.magnification
            if !self.pinchSpent, abs(self.pinchAccum) > 0.18 {
                self.pinchSpent = true
                self.gesture(self.pinchAccum > 0 ? .pinchOut : .pinchIn, on: island)
            }
            if event.phase == .ended || event.phase == .cancelled { self.pinchAccum = 0; self.pinchSpent = false }
            return nil
        }
    }

    /// ⌃⌥Space anywhere starts (or stops) listening. Global key monitoring rides on the
    /// Accessibility permission Perch already has for the media keys.
    private func installHotkey() {
        let handler: (NSEvent) -> Bool = { [weak self] event in
            guard let self, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.control, .option] else { return false }
            if event.keyCode == 49, self.prefs.voiceHotkey {
                self.perform(.voiceCommand, on: self.activeIsland, source: "hotkey")
                return true
            }
            // ⌃⌥C: Controls on the screen you're working on.
            if event.keyCode == 8, self.prefs.controlsHotkey {
                let island = self.activeIsland ?? self.islandUnderPointer ?? self.islands.first
                self.perform(.showControls, on: island, source: "hotkey")
                self.focusForKeyboard(island)
                return true
            }
            // ⌃⌥I: open the island and drive it from the keyboard (P1-21).
            if event.keyCode == 34, self.prefs.controlsHotkey {
                let island = self.activeIsland ?? self.islandUnderPointer ?? self.islands.first
                self.perform(.openIsland, on: island, source: "hotkey")
                self.focusForKeyboard(island)
                return true
            }
            return false
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { _ = handler($0) }) { hotkeyMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { handler($0) ? nil : $0 }) { hotkeyMonitors.append(l) }
    }

    private let islandKeys = IslandKeys()

    /// Lets the keyboard drive an island opened from the keyboard, without taking focus from
    /// the app in front: ← → change page (in Controls: volume), ↑ ↓ brightness in Controls,
    /// Space plays or pauses, Esc closes. See `IslandKeys`.
    private func focusForKeyboard(_ island: Island?) {
        guard let island else { return }
        keyboardIsland = island
        islandKeys.stillOpen = { island.state.mode != .collapsed }
        islandKeys.onOtherKey = { [weak self] in self?.endKeyboardSession(closing: true) }
        islandKeys.onKey = { [weak self] key in
            guard let self else { return false }
            self.armKeyboardIdle()
            let controls = island.state.mode == .controls
            switch key {
            case .left: _ = self.perform(controls ? .volumeDown : .previousPage, on: island, source: "key")
            case .right: _ = self.perform(controls ? .volumeUp : .nextPage, on: island, source: "key")
            case .up: guard controls else { return false }; _ = self.perform(.brightnessUp, on: island, source: "key")
            case .down: guard controls else { return false }; _ = self.perform(.brightnessDown, on: island, source: "key")
            case .space: _ = self.perform(.playPause, on: island, source: "key")
            case .escape:
                self.endKeyboardSession(closing: true)
            }
            return true
        }
        islandKeys.start()
        armKeyboardIdle()
    }

    /// The island opened from the keyboard, while its keys are live.
    private var keyboardIsland: Island?
    private var keyboardIdle: DispatchWorkItem?
    /// Seconds without an island key before a keyboard-opened island folds away.
    private let keyboardIdleTime: Double = 6

    /// A keyboard-opened island has no pointer leaving it to close it, so it closes after a
    /// few idle seconds, unless the pointer has come to rest on it.
    private func armKeyboardIdle() {
        keyboardIdle?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let island = self.keyboardIsland else { return }
            if island.state.pointerInside() { self.armKeyboardIdle(); return }
            self.endKeyboardSession(closing: true)
        }
        keyboardIdle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + keyboardIdleTime, execute: work)
    }

    /// Ends keyboard control: Esc, another key typed, a click elsewhere or the idle time.
    /// Space and the arrows go back to the app in front at once.
    private func endKeyboardSession(closing: Bool) {
        guard let island = keyboardIsland else { return }
        keyboardIsland = nil
        keyboardIdle?.cancel()
        keyboardIdle = nil
        islandKeys.stop()
        if closing, island.state.mode != .collapsed, !island.state.pointerInside() {
            _ = perform(.closeIsland, on: island, source: "key")
        }
    }

    // MARK: gestures and actions

    /// The island on the screen the pointer is on, even when it isn't over the island.
    private var islandUnderPointer: Island? {
        let p = NSEvent.mouseLocation
        return islands.first { $0.screen.frame.contains(p) }
    }

    /// A recognised gesture on one island → whatever Settings › Gestures maps it to.
    func gesture(_ kind: GestureKind, on island: Island?) {
        // A stepped-aside island ignores hovers and gestures; keys and voice still work.
        // Unless you've called it back by reaching for the top edge.
        if let state = (island ?? activeIsland)?.state, state.quiet != nil, !state.summoned { return }
        // A folded wait card comes back when the island is hovered or clicked.
        if kind == .hover || kind == .click, prefs.isOn(.agents), let state = (island ?? activeIsland)?.state, !state.editing,
           state.unfoldWait(byHover: kind == .hover,
                            stillWaiting: { id in AgentCenter.shared.ledger.sessions.contains { $0.id == id && $0.isHalted } },
                            fallback: { AgentCenter.shared.oldestWaitingCard(excluding: $0) }) {
            return
        }
        // A click on an alert you can act on opens it, whatever a click is set to do.
        if kind == .click, openTarget(of: island) { return }
        // A click on a quick view (agents on hover, a Live Activity's details, the music Glance)
        // goes to its page: the same details, in full.
        if kind == .click, let state = (island ?? activeIsland)?.state, !state.editing,
           state.agentCard == nil, state.pagePrompt == nil, let tile = pageDestination(state) {
            goToPage(tile, on: state)
            return
        }
        // The page prompt: only its buttons do anything.
        if let state = (island ?? activeIsland)?.state, state.pagePrompt != nil, !state.isOpenPanel { return }
        // An agent's card: its buttons answer it; a click elsewhere on it opens the Agents page.
        if let state = (island ?? activeIsland)?.state, state.agentCard != nil, !state.isOpenPanel {
            if kind == .click {
                state.dismissAgentCard()
                openAgents(state)
            }
            return
        }
        let action = prefs.action(for: kind)
        // A click on an open island lands on the island, button or not: it never closes it.
        // Empty space between controls (beside Vitals' tabs, say) isn't a way out; leaving is.
        if [.click, .doubleClick].contains(kind), [.toggleIsland, .closeIsland].contains(action),
           let state = (island ?? activeIsland)?.state, [.expanded, .controls, .activity, .agents].contains(state.mode) { return }
        (island ?? activeIsland)?.state.log("gesture \(kind.rawValue) -> \(action.rawValue)")
        guard action != .none else { return }
        if prefs.hapticFeedback, kind != .hover {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        let wasCollapsed = (island ?? activeIsland)?.state.mode == .collapsed
        let spanBefore = (island ?? activeIsland).map { $0.host.interactiveFrame.minX...$0.host.interactiveFrame.maxX }
        perform(action, on: island ?? activeIsland, source: kind.rawValue)
        if let i = island ?? activeIsland {
            if ClickThrough.glanceOpenedByHover(isHover: kind == .hover, wasCollapsed: wasCollapsed, nowPeek: i.state.mode == .peek) {
                i.hoverOpened = true
                i.hoverSpan = spanBefore
            } else if wasCollapsed || i.state.mode != .peek {
                i.clearHoverOpen()
            }
        }
        // Teach the Controls gesture once, the first time the island is explored.
        if kind == .hover, !prefs.controlsTipShown, prefs.action(for: .swipeDownRight) == .showControls,
           let state = (island ?? activeIsland)?.state {
            prefs.controlsTipShown = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                state.present(Transient(kind: .alert(symbol: "switch.2", title: "Controls",
                                                     detail: "Pull down on the right end", tint: .blue), duration: 2.6))
            }
        }
    }

    /// The one place every action is carried out. Returns a short spoken-style reply.
    @discardableResult
    func perform(_ action: PerchAction, on island: Island?, source: String) -> String {
        usage.record(action, source: source)
        Onboarding.shared.saw(action)
        let state = island?.state
        let step = 1.0 / 16.0
        switch action {
        case .none:
            return ""
        case .peek:
            // Resting on a running Live Activity shows its details and controls instead.
            // Resting on the agents' count shows the quick list; a click there opens their page.
            if let state, state.mode == .collapsed, state.agentsTakeOver(prefs: prefs, live: liveContext) {
                withAnimation(.hover) { state.mode = .agents }
            } else if let state, state.mode == .collapsed, state.takeover(prefs: prefs) != nil {
                withAnimation(.hover) { state.mode = .activity }
            } else {
                withAnimation(.hover) { if state?.mode == .collapsed { state?.mode = .peek } }
            }
        case .showControls:
            // A second time closes it, so the same gesture or shortcut opens and shuts.
            withAnimation(.island) { state?.mode = state?.mode == .controls ? .collapsed : .controls }
        case .openIsland:
            withAnimation(.island) { state?.mode = .expanded }
        case .closeIsland:
            withAnimation(.island) { state?.mode = .collapsed }
        case .toggleIsland:
            // With a Live Activity on the island, a click opens that activity first.
            // Agents alone on the island, or one waiting for you: a click goes to them.
            if state?.mode == .collapsed, let state,
               state.agentsTakeOver(prefs: prefs, live: liveContext) || (prefs.isOn(.agents) && AgentCenter.shared.waiting > 0) {
                openAgents(state)
            } else if state?.mode == .collapsed, let state, state.takeover(prefs: prefs) != nil {
                withAnimation(.island) { state.mode = .activity }
            } else {
                let isOpen = [.expanded, .controls, .activity, .agents].contains(state?.mode)
                withAnimation(.island) { state?.mode = isOpen ? .collapsed : .expanded }
            }
        case .nextPage, .previousPage:
            if state?.mode != .expanded { withAnimation(.island) { state?.mode = .expanded } }
            state?.cyclePage(forward: action == .nextPage)
        case .playPause:
            media.playPause(); return media.isPlaying ? "Playing." : "Paused."
        case .nextTrack:
            media.next(); return "Next track."
        case .previousTrack:
            media.previous(); return "Previous track."
        case .volumeUp, .volumeDown:
            controls.setVolume(VolumeService.volume + (action == .volumeUp ? step : -step))
            showLevelHUD(for: .volume)
            usage.recordLevel("volume", VolumeService.volume, source: source)
            return "Volume \(Int(VolumeService.volume * 100)) percent."
        case .toggleMute:
            controls.toggleMute()
            showLevelHUD(for: .volume)
            return controls.muted ? "Muted." : "Unmuted."
        case .brightnessUp, .brightnessDown:
            guard BrightnessService.isAvailable else { return "Brightness isn't controllable on this display." }
            controls.setBrightness(BrightnessService.brightness + (action == .brightnessUp ? step : -step))
            showLevelHUD(for: .brightness)
            usage.recordLevel("brightness", BrightnessService.brightness, source: source)
            return "Brightness \(Int(BrightnessService.brightness * 100)) percent."
        case .keyboardUp, .keyboardDown:
            guard KeyboardBacklight.isAvailable else { return "This keyboard has no adjustable backlight." }
            controls.setKeyboard(KeyboardBacklight.level + (action == .keyboardUp ? 0.1 : -0.1))
            showLevelHUD(for: .keyboard)
            return "Keyboard light \(Int(KeyboardBacklight.level * 100)) percent."
        case .toggleAwake:
            controls.toggleAwake()
            present(Transient(kind: .alert(symbol: "cup.and.saucer.fill", title: "Keep Awake",
                                           detail: controls.awake ? "On" : "Off", tint: controls.awake ? .yellow : .neutral)))
            return controls.awake ? "Keeping your Mac awake." : "Your Mac can sleep again."
        case .toggleDarkMode:
            controls.toggleDarkMode()
            return "Switching Dark Mode."
        case .lockScreen:
            lockWithMoment(); return "Locking."
        case .voiceCommand:
            voice.toggle()
        case .editIsland:
            editIsland()
        case .openSettings:
            showSettings()
        }
        return ""
    }

    /// The island's own HUD for whatever just changed.
    private func showLevelHUD(for target: AdjustTarget) {
        switch target {
        case .none: break
        case .volume: present(Transient(kind: .volume(VolumeService.volume, muted: VolumeService.isMuted), duration: 1.4))
        case .brightness: present(Transient(kind: .brightness(BrightnessService.brightness), duration: 1.4))
        case .keyboard:
            present(Transient(kind: .alert(symbol: "light.max", title: "Keyboard",
                                           detail: "\(Int(KeyboardBacklight.level * 100))%", tint: .neutral), duration: 1.4))
        }
    }

    // MARK: voice commands

    private func execute(_ command: VoiceCommand) -> String {
        switch command {
        case .action(let a):
            return perform(a, on: activeIsland, source: "voice")
        case .timer(let minutes):
            activities.startTimer(minutes: minutes)
            let m = Int(minutes)
            return minutes < 1 ? "Timer set for \(Int(minutes * 60)) seconds." : "Timer set for \(m) minute\(m == 1 ? "" : "s")."
        case .pomodoro(let start):
            if start { activities.startPomodoro(); return "Focus for \(Int(prefs.pomodoroFocusMinutes)) minutes. Go." }
            activities.stopPomodoro(); return "Pomodoro ended."
        case .stopTimer:
            activities.cancelTimer(); return "Timer stopped."
        case .setLevel(let target, let value):
            switch target {
            case .none: return ""
            case .volume: controls.setVolume(value); usage.recordLevel("volume", value, source: "voice")
            case .brightness:
                guard BrightnessService.isAvailable else { return "Brightness isn't controllable here." }
                controls.setBrightness(value); usage.recordLevel("brightness", value, source: "voice")
            case .keyboard:
                guard KeyboardBacklight.isAvailable else { return "This keyboard has no adjustable backlight." }
                controls.setKeyboard(value)
            }
            showLevelHUD(for: target)
            return "\(target.title) \(Int(value * 100)) percent."
        case .page(let n):
            guard let state = activeIsland?.state, prefs.shownPages.indices.contains(n) else { return "There's no page \(n + 1)." }
            withAnimation(.island) { state.page = n; state.mode = .expanded }
            return "Page \(n + 1)."
        case .setting(let key, let on):
            return applySetting(key, on)
        case .openApp(let name):
            guard let url = VoiceCommands.appURL(named: name) else { return "I couldn't find an app called \(name)." }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return "Opening \(url.deletingPathExtension().lastPathComponent)."
        case .quitApp(let name):
            let n = name.lowercased()
            guard let app = NSWorkspace.shared.runningApplications.first(where: {
                ($0.localizedName?.lowercased() ?? "").hasPrefix(n) && $0.bundleIdentifier != Bundle.main.bundleIdentifier
            }) else { return "\(name.capitalized) isn't running." }
            app.terminate()
            return "Quitting \(app.localizedName ?? name)."
        case .query(let what):
            switch what {
            case "time": return "It's \(time.now.formatted(date: .omitted, time: .shortened))."
            case "date": return "It's \(time.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))."
            case "battery":
                return power.hasBattery ? "Battery is at \(power.percentage) percent\(power.isCharging ? " and charging" : "")." : "You're on power."
            case "volume": return controls.muted ? "Sound is muted." : "Volume is \(Int(VolumeService.volume * 100)) percent."
            case "playing":
                return media.hasTrack ? "\(media.now.title)\(media.now.artist.isEmpty ? "" : " by \(media.now.artist)")." : "Nothing's playing."
            default: return ""
            }
        case .feedback(let text):
            feedback.submit(text, source: "voice")
            return "Sent to Claude Code."
        }
    }

    private func applySetting(_ key: String, _ on: Bool?) -> String {
        let value = on ?? true
        withAnimation(.island) {
            switch key {
            case "glass": prefs.background = .glass
            case "clear": prefs.background = .clear
            case "solid": prefs.background = .solid
            case "tinted": prefs.background = .tinted
            case "lightTheme": prefs.theme = .light
            case "darkTheme": prefs.theme = .dark
            case "systemTheme": prefs.theme = .system
            case "bouncy": prefs.motion = .bouncy
            case "snappy": prefs.motion = .snappy
            case "smooth": prefs.motion = .smooth
            case "reduceMotion": prefs.reduceMotion = value
            case "haptics": prefs.hapticFeedback = value
            case "hover": prefs.expandOnHover = value
            case "visualizer": prefs.showVisualizer = value
            case "seconds": prefs.showSeconds = value
            case "analogClock": prefs.analogClock = value
            case "batteryAlerts": prefs.batteryAlerts = value
            case "bluetoothAlerts": prefs.bluetoothAlerts = value
            case "focusAlerts": prefs.focusAlerts = value
            case "spokenReplies": prefs.spokenReplies = value
            case "learn": prefs.learnFromUsage = value
            case "swipePages": prefs.swipeToChangePage = value
            case "awake": if AwakeService.isOn != value { controls.toggleAwake() }
            case "darkMode": if on == nil || DarkModeService.isOn != value { controls.toggleDarkMode() }
            default: break
            }
        }
        let names = ["glass": "Glass look", "clear": "Clear look", "solid": "Solid look", "tinted": "Tinted look",
                     "lightTheme": "Light theme", "darkTheme": "Dark theme", "systemTheme": "System theme",
                     "bouncy": "Bouncy motion", "snappy": "Snappy motion", "smooth": "Smooth motion"]
        if let n = names[key] { return "\(n) on." }
        return "\(key == "awake" ? "Keep Awake" : key == "darkMode" ? "Dark Mode" : key) \(on == false ? "off" : "on")."
    }

    private func vitalsDiagnostics() -> [String: Any] {
        let v = VitalsMonitor.shared
        let c = v.context
        return [
            "interval": v.interval,
            "lastSample": v.lastSample.map { "\($0)" } ?? "never",
            "context": "battery=\(c.onBattery) \(c.percent)% left=\(c.minutesLeft ?? -1) watts=\(c.systemWatts ?? -1) pressure=\(c.pressure) thermal=\(c.thermal.rawValue) lpm=\(c.lowPowerMode)",
            "apps": v.apps.count,
            "topMemory": VitalsEngine.ranked(v.apps, by: .memory).prefix(6).map { "\($0.name) \(VitalsEngine.bytes($0.memory)) pids=\($0.pids.count) helpers=\($0.helpers.map(\.count).reduce(0, +)) main=\($0.mainPID ?? -1) sys=\($0.isSystem)" },
            "topCPU": VitalsEngine.ranked(v.apps, by: .cpu).prefix(6).map { "\($0.name) \(Int(($0.cpu * 100).rounded()))%" },
            "topEnergy": VitalsEngine.ranked(v.apps, by: .energy).prefix(6).map { String(format: "%@ %.2fW wk=%.0f", $0.name, $0.estimatedWatts, $0.wakeups) },
            "findings": v.findings.map { "\($0.detector.rawValue): \($0.title) — \($0.detail)" },
            "sleepBlockers": v.sleepBlockers.map { "\($0.name) \(Int($0.seconds))s" },
            "swap": VitalsEngine.bytes(v.swapUsed),
            "page": prefs.shownPageIndex(containing: .tile(.vitals)).map { "\($0)" } ?? "none",
        ]
    }

    private func statusSnapshot() -> [String: Any] {
        [
            "time": time.now.formatted(date: .complete, time: .shortened),
            "timeZone": time.timeZone.identifier,
            "battery": power.hasBattery ? "\(power.percentage)%\(power.isCharging ? " charging" : "")" : "AC power",
            "volume": controls.muted ? "muted" : "\(Int(VolumeService.volume * 100))%",
            "brightness": BrightnessService.isAvailable ? "\(Int(BrightnessService.brightness * 100))%" : "n/a",
            "keyboardLight": KeyboardBacklight.isAvailable ? "\(Int(KeyboardBacklight.level * 100))%" : "n/a",
            "darkMode": DarkModeService.isOn,
            "keepAwake": AwakeService.isOn,
            "nowPlaying": media.hasTrack ? "\(media.now.title) — \(media.now.artist) (\(media.isPlaying ? "playing" : "paused"))" : "nothing",
            "frontApp": NSWorkspace.shared.frontmostApplication?.localizedName ?? "",
            "perchLook": "\(prefs.background.rawValue), \(prefs.theme.rawValue) theme, \(prefs.motion.rawValue) motion",
            "nextEvent": calendar.events.first.map { "\($0.title) at \($0.start.formatted(date: .omitted, time: .shortened))" } ?? "none",
        ]
    }

    /// The Perch window is oversized (full screen width, tall enough to animate into)
    /// so its content can expand without ever resizing the window. Everywhere outside
    /// the island's own shape has to be click-through, or it blocks every other app's
    /// title bar and traffic-light buttons underneath it. AppKit's hit-testing only
    /// decides which subview of *our own* window handles a click — it never lets a
    /// click fall through to the window behind — so instead we track the cursor and
    /// flip `ignoresMouseEvents` on the window itself as it crosses the island's shape.
    private func installClickThroughMonitor() {
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.updateClickThrough()
            return event
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            self?.updateClickThrough()
        }
    }

    // MARK: catching dragged files

    private var dragMonitors: [Any] = []
    private var dragChangeAtMouseDown = 0
    private var fileDragActive = false

    /// A file being dragged (from Finder, Mail, a browser…) produces no mouse-moved
    /// events, so the click-through monitor never sees it coming and the island stays
    /// click-through — it can't receive the drop. Watch drags directly: once the drag
    /// pasteboard holds files and the pointer comes near an island, open that island
    /// into a drop target and hold it open until the drag ends.
    private func installFileDragMonitor() {
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            self?.dragChangeAtMouseDown = NSPasteboard(name: .drag).changeCount
            // A click in another app ends keyboard control of the island and closes it.
            self?.endKeyboardSession(closing: true)
        }) { dragMonitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            self?.fileDragMoved()
        }) { dragMonitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            self?.fileDragEnded()
        }) { dragMonitors.append(m) }
        // A drop whose mouse-up lands on Perch's own window never reaches the global monitor.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] event in
            self?.fileDragEnded()
            return event
        }) { dragMonitors.append(m) }
    }

    private func fileDragMoved() {
        guard prefs.dropAnywhere else { return }
        if !fileDragActive {
            let pb = NSPasteboard(name: .drag)
            guard pb.changeCount != dragChangeAtMouseDown,
                  pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
                    || HitTestHostingView<AnyView>.isPromise(pb) else { return }
            fileDragActive = true
        }
        let point = NSEvent.mouseLocation
        for island in islands where island.state.quiet == nil {
            let near = isNear(point, island)
            if island.state.fileDragNear != near {
                withAnimation(.island) { island.state.fileDragNear = near }
            }
            // Let the window take the drop; the hosting view's hit region still limits it to the island.
            if near, island.window.ignoresMouseEvents { island.window.ignoresMouseEvents = false }
        }
    }

    /// The catch zone: the island itself plus `dragCatchDistance` around it, from the top of the screen.
    private func isNear(_ point: NSPoint, _ island: Island) -> Bool {
        let frame = island.window.frame
        guard frame.minX...frame.maxX ~= point.x else { return false }
        let catchDistance = CGFloat(prefs.dragCatchDistance)
        let half = max(island.host.interactiveFrame.width / 2, island.state.notchSize.width / 2 + 40)
        let height = island.host.interactiveFrame.height
        return abs(point.x - frame.midX) <= half + catchDistance
            && point.y >= frame.maxY - height - catchDistance
    }

    private func fileDragEnded() {
        guard fileDragActive else { return }
        fileDragActive = false
        // Give the drop handler a moment to run before folding the target away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            for island in self.islands where island.state.fileDragNear {
                withAnimation(.island) { island.state.fileDragNear = false }
                if island.state.mode != .collapsed {
                    island.state.scheduleCollapse(after: self.prefs.hoverGrace, prefs: self.prefs)
                }
            }
            self.updateClickThrough()
        }
    }

    private func updateClickThrough(at point: NSPoint? = nil) {
        let screenPoint = point ?? NSEvent.mouseLocation
        for island in islands {
            let state = island.state
            if state.quiet != nil {
                let midX = island.window.frame.midX, half = max(island.host.interactiveFrame.width, state.notchSize.width) / 2
                if !state.summoned,
                   QuietWatch.reaches(screenPoint, screen: island.screen.frame, islandMidX: midX, halfWidth: half) {
                    withAnimation(.island) { state.summoned = true }
                } else if state.summoned, state.mode == .collapsed, state.transient == nil, !state.editing,
                          !island.host.interactiveFrame.insetBy(dx: -24, dy: -24).contains(island.window.convertPoint(fromScreen: screenPoint)) {
                    // Moved away with it closed: step aside again.
                    withAnimation(.island) { state.summoned = false }
                }
            }
            let hidden = state.steppedAside
            let local = island.window.convertPoint(fromScreen: screenPoint)
            let inside = !hidden && island.host.interactiveFrame.contains(local)
            trackNearHover(island, at: local, inside: inside)
            let ignore = ClickThrough.shouldIgnore(local, clickThroughInput(island, mouse: screenPoint))
            if island.window.ignoresMouseEvents != ignore { island.window.ignoresMouseEvents = ignore }
            // The lock-screen copy is decided by the same rule: only a really locked Mac lets it take clicks.
            if let lock = island.lock {
                let lockIgnore = ClickThrough.shouldIgnore(local, clickThroughInput(island, lock: true))
                if lock.window.ignoresMouseEvents != lockIgnore { lock.window.ignoresMouseEvents = lockIgnore }
            }
        }
    }

    private func clickThroughInput(_ island: Island, lock: Bool = false, mouse: CGPoint? = nil) -> ClickThrough.Input {
        if lock {
            return ClickThrough.Input(kind: .lock, hit: island.lock?.host.interactiveFrame ?? .zero,
                                      lockShown: island.lock?.isShown == true, reallyLocked: sessionLocked)
        }
        return ClickThrough.Input(kind: .island, hit: island.host.interactiveFrame, steppedAside: island.state.steppedAside,
                                  dragCatch: fileDragActive && island.state.fileDragNear,
                                  pointerNearIsland: mouse.map { isNear($0, island) } ?? true)
    }

    /// Hover reach (Settings › Hover): resting the pointer near the bare island, not just on
    /// it, opens the Glance after the usual rest. Inside the menu-bar strip only the notch itself
    /// counts (ClickThrough.hoverZone), so the menu bar beside the notch is never covered.
    #if DEBUG
    /// Test channel "bare:1": treat a wide island as bare, to check the hover area without
    /// pausing whatever is playing.
    static var testTreatsIslandAsBare = false
    #endif

    private func trackNearHover(_ island: Island, at point: CGPoint, inside: Bool) {
        let state = island.state
        // Only the bare island needs it: one showing music or a Glance is already wide enough
        // to land on, and a margin around that would reach well into the menu bar.
        let bare = CanvasGeometry.size(of: [], notch: state.notchSize, physical: state.hasPhysicalNotch,
                                       customs: [], open: false).width
        var isBare = island.host.interactiveFrame.width <= bare + 8 + 1
        #if DEBUG
        if Self.testTreatsIslandAsBare { isBare = true }
        #endif
        if state.mode == .collapsed { island.nearOpened = false }
        if state.mode != .peek { island.clearHoverOpen() }
        let margin = isBare || island.nearOpened ? prefs.hoverReach.margin : 0
        let inZone = margin > 0 && prefs.expandOnHover && !state.steppedAside && !state.editing
            && island.nearZone(margin).contains(point)
        defer { island.inNearZone = inZone }
        if inZone, !inside, state.mode == .collapsed, island.nearWork == nil {
            let work = DispatchWorkItem { [weak self, weak island] in
                guard let self, let island else { return }
                island.nearWork = nil
                let p = island.window.convertPoint(fromScreen: NSEvent.mouseLocation)
                guard island.state.mode == .collapsed, island.nearZone(self.prefs.hoverReach.margin).contains(p) else { return }
                island.state.log("near hover")
                island.nearOpened = true
                self.gesture(.hover, on: island)
            }
            island.nearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + prefs.hoverDelay, execute: work)
        } else if !inZone {
            island.nearWork?.cancel()
            island.nearWork = nil
            // Left the near zone without ever touching the island: fold the Glance away.
            if island.inNearZone, island.nearOpened, !inside, state.mode == .peek {
                state.scheduleCollapse(after: prefs.hoverGrace, prefs: prefs)
            }
        }
        // In the menu-bar strip a hover-opened Glance stays open only over the notch itself. The
        // collapse fires after the grace (pointerInside and the view's onHover agree it isn't inside).
        let leaving = island.hoverOpened && state.mode == .peek
            && !ClickThrough.stripKeepsGlance(point, windowSize: island.window.frame.size, notch: state.notchSize, span: island.hoverSpan)
        if leaving, !island.stripArmed {
            island.stripArmed = true
            state.scheduleCollapse(after: prefs.hoverGrace, prefs: prefs)
        } else if !leaving { island.stripArmed = false }
    }

    // MARK: settings

    /// The Settings content, optionally opened on a given pane.
    private func makeSettingsView(pane: SettingsView.Pane?, query: String = "", anchor: String? = nil) -> AnyView {
        let view = SettingsView(
            initialPane: pane,
            initialQuery: query,
            initialAnchor: anchor,
            onRequestAccessibility: { MediaKeyTap.requestAccessibility() },
            onRestartKeyTap: { [weak self] in
                self?.keyTap.stop()
                self?.keyTap.start()
            },
            onPreview: { [weak self] in
                self?.present(Transient(kind: .alert(
                    symbol: "sparkles", title: "\(Brand.name)", detail: "Ready", tint: .green
                )))
            },
            onEditIsland: { [weak self] in self?.editIsland() },
            onEditControls: { [weak self] in self?.editIsland(page: IslandState.controlsPage) },
            onEditHover: { [weak self] in self?.editIsland(page: IslandState.hoverPage) },
            onPreviewHover: { [weak self] in self?.previewHover() },
            onClearShelf: { [weak self] in
                self?.shelf.clear()
                self?.settingsIsland?.state.present(Transient(kind: .alert(
                    symbol: "tray", title: "Shelf", detail: "Cleared", tint: .neutral)))
            },
            onTryDropZone: { [weak self] in
                guard let state = (self?.settingsIsland ?? self?.islands.first)?.state else { return }
                withAnimation(.island) { state.fileDragNear = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    withAnimation(.island) { state.fileDragNear = false }
                }
            },
            onEditMoment: { [weak self] moment in self?.editIsland(page: moment.editPage) },
            onPlayMoment: { [weak self] moment in self?.playMoment(moment) },
            onSendFeedback: { [weak self] in self?.showSendFeedback(fromCrash: false) }
        )
        .environmentObject(prefs)
        .environmentObject(time)
        .environmentObject(feedback)
        .environmentObject(controls)
        .environmentObject(bus)
        .environmentObject(usage)
        .environmentObject(activities)
        .environmentObject(DeviceBatteries.shared)
        .environmentObject(voice)
        .environmentObject(media)
        .environmentObject(calendar)
        .environmentObject(power)
        return AnyView(view)
    }

    #if DEBUG
    /// Renders one Settings pane at full length off-screen (no scrolling, nothing
    /// cropped) to $TMPDIR/perch-diagnostics/settings-<pane>.png, for layout checks.
    private func renderSettingsPane(_ pane: SettingsView.Pane, height: CGFloat = 1700, query: String = "", anchor: String? = nil) {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 820, height: height),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: makeSettingsView(pane: pane, query: query, anchor: anchor))
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -6000, y: 0))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics")
            if let view = window.contentView {
                Self.render(view, rect: view.bounds, to: dir.appendingPathComponent("settings-\(pane.rawValue).png"))
            }
            window.orderOut(nil)
        }
    }
    #endif

    func showSettings(pane: SettingsView.Pane? = nil) {
        PerchLog.shared.note("settings opened")
        if let settingsWindow {
            if let pane { settingsWindow.contentView = NSHostingView(rootView: makeSettingsView(pane: pane)) }
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = makeSettingsView(pane: pane)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "\(Brand.name) Settings"
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: accessibility

    private var accessibilityTimer: Timer?

    /// Until Accessibility is granted the volume/brightness keys can't be intercepted.
    /// Check quietly every couple of seconds and switch the keys over the moment it is —
    /// no relaunch, no button to press.
    private func watchForAccessibility() {
        guard !MediaKeyTap.hasAccessibility else { return }
        accessibilityTimer?.invalidate()
        accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self, MediaKeyTap.hasAccessibility else { return }
            timer.invalidate()
            self.accessibilityTimer = nil
            self.keyTap.stop()
            self.keyTap.start()
            self.present(Transient(kind: .alert(
                symbol: "keyboard.fill", title: "Keys ready", detail: "Volume · Light", tint: .green
            ), duration: 2.6))
        }
    }

    // MARK: feedback

    func handle(_ url: URL) {
        if url.host == "command",
           let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "text" })?.value {
            voice.handle(text, source: "siri")
            return
        }
        feedback.handle(url)
    }

    /// A small window to type (or dictate, with the Fn key) a note for Claude.
    func showFeedbackComposer() {
        if let feedbackWindow {
            feedbackWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = FeedbackComposer { [weak self] text in
            self?.feedback.submit(text, source: "menu")
            self?.feedbackWindow?.close()
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Feedback for Claude"
        window.titlebarAppearsTransparent = true
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        feedbackWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The "Send feedback" window (W-8). From the crash prompt it opens with the crash file
    /// ticked; from the menu and Settings the crash box is shown unticked when a file exists.
    func showSendFeedback(fromCrash: Bool) {
        PerchLog.shared.note("feedback window opened")
        if let sendFeedbackWindow {
            if fromCrash { sendFeedbackModel?.reuseForCrash(pending: ReportService.shared.pending) }
            sendFeedbackWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let reports = ReportService.shared
        // From the prompt: only the new crash files (none for a hang alone, so no crash box).
        let files = fromCrash ? reports.pending : reports.recentCrashFiles(days: 7)
        feedbackDelivery.sweepLeftovers()
        let model = SendFeedbackModel(
            fromCrash: fromCrash, crashFiles: files,
            takePicture: { [weak self] in
                guard let island = self?.activeIsland else { return nil }
                return IslandPicture.png(view: island.host, rect: island.host.interactiveFrame)
            },
            readLog: { PerchLog.shared.entries() },
            delivery: feedbackDelivery)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Send feedback"
        window.contentView = NSHostingView(rootView: SendFeedbackView(model: model, onClose: { [weak window] in window?.close() }))
        window.center()
        window.isReleasedWhenClosed = false
        let closeToken = TokenBox()
        closeToken.value = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            if let t = closeToken.value { NotificationCenter.default.removeObserver(t) }
            // Closing sends and saves nothing; a crash offered here counts as handled.
            let wasCrash = self?.sendFeedbackModel?.fromCrash ?? fromCrash
            self?.sendFeedbackModel?.cancel()
            self?.sendFeedbackModel = nil
            self?.sendFeedbackWindow = nil
            if wasCrash { ReportService.shared.dismissReports() }
        }
        sendFeedbackModel = model
        sendFeedbackWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: lock & unlock moments

    private var momentWork: DispatchWorkItem?

    /// Plays a moment on every island for its set duration, then folds away.
    func playMoment(_ moment: Moment, then completion: (() -> Void)? = nil) {
        momentWork?.cancel()
        let animation = Animation.styled(moment.style(prefs), speed: prefs.momentSpeed)
        for island in islands where !island.state.editing {
            withAnimation(animation) {
                island.state.mode = .collapsed
                island.state.moment = moment
            }
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            completion?()
            withAnimation(animation) { self.islands.forEach { if $0.state.moment == moment { $0.state.moment = nil } } }
        }
        momentWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + moment.duration(prefs), execute: work)
    }

    /// Locks from Perch (button, voice, gesture): the Lock moment plays first, since
    /// once the lock screen is up nothing else can be seen.
    func lockWithMoment() {
        guard prefs.lockMoment else { LockScreen.now(); return }
        playMoment(.lock) { LockScreen.now() }
    }

    /// Plays the hover once — in, a beat, out — on the island you're looking at.
    func previewHover(on target: Island? = nil) {
        guard let state = (target ?? settingsIsland ?? activeIsland ?? islands.first)?.state, !state.editing else { return }
        hoverPreviewWork?.cancel()
        let open = DispatchWorkItem {
            withAnimation(.hover) { state.mode = .peek }
        }
        let close = DispatchWorkItem {
            if state.mode == .peek { withAnimation(.hover) { state.mode = .collapsed } }
        }
        hoverPreviewWork = close
        if state.mode == .peek {
            // Already showing: fold and replay so the animation itself is visible.
            withAnimation(.hover) { state.mode = .collapsed }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: open)
        } else {
            DispatchQueue.main.async(execute: open)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: close)
    }
    private var hoverPreviewWork: DispatchWorkItem?

    /// Puts the island under the pointer (or the notch's) into edit mode.
    func editIsland(page: Int? = nil) {
        guard let island = activeIsland ?? islands.first else { return }
        settingsWindow?.orderOut(nil)
        withAnimation(.island) {
            island.state.editPage = page
            island.state.editing = true
        }
    }

    /// Opens the island on one page of the layout, e.g. from the layout editor.
    func showPage(_ index: Int) {
        guard let state = activeIsland?.state else { return }
        withAnimation(.island) {
            state.page = min(max(index, 0), max(prefs.shownPages.count - 1, 0))
            state.mode = .expanded
        }
    }

    // MARK: diagnostics (Debug builds only)

    #if DEBUG
    private var lastLicenseResult = ""
    #endif

    // The test channel below can synthesise clicks, drags and keystrokes with Perch's
    // Accessibility permission, and any process on the Mac can post to it. It must never
    // ship: everything here compiles only into Debug builds (`./build.sh --debug`).
    #if DEBUG

    /// Lets a script check the running app without Screen Recording permission: Perch
    /// renders its own windows and writes them, plus its live state, to
    /// $TMPDIR/perch-diagnostics/. Post `app.perch.diagnostics` with object
    /// "snapshot", "open:<page>", "close" or "settings".
    private func installDiagnostics() {
        // Selector-based so delivery can be immediate: the block API holds notifications
        // while Perch (a background accessory app) is inactive.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(handleDiagnostics(_:)),
            name: .init("app.perch.diagnostics"), object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleDiagnostics(_ note: Notification) {
        guard let command = note.object as? String else { return }
        // What a test command sets off (including synthesised clicks and swipes, which land a
        // moment later) isn't the person using Perch.
        UsageStore.ignoreUntil = Date().addingTimeInterval(8)
        if AddOnDiagnostics.handle(command) { return }
        if WidgetTestHooks.handle(command) { return }
        if command.hasPrefix("open:"), let page = Int(command.dropFirst(5)) {
            showPage(page)
        } else if command == "close" {
            withAnimation(.island) { islands.forEach { $0.state.mode = .collapsed } }
        } else if command == "peek" {
            withAnimation(.island) { islands.forEach { $0.state.mode = .peek } }
        } else if command == "edit" {
            editIsland()
        } else if command == "edit:hovermusic" {
            editIsland(page: IslandState.hoverMusicPage)
        } else if command == "edit:hover" {
            editIsland(page: IslandState.hoverPage)
        } else if command == "edit:unlock" || command == "edit:lock" {
            editIsland(page: command == "edit:unlock" ? IslandState.unlockPage : IslandState.lockPage)
        } else if command == "moment:unlock" || command == "moment:lock" {
            playMoment(command == "moment:unlock" ? .unlock : .lock)
        } else if command.hasPrefix("dragpath:") {
            // "dragpath:sx:sy:ex:ey" in top-left screen points: a real press-drag-release,
            // pausing over the end, then the pointer goes back where it was.
            let v = command.dropFirst(9).split(separator: ":").compactMap { Double($0) }
            guard v.count == 4 else { return }
            let start = CGPoint(x: v[0], y: v[1]), end = CGPoint(x: v[2], y: v[3])
            let h = NSScreen.screens.first?.frame.height ?? 0
            let original = CGPoint(x: NSEvent.mouseLocation.x, y: h - NSEvent.mouseLocation.y)
            func post(_ t: CGEventType, _ p: CGPoint) {
                CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            }
            DispatchQueue.global().async {
                post(.mouseMoved, start); usleep(150_000)
                post(.leftMouseDown, start); usleep(150_000)
                for i in 1...60 {
                    let t = CGFloat(i) / 60
                    post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
                    usleep(25_000)
                }
                for _ in 0..<20 { post(.leftMouseDragged, end); usleep(50_000) }
                post(.leftMouseUp, end); usleep(500_000)
                post(.mouseMoved, original)
            }
        } else if command.hasPrefix("alert:") {
            // "alert:<title>|<detail>[|<symbol>]"
            let parts = command.dropFirst(6).split(separator: "|").map(String.init)
            let symbol = parts.count > 2 ? parts[2] : "checkmark.circle.fill"
            islands.first?.state.present(Transient(kind: .alert(symbol: symbol, title: parts.first ?? "",
                                                                 detail: parts.count > 1 ? parts[1] : nil, tint: parts.count > 2 ? .blue : .green), duration: 3))
        } else if command.hasPrefix("hud:volume") || command.hasPrefix("hud:brightness") {
            // "hud:volume" or "hud:volume:0.0" — shows the HUD at a level, changing nothing.
            let parts = command.split(separator: ":")
            let level = parts.count > 2 ? Double(parts[2]) : nil
            islands.first?.state.present(Transient(kind: parts[1] == "volume" ? .volume(level ?? 0.4, muted: false) : .brightness(level ?? 0.6)))
        } else if command == "shelf:removefirst" {
            if let first = shelf.items.first { shelf.remove(first) }
        } else if command.hasPrefix("swipe:") {
            // "swipe:<dx>:<dy>:<x offset from the island centre>" — a real two-finger
            // trackpad swipe (began / changed / ended), posted over the island.
            let v = command.dropFirst(6).split(separator: ":").compactMap { Double($0) }
            guard v.count == 3, let island = islands.first else { return }
            let h = NSScreen.screens.first?.frame.height ?? 0
            let at = CGPoint(x: island.window.frame.midX + v[2], y: h - island.window.frame.maxY + 14)
            let original = CGPoint(x: NSEvent.mouseLocation.x, y: h - NSEvent.mouseLocation.y)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
            DispatchQueue.global().async {
                usleep(200_000)
                for (i, phase) in [1, 2, 2, 2, 2, 2, 4].enumerated() {   // began, changed…, ended
                    let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                    wheel1: Int32(i == 0 || phase == 4 ? 0 : v[1] / 5), wheel2: Int32(i == 0 || phase == 4 ? 0 : v[0] / 5), wheel3: 0)
                    e?.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                    e?.setIntegerValueField(CGEventField(rawValue: 99)!, value: Int64(phase))
                    e?.location = at
                    e?.post(tap: .cghidEventTap)
                    usleep(16_000)
                }
                usleep(1_500_000)
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: original, mouseButton: .left)?.post(tap: .cghidEventTap)
            }
        } else if command == "hotkey:controls" {
            // A real ⌃⌥C keystroke, as if typed in the front app.
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 8, keyDown: down)
                e?.flags = [.maskControl, .maskAlternate]
                e?.post(tap: .cghidEventTap)
            }
        } else if command == "charging" {
            let p = powerService.read()
            islands.first?.state.present(Transient(kind: .charging(percent: p.percentage,
                                                                   minutesToFull: p.timeToFullMinutes > 0 ? p.timeToFullMinutes : 84), duration: 3))
        } else if command.hasPrefix("device:") {
            // "device:AirPods Pro|airpodspro|L80,R76,C55" — the connect animation, for checking.
            let parts = command.dropFirst(7).split(separator: "|").map(String.init)
            guard parts.count == 3 else { return }
            let batteries = parts[2].split(separator: ",").compactMap { b -> DeviceBattery? in
                let label = String(b.prefix { !$0.isNumber })
                return Int(b.drop { !$0.isNumber }).map { DeviceBattery(label: label, percent: $0) }
            }
            islands.first?.state.present(Transient(kind: .device(name: parts[0], symbol: parts[1], batteries: batteries), duration: 3.2))
        } else if command.hasPrefix("click:") {
            // "click:<x>:<y>" in top-left screen points — a real click, pointer put back after.
            let v = command.dropFirst(6).split(separator: ":").compactMap { Double($0) }
            guard v.count == 2 else { return }
            let at = CGPoint(x: v[0], y: v[1])
            let h = NSScreen.screens.first?.frame.height ?? 0
            let original = CGPoint(x: NSEvent.mouseLocation.x, y: h - NSEvent.mouseLocation.y)
            func post(_ t: CGEventType, _ p: CGPoint) {
                CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            }
            DispatchQueue.global().async {
                post(.mouseMoved, at); usleep(250_000)
                post(.leftMouseDown, at); usleep(60_000)
                post(.leftMouseUp, at); usleep(400_000)
                post(.mouseMoved, original)
            }
        } else if command == "media:replay:music" {
            MediaLog.clear()
            media.replayBrowserChange(musicApp: true)
        } else if command == "media:replay" {
            MediaLog.clear()
            media.replayBrowserChange()
        } else if command == "media:clearlog" {
            MediaLog.clear()
        } else if command == "media:next" {
            media.next()
        } else if command == "media:previous" {
            media.previous()
        } else if command == "playpause" {
            media.playPause()
        } else if command == "dragnear" || command == "dragend" {
            withAnimation(.island) { islands.first?.state.fileDragNear = command == "dragnear" }
        } else if command == "hoverpreview" {
            previewHover(on: islands.first)
        } else if command == "done" {
            withAnimation(.island) { islands.forEach { $0.state.editing = false; $0.state.mode = .collapsed } }
        } else if command.hasPrefix("place:") {
            // "place:<item token>:<x>:<y>:<scale>" on the resting island — the same change a drag makes.
            let parts = command.dropFirst(6).split(separator: ":").map(String.init)
            guard parts.count >= 4, let x = Double(parts[parts.count - 3]), let y = Double(parts[parts.count - 2]),
                  let scale = Double(parts[parts.count - 1]),
                  let item = Item(token: parts.dropLast(3).joined(separator: ":")) else { return }
            var canvas = prefs.design.resting
            canvas.placements.removeAll { $0.item == item }
            let edit = islands.first?.state.editSize ?? CGSize(width: 900, height: 300)
            let placed = CanvasGeometry.settled(Placement(item: item, x: x, y: y, scale: scale), among: canvas.placements,
                                                notch: islands.first?.state.notchSize ?? CanvasGeometry.defaultNotch,
                                                customs: prefs.customWidgets,
                                                bounds: CGRect(x: -edit.width / 2 + 4, y: 0, width: edit.width - 8,
                                                               height: edit.height - IslandState.editToolbarHeight - 2))
            canvas.placements.append(placed)
            withAnimation(.island) { prefs.design.resting = canvas }
        } else if command.hasPrefix("postkey:"), let code = CGKeyCode(String(command.dropFirst(8))) {
            // A real key press, posted with Perch's own Accessibility permission.
            for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap) }
        } else if command.hasPrefix("health:missing:") {
            FeatureHealth.simulatedMissing = Set(command.dropFirst(15).split(separator: ",").map(String.init))
        } else if command.hasPrefix("skins:export:") {
            // Every skin's icon at 1024 px, for review and for marketing.
            let dir = URL(fileURLWithPath: String(command.dropFirst(13)))
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for skin in Skin.all {
                if let image = MainActor.assumeIsolated({ SkinArtIcon(skin: skin).image(pixels: 1024) }), let tiff = image.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("\(skin.id).png"))
                }
            }
        } else if command.hasPrefix("emblems:") {
            // Every emblem, gold on black, for judging the set side by side.
            let dir = URL(fileURLWithPath: String(command.dropFirst(8)))
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for e in Emblem.allCases {
                let image = MainActor.assumeIsolated { () -> NSImage? in
                    let v = EmblemView(emblem: e, metal: gold, cut: .black).padding(24).frame(width: 300, height: 300).background(Color(white: 0.08))
                    let r = ImageRenderer(content: v); r.scale = 1; return r.nsImage
                }
                if let tiff = image?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("\(e.rawValue).png"))
                }
            }
        } else if command.hasPrefix("artproof:") {
            let dir = URL(fileURLWithPath: String(command.dropFirst(9)))
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for id in ["lions-courage", "frost-wolf", "night-guardian"] {
                let image = MainActor.assumeIsolated { () -> NSImage? in
                    guard let skin = Skin.find(id) else { return nil }; let r = ImageRenderer(content: SkinArtIcon(skin: skin, size: 1024)); r.scale = 1; return r.nsImage
                }
                if let tiff = image?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("\(id).png"))
                }
            }
        } else if command.hasPrefix("skin:") {
            prefs.skinID = String(command.dropFirst(5))
        } else if command == "keyboard:open" {
            let island = activeIsland ?? islands.first
            _ = perform(.openIsland, on: island, source: "hotkey")
            focusForKeyboard(island)
        } else if command == "tour:start" {
            Onboarding.shared.start(rerun: true)
        } else if command.hasPrefix("tour:choose:"), let preset = Onboarding.Preset(rawValue: String(command.dropFirst(12))) {
            Onboarding.shared.pick(preset)
        } else if command == "tour:next" {
            Onboarding.shared.advance()
        } else if command == "tour:finish" {
            Onboarding.shared.finish()
        } else if command == "reach" || command == "unreach" {
            // The pointer pressed against the top edge above the island, or moved well away.
            guard let island = islands.first else { return }
            let f = island.screen.frame
            updateClickThrough(at: command == "reach" ? NSPoint(x: f.midX, y: f.maxY - 1) : NSPoint(x: f.midX, y: f.midY))
        } else if command.hasPrefix("film:") {
            // "film:peek:<name>" or "film:open:<name>" or "film:page:<name>": does it, then grabs
            // the island every 40 ms for 0.6 s, as the window server composites it, to film:<name>-NN.png.
            let parts = command.split(separator: ":").map(String.init)
            guard parts.count == 3, let island = islands.first else { return }
            typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics/film")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            switch parts[1] {
            case "peek": withAnimation(.hover) { island.state.mode = .peek }
            case "open": withAnimation(.island) { island.state.mode = .expanded }
            case "page": island.state.cyclePage(forward: true)
            default: return
            }
            let start = CACurrentMediaTime()
            for i in 0..<15 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.04) {
                    guard let image = create(.null, 8, UInt32(island.window.windowNumber), 1)?.takeRetainedValue() else { return }
                    let ms = Int((CACurrentMediaTime() - start) * 1000)
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent(String(format: "%@-%02d-%03dms.png", parts[2], i, ms)))
                }
            }
        } else if command == "lockpreview:1" || command == "lockpreview:0" {
            // Shows the lock-screen island without locking, to check what it draws.
            islands.forEach { $0.lock?.show(command == "lockpreview:1") }
            updateClickThrough()
        } else if command == "fakewake" {
            // What a wake or session-active signal does: re-check the real lock state.
            reconcileLock()
        } else if command == "clickprobe" {
            runClickProbe()
        } else if command == "lockexpand" {
            islands.forEach { $0.lock?.model.expanded.toggle() }
        } else if command == "shelftab:clips" || command == "shelftab:files" {
            islands.forEach { $0.state.shelfShowsClips = command == "shelftab:clips" }
        } else if command.hasPrefix("clip:") {
            ClipboardStore.shared.remember(.text(String(command.dropFirst(5))))
        } else if command == "clips:clear" {
            ClipboardStore.shared.clear()
        } else if command == "vitals:sample" {
            VitalsMonitor.shared.sampleSoon { [weak self] in self?.writeDiagnostics() }
        } else if command == "builtin:1" || command == "builtin:0" {
            diagnosticsUsesBuiltIn = command == "builtin:1"
        } else if command.hasPrefix("vitals:say:"), let d = VitalsDetector(rawValue: String(command.dropFirst(11))) {
            // Shows what a detector's alert looks like, without waiting for the real condition.
            let app = VitalsMonitor.shared.apps.max { $0.memory < $1.memory }?.name ?? "Safari"
            sayVitals(VitalsEngine.sampleFinding(d, app: app))
        } else if command == "vitals:memory" || command == "vitals:heat" {
            // What the memory and heat warnings look like, naming the real biggest app right now.
            let apps = VitalsMonitor.shared.apps.filter { $0.id != Bundle.main.bundlePath }
            let alert = command == "vitals:memory"
                ? VitalsEngine.memoryWarning(pressure: 2, diskFree: VitalsMonitor.shared.diskFree, apps: apps)
                : VitalsEngine.heatWarning(thermal: .serious, apps: apps.map { var a = $0; a.cpu = max(a.cpu, a.memory > 1e9 ? 0.6 : 0); return a })
            if let alert { VitalsMonitor.shared.onAlert?(alert) }
        } else if command.hasPrefix("showpage:"), let n = Int(command.dropFirst(9)) {
            showPage(n)
        } else if command == "vitals:cost" {
            VitalsMonitor.shared.measureCost { text in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics/vitals-cost.txt")
                try? text.write(to: url, atomically: true, encoding: .utf8)
            }
        } else if command.hasPrefix("vitals:night:") {
            // The morning report, built from this Mac's real power log for the last N hours.
            let hours = Double(command.dropFirst(13)) ?? 8
            let log = VitalsMonitor.powerLog() ?? ""
            let report = VitalsEngine.sleepReport(log: log, since: Date().addingTimeInterval(-hours * 3600))
            VitalsMonitor.shared.onOvernight?(12, hours, report)
        } else if command.hasPrefix("vitals:lens:"), let l = VitalsLens(rawValue: String(command.dropFirst(12))) {
            VitalsMonitor.shared.requestedLens = l
        } else if command.hasPrefix("vitals:app:") {
            VitalsMonitor.shared.requestedApp = String(command.dropFirst(11))
        } else if command == "vitals:back" {
            VitalsMonitor.shared.requestedLens = VitalsMonitor.shared.requestedLens ?? .memory
        } else if command == "vitals:unplug" {
            _ = vitalsPowerMoment(.unplugged(powerService.read()))
        } else if command == "vitals:low" {
            _ = vitalsPowerMoment(.low(powerService.read()))
        } else if command == "bare:1" || command == "bare:0" {
            Self.testTreatsIslandAsBare = command == "bare:1"
        } else if command.hasPrefix("quiet:") {
            switch command.dropFirst(6) {
            case "sharing": QuietWatch.forced = .some(.sharing)
            case "fullscreen": QuietWatch.forced = .some(.fullScreen)
            default: QuietWatch.forced = nil
            }
            applyQuiet()
        } else if command == "report:dismiss" {
            ReportService.shared.dismissReports()
        } else if command == "update:check" {
            UpdateService.shared.check()
        } else if command == "update:install" {
            UpdateService.shared.install()
        } else if command.hasPrefix("license:") {
            // "license:trial|free|licensed" forces a state and switches gating on;
            // "license:off" switches gating off; "license:clear" goes back to the real state;
            // "license:activate:<path>" installs a licence file; "license:deactivate".
            let arg = String(command.dropFirst(8))
            if arg.hasPrefix("activate:") {
                UserDefaults.standard.removeObject(forKey: "debugLicenseState")
                let text = (try? String(contentsOfFile: String(arg.dropFirst(9)), encoding: .utf8)) ?? ""
                let result = LicenseStore.shared.activate(text)
                lastLicenseResult = "\(result)"
            } else if arg == "deactivate" {
                LicenseStore.shared.deactivate()
            } else if arg == "clear" {
                UserDefaults.standard.removeObject(forKey: "debugLicenseState")
            } else {
                UserDefaults.standard.set(arg, forKey: "debugLicenseState")
            }
            LicenseStore.shared.refresh()
            media.refreshGating()
        } else if command.hasPrefix("pref:") {
            // "pref:background=glass", "pref:theme=light", "pref:motion=bouncy"
            let kv = command.dropFirst(5).split(separator: "=").map(String.init)
            guard kv.count == 2 else { return }
            withAnimation(.island) {
                switch kv[0] {
                case "background": if let v = IslandBackground(rawValue: kv[1]) { prefs.background = v }
                case "theme": if let v = IslandTheme(rawValue: kv[1]) { prefs.theme = v }
                case "motion": if let v = MotionStyle(rawValue: kv[1]) { prefs.motion = v }
                case "analog": prefs.analogClock = kv[1] == "1"
                case "reduceMotion": prefs.reduceMotion = kv[1] == "1"
                case "hoverReach": if let v = HoverReach(rawValue: kv[1]) { prefs.hoverReach = v }
                case "continuousSwipe": prefs.continuousSwipe = kv[1] == "1"
                case "swipeRightForNext": prefs.swipeRightForNext = kv[1] == "1"
                case "pageEffect": if let v = PageEffect(rawValue: kv[1]) { prefs.pageEffect = v }
                case "agentsWing": if let v = AgentWingStyle(rawValue: kv[1]) { prefs.agentsWing = v }
                case "skinMoments": prefs.skinMoments = kv[1] == "1"
                case "liveVisualizer": prefs.liveVisualizer = kv[1] == "1"
                case "openToLastPage": prefs.openToLastPage = kv[1] == "1"
                case "showVisualizer": prefs.showVisualizer = kv[1] == "1"
                case "hoverStyle": if let v = HoverStyle(rawValue: kv[1]) { prefs.hoverStyle = v }
                case "glanceWidth": if let v = Double(kv[1]) { prefs.glanceWidth = v }
                default: break
                }
            }
        } else if command.hasPrefix("say:") {
            voice.handle(String(command.dropFirst(4)), source: "test")
        } else if command.hasPrefix("gesture:"), let g = GestureKind(rawValue: String(command.dropFirst(8))) {
            gesture(g, on: activeIsland)
        } else if command.hasPrefix("tilesize:") {
            // "tilesize:<page>:<item>:<w>:<h>" — the same change dragging the corner makes.
            let v = command.dropFirst(9).split(separator: ":").compactMap { Double($0) }
            guard v.count == 4, prefs.design.pages.indices.contains(Int(v[0])),
                  prefs.design.pages[Int(v[0])].placements.indices.contains(Int(v[1])) else { return }
            withAnimation(.island) {
                prefs.design.pages[Int(v[0])].placements[Int(v[1])].w = v[2]
                prefs.design.pages[Int(v[0])].placements[Int(v[1])].h = v[3]
            }
        } else if command.hasPrefix("arrange:"), case let v = command.dropFirst(8).split(separator: ":"), v.count == 2,
                  let i = Int(v[0]), prefs.design.pages.indices.contains(i), let style = PageArrangement(rawValue: String(v[1])),
                  let laid = style.arranged(prefs.design.pages[i], customs: prefs.customWidgets, bar: CanvasGeometry.barHeight) {
            withAnimation(.island) { prefs.design.pages[i] = laid }
        } else if command.hasPrefix("tidy:"), let i = Int(command.dropFirst(5)), prefs.design.pages.indices.contains(i) {
            let width = (islands.first?.state.editSize.width ?? 900) - 40
            withAnimation(.island) {
                prefs.design.pages[i] = Magnet.tidy(prefs.design.pages[i], customs: prefs.customWidgets,
                                                    maxWidth: width, bar: CanvasGeometry.bar(islands.first?.state.notchSize ?? CanvasGeometry.defaultNotch))
            }
        } else if command.hasPrefix("editpage:"), let i = Int(command.dropFirst(9)) {
            editIsland(page: i)
        } else if command.hasPrefix("addpage:") {
            // "addpage:smartStack,rings" — a new open-island page with those widgets in a row.
            let tiles = command.dropFirst(8).split(separator: ",").compactMap { Tile(token: String($0)) }
            guard !tiles.isEmpty else { return }
            withAnimation(.island) {
                prefs.design.addPage(CanvasGeometry.page(from: tiles, customs: prefs.customWidgets))
                showPage(prefs.shownPages.count - 1)
            }
        } else if command.hasPrefix("hovertest:"),
                  case let parts = command.dropFirst(10).split(separator: ":"),
                  let i = Int(parts[0]), islands.indices.contains(i) {
            // Moves the real pointer onto an island (so the real hover path runs), records
            // what happened, and puts the pointer back where it was. "hovertest:0:110" rests
            // it 110 pt right of the middle instead, to check the hover area beside the island.
            let island = islands[i]
            let dx = parts.count > 1 ? CGFloat(Double(parts[1]) ?? 0) : 0
            let original = NSEvent.mouseLocation
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            func cg(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }
            let target = NSPoint(x: island.screen.frame.midX + dx, y: island.screen.frame.maxY - 12)
            CGWarpMouseCursorPosition(cg(NSPoint(x: target.x, y: target.y - 60)))
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: cg(NSPoint(x: target.x, y: target.y - 60)), mouseButton: .left)?.post(tap: .cghidEventTap)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                CGWarpMouseCursorPosition(cg(target))
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: cg(target), mouseButton: .left)?.post(tap: .cghidEventTap)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    self.writeDiagnostics()
                    let log = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics/hovertest.txt")
                    try? "\(island.screen.localizedName): \(island.state.mode) \(island.state.size(prefs: self.prefs, live: self.liveContext, isDropTarget: false))"
                        .write(to: log, atomically: true, encoding: .utf8)
                    CGWarpMouseCursorPosition(cg(original))
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: cg(original), mouseButton: .left)?.post(tap: .cghidEventTap)
                }
            }
        } else if command == "controls" {
            withAnimation(.island) { activeIsland?.state.mode = .controls }
        } else if command.hasPrefix("fsprobe:") {
            lastLicenseResult = "fullscreen=\(MediaController.isFullScreen(String(command.dropFirst(8))))"
        } else if command.hasPrefix("agent:") {
            // "agent:<tool>:<event>:<session>[:<text>]" feeds a hook event in, as a hook would.
            let parts = command.dropFirst(6).split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, let tool = AgentTool(rawValue: parts[0]) else { return }
            let text = parts.count > 3 ? parts[3] : nil
            var payload: [String: Any] = ["hook_event_name": parts[1], "session_id": parts[2], "cwd": "/Users/demo/perch"]
            switch parts[1] {
            case "Stop", "StopFailure": payload["last_assistant_message"] = text ?? "Fixed the double cover animation for browser music."
            case "Notification": payload["notification_type"] = "agent_needs_input"; payload["message"] = text ?? "Which branch should I use?"
            case "PostToolUse":
                // "<Tool>|<what>": a file path, or a command for Bash, or a pattern for Grep.
                let bits = (text ?? "Edit|/tmp/Layout.swift").split(separator: "|", maxSplits: 1).map(String.init)
                payload["tool_name"] = bits[0]
                let what = bits.count > 1 ? bits[1] : ""
                let key = ["Bash": "command", "Grep": "pattern", "Glob": "pattern", "WebFetch": "url", "WebSearch": "query"][bits[0]] ?? "file_path"
                payload["tool_input"] = [key: what]
            default: break
            }
            AgentCenter.shared.inject(tool: tool, payload: payload)
        } else if command.hasPrefix("notice:") {
            // "notice:<type>:<title>:<text>[:<cwd>]" sends a result notice in, as `perch-hook notify` would.
            let parts = command.dropFirst(7).split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard let type = parts.first, !type.isEmpty else { return }
            var payload: [String: Any] = ["status": type]
            if parts.count > 1, !parts[1].isEmpty { payload["title"] = parts[1] }
            if parts.count > 2, !parts[2].isEmpty { payload["message"] = parts[2] }
            if parts.count > 3, !parts[3].isEmpty { payload["cwd"] = parts[3] }
            AgentCenter.shared.inject(tool: .script, payload: payload, host: ("com.apple.Terminal", nil))
        } else if command == "agentanswer:allow" || command == "agentanswer:deny" {
            if let a = AgentCenter.shared.approvals.first { AgentCenter.shared.answer(a.id, allow: command.hasSuffix("allow")) }
        } else if command.hasPrefix("droppage:"), let tile = Tile(token: String(command.dropFirst(9))) {
            prefs.design.pages.removeAll { $0.contains(.tile(tile)) }
        } else if command == "agentstate" {
            let c = AgentCenter.shared
            let card = activeIsland?.state.agentCard.map { "\($0.kind)" } ?? "none"
            lastLicenseResult = "listening=\(c.isListening) working=\(c.working) waiting=\(c.waiting) unseen=\(c.unseenDone) approvals=\(c.approvals.count) card=\(card) mode=\(activeIsland?.state.mode ?? .collapsed) page=\(activeIsland?.state.page ?? -1)/\(prefs.shownPages.count) agentsPage=\(prefs.shownPageIndex(containing: .tile(.agents)).map(String.init) ?? "none") prompt=\(activeIsland?.state.pagePrompt?.name ?? "none")"
        } else if command.hasPrefix("axbuttons:") {
            // Counts and Stop-like labels only, to learn a chat app's Stop button.
            let labels = ChatAppWatch.buttonLabels(bundle: String(command.dropFirst(10)))
            lastLicenseResult = "buttons=\(labels.count) " + labels.filter { $0.lowercased().contains("stop") || $0 == "not running" }.joined(separator: " ; ")
        } else if command.hasPrefix("tabprobe:") {
            // Counts only: no tab titles leave the app.
            let tabs = BrowserTabTitles.titles(of: String(command.dropFirst(9)), track: UUID().uuidString)
            lastLicenseResult = "tabs=\(tabs.count) music=\(tabs.filter(MediaKind.isMusicSite).count) video=\(tabs.filter(MediaKind.isVideoSite).count)"
        } else if command == "ax" {
            // Adds Perch to System Settings › Accessibility and shows macOS's own prompt.
            MediaKeyTap.requestAccessibility()
            watchForAccessibility()
        } else if command == "siri" {
            feedback.installSiriShortcut { error in
                let log = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics/siri.txt")
                try? (error ?? "ok").write(to: log, atomically: true, encoding: .utf8)
            }
        } else if command == "feedback:open" || command == "feedback:open:crash" {
            showSendFeedback(fromCrash: command == "feedback:open:crash")
        } else if command == "feedback:ax" {
            // The window's controls (role and label), for the accessibility check.
            var lines: [String] = []
            func walk(_ element: Any?, _ depth: Int) {
                guard let e = element as? NSAccessibilityProtocol else { return }
                let role = e.accessibilityRole()?.rawValue ?? "?"
                let label = e.accessibilityLabel() ?? ""
                lines.append(String(repeating: "  ", count: depth) + "\(role) \(label)")
                (e.accessibilityChildren() ?? []).forEach { walk($0, depth + 1) }
            }
            walk(sendFeedbackWindow?.contentView, 0)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("feedback-ax.txt"), atomically: true, encoding: .utf8)
        } else if command.hasPrefix("feedback:") {
            feedback.submit(String(command.dropFirst(9)), source: "test")
        } else if command == "settings" {
            showSettings()
        } else if command.hasPrefix("settingssearch:") {
            renderSettingsPane(.general, height: 700, query: String(command.dropFirst(15)))
        } else if command.hasPrefix("settingsjump:") {
            // settingsjump:<pane>:<setting> — what picking a search result shows, lit row and all.
            let parts = command.dropFirst(13).split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, let pane = SettingsView.Pane(rawValue: parts[0]) {
                renderSettingsPane(pane, height: 700, anchor: parts[1])
            }
        } else if command.hasPrefix("settingspane:"), let pane = SettingsView.Pane(rawValue: String(command.dropFirst(13))) {
            renderSettingsPane(pane)
        } else if command == "snapshot" {
            writeDiagnostics()
        }
    }

    private var clickProbeResults: [[String: Any]] = []

    /// "clickprobe": for each island state the channel can set (collapsed, peek, open, a file drag
    /// near, an alert, the lock-screen copy shown), runs click-through at points in the menu-bar
    /// strip and beside the island, and records for the main and lock windows whether they would
    /// ignore the click. Results land under "clickprobe" in state.json. Pass: every point outside
    /// the island's hit region reports ignore=true for both windows (the lock one only when
    /// macOS isn't really locked).
    private func runClickProbe() {
        guard let island = islands.first(where: { $0.state.hasPhysicalNotch }) ?? islands.first else { return }
        clickProbeResults = []
        let f = island.screen.frame
        let midX = f.midX
        // Screen offsets from the notch centre, as (dx, distance below the top): menu items either
        // side of the notch (the 1470 pt layout's 560, 600, 900, 1200), the traffic lights, and the notch.
        let points: [(String, CGFloat, CGFloat)] = [("menu-left-1", -175, 12), ("menu-left-2", -135, 12), ("menu-right-1", 165, 12),
                                                    ("menu-right-2", 465, 12), ("traffic-lights", -665, 45), ("notch", 0, 12)]
        let states = ["collapsed", "peek", "open", "dragnear", "alert", "lockpreview"]
        func settle() {
            island.state.mode = .collapsed
            island.state.fileDragNear = false
            fileDragActive = false
            islands.forEach { $0.lock?.show(false) }
            updateClickThrough(at: NSPoint(x: midX, y: f.minY + 100))
        }
        func step(_ i: Int) {
            guard i < states.count else {
                settle()
                writeDiagnostics()
                return
            }
            let name = states[i]
            settle()
            switch name {
            case "peek": withAnimation(.island) { island.state.mode = .peek }
            case "open": withAnimation(.island) { island.state.mode = .expanded }
            case "dragnear": fileDragActive = true; withAnimation(.island) { island.state.fileDragNear = true }
            case "alert":
                island.state.present(Transient(kind: .alert(symbol: "checkmark.circle.fill", title: "Click probe", detail: "test", tint: .green), duration: 6))
            case "lockpreview": island.lock?.show(true)
            default: break
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                for (label, dx, below) in points {
                    let screenPoint = NSPoint(x: midX + dx, y: f.maxY - below)
                    updateClickThrough(at: screenPoint)
                    let local = island.window.convertPoint(fromScreen: screenPoint)
                    let inHit = island.host.interactiveFrame.contains(local)
                    let mainIgnores = island.window.ignoresMouseEvents
                    let lockIgnores = island.lock?.window.ignoresMouseEvents ?? true
                    clickProbeResults.append([
                        "state": name, "point": label, "x": Int(midX + dx - f.minX), "yFromTop": Int(below),
                        "inHitRegion": inHit, "mainIgnores": mainIgnores, "lockIgnores": lockIgnores,
                        "pass": lockIgnores && (inHit || name == "dragnear" || mainIgnores),
                    ])
                }
                step(i + 1)
            }
        }
        step(0)
    }

    private func writeDiagnostics() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-diagnostics")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for (index, island) in islands.enumerated() {
            // Only the strip the island can occupy, centred on the notch.
            let frame = island.window.frame
            let width = min(1000, frame.width)
            let rect = NSRect(x: (frame.width - width) / 2, y: 0, width: width, height: frame.height)
            Self.render(island.host, rect: rect, to: dir.appendingPathComponent("island-\(index).png"))
        }
        // As the window server composites it (glass included), where macOS allows capturing
        // our own windows. Looked up at runtime: the call is hidden from newer SDKs.
        typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
            let create = unsafeBitCast(symbol, to: CreateImage.self)
            for (index, island) in islands.enumerated() {
                // kCGWindowListOptionIncludingWindow = 8, kCGWindowImageBoundsIgnoreFraming = 1
                if let image = create(.null, 8, UInt32(island.window.windowNumber), 1)?.takeRetainedValue() {
                    let rep = NSBitmapImageRep(cgImage: image)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent("composited-\(index).png"))
                }
                if let lock = island.lock, lock.window.alphaValue > 0,
                   let image = create(.null, 8, UInt32(lock.window.windowNumber), 1)?.takeRetainedValue() {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: dir.appendingPathComponent("lock-\(index).png"))
                }
            }
        }
        if let panel = Onboarding.shared.panel, let view = panel.contentView {
            Self.render(view, rect: view.bounds, to: dir.appendingPathComponent("onboarding.png"))
        }
        if let view = settingsWindow?.contentView, settingsWindow?.isVisible == true {
            Self.render(view, rect: view.bounds, to: dir.appendingPathComponent("settings.png"))
        }

        let sync = time.sync
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = time.timeZone
        let info: [String: Any] = [
            "islands": islands.map { island -> [String: Any] in
                [
                    "screen": island.screen.localizedName,
                    "physicalNotch": island.state.hasPhysicalNotch,
                    "mode": "\(island.state.mode)",
                    "page": island.state.page,
                    "size": "\(island.state.size(prefs: prefs, live: liveContext, isDropTarget: false))",
                    "editing": island.state.editing,
                    "log": island.state.eventLog,
                    "ignoresMouse": island.window.ignoresMouseEvents,
                    "hitRegion": "\(island.host.interactiveFrame)",
                    "lockShown": island.lock?.isShown ?? false,
                    "lockIgnoresMouse": island.lock?.window.ignoresMouseEvents ?? true,
                    "lockHitRegion": island.lock.map { "\($0.host.interactiveFrame)" } ?? "none",
                    "windowFrame": "\(island.window.frame)",
                ]
            },
            "design": ([prefs.design.resting] + prefs.design.pages).enumerated().map { index, canvas -> String in
                let items = canvas.placements.map { p in
                    "\(p.item.token)@(\(Int(p.x)),\(Int(p.y)))x\(String(format: "%.2f", p.scale))"
                }
                return (index == 0 ? "resting: " : "page \(index): ") + items.joined(separator: "  ")
            },
            "media": "\(media.now.app) · \(media.now.title) · playing=\(media.isPlaying)",
            "visualizer": AudioLevels.shared.isLive ? "live audio" : (AudioSpectrum.shared.isRunning ? "tap running, silent" : (AudioSpectrum.shared.unavailable ? "unavailable" : (AudioLevels.shared.bands.isEmpty ? "off (not on screen)" : "stand-in"))),
            "levels": AudioLevels.shared.bands.prefix(8).map { (($0 * 100).rounded()) / 100 },
            "accessibilityTrusted": MediaKeyTap.hasAccessibility,
            "license": [
                "enforced": LicensePolicy.enforced,
                "state": "\(LicenseStore.shared.state)",
                "allowed": Capability.allCases.filter { LicenseStore.shared.allows($0) }.map(\.rawValue),
                "lastActivation": lastLicenseResult,
                "shelfCount": shelf.items.count,
                "mediaHiddenReason": media.hiddenReason ?? "",
                "activities": activities.activities.map(\.id),
                "update": "\(UpdateService.shared.phase)",
                "pendingReports": ReportService.shared.pending.map(\.lastPathComponent),
                "islandKeys": "\(islandKeys.isActive) seen=\(islandKeys.seen) last: \(islandKeys.last)",
                "frontApp": NSWorkspace.shared.frontmostApplication?.localizedName ?? "",
                "health": FeatureHealth.items(nowPlayingLive: media.nowPlayingLive).map { "\($0.id)=\($0.status == .ok ? "ok" : "fallback")" },
                "tour": Onboarding.shared.step.map { "\($0)" } ?? "none",
                "clips": ClipboardStore.shared.clips.map { clip -> String in
                    switch clip.content {
                    case .text(let t): return "text:\(t.prefix(40))"
                    case .image: return "image"
                    case .files(let u): return "files:\(u.count)"
                    }
                },
                "quiet": islands.map { "\($0.state.quiet.map { "\($0)" } ?? "none") held=\($0.state.held.count) summoned=\($0.state.summoned)" },
                "voiceReply": "\(voice.phase)",
                "vitals": vitalsDiagnostics(),
            ] as [String: Any],
            "voice": "\(voice.phase)",
            "clickprobe": clickProbeResults,
            "keyboardLight": KeyboardBacklight.isAvailable ? KeyboardBacklight.level : -1,
            "insights": usage.insights.map(\.title),
            "suggestion": usage.suggestion?.name ?? "",
            "bundlePath": Bundle.main.bundlePath,
            "pages": prefs.layout.pages.map { $0.tiles.map(\.token) },
            "customWidgets": prefs.customWidgets.map { "\($0.name) [\($0.kind.rawValue), \($0.size.rawValue)]" },
            "timeZone": time.timeZone.identifier,
            "timeZoneAbbreviation": time.timeZone.abbreviation() ?? "",
            "macClock": formatter.string(from: Date()),
            "appleClock": formatter.string(from: time.now),
            "ntpServer": sync?.server ?? time.server,
            "ntpAddress": sync?.address ?? "",
            "offsetMs": (sync?.offset ?? .nan) * 1000,
            "roundTripMs": (sync?.roundTrip ?? .nan) * 1000,
            "syncedAt": sync.map { formatter.string(from: $0.at) } ?? "",
            "syncError": time.lastError ?? "",
        ]
        // JSON can't hold NaN or infinity; one bad number must not lose the whole file.
        func clean(_ v: Any) -> Any {
            if let d = v as? Double { return d.isFinite ? d : "\(d)" }
            if let a = v as? [Any] { return a.map(clean) }
            if let m = v as? [String: Any] { return m.mapValues(clean) }
            return v
        }
        let safe = clean(info)
        if let data = try? JSONSerialization.data(withJSONObject: safe, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        } else {
            try? "{\"error\": \"state not serialisable\"}".write(to: dir.appendingPathComponent("state.json"), atomically: true, encoding: .utf8)
        }
    }

    private static func render(_ view: NSView, rect: NSRect, to url: URL) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
    #endif

    // MARK: energy probe (`./build.sh --energy` only)

    // A few harmless commands for scripts/energy-check.sh, which measures an optimized build:
    // open a page, close, feed an agent event, pick the agent wing, report the state. No clicks
    // or keystrokes. Compiled only with ENERGY_PROBE, which the normal builds never set.
    #if ENERGY_PROBE
    private var probePack: String?

    private func installEnergyProbe() {
        UsageStore.ignoreUntil = .distantFuture   // the check isn't someone using Perch
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(handleEnergyProbe(_:)),
            name: .init("app.perch.energyprobe"), object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func handleEnergyProbe(_ note: Notification) {
        guard let command = note.object as? String else { return }
        let parts = command.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        switch parts.first {
        case "open":
            if parts.count > 1, let page = Int(parts[1]) { showPage(page) }
        case "close":
            withAnimation(.island) { islands.forEach { $0.state.mode = .collapsed } }
        case "wing":
            if parts.count > 1, let style = AgentWingStyle(rawValue: parts[1]) { prefs.agentsWing = style }
        case "addon":
            // addon:<id>:on|off, or addon:all:on|off
            guard parts.count > 2 else { return }
            let which = parts[1] == "all" ? AddOn.allCases : AddOn(rawValue: parts[1]).map { [$0] } ?? []
            which.forEach { prefs.setOn($0, parts[2] == "on") }
        case "pack":
            // pack:<id>: a new user's switches, then the pack replaces the island (no undo saved).
            guard parts.count > 1, let preset = Onboarding.Preset(rawValue: parts[1]) else { return }
            prefs.featuresOff = []
            WelcomePacks.apply(preset, pages: preset.pages, mode: .replace, saveUndo: false)
            probePack = preset.rawValue
        case "log":
            // log:off | log:on | log:burst:<n>: the activity log's switch and a run of fixed-word notes
            if parts.count > 1 {
                switch parts[1] {
                case "off": PerchLog.shared.enabled = false
                case "on": PerchLog.shared.enabled = true
                case "burst":
                    let n = parts.count > 2 ? min(max(Int(parts[2]) ?? 0, 0), 1000) : 0
                    for _ in 0..<n { PerchLog.shared.note("energy probe event") }
                default: break
                }
            }
        case "agent":
            // agent:<event>:<session>[:<Tool>|<what>]
            guard parts.count >= 3 else { return }
            var payload: [String: Any] = ["hook_event_name": parts[1], "session_id": parts[2], "cwd": "/tmp/energy-check"]
            if parts[1] == "Notification" {
                payload["notification_type"] = "agent_needs_input"
                payload["message"] = "Which branch should I use?"
            }
            if parts[1] == "PostToolUse" {
                let bits = (parts.count > 3 ? parts[3] : "Edit|/tmp/App.swift").split(separator: "|", maxSplits: 1).map(String.init)
                payload["tool_name"] = bits[0]
                payload["tool_input"] = [bits[0] == "Grep" ? "pattern" : "file_path": bits.count > 1 ? bits[1] : ""]
            }
            AgentCenter.shared.inject(tool: .claudeCode, payload: payload)
        case "notice":
            // notice:success | failed | needs-decision | clear: a result card with fixed words
            // (W-13, AC-13). `clear` puts away every pending decision, like a click on Open.
            guard parts.count > 1 else { return }
            if parts[1] == "clear" {
                let c = AgentCenter.shared
                c.ledger.sessions.filter { $0.notice?.pending == true }.forEach { c.putAwayNotice($0.id) }
                return
            }
            let payload: [String: Any] = ["status": parts[1], "title": "Energy check", "message": "Energy check result", "cwd": "/tmp/energy-check"]
            AgentCenter.shared.inject(tool: .script, payload: payload, host: ("com.apple.Terminal", 1))
        case "state":
            let c = AgentCenter.shared
            let state: [String: Any] = [
                "mode": "\(activeIsland?.state.mode ?? .collapsed)",
                "page": activeIsland?.state.page ?? -1,
                "pages": prefs.shownPages.count,
                "pageNames": prefs.shownPages.map { $0.placements.map { "\($0.item)" }.joined(separator: "+") },
                "working": c.working, "waiting": c.waiting,
                "playing": media.now.isPlaying,
                "wing": prefs.agentsWing.rawValue,
                "front": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
                "addons": AddOnCenter.shared.running.map(\.rawValue).sorted(),
                "testonly": QuitOnLastWindow.onlyBundlePrefix ?? "",
                "pack": probePack ?? "",
                "packPages": Onboarding.Preset(rawValue: probePack ?? "").map { max(1, $0.pages.count) } ?? 0,
                "logLines": PerchLog.shared.text().split(separator: "\n").count,
                "logBytes": PerchLog.shared.text().utf8.count,
                "logWrites": PerchLog.shared.writeCount,
            ].merging(WidgetTestHooks.state()) { mine, _ in mine }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("perch-energy")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: dir.appendingPathComponent("state.json"))
            }
        default: WidgetTestHooks.probe(parts)
        }
    }
    #endif

    // MARK: menu bar commands

    func toggleIsland() {
        guard let state = activeIsland?.state else { return }
        withAnimation(.island) {
            state.mode = state.mode == .expanded ? .collapsed : .expanded
        }
    }
}

/// One island: its window on one display, and that window's own open/closed state.
final class Island {
    let screen: NSScreen
    let state: IslandState
    let window: NotchWindow
    let host: HitTestHostingView<AnyView>

    init(screen: NSScreen, state: IslandState, window: NotchWindow, host: HitTestHostingView<AnyView>) {
        self.screen = screen
        self.state = state
        self.window = window
        self.host = host
    }

    /// The island's copy above the lock screen, where SkyLight allows it.
    var lock: LockIsland?

    /// Pending hover from resting near the island, and whether the pointer was near it last move.
    var nearWork: DispatchWorkItem?
    var inNearZone = false
    /// The Glance showing now was opened from near the island, so nearness keeps it open.
    var nearOpened = false
    /// The Glance showing now was opened by hover (from the notch or from near it), not by a click or key.
    var hoverOpened = false
    /// A strip collapse is already scheduled for this stretch in the menu bar.
    var stripArmed = false
    /// The collapsed island's horizontal span (window coordinates) when hover opened the Glance.
    var hoverSpan: ClosedRange<CGFloat>?
    func clearHoverOpen() { hoverOpened = false; stripArmed = false; hoverSpan = nil }

    /// The island's hit area grown by `margin` beside and below it, but never into the menu-bar strip beside the notch.
    func nearZone(_ margin: CGFloat) -> ClickThrough.HoverZone {
        ClickThrough.hoverZone(hit: host.interactiveFrame,
                               barHeight: state.notchSize.height, windowSize: window.frame.size, margin: margin)
    }

    /// Keeps clicks passing through everywhere except the island itself.
    func updateHitRegion(size: CGSize) {
        let bounds = window.frame.size
        let padding: CGFloat = 4
        host.interactiveFrame = CGRect(
            x: (bounds.width - size.width) / 2 - padding,
            y: bounds.height - size.height - padding,
            width: size.width + padding * 2,
            height: size.height + padding * 2
        )
    }
}

/// Holds a notification observer so its own callback can remove it.
final class TokenBox: @unchecked Sendable { var value: NSObjectProtocol? }
