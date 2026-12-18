import Foundation

/// Where a part sits in the mini island, the way the Dynamic Island splits its compact
/// presentation around the camera: a leading wing, a trailing wing, and a strip below.
enum Zone: String, Codable, CaseIterable, Identifiable {
    case leading, trailing, below
    var id: String { rawValue }
}

/// One small piece of the mini island — an icon, a button, a readout. Every part is a
/// plugin: it is described once in `PartPlugin.all` and rendered by `PartView`.
enum Part: Hashable, Codable {
    case artwork, title, playPause, previous, next, visualizer
    case clock, date, battery, nextEvent, analogClock, calendarIcon
    case volumeSlider, brightnessSlider, keyboardSlider
    case muteButton, awakeButton, darkModeButton, lockButton, voiceButton, settingsButton, editButton
    case suggestedApp, glance, lockGlyph, liveActivity, timerButton, deviceBatteries, trackInfo
    case macRings, batteryGauge, volumeGauge, brightnessGauge
    /// AI agents at a glance: working, waiting for you, finished.
    case agents
    case custom(UUID)

    var token: String {
        if case .custom(let id) = self { return "part:custom:\(id.uuidString)" }
        return "part:\(PartPlugin.key(for: self))"
    }

    init?(token: String) {
        guard token.hasPrefix("part:") else { return nil }
        let key = String(token.dropFirst(5))
        if key.hasPrefix("custom:"), let id = UUID(uuidString: String(key.dropFirst(7))) {
            self = .custom(id); return
        }
        guard let plugin = PartPlugin.all.first(where: { $0.key == key }) else { return nil }
        self = plugin.part
    }
}

/// What a part needs before it shows up. Parts with nothing to show step aside, and the
/// island closes the gap, so it never sits there with an empty slot.
enum PartRequirement {
    case always, track, event, brightness, keyboard, suggestion, activity
    /// An agent is working, waiting for you, or has a result you haven't seen.
    case agents
}

/// The registry. Adding a part to Perch is one entry here plus its case in `PartView`.
struct PartPlugin {
    let part: Part
    let key: String
    let name: String
    let symbol: String
    let width: CGFloat
    let group: String
    let requires: PartRequirement

    static let all: [PartPlugin] = [
        PartPlugin(part: .artwork, key: "artwork", name: "Album art", symbol: "photo", width: 22, group: "Music", requires: .track),
        PartPlugin(part: .title, key: "title", name: "Song title", symbol: "textformat", width: 96, group: "Music", requires: .track),
        PartPlugin(part: .trackInfo, key: "trackInfo", name: "Song & artist", symbol: "music.note.list", width: 210, group: "Music", requires: .track),
        PartPlugin(part: .previous, key: "previous", name: "Previous", symbol: "backward.fill", width: 22, group: "Music", requires: .track),
        PartPlugin(part: .playPause, key: "playPause", name: "Play / Pause", symbol: "playpause.fill", width: 22, group: "Music", requires: .track),
        PartPlugin(part: .next, key: "next", name: "Next", symbol: "forward.fill", width: 22, group: "Music", requires: .track),
        PartPlugin(part: .visualizer, key: "visualizer", name: "Visualizer", symbol: "waveform", width: 24, group: "Music", requires: .track),
        PartPlugin(part: .clock, key: "clock", name: "Time", symbol: "clock", width: 58, group: "Glance", requires: .always),
        PartPlugin(part: .date, key: "date", name: "Date", symbol: "calendar", width: 64, group: "Glance", requires: .always),
        PartPlugin(part: .analogClock, key: "analogClock", name: "Clock face", symbol: "clock.fill", width: 22, group: "Glance", requires: .always),
        PartPlugin(part: .calendarIcon, key: "calendarIcon", name: "Calendar icon", symbol: "calendar", width: 22, group: "Glance", requires: .always),
        PartPlugin(part: .battery, key: "battery", name: "Battery", symbol: "battery.75", width: 56, group: "Glance", requires: .always),
        PartPlugin(part: .volumeSlider, key: "volumeSlider", name: "Volume slider", symbol: "speaker.wave.2.fill", width: 190, group: "Controls", requires: .always),
        PartPlugin(part: .brightnessSlider, key: "brightnessSlider", name: "Brightness slider", symbol: "sun.max.fill", width: 190, group: "Controls", requires: .brightness),
        PartPlugin(part: .keyboardSlider, key: "keyboardSlider", name: "Keyboard light slider", symbol: "light.max", width: 190, group: "Controls", requires: .keyboard),
        PartPlugin(part: .muteButton, key: "muteButton", name: "Mute", symbol: "speaker.slash.fill", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .awakeButton, key: "awakeButton", name: "Keep Awake", symbol: "cup.and.saucer.fill", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .darkModeButton, key: "darkModeButton", name: "Dark Mode", symbol: "circle.lefthalf.filled", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .lockButton, key: "lockButton", name: "Lock Screen", symbol: "lock.fill", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .voiceButton, key: "voiceButton", name: "Voice", symbol: "waveform", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .editButton, key: "editButton", name: "Edit Island", symbol: "slider.horizontal.3", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .settingsButton, key: "settingsButton", name: "Settings", symbol: "gearshape.fill", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .macRings, key: "macRings", name: "Mac Rings", symbol: "circle.circle", width: 22, group: "Watch", requires: .always),
        PartPlugin(part: .batteryGauge, key: "batteryGauge", name: "Battery gauge", symbol: "gauge.with.dots.needle.67percent", width: 24, group: "Watch", requires: .always),
        PartPlugin(part: .volumeGauge, key: "volumeGauge", name: "Volume gauge", symbol: "speaker.wave.2.circle", width: 24, group: "Watch", requires: .always),
        PartPlugin(part: .brightnessGauge, key: "brightnessGauge", name: "Brightness gauge", symbol: "sun.max.circle", width: 24, group: "Watch", requires: .brightness),
        PartPlugin(part: .suggestedApp, key: "suggestedApp", name: "Suggested app", symbol: "sparkles", width: 22, group: "Smart", requires: .suggestion),
        PartPlugin(part: .glance, key: "glance", name: "Glance", symbol: "rectangle.topthird.inset.filled", width: 260, group: "Glance", requires: .always),
        PartPlugin(part: .lockGlyph, key: "lockGlyph", name: "Lock", symbol: "lock.fill", width: 22, group: "Glance", requires: .always),
        PartPlugin(part: .agents, key: "agents", name: "AI Agents", symbol: "sparkles", width: 32, group: "Smart", requires: .agents),
        PartPlugin(part: .liveActivity, key: "liveActivity", name: "Live Activity", symbol: "dot.radiowaves.left.and.right", width: 86, group: "Live", requires: .activity),
        PartPlugin(part: .deviceBatteries, key: "deviceBatteries", name: "Device batteries", symbol: "battery.100", width: 120, group: "Watch", requires: .always),
        PartPlugin(part: .timerButton, key: "timerButton", name: "Timer", symbol: "timer", width: 26, group: "Controls", requires: .always),
        PartPlugin(part: .nextEvent, key: "nextEvent", name: "Next event", symbol: "calendar.badge.clock", width: 110, group: "Glance", requires: .event),
    ]

    static func key(for part: Part) -> String {
        all.first { $0.part == part }?.key ?? "custom"
    }

    /// Built-ins come from the table; your own widgets plug in through `CustomWidget`.
    static func info(for part: Part, customs: [CustomWidget]) -> PartPlugin {
        if let builtIn = all.first(where: { $0.part == part }) { return builtIn }
        guard case .custom(let id) = part, let widget = customs.first(where: { $0.id == id }) else {
            return PartPlugin(part: part, key: "missing", name: "Widget", symbol: "square.dashed", width: 22, group: "Yours", requires: .always)
        }
        return PartPlugin(part: part, key: "custom", name: widget.name, symbol: widget.symbol,
                          width: compactWidth(of: widget), group: "Yours", requires: .always)
    }

    /// Icons for launchers and notes; a short readout for clocks, countdowns and commands.
    static func compactWidth(of widget: CustomWidget) -> CGFloat {
        switch widget.kind {
        case .launcher, .note: return 22
        case .worldClock, .countdown: return 78
        case .script: return 110
        }
    }
}

/// The mini island's arrangement.
struct CompactLayout: Codable, Equatable {
    var leading: [Part]
    var trailing: [Part]
    var below: [Part]

    static let spacing: CGFloat = 8
    /// Breathing room between a wing's content and the island's rounded outer edge.
    static let edgeInset: CGFloat = 12
    /// Clearance kept from the camera housing.
    static let notchClearance: CGFloat = 10
    static let belowHeight: CGFloat = 30
    /// Widest a single wing may get.
    static let maxWingWidth: CGFloat = 260

    static let standard = CompactLayout(
        leading: [.artwork, .title],
        trailing: [.previous, .playPause, .next],
        below: []
    )

    subscript(zone: Zone) -> [Part] {
        get {
            switch zone {
            case .leading: return leading
            case .trailing: return trailing
            case .below: return below
            }
        }
        set {
            switch zone {
            case .leading: leading = newValue
            case .trailing: trailing = newValue
            case .below: below = newValue
            }
        }
    }

    func contains(_ part: Part) -> Bool {
        Zone.allCases.contains { self[$0].contains(part) }
    }

    static func width(of parts: [Part], customs: [CustomWidget]) -> CGFloat {
        guard !parts.isEmpty else { return 0 }
        return parts.map { PartPlugin.info(for: $0, customs: customs).width }.reduce(0, +)
            + CGFloat(parts.count - 1) * spacing
    }

    func pruned(customs: [CustomWidget]) -> CompactLayout {
        let ids = Set(customs.map(\.id))
        var copy = self
        for zone in Zone.allCases {
            copy[zone].removeAll {
                if case .custom(let id) = $0 { return !ids.contains(id) }
                return false
            }
        }
        return copy
    }
}
