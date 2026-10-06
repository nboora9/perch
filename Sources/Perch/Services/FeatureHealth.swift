import Foundation

/// Perch uses a few things macOS doesn't officially offer (ARCHITECTURE.md §10). Each is
/// checked at launch; when one is missing its feature steps back to a fallback instead of
/// failing, and Settings › General lists what's working (P1-24).
enum FeatureHealth {
    enum Status: Equatable { case ok, fallback(String) }

    struct Item: Identifiable, Equatable {
        let id: String
        let name: String
        let status: Status
    }

    #if DEBUG
    /// Test channel: pretend these are missing ("health:missing:brightness,keyboard").
    static var simulatedMissing: Set<String> = []
    #endif

    /// True when `id` is being simulated as missing (always false in Release).
    static func simulated(_ id: String) -> Bool {
        #if DEBUG
        return simulatedMissing.contains(id)
        #else
        return false
        #endif
    }

    static func items(nowPlayingLive: Bool) -> [Item] {
        [
            Item(id: "nowplaying", name: "Now Playing from every app",
                 status: NowPlayingBridge.isAvailable && nowPlayingLive && !simulated("nowplaying")
                    ? .ok : .fallback("Showing Music and Spotify only")),
            Item(id: "brightness", name: "Display brightness",
                 status: BrightnessService.isAvailable ? .ok : .fallback("The system brightness box stays; no brightness slider")),
            Item(id: "keyboard", name: "Keyboard light",
                 status: KeyboardBacklight.isAvailable ? .ok : .fallback("Not available on this Mac; the slider is hidden")),
            Item(id: "lock", name: "Lock screen",
                 status: LockScreen.isAvailable ? .ok : .fallback("Lock puts the display to sleep instead")),
            Item(id: "lockisland", name: "Island on the lock screen",
                 status: SkyLight.isAvailable && !simulated("lockisland") ? .ok : .fallback("The island hides while the Mac is locked")),
            Item(id: "capture", name: "Screen sharing detection",
                 status: QuietWatch.captureCheckAvailable && !simulated("capture")
                    ? .ok : .fallback("Only ⌘⇧5 recordings are noticed")),
            Item(id: "keys", name: "Volume and brightness keys",
                 status: MediaKeyTap.hasAccessibility ? .ok : .fallback("Needs Accessibility; the system HUDs stay")),
        ]
    }
}
