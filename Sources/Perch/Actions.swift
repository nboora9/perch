import Foundation

/// Everything Perch can do, in one vocabulary shared by gestures, voice commands, the
/// Claude assistant and the usage log.
enum PerchAction: String, CaseIterable, Codable, Identifiable {
    case none
    case peek, showControls, openIsland, closeIsland, toggleIsland
    case nextPage, previousPage
    case playPause, nextTrack, previousTrack
    case volumeUp, volumeDown, toggleMute
    case brightnessUp, brightnessDown
    case keyboardUp, keyboardDown
    case toggleAwake, toggleDarkMode, lockScreen
    case voiceCommand, editIsland, openSettings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Nothing"
        case .peek: return "Swell (peek)"
        case .showControls: return "Show Controls"
        case .openIsland: return "Open the island"
        case .closeIsland: return "Close the island"
        case .toggleIsland: return "Open / close"
        case .nextPage: return "Next page"
        case .previousPage: return "Previous page"
        case .playPause: return "Play / Pause"
        case .nextTrack: return "Next track"
        case .previousTrack: return "Previous track"
        case .volumeUp: return "Volume up"
        case .volumeDown: return "Volume down"
        case .toggleMute: return "Mute / unmute"
        case .brightnessUp: return "Brightness up"
        case .brightnessDown: return "Brightness down"
        case .keyboardUp: return "Keyboard light up"
        case .keyboardDown: return "Keyboard light down"
        case .toggleAwake: return "Keep Mac awake"
        case .toggleDarkMode: return "Dark Mode on / off"
        case .lockScreen: return "Lock screen"
        case .voiceCommand: return "Voice command"
        case .editIsland: return "Edit Island"
        case .openSettings: return "\(Brand.name) Settings"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "nosign"
        case .peek: return "capsule"
        case .showControls: return "switch.2"
        case .openIsland: return "arrow.down.right.and.arrow.up.left"
        case .closeIsland: return "arrow.up.left.and.arrow.down.right"
        case .toggleIsland: return "rectangle.expand.vertical"
        case .nextPage: return "chevron.right"
        case .previousPage: return "chevron.left"
        case .playPause: return "playpause.fill"
        case .nextTrack: return "forward.fill"
        case .previousTrack: return "backward.fill"
        case .volumeUp: return "speaker.wave.3.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .toggleMute: return "speaker.slash.fill"
        case .brightnessUp: return "sun.max.fill"
        case .brightnessDown: return "sun.min.fill"
        case .keyboardUp: return "light.max"
        case .keyboardDown: return "light.min"
        case .toggleAwake: return "cup.and.saucer.fill"
        case .toggleDarkMode: return "circle.lefthalf.filled"
        case .lockScreen: return "lock.fill"
        case .voiceCommand: return "waveform"
        case .editIsland: return "slider.horizontal.3"
        case .openSettings: return "gearshape.fill"
        }
    }

    /// Hover can only do gentle things — it must never act just because the pointer
    /// drifted past the menu bar.
    static let hoverSafe: [PerchAction] = [.none, .peek, .showControls, .openIsland]
}

/// The gestures Perch recognises on the island.
enum GestureKind: String, CaseIterable, Codable, Identifiable {
    case hover, click, doubleClick, longPress
    case swipeLeft, swipeRight, swipeUp, swipeDown, swipeDownRight
    case pinchOut, pinchIn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hover: return "Rest the pointer"
        case .click: return "Click"
        case .doubleClick: return "Double-click"
        case .longPress: return "Press and hold"
        case .swipeLeft: return "Two-finger swipe left"
        case .swipeRight: return "Two-finger swipe right"
        case .swipeUp: return "Two-finger swipe up"
        case .swipeDown: return "Pull down (left or middle)"
        case .swipeDownRight: return "Pull down on the right side"
        case .pinchOut: return "Pinch open"
        case .pinchIn: return "Pinch closed"
        }
    }

    var symbol: String {
        switch self {
        case .hover: return "cursorarrow.motionlines"
        case .click: return "cursorarrow.click"
        case .doubleClick: return "cursorarrow.click.2"
        case .longPress: return "hand.point.up.left.fill"
        case .swipeLeft: return "hand.draw"
        case .swipeRight: return "hand.draw"
        case .swipeUp: return "arrow.up.to.line"
        case .swipeDown: return "arrow.down.to.line"
        case .swipeDownRight: return "arrow.down.right"
        case .pinchOut: return "arrow.up.left.and.arrow.down.right"
        case .pinchIn: return "arrow.down.right.and.arrow.up.left"
        }
    }

    /// Apple-like defaults: direct manipulation first (pull down to open, push up to
    /// close, swipe across to page), hold to talk like Siri, nothing destructive.
    var defaultAction: PerchAction {
        switch self {
        case .hover: return .peek
        case .click: return .toggleIsland
        case .doubleClick: return .none
        case .longPress: return .voiceCommand
        // Swipe right for the next page, left to go back (your call, 7 Oct).
        case .swipeLeft: return .previousPage
        case .swipeRight: return .nextPage
        case .swipeUp: return .closeIsland
        case .swipeDown: return .openIsland
        // Like iPhone: pull down from the right for Control Center.
        case .swipeDownRight: return .showControls
        case .pinchOut: return .showControls
        case .pinchIn: return .closeIsland
        }
    }

    var choices: [PerchAction] {
        self == .hover ? PerchAction.hoverSafe : PerchAction.allCases.filter { $0 != .peek }
    }
}

/// What two-finger scrolling with ⌥ held adjusts, continuously.
enum AdjustTarget: String, CaseIterable, Codable, Identifiable {
    case none, volume, brightness, keyboard
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "Nothing"
        case .volume: return "Volume"
        case .brightness: return "Display brightness"
        case .keyboard: return "Keyboard backlight"
        }
    }
}
