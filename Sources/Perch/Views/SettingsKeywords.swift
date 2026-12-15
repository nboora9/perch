extension SettingsView.Pane {
    /// Words people search for that a pane covers without using them in a label.
    var keywords: String {
        switch self {
        case .general: return "permissions accessibility login startup update version crash report quit welcome tour notch"
        case .appearance: return "look theme dark light glass tint color colour corner radius shadow animation motion material"
        case .island: return "layout edit arrange widgets pages controls panel buttons custom widget"
        case .live: return "timer pomodoro download airdrop recording charging airpods iphone battery health activity"
        case .hover: return "glance peek pointer hover delay width timing area zone near reach sensitivity"
        case .moments: return "lock unlock animation moment lock screen locked"
        case .shelf: return "drop drag files screenshot shelf clipboard copy paste history select multiple remove"
        case .gestures: return "trackpad swipe scroll pinch click gesture keyboard shortcut hotkey volume brightness continuous pages haptic effect transition animation slide flip direction reverse natural"
        case .voice: return "voice speech siri claude ai assistant api key microphone dictation"
        case .insights: return "usage screen time privacy patterns"
        case .vitals: return "memory battery cpu energy performance slow hot fan drain leak sleep awake activity monitor process quit force restart app rules low power"
        case .clock: return "time zone clock face seconds apple time sync"
        case .media: return "music now playing spotify youtube video visualizer volume brightness hud"
        case .alerts: return "notifications charging bluetooth focus quiet full screen sharing do not disturb"
        case .feedback: return "feedback email bug report contact"
        }
    }
}
