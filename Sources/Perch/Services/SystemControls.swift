import AppKit
import Combine
import IOKit.pwr_mgt

/// Keyboard backlight, through CoreBrightness's `KeyboardBrightnessClient` — private,
/// like DisplayServices for screen brightness, because macOS offers no public API.
/// Every call is looked up at runtime; if anything is missing the control hides itself.
enum KeyboardBacklight {
    private static let client: NSObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()

    private static var keyboardID: UInt64? {
        guard let client else { return nil }
        let sel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard client.responds(to: sel),
              let ids = client.perform(sel)?.takeRetainedValue() as? [NSNumber], let first = ids.first else { return nil }
        return first.uint64Value
    }

    static var isAvailable: Bool { keyboardID != nil && !FeatureHealth.simulated("keyboard") }

    static var level: Double {
        guard let client, let id = keyboardID else { return 0 }
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        guard client.responds(to: sel) else { return 0 }
        typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
        let fn = unsafeBitCast(client.method(for: sel), to: Get.self)
        return Double(fn(client, sel, id))
    }

    static func setLevel(_ value: Double) {
        guard let client, let id = keyboardID else { return }
        let sel = NSSelectorFromString("setBrightness:forKeyboard:")
        guard client.responds(to: sel) else { return }
        typealias Set = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        let fn = unsafeBitCast(client.method(for: sel), to: Set.self)
        _ = fn(client, sel, Float(min(max(value, 0), 1)), id)
    }
}

/// Keeps the display awake, like `caffeinate -d`, with a public IOKit assertion.
enum AwakeService {
    private static var assertion: IOPMAssertionID = 0

    static var isOn: Bool { assertion != 0 }

    static func set(_ on: Bool) {
        if on, assertion == 0 {
            var id: IOPMAssertionID = 0
            if IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Perch: Keep Awake" as CFString, &id) == kIOReturnSuccess {
                assertion = id
            }
        } else if !on, assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
    }
}

enum DarkModeService {
    static var isOn: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    /// Asks System Events to flip it — macOS asks once for Automation permission.
    static func toggle() {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")?
                .executeAndReturnError(&error)
            if let error { NSLog("Perch: dark mode toggle failed: \(error)") }
        }
    }
}

enum LockScreen {
    private typealias Lock = @convention(c) () -> Void
    private static let lock: Lock? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let sym = dlsym(handle, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(sym, to: Lock.self)
    }()
    static var isAvailable: Bool { lock != nil && !FeatureHealth.simulated("lock") }

    static func now() {
        if isAvailable, let lock {
            lock()
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}

/// Live levels for the controls. Polls only while something on screen is showing them.
final class ControlsModel: ObservableObject {
    @Published private(set) var volume: Double = 0
    @Published private(set) var muted = false
    @Published private(set) var brightness: Double = 0
    @Published private(set) var keyboard: Double = 0
    @Published private(set) var awake = false
    @Published private(set) var darkMode = false

    let brightnessAvailable = BrightnessService.isAvailable
    let keyboardAvailable = KeyboardBacklight.isAvailable

    private var watchers = 0
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    init() {
        refresh()
        observer = DistributedNotificationCenter.default().addObserver(
            forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { [weak self] _ in self?.darkMode = DarkModeService.isOn }
    }

    func watch() {
        watchers += 1
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func unwatch() {
        watchers = max(watchers - 1, 0)
        if watchers == 0 { timer?.invalidate(); timer = nil }
    }

    func refresh() {
        let v = VolumeService.volume, m = VolumeService.isMuted
        if abs(v - volume) > 0.004 { volume = v }
        if m != muted { muted = m }
        if brightnessAvailable {
            let b = BrightnessService.brightness
            if abs(b - brightness) > 0.004 { brightness = b }
        }
        if keyboardAvailable {
            let k = KeyboardBacklight.level
            if abs(k - keyboard) > 0.004 { keyboard = k }
        }
        if awake != AwakeService.isOn { awake = AwakeService.isOn }
        if darkMode != DarkModeService.isOn { darkMode = DarkModeService.isOn }
    }

    // MARK: setters — change the system, then reflect it immediately

    func setVolume(_ v: Double) {
        if muted, v > 0 { VolumeService.setMuted(false); muted = false }
        VolumeService.setVolume(v)
        volume = min(max(v, 0), 1)
    }

    func toggleMute() {
        VolumeService.toggleMute()
        muted = VolumeService.isMuted
    }

    func setBrightness(_ v: Double) {
        guard brightnessAvailable else { return }
        BrightnessService.setBrightness(v)
        brightness = min(max(v, 0), 1)
    }

    func setKeyboard(_ v: Double) {
        guard keyboardAvailable else { return }
        KeyboardBacklight.setLevel(v)
        keyboard = min(max(v, 0), 1)
    }

    func toggleAwake() {
        AwakeService.set(!AwakeService.isOn)
        awake = AwakeService.isOn
    }

    func toggleDarkMode() {
        DarkModeService.toggle()
        darkMode.toggle()   // optimistic; the system notification confirms it
    }

    func adjust(_ target: AdjustTarget, by delta: Double) {
        switch target {
        case .none: break
        case .volume: setVolume(VolumeService.volume + delta)
        case .brightness: setBrightness(BrightnessService.brightness + delta)
        case .keyboard: setKeyboard(KeyboardBacklight.level + delta)
        }
    }
}
