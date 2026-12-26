extension SettingsView.Pane {
    /// Words people search for that a pane covers without using them in a label,
    /// including the names of the panes these settings used to live in.
    var keywords: String {
        switch self {
        case .addons: return "add-ons addons windows finder scroll direction mouse wheel reverse quit last window close snap snapping tile halves maximize new text file alt tab window switcher move file files option command v copy paste"
        case .features: return "features tools switch on off enable disable important interrupt star vitals your mac today meetings join markets stocks ai agents claude code codex coming soon background focus pomodoro do not disturb meeting call mute clipboard pin search timeline day left out apps"
        case .general: return "login startup launch keyboard shortcut hotkey update version haptic welcome tour notch screens displays"
        case .appearance: return "look theme dark light glass tint color colour corner radius shadow material skin clock face seconds"
        case .motion: return "animation motion reduce speed unlock lock moment hover style bounce fade page effect transition skin animations"
        case .layout: return "layout edit arrange widgets pages controls panel island widgets custom widget glance linger keep open welcome pack starter packs standard music developer focus minimal your own undo put back"
        case .pointer: return "hover pointer cursor delay timing area zone near reach glance peek trackpad swipe scroll pinch click gesture gestures continuous direction sensitivity"
        case .alerts: return "notifications charging battery bluetooth airpods focus quiet full screen sharing recording do not disturb"
        case .live: return "timer pomodoro download airdrop recording live activity"
        case .media: return "music now playing spotify youtube video visualizer volume brightness hud huds"
        case .shelf: return "drop drag files screenshot shelf clipboard copy paste history select multiple remove drops"
        case .vitals: return "memory battery cpu energy performance slow hot fan drain leak sleep awake activity monitor process quit force restart app rules low power"
        case .agents: return "ai agents claude code codex chatgpt cursor hooks approve allow deny permission done finished notify script terminal vs code"
        case .voice: return "voice speech siri claude ai assistant api key microphone dictation"
        case .phone: return "iphone ipad phone battery health steps rings activity shortcut"
        case .insights: return "usage screen time patterns charts goal rings app types productivity entertainment social"
        case .privacy: return "privacy data history clear delete erase keep usage learning keychain pinned pins clipboard focus blocks"
        case .about: return "about help feedback email bug glitch idea report crash diagnostics feature health permissions accessibility time sync server clock quit version"
        }
    }
}

extension SettingsView {
    /// Extra words for single settings, so a search for "entertainment" lands on the right row.
    static let labelKeywords: [String: String] = [
        "Change an app's type": "app types type kind category work entertainment social other productivity productive",
        "Reset All App Types to Automatic…": "reset app type types automatic",
    ]
}
