import AppKit
import Combine
import ServiceManagement

/// Every user-facing toggle lives here. Backed by UserDefaults, observable by SwiftUI.
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let d = UserDefaults.standard

    // MARK: Live activities
    @Published var showNowPlaying: Bool { didSet { d.set(showNowPlaying, forKey: "showNowPlaying") } }
    @Published var showVisualizer: Bool { didSet { d.set(showVisualizer, forKey: "showVisualizer") } }
    /// Drive the visualizer from the real audio (asks once for audio-capture permission).
    @Published var liveVisualizer: Bool { didSet { d.set(liveVisualizer, forKey: "liveVisualizer") } }

    // MARK: Layout
    /// What the expanded island shows, page by page. Edited by drag and drop in Settings.
    @Published var layout: IslandLayout { didSet { save(layout, forKey: "layout") } }
    /// Everything placed on the island — resting and on each open page — with position and size.
    @Published var design: IslandDesign { didSet { save(design, forKey: "design") } }
    /// Reopen the island on the page it was last on (otherwise always page 1).
    @Published var openToLastPage: Bool { didSet { d.set(openToLastPage, forKey: "openToLastPage") } }
    /// Keep music parts in the mini island while a track is paused, not just while it plays.
    @Published var keepMusicWhenPaused: Bool { didSet { d.set(keepMusicWhenPaused, forKey: "keepMusicWhenPaused") } }
    /// Widgets built in Settings › Layout.
    @Published var customWidgets: [CustomWidget] {
        didSet {
            save(customWidgets, forKey: "customWidgets")
            let pruned = layout.pruned(customs: customWidgets)
            if pruned != layout { layout = pruned }
            let prunedDesign = design.pruned(customs: customWidgets)
            if prunedDesign != design { design = prunedDesign }
        }
    }

    /// Which media shows on the island.
    @Published var nowPlayingSources: NowPlayingSources { didSet { d.set(nowPlayingSources.rawValue, forKey: "nowPlayingSources") } }
    /// Keep the island quiet while the playing app fills the screen (a film, a full-screen video).
    @Published var hideNowPlayingInFullScreen: Bool { didSet { d.set(hideNowPlayingInFullScreen, forKey: "hideNowPlayingInFullScreen") } }

    // MARK: HUDs
    @Published var replaceVolumeHUD: Bool { didSet { d.set(replaceVolumeHUD, forKey: "replaceVolumeHUD") } }
    @Published var replaceBrightnessHUD: Bool { didSet { d.set(replaceBrightnessHUD, forKey: "replaceBrightnessHUD") } }

    // MARK: Alerts
    @Published var batteryAlerts: Bool { didSet { d.set(batteryAlerts, forKey: "batteryAlerts") } }
    @Published var bluetoothAlerts: Bool { didSet { d.set(bluetoothAlerts, forKey: "bluetoothAlerts") } }
    @Published var focusAlerts: Bool { didSet { d.set(focusAlerts, forKey: "focusAlerts") } }
    @Published var idlePresence: Bool { didSet { d.set(idlePresence, forKey: "idlePresence") } }

    // MARK: Look & feel
    /// Draw a virtual island on Macs (or displays) without a physical notch.
    @Published var virtualIslandOnAllScreens: Bool { didSet { d.set(virtualIslandOnAllScreens, forKey: "virtualIslandOnAllScreens") } }
    @Published var expandOnHover: Bool { didSet { d.set(expandOnHover, forKey: "expandOnHover") } }
    @Published var cornerRadius: Double { didSet { d.set(cornerRadius, forKey: "cornerRadius") } }
    @Published var hapticFeedback: Bool { didSet { d.set(hapticFeedback, forKey: "hapticFeedback") } }

    // MARK: Appearance
    @Published var background: IslandBackground { didSet { d.set(background.rawValue, forKey: "background") } }
    @Published var theme: IslandTheme { didSet { d.set(theme.rawValue, forKey: "theme") } }
    /// Colour for the Tinted background and the tint laid over Glass.
    @Published var tintHex: String { didSet { d.set(tintHex, forKey: "tintHex") } }
    /// How strongly the tint shows through Glass, 0…1.
    @Published var glassTint: Double { didSet { d.set(glassTint, forKey: "glassTint") } }
    @Published var showBorder: Bool { didSet { d.set(showBorder, forKey: "showBorder") } }
    @Published var showShadow: Bool { didSet { d.set(showShadow, forKey: "showShadow") } }
    @Published var motion: MotionStyle { didSet { d.set(motion.rawValue, forKey: "motion") } }
    @Published var reduceMotion: Bool { didSet { d.set(reduceMotion, forKey: "reduceMotion") } }
    /// Motion is reduced, here or in System Settings › Accessibility: every animation choice
    /// (hover style, Animation, page effect, skin animations) plays as a short fade instead.
    var motionReduced: Bool { reduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The island skin ("" = none). Colours whichever material and appearance are chosen.
    @Published var skinID: String { didSet { d.set(skinID, forKey: "skinID") } }
    /// The skin's moments: an owl with the post, a web-line, a searchlight. Off with Reduce Motion.
    @Published var skinMoments: Bool { didSet { d.set(skinMoments, forKey: "skinMoments") } }

    // MARK: Gestures
    /// 0 = needs a long, deliberate swipe to change page; 1 = the lightest flick does it.
    @Published var swipeSensitivity: Double { didSet { d.set(swipeSensitivity, forKey: "swipeSensitivity") } }
    @Published var scrollToOpen: Bool { didSet { d.set(scrollToOpen, forKey: "scrollToOpen") } }
    @Published var swipeToChangePage: Bool { didSet { d.set(swipeToChangePage, forKey: "swipeToChangePage") } }
    /// Seconds the pointer rests on the island before it swells.
    @Published var hoverDelay: Double { didSet { d.set(hoverDelay, forKey: "hoverDelay") } }
    /// How near the pointer must come to count as a hover (see HoverReach).
    /// Keep the island on the notch while the Mac is locked (lock-safe content only).
    @Published var showOnLockScreen: Bool { didSet { d.set(showOnLockScreen, forKey: "showOnLockScreen") } }
    /// One long two-finger swipe across the open island keeps turning pages, a tick each.
    /// Swipe right for the next page (the default since 7 Oct); off: swipe left, as before.
    @Published var swipeRightForNext: Bool { didSet { d.set(swipeRightForNext, forKey: "swipeRightForNext") } }
    @Published var continuousSwipe: Bool { didSet { d.set(continuousSwipe, forKey: "continuousSwipe") } }
    /// How pages give way to one another on the open island.
    @Published var pageEffect: PageEffect { didSet { d.set(pageEffect.rawValue, forKey: "pageEffect") } }
    @Published var hoverReach: HoverReach { didSet { d.set(hoverReach.rawValue, forKey: "hoverReach") } }

    /// How the Glance arrives and leaves.
    @Published var hoverStyle: HoverStyle { didSet { d.set(hoverStyle.rawValue, forKey: "hoverStyle") } }
    /// Multiplies the hover animation's duration: 0.5 is twice as quick, 2 is twice as slow.
    @Published var hoverSpeed: Double { didSet { d.set(hoverSpeed, forKey: "hoverSpeed") } }
    /// Seconds the Glance stays after the pointer leaves.
    @Published var hoverGrace: Double { didSet { d.set(hoverGrace, forKey: "hoverGrace") } }
    /// Width of the Glance strip, in points.
    @Published var glanceWidth: Double { didSet { d.set(glanceWidth, forKey: "glanceWidth") } }

    /// Gesture → action, keyed by `GestureKind.rawValue`. Missing entries use the default.
    @Published var gestureMap: [String: String] { didSet { d.set(gestureMap, forKey: "gestureMap") } }
    /// Two-finger scroll over the island with ⌥ held adjusts this, continuously.
    @Published var optionScrollTarget: AdjustTarget { didSet { d.set(optionScrollTarget.rawValue, forKey: "optionScrollTarget") } }

    func action(for gesture: GestureKind) -> PerchAction {
        if let custom = gestureMap[gesture.rawValue].flatMap(PerchAction.init(rawValue:)) { return custom }
        // Settings › Gestures › Next page: which way a two-finger swipe goes forward.
        if !swipeRightForNext {
            if gesture == .swipeLeft { return .nextPage }
            if gesture == .swipeRight { return .previousPage }
        }
        return gesture.defaultAction
    }

    // MARK: Lock & unlock
    // `idlePresence` (above) is whether the Unlock moment plays.
    @Published var lockMoment: Bool { didSet { d.set(lockMoment, forKey: "lockMoment") } }
    @Published var unlockStyle: HoverStyle { didSet { d.set(unlockStyle.rawValue, forKey: "unlockStyle") } }
    @Published var lockStyle: HoverStyle { didSet { d.set(lockStyle.rawValue, forKey: "lockStyle") } }
    @Published var unlockDuration: Double { didSet { d.set(unlockDuration, forKey: "unlockDuration") } }
    @Published var lockDuration: Double { didSet { d.set(lockDuration, forKey: "lockDuration") } }
    /// Duration multiplier for both moments' animations.
    @Published var momentSpeed: Double { didSet { d.set(momentSpeed, forKey: "momentSpeed") } }

    // MARK: Live Activities
    /// Which kinds may appear (LiveActivity.Kind raw values).
    @Published var liveActivityKinds: [String] { didSet { d.set(liveActivityKinds, forKey: "liveActivityKinds") } }
    /// While something's running, it takes the resting island (like the Dynamic Island).
    @Published var liveActivitiesTakeOver: Bool { didSet { d.set(liveActivitiesTakeOver, forKey: "liveActivitiesTakeOver") } }
    @Published var pomodoroFocusMinutes: Double { didSet { d.set(pomodoroFocusMinutes, forKey: "pomodoroFocusMinutes") } }
    @Published var pomodoroBreakMinutes: Double { didSet { d.set(pomodoroBreakMinutes, forKey: "pomodoroBreakMinutes") } }
    @Published var activitySounds: Bool { didSet { d.set(activitySounds, forKey: "activitySounds") } }
    /// A charging animation when the power cable goes in.
    @Published var chargingAnimation: Bool { didSet { d.set(chargingAnimation, forKey: "chargingAnimation") } }
    /// AirPods and other devices connecting get an animation with their batteries.
    @Published var deviceAnimation: Bool { didSet { d.set(deviceAnimation, forKey: "deviceAnimation") } }

    // MARK: Shelf
    /// Catch a file being dragged anywhere near the notch, whatever the island is showing.
    @Published var dropAnywhere: Bool { didSet { d.set(dropAnywhere, forKey: "dropAnywhere") } }
    /// How close (points) a dragged file has to come to the island before it opens to catch it.
    @Published var dragCatchDistance: Double { didSet { d.set(dragCatchDistance, forKey: "dragCatchDistance") } }
    /// Quiet modes (P1-17, P1-18): the island steps aside, and alerts wait.
    @Published var quietInFullScreen: Bool { didSet { d.set(quietInFullScreen, forKey: "quietInFullScreen") } }
    @Published var quietWhileSharing: Bool { didSet { d.set(quietWhileSharing, forKey: "quietWhileSharing") } }
    /// Apps that keep the island even when they're full screen (bundle identifiers).
    @Published var quietExceptions: [String] { didSet { d.set(quietExceptions, forKey: "quietExceptions") } }
    /// After a drop, open the island on the Shelf page so you can see what landed.
    @Published var openShelfAfterDrop: Bool { didSet { d.set(openShelfAfterDrop, forKey: "openShelfAfterDrop") } }
    @Published var shelfLimit: Int { didSet { d.set(shelfLimit, forKey: "shelfLimit") } }
    /// Items dragged out of the Shelf and dropped somewhere leave it.
    @Published var shelfRemoveAfterDrop: Bool { didSet { d.set(shelfRemoveAfterDrop, forKey: "shelfRemoveAfterDrop") } }
    /// The Shelf's clipboard: the last few copies, never passwords, kept in memory only.
    @Published var clipboardHistory: Bool { didSet { d.set(clipboardHistory, forKey: "clipboardHistory") } }
    @Published var clipboardLimit: Int { didSet { d.set(clipboardLimit, forKey: "clipboardLimit") } }

    // MARK: Vitals (Settings › Vitals)
    /// The Vitals page: which apps are eating memory, battery or CPU, and for how long.
    @Published var vitalsPage: Bool { didSet { d.set(vitalsPage, forKey: "vitalsPage"); applyVitalsPage() } }
    /// The view the page opens on. Automatic: Energy on battery, Memory on power.
    @Published var vitalsOpensOn: VitalsOpensOn { didSet { d.set(vitalsOpensOn.rawValue, forKey: "vitalsOpensOn") } }
    /// On battery: alert when one app costs more than this many minutes of battery an hour.
    @Published var vitalsBatteryCostLimit: Double { didSet { d.set(vitalsBatteryCostLimit, forKey: "vitalsBatteryCostLimit") } }
    /// On power: alert when one app uses more than this (GB). 0: automatic (share of memory, only under pressure).
    @Published var vitalsMemoryLimitGB: Double { didSet { d.set(vitalsMemoryLimitGB, forKey: "vitalsMemoryLimitGB") } }
    @Published var vitalsWarnSleepBlockers: Bool { didSet { d.set(vitalsWarnSleepBlockers, forKey: "vitalsWarnSleepBlockers") } }
    /// Suggest Low Power Mode when the battery falls below this (%). 0: never.
    @Published var vitalsLowPowerBelow: Int { didSet { d.set(vitalsLowPowerBelow, forKey: "vitalsLowPowerBelow") } }
    @Published var vitalsSamplingBattery: VitalsSampling { didSet { d.set(vitalsSamplingBattery.rawValue, forKey: "vitalsSamplingBattery") } }
    @Published var vitalsSamplingPower: VitalsSampling { didSet { d.set(vitalsSamplingPower.rawValue, forKey: "vitalsSamplingPower") } }
    /// Detector → sensitivity. Missing entries use each detector's own default.
    @Published var vitalsSensitivity: [String: String] { didSet { d.set(vitalsSensitivity, forKey: "vitalsSensitivity") } }
    @Published var vitalsMomentUnplug: Bool { didSet { d.set(vitalsMomentUnplug, forKey: "vitalsMomentUnplug") } }
    @Published var vitalsMomentCharger: Bool { didSet { d.set(vitalsMomentCharger, forKey: "vitalsMomentCharger") } }
    @Published var vitalsMomentLowBattery: Bool { didSet { d.set(vitalsMomentLowBattery, forKey: "vitalsMomentLowBattery") } }
    @Published var vitalsMomentMorning: Bool { didSet { d.set(vitalsMomentMorning, forKey: "vitalsMomentMorning") } }
    /// Warn before macOS runs out of application memory.
    @Published var vitalsWarnMemory: Bool { didSet { d.set(vitalsWarnMemory, forKey: "vitalsWarnMemory") } }
    /// Say when the Mac is hot, and which app is heating it.
    @Published var vitalsWarnHeat: Bool { didSet { d.set(vitalsWarnHeat, forKey: "vitalsWarnHeat") } }
    /// The same alert waits at least this many hours before it's said again.
    @Published var vitalsRepeatHours: Double { didSet { d.set(vitalsRepeatHours, forKey: "vitalsRepeatHours") } }
    /// Bundle ID (or app name) → VitalsAppRule.
    @Published var vitalsAppRules: [String: String] { didSet { d.set(vitalsAppRules, forKey: "vitalsAppRules") } }
    /// The user's choice of Screen Time type per app (bundle id to AppType raw value). Local only.
    @Published var appTypeOverrides: [String: String] { didSet { d.set(appTypeOverrides, forKey: "appTypeOverrides") } }
    /// nil goes back to the automatic type.
    func setAppType(_ type: AppType?, for id: String) { appTypeOverrides = AppTypes.applying(type, for: id, to: appTypeOverrides) }
    func resetAppTypes() { appTypeOverrides = [:] }
    @Published var vitalsHistoryDays: Int { didSet { d.set(vitalsHistoryDays, forKey: "vitalsHistoryDays") } }
    @Published var vitalsRestartFirst: Bool { didSet { d.set(vitalsRestartFirst, forKey: "vitalsRestartFirst") } }
    @Published var vitalsAllowForceQuit: Bool { didSet { d.set(vitalsAllowForceQuit, forKey: "vitalsAllowForceQuit") } }

    func vitalsSensitivity(_ detector: VitalsDetector) -> VitalsSensitivity {
        vitalsSensitivity[detector.rawValue].flatMap(VitalsSensitivity.init(rawValue:)) ?? detector.defaultSensitivity
    }

    /// The settings as the engine reads them.
    var vitalsRules: VitalsRules {
        var r = VitalsRules()
        for d in VitalsDetector.allCases { r.sensitivity[d] = vitalsSensitivity(d) }
        r.batteryCostLimit = vitalsBatteryCostLimit
        r.memoryLimit = vitalsMemoryLimitGB > 0 ? vitalsMemoryLimitGB * 1_000_000_000 : nil
        r.warnSleepBlockers = vitalsWarnSleepBlockers
        r.appRules = vitalsAppRules.compactMapValues(VitalsAppRule.init(rawValue:))
        r.repeatWait = vitalsRepeatHours * 3600
        return r
    }

    /// Every Vitals choice back to the recommended setup (the page itself stays as it is).
    func restoreVitalsDefaults() {
        vitalsOpensOn = .lastUsed
        vitalsBatteryCostLimit = 15
        vitalsMemoryLimitGB = 0
        vitalsWarnSleepBlockers = true
        vitalsLowPowerBelow = 20
        vitalsSamplingBattery = .lighter
        vitalsSamplingPower = .balanced
        vitalsSensitivity = [:]
        vitalsMomentUnplug = true
        vitalsMomentCharger = true
        vitalsMomentLowBattery = true
        vitalsMomentMorning = true
        vitalsWarnMemory = true
        vitalsWarnHeat = true
        vitalsRepeatHours = 1
        vitalsHistoryDays = 7
        vitalsRestartFirst = true
        vitalsAllowForceQuit = true
    }

    // MARK: Restore Recommended (Motion, Pointer & Gestures)
    // The same values `init` falls back to when nothing is saved; Settings' tests keep them in step.

    /// How many Motion settings differ from their recommended value.
    var motionChanges: Int {
        [reduceMotion != false, motion != .smooth, skinMoments != true, hoverStyle != .swell, hoverSpeed != 1,
         idlePresence != true, unlockStyle != .cascade, unlockDuration != 2.5,
         lockMoment != true, lockStyle != .swell, lockDuration != 1.1, momentSpeed != 1, pageEffect != .slide]
            .filter { $0 }.count
    }

    func restoreMotionDefaults() {
        reduceMotion = false; motion = .smooth; skinMoments = true
        hoverStyle = .swell; hoverSpeed = 1
        idlePresence = true; unlockStyle = .cascade; unlockDuration = 2.5
        lockMoment = true; lockStyle = .swell; lockDuration = 1.1
        momentSpeed = 1; pageEffect = .slide
    }

    /// How many Pointer & Gestures settings differ from their recommended value (each changed gesture counts).
    var pointerChanges: Int {
        [expandOnHover != true, hoverReach != .near, hoverDelay != 0.08, hoverGrace != 0.3,
         swipeToChangePage != true, swipeRightForNext != true, continuousSwipe != false,
         swipeSensitivity != 0.5, scrollToOpen != true, optionScrollTarget != .volume]
            .filter { $0 }.count + gestureMap.count
    }

    func restorePointerDefaults() {
        expandOnHover = true; hoverReach = .near; hoverDelay = 0.08; hoverGrace = 0.3
        gestureMap = [:]
        swipeToChangePage = true; swipeRightForNext = true; continuousSwipe = false
        swipeSensitivity = 0.5; scrollToOpen = true; optionScrollTarget = .volume
    }

    /// Adds the Vitals page (at the end) or takes it away, to match the switch.
    private func applyVitalsPage() {
        let has = design.pageIndex(containing: .tile(.vitals)) != nil
        if vitalsPage && !has {
            design.addPage(CanvasGeometry.vitalsPage())
        } else if !vitalsPage && has {
            design.pages.removeAll { $0.contains(.tile(.vitals)) }
        }
    }
    /// Seconds the island stays open after the pointer leaves, for the things listed in `lingerItems`.
    @Published var lingerTime: Double { didSet { d.set(lingerTime, forKey: "lingerTime") } }
    /// Pages holding any of these (item tokens, or "controls" for the Controls panel)
    /// stay open for `lingerTime` instead of folding away at once.
    @Published var lingerItems: [String] { didSet { d.set(lingerItems, forKey: "lingerItems") } }
    /// Features switched off (Settings › Features), by `Feature` raw value. Empty: all on.
    @Published var featuresOff: [String] { didSet { d.set(featuresOff, forKey: "featuresOff") } }
    /// Features allowed to open the notch by themselves to alert you.
    @Published var featuresImportant: [String] { didSet { d.set(featuresImportant, forKey: "featuresImportant") } }
    /// Add-ons switched on (Settings › Add-ons), by `AddOn` raw value. Empty: all off.
    /// The saved add-on list; anything that is not an array of strings reads as empty.
    static func readAddonsOn(_ d: UserDefaults) -> [String] { d.stringArray(forKey: "addonsOn") ?? [] }
    @Published var addonsOn: [String] { didSet { d.set(addonsOn, forKey: "addonsOn") } }

    // MARK: AI Agents
    /// Allow and Deny an agent's request from the notch, instead of only in its own window.
    @Published var agentsApproveFromNotch: Bool { didSet { d.set(agentsApproveFromNotch, forKey: "agentsApproveFromNotch") } }
    /// Say when an agent finishes, with what it did.
    @Published var agentsShowDone: Bool { didSet { d.set(agentsShowDone, forKey: "agentsShowDone") } }
    /// Result notices (done, failed, needs your decision) sent with `perch-hook notify --result`.
    @Published var agentsResultNotices: Bool { didSet { d.set(agentsResultNotices, forKey: "agentsResultNotices") } }
    /// What the island's right side shows while agents work on their own.
    @Published var agentsWing: AgentWingStyle { didSet { d.set(agentsWing.rawValue, forKey: "agentsWing") } }
    /// Watch the Claude and ChatGPT apps for a reply finishing.
    @Published var agentsWatchChatApps: Bool { didSet { d.set(agentsWatchChatApps, forKey: "agentsWatchChatApps") } }

    // MARK: Voice & Claude
    @Published var voiceHotkey: Bool { didSet { d.set(voiceHotkey, forKey: "voiceHotkey") } }
    /// ⌃⌥C opens and closes Controls from anywhere.
    @Published var controlsHotkey: Bool { didSet { d.set(controlsHotkey, forKey: "controlsHotkey") } }
    /// The one-time "pull down on the right for Controls" hint has been shown.
    @Published var controlsTipShown: Bool { didSet { d.set(controlsTipShown, forKey: "controlsTipShown") } }
    @Published var spokenReplies: Bool { didSet { d.set(spokenReplies, forKey: "spokenReplies") } }
    @Published var claudeEnabled: Bool { didSet { d.set(claudeEnabled, forKey: "claudeEnabled") } }
    @Published var claudeModel: String { didSet { d.set(claudeModel, forKey: "claudeModel") } }
    @Published var claudeEffort: String { didSet { d.set(claudeEffort, forKey: "claudeEffort") } }
    /// Lets Claude run AppleScript / shell commands — each one still needs a click to allow.
    @Published var claudeAllowScripts: Bool { didSet { d.set(claudeAllowScripts, forKey: "claudeAllowScripts") } }

    // MARK: Insights
    @Published var learnFromUsage: Bool { didSet { d.set(learnFromUsage, forKey: "learnFromUsage") } }
    @Published var autoEveningBrightness: Bool { didSet { d.set(autoEveningBrightness, forKey: "autoEveningBrightness") } }
    @Published var autoAppVolume: Bool { didSet { d.set(autoAppVolume, forKey: "autoAppVolume") } }
    /// Daily screen-time goal for the Mac Rings, in hours.
    @Published var screenTimeGoal: Double { didSet { d.set(screenTimeGoal, forKey: "screenTimeGoal") } }

    // MARK: Clock
    @Published var showSeconds: Bool { didSet { d.set(showSeconds, forKey: "showSeconds") } }
    @Published var analogClock: Bool {
        didSet {
            d.set(analogClock, forKey: "analogClock")
            // Kept in step with the face picker (older settings, voice and Claude use this).
            if analogClock, clockFace != .analog { clockFace = .analog }
            if !analogClock, clockFace == .analog { clockFace = .digital }
        }
    }
    /// The Clock widget's face — StandBy-style choices.
    @Published var clockFace: ClockFace {
        didSet {
            d.set(clockFace.rawValue, forKey: "clockFace")
            let isAnalog = clockFace == .analog
            if analogClock != isAnalog { analogClock = isAnalog }
        }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            d.set(launchAtLogin, forKey: "launchAtLogin")
            applyLaunchAtLogin()
        }
    }

    private init() {
        showNowPlaying = d.object(forKey: "showNowPlaying") == nil ? true : d.bool(forKey: "showNowPlaying")
        showVisualizer = d.object(forKey: "showVisualizer") == nil ? true : d.bool(forKey: "showVisualizer")
        liveVisualizer = d.bool(forKey: "liveVisualizer")   // opt-in: asks for audio permission
        let customs = Self.load([CustomWidget].self, from: d, key: "customWidgets") ?? []
        customWidgets = customs
        let oldLayout = (Self.load(IslandLayout.self, from: d, key: "layout") ?? IslandLayout.migrated(
            showMedia: d.object(forKey: "showNowPlaying") == nil ? true : d.bool(forKey: "showNowPlaying"),
            showCalendar: d.object(forKey: "showCalendar") == nil ? true : d.bool(forKey: "showCalendar"),
            showShelf: d.object(forKey: "showShelf") == nil ? true : d.bool(forKey: "showShelf"),
            duo: d.bool(forKey: "duoView")
        )).pruned(customs: customs)
        layout = oldLayout
        let fresh = d.object(forKey: "layout") == nil && d.object(forKey: "compactLayout") == nil
            && d.object(forKey: "showNowPlaying") == nil
        var startDesign = CanvasGeometry.design(
            compact: Self.load(CompactLayout.self, from: d, key: "compactLayout") ?? .standard,
            layout: oldLayout,
            customs: customs)
        // A fresh install starts on the Standard pack: Perch as its makers use it.
        if fresh { startDesign = Onboarding.Preset.standard.design(customs: customs) }
        design = (Self.load(IslandDesign.self, from: d, key: "design") ?? startDesign).pruned(customs: customs)
        nowPlayingSources = NowPlayingSources(rawValue: d.string(forKey: "nowPlayingSources") ?? "") ?? .music
        hideNowPlayingInFullScreen = d.object(forKey: "hideNowPlayingInFullScreen") == nil ? true : d.bool(forKey: "hideNowPlayingInFullScreen")
        openToLastPage = d.object(forKey: "openToLastPage") == nil ? true : d.bool(forKey: "openToLastPage")
        keepMusicWhenPaused = d.object(forKey: "keepMusicWhenPaused") == nil ? true : d.bool(forKey: "keepMusicWhenPaused")
        replaceVolumeHUD = d.object(forKey: "replaceVolumeHUD") == nil ? true : d.bool(forKey: "replaceVolumeHUD")
        replaceBrightnessHUD = d.object(forKey: "replaceBrightnessHUD") == nil ? true : d.bool(forKey: "replaceBrightnessHUD")
        batteryAlerts = d.object(forKey: "batteryAlerts") == nil ? true : d.bool(forKey: "batteryAlerts")
        bluetoothAlerts = d.object(forKey: "bluetoothAlerts") == nil ? true : d.bool(forKey: "bluetoothAlerts")
        focusAlerts = d.object(forKey: "focusAlerts") == nil ? true : d.bool(forKey: "focusAlerts")
        idlePresence = d.object(forKey: "idlePresence") == nil ? true : d.bool(forKey: "idlePresence")
        virtualIslandOnAllScreens = d.object(forKey: "virtualIslandOnAllScreens") == nil ? true : d.bool(forKey: "virtualIslandOnAllScreens")
        expandOnHover = d.object(forKey: "expandOnHover") == nil ? true : d.bool(forKey: "expandOnHover")
        cornerRadius = d.object(forKey: "cornerRadius") == nil ? 14 : d.double(forKey: "cornerRadius")
        hapticFeedback = d.object(forKey: "hapticFeedback") == nil ? true : d.bool(forKey: "hapticFeedback")
        background = IslandBackground(rawValue: d.string(forKey: "background") ?? "") ?? .solid
        theme = IslandTheme(rawValue: d.string(forKey: "theme") ?? "") ?? .dark
        tintHex = d.string(forKey: "tintHex") ?? "#1C1C1E"
        glassTint = d.object(forKey: "glassTint") == nil ? 0.25 : d.double(forKey: "glassTint")
        showBorder = d.object(forKey: "showBorder") == nil ? true : d.bool(forKey: "showBorder")
        showShadow = d.object(forKey: "showShadow") == nil ? true : d.bool(forKey: "showShadow")
        motion = MotionStyle(rawValue: d.string(forKey: "motion") ?? "") ?? .smooth
        reduceMotion = d.bool(forKey: "reduceMotion")
        swipeSensitivity = d.object(forKey: "swipeSensitivity") == nil ? 0.5 : d.double(forKey: "swipeSensitivity")
        scrollToOpen = d.object(forKey: "scrollToOpen") == nil ? true : d.bool(forKey: "scrollToOpen")
        swipeToChangePage = d.object(forKey: "swipeToChangePage") == nil ? true : d.bool(forKey: "swipeToChangePage")
        hoverDelay = d.object(forKey: "hoverDelay") == nil ? 0.08 : d.double(forKey: "hoverDelay")
        hoverReach = HoverReach(rawValue: d.string(forKey: "hoverReach") ?? "") ?? .near
        pageEffect = PageEffect(rawValue: d.string(forKey: "pageEffect") ?? "") ?? .slide
        showOnLockScreen = d.object(forKey: "showOnLockScreen") == nil ? true : d.bool(forKey: "showOnLockScreen")
        swipeRightForNext = d.object(forKey: "swipeRightForNext") == nil ? true : d.bool(forKey: "swipeRightForNext")
        continuousSwipe = d.bool(forKey: "continuousSwipe")   // off: one page per swipe, as it always was
        hoverStyle = HoverStyle(rawValue: d.string(forKey: "hoverStyle") ?? "") ?? .swell
        hoverSpeed = d.object(forKey: "hoverSpeed") == nil ? 1 : d.double(forKey: "hoverSpeed")
        hoverGrace = d.object(forKey: "hoverGrace") == nil ? 0.3 : d.double(forKey: "hoverGrace")
        glanceWidth = d.object(forKey: "glanceWidth") == nil ? 260 : d.double(forKey: "glanceWidth")
        gestureMap = d.dictionary(forKey: "gestureMap") as? [String: String] ?? [:]
        optionScrollTarget = AdjustTarget(rawValue: d.string(forKey: "optionScrollTarget") ?? "") ?? .volume
        lockMoment = d.object(forKey: "lockMoment") == nil ? true : d.bool(forKey: "lockMoment")
        unlockStyle = HoverStyle(rawValue: d.string(forKey: "unlockStyle") ?? "") ?? .cascade
        lockStyle = HoverStyle(rawValue: d.string(forKey: "lockStyle") ?? "") ?? .swell
        unlockDuration = d.object(forKey: "unlockDuration") == nil ? 2.5 : d.double(forKey: "unlockDuration")
        lockDuration = d.object(forKey: "lockDuration") == nil ? 1.1 : d.double(forKey: "lockDuration")
        momentSpeed = d.object(forKey: "momentSpeed") == nil ? 1 : d.double(forKey: "momentSpeed")
        liveActivityKinds = d.stringArray(forKey: "liveActivityKinds") ?? LiveActivity.Kind.allCases.map(\.rawValue)
        liveActivitiesTakeOver = d.object(forKey: "liveActivitiesTakeOver") == nil ? true : d.bool(forKey: "liveActivitiesTakeOver")
        pomodoroFocusMinutes = d.object(forKey: "pomodoroFocusMinutes") == nil ? 25 : d.double(forKey: "pomodoroFocusMinutes")
        pomodoroBreakMinutes = d.object(forKey: "pomodoroBreakMinutes") == nil ? 5 : d.double(forKey: "pomodoroBreakMinutes")
        activitySounds = d.object(forKey: "activitySounds") == nil ? true : d.bool(forKey: "activitySounds")
        chargingAnimation = d.object(forKey: "chargingAnimation") == nil ? true : d.bool(forKey: "chargingAnimation")
        deviceAnimation = d.object(forKey: "deviceAnimation") == nil ? true : d.bool(forKey: "deviceAnimation")
        dropAnywhere = d.object(forKey: "dropAnywhere") == nil ? true : d.bool(forKey: "dropAnywhere")
        dragCatchDistance = d.object(forKey: "dragCatchDistance") == nil ? 120 : d.double(forKey: "dragCatchDistance")
        // Perch became the default skin in 0.9 beta 4. Before that, "" (None) was everyone's
        // default rather than a choice, so it moves to Perch once; choosing None later sticks.
        if !d.bool(forKey: "skinDefaultIsPerch") {
            if d.string(forKey: "skinID") == "" { d.removeObject(forKey: "skinID") }
            d.set(true, forKey: "skinDefaultIsPerch")
        }
        skinID = d.string(forKey: "skinID") ?? Skin.defaultID
        skinMoments = d.object(forKey: "skinMoments") == nil ? true : d.bool(forKey: "skinMoments")
        quietInFullScreen = d.object(forKey: "quietInFullScreen") == nil ? true : d.bool(forKey: "quietInFullScreen")
        quietWhileSharing = d.object(forKey: "quietWhileSharing") == nil ? true : d.bool(forKey: "quietWhileSharing")
        quietExceptions = d.stringArray(forKey: "quietExceptions") ?? []
        openShelfAfterDrop = d.object(forKey: "openShelfAfterDrop") == nil ? true : d.bool(forKey: "openShelfAfterDrop")
        shelfLimit = d.object(forKey: "shelfLimit") == nil ? 12 : d.integer(forKey: "shelfLimit")
        shelfRemoveAfterDrop = d.bool(forKey: "shelfRemoveAfterDrop")
        clipboardHistory = d.object(forKey: "clipboardHistory") == nil ? true : d.bool(forKey: "clipboardHistory")
        clipboardLimit = d.object(forKey: "clipboardLimit") == nil ? 4 : d.integer(forKey: "clipboardLimit")
        vitalsPage = d.object(forKey: "vitalsPage") == nil ? true : d.bool(forKey: "vitalsPage")
        // Last used arrived after Automatic, which was the default: those still on it move
        // to Last used, once, so the tab you pick stays picked.
        if !d.bool(forKey: "vitalsLastUsed1") {
            if d.string(forKey: "vitalsOpensOn") == VitalsOpensOn.automatic.rawValue { d.removeObject(forKey: "vitalsOpensOn") }
            d.set(true, forKey: "vitalsLastUsed1")
        }
        vitalsOpensOn = VitalsOpensOn(rawValue: d.string(forKey: "vitalsOpensOn") ?? "") ?? .lastUsed
        vitalsBatteryCostLimit = d.object(forKey: "vitalsBatteryCostLimit") == nil ? 15 : d.double(forKey: "vitalsBatteryCostLimit")
        vitalsMemoryLimitGB = d.double(forKey: "vitalsMemoryLimitGB")
        vitalsWarnSleepBlockers = d.object(forKey: "vitalsWarnSleepBlockers") == nil ? true : d.bool(forKey: "vitalsWarnSleepBlockers")
        vitalsLowPowerBelow = d.object(forKey: "vitalsLowPowerBelow") == nil ? 20 : d.integer(forKey: "vitalsLowPowerBelow")
        vitalsSamplingBattery = VitalsSampling(rawValue: d.string(forKey: "vitalsSamplingBattery") ?? "") ?? .lighter
        vitalsSamplingPower = VitalsSampling(rawValue: d.string(forKey: "vitalsSamplingPower") ?? "") ?? .balanced
        vitalsSensitivity = d.dictionary(forKey: "vitalsSensitivity") as? [String: String] ?? [:]
        vitalsMomentUnplug = d.object(forKey: "vitalsMomentUnplug") == nil ? true : d.bool(forKey: "vitalsMomentUnplug")
        vitalsMomentCharger = d.object(forKey: "vitalsMomentCharger") == nil ? true : d.bool(forKey: "vitalsMomentCharger")
        vitalsMomentLowBattery = d.object(forKey: "vitalsMomentLowBattery") == nil ? true : d.bool(forKey: "vitalsMomentLowBattery")
        // On by default since it says why the Mac woke, not just what was lost.
        vitalsMomentMorning = d.object(forKey: "vitalsMomentMorning") == nil ? true : d.bool(forKey: "vitalsMomentMorning")
        vitalsWarnMemory = d.object(forKey: "vitalsWarnMemory") == nil ? true : d.bool(forKey: "vitalsWarnMemory")
        vitalsWarnHeat = d.object(forKey: "vitalsWarnHeat") == nil ? true : d.bool(forKey: "vitalsWarnHeat")
        vitalsRepeatHours = d.object(forKey: "vitalsRepeatHours") == nil ? 1 : d.double(forKey: "vitalsRepeatHours")
        vitalsAppRules = d.dictionary(forKey: "vitalsAppRules") as? [String: String] ?? [:]
        appTypeOverrides = d.dictionary(forKey: "appTypeOverrides") as? [String: String] ?? [:]
        vitalsHistoryDays = d.object(forKey: "vitalsHistoryDays") == nil ? 7 : d.integer(forKey: "vitalsHistoryDays")
        vitalsRestartFirst = d.object(forKey: "vitalsRestartFirst") == nil ? true : d.bool(forKey: "vitalsRestartFirst")
        vitalsAllowForceQuit = d.object(forKey: "vitalsAllowForceQuit") == nil ? true : d.bool(forKey: "vitalsAllowForceQuit")
        lingerTime = d.object(forKey: "lingerTime") == nil ? 2 : d.double(forKey: "lingerTime")
        lingerItems = d.stringArray(forKey: "lingerItems") ?? ["tile:shelf", "controls"]
        featuresOff = d.stringArray(forKey: "featuresOff") ?? []
        addonsOn = Self.readAddonsOn(d)
        featuresImportant = Self.importantFeatures(d)
        agentsApproveFromNotch = d.object(forKey: "agentsApproveFromNotch") == nil ? true : d.bool(forKey: "agentsApproveFromNotch")
        agentsShowDone = d.object(forKey: "agentsShowDone") == nil ? true : d.bool(forKey: "agentsShowDone")
        agentsResultNotices = d.object(forKey: "agentsResultNotices") == nil ? true : d.bool(forKey: "agentsResultNotices")
        agentsWing = AgentWingStyle(rawValue: d.string(forKey: "agentsWing") ?? "") ?? .bird
        agentsWatchChatApps = d.object(forKey: "agentsWatchChatApps") == nil ? true : d.bool(forKey: "agentsWatchChatApps")
        voiceHotkey = d.object(forKey: "voiceHotkey") == nil ? true : d.bool(forKey: "voiceHotkey")
        controlsHotkey = d.object(forKey: "controlsHotkey") == nil ? true : d.bool(forKey: "controlsHotkey")
        controlsTipShown = d.bool(forKey: "controlsTipShown")
        spokenReplies = d.object(forKey: "spokenReplies") == nil ? true : d.bool(forKey: "spokenReplies")
        claudeEnabled = d.bool(forKey: "claudeEnabled")
        claudeModel = {
            // Older saves named models the picker no longer lists; move them to the current ones.
            let saved = UserDefaults.standard.string(forKey: "claudeModel") ?? "claude-opus-5-5"
            return ["claude-opus-5": "claude-opus-5-5", "claude-sonnet-5": "claude-sonnet-5-5"][saved] ?? saved
        }()
        claudeEffort = d.string(forKey: "claudeEffort") ?? "low"
        claudeAllowScripts = d.bool(forKey: "claudeAllowScripts")
        learnFromUsage = d.object(forKey: "learnFromUsage") == nil ? true : d.bool(forKey: "learnFromUsage")
        autoEveningBrightness = d.bool(forKey: "autoEveningBrightness")
        autoAppVolume = d.bool(forKey: "autoAppVolume")
        screenTimeGoal = d.object(forKey: "screenTimeGoal") == nil ? 8 : d.double(forKey: "screenTimeGoal")
        showSeconds = d.object(forKey: "showSeconds") == nil ? true : d.bool(forKey: "showSeconds")
        analogClock = d.bool(forKey: "analogClock")
        clockFace = ClockFace(rawValue: d.string(forKey: "clockFace") ?? "") ?? (d.bool(forKey: "analogClock") ? .analog : .digital)
        launchAtLogin = d.bool(forKey: "launchAtLogin")
        // Vitals arrived as a page of its own: add it once, at the end, for everyone.
        if !d.bool(forKey: "vitalsPageAdded") {
            if vitalsPage, design.pageIndex(containing: .tile(.vitals)) == nil { design.addPage(CanvasGeometry.vitalsPage()) }
            d.set(true, forKey: "vitalsPageAdded")
        }
        // Step 1 of the page refresh: System + Network become Your Mac, Clock + Battery
        // Health become Today. The old arrangement is kept, so it can be put back.
        if !d.bool(forKey: "pagesRefreshed1") {
            let refreshed = CanvasGeometry.refreshedPages(design.pages)
            if refreshed != design.pages {
                save(design, forKey: "designBeforePageRefresh")
                design.pages = refreshed
            }
            d.set(true, forKey: "pagesRefreshed1")
        }
        // Screen Time grew from the Rings tile into a page.
        if !d.bool(forKey: "screenTimePage1") {
            design.pages = CanvasGeometry.screenTimePages(design.pages)
            d.set(true, forKey: "screenTimePage1")
        }
        // Today grew rows for the next event and your devices' batteries.
        let resized = CanvasGeometry.resizedFullPages(design.pages, earlier: [.today: [CGSize(width: 440, height: 128), CGSize(width: 440, height: 150), CGSize(width: 440, height: 196)]])
        if resized != design.pages { design.pages = resized }
        // Controls became a panel of modules. The arrangement before is kept, so it can be put back.
        if !d.bool(forKey: "controlsModules1") {
            if !design.controls.contains(.tile(.controls)) {
                save(design.controls, forKey: "controlsBeforeModules")
                design.controls = CanvasGeometry.defaultControls()
            }
            d.set(true, forKey: "controlsModules1")
        }
        // The music Glance gained the song title (layout v2); it hadn't been customised yet.
        if d.integer(forKey: "hoverMusicLayout") < 2 {
            design.hoverMusic = CanvasGeometry.defaultHoverMusic()
            d.set(2, forKey: "hoverMusicLayout")
        }
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) { d.set(data, forKey: key) }
    }

    /// The features marked Important. AI Agents arrived after Important did: it starts
    /// Important for everyone, once.
    private static func importantFeatures(_ d: UserDefaults) -> [String] {
        var list = d.stringArray(forKey: "featuresImportant") ?? Feature.defaultImportant.map(\.rawValue)
        if !d.bool(forKey: "agentsImportantSeeded") {
            d.set(true, forKey: "agentsImportantSeeded")
            if !list.contains(Feature.agents.rawValue) {
                list.append(Feature.agents.rawValue)
                d.set(list, forKey: "featuresImportant")
            }
        }
        return list
    }

    private static func load<T: Decodable>(_ type: T.Type, from d: UserDefaults, key: String) -> T? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func applyLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        do {
            if launchAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
        } catch {
            NSLog("Perch: launch-at-login change failed: \(error.localizedDescription)")
        }
    }
}

enum NowPlayingSources: String, CaseIterable, Identifiable {
    /// Music apps only (Music, Spotify, Podcasts…): nothing from a browser.
    case musicApps
    /// Music apps and music sites in a browser (YouTube Music, Spotify, SoundCloud…); no videos.
    case music
    /// Videos too (YouTube, Netflix…).
    case everything
    var id: String { rawValue }
    var title: String {
        switch self {
        case .musicApps: return "Music apps only"
        case .music: return "Music, also in browsers"
        case .everything: return "Everything, including videos"
        }
    }
}

/// Clock widget faces, after iPhone StandBy.
enum ClockFace: String, CaseIterable, Identifiable {
    case digital, analog, float, solar, big, night
    var id: String { rawValue }
    var title: String {
        switch self {
        case .digital: return "Digital"
        case .analog: return "Analog"
        case .float: return "Float"
        case .solar: return "Solar"
        case .big: return "Big"
        case .night: return "Night"
        }
    }
    var next: ClockFace {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}
