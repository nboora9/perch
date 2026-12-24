import Foundation

/// Something that can sit in the expanded island: a built-in widget or one the user made.
enum Tile: Hashable, Codable {
    case media, calendar, clock, battery, shelf, rings, smartStack
    case system, network, speedTest, batteryHealth, storage, health, vitals
    /// Full pages built from the Page Kit: Your Mac (System + Network), Today (Clock + Battery).
    case mac, today
    /// The Controls panel, in modules that follow what you're doing.
    case controls
    /// AI Agents: who's working, who needs you, what finished.
    case agents
    /// Better widgets: a focus block, the call you're on, what you copied.
    case focus, meeting, clipboard
    case custom(UUID)

    static let builtIns: [Tile] = [.media, .calendar, .clock, .battery, .shelf, .rings, .smartStack,
                                   .system, .network, .speedTest, .batteryHealth, .storage, .health, .vitals, .mac, .today, .agents,
                                   .focus, .meeting, .clipboard]

    /// Round-trips through a plain string so tiles can travel through drag and drop.
    var token: String {
        switch self {
        case .media: return "media"
        case .calendar: return "calendar"
        case .clock: return "clock"
        case .battery: return "battery"
        case .shelf: return "shelf"
        case .rings: return "rings"
        case .smartStack: return "smartStack"
        case .system: return "system"
        case .network: return "network"
        case .speedTest: return "speedTest"
        case .batteryHealth: return "batteryHealth"
        case .storage: return "storage"
        case .health: return "health"
        case .vitals: return "vitals"
        case .mac: return "mac"
        case .today: return "today"
        case .controls: return "controls"
        case .agents: return "agents"
        case .focus: return "focus"
        case .meeting: return "meeting"
        case .clipboard: return "clipboard"
        case .custom(let id): return "custom:\(id.uuidString)"
        }
    }

    init?(token: String) {
        switch token {
        case "media": self = .media
        case "calendar": self = .calendar
        case "clock": self = .clock
        case "battery": self = .battery
        case "shelf": self = .shelf
        case "rings": self = .rings
        case "smartStack": self = .smartStack
        case "system": self = .system
        case "network": self = .network
        case "speedTest": self = .speedTest
        case "batteryHealth": self = .batteryHealth
        case "storage": self = .storage
        case "health": self = .health
        case "vitals": self = .vitals
        case "mac": self = .mac
        case "today": self = .today
        case "controlsPanel", "controls": self = .controls
        case "agents": self = .agents
        case "focus": self = .focus
        case "meeting": self = .meeting
        case "clipboard": self = .clipboard
        default:
            guard token.hasPrefix("custom:"), let id = UUID(uuidString: String(token.dropFirst(7))) else { return nil }
            self = .custom(id)
        }
    }
}

extension Tile {
    /// Pages that have a size of their own, rather than the standard 132-point-high tile.
    var fixedSize: CGSize? {
        switch self {
        case .vitals: return VitalsTile.size
        case .mac: return MacTile.size
        case .today: return TodayTile.size
        case .controls: return ControlsPanel.size
        case .agents: return AgentsTile.size
        default: return nil
        }
    }
}

/// A page of the expanded island: tiles laid out left to right. The island grows to fit them.
struct IslandPage: Identifiable, Codable, Equatable {
    var id = UUID()
    var tiles: [Tile]
}

struct IslandLayout: Codable, Equatable {
    var pages: [IslandPage]

    /// Widest the row of tiles may get before it would crowd the menu bar.
    static let maxContentWidth: CGFloat = 900
    static let tileSpacing: CGFloat = 14
    /// The divider plus the spacing on either side of it.
    static let dividerWidth: CGFloat = 1

    static let standard = IslandLayout(pages: [
        IslandPage(tiles: [.media]),
        IslandPage(tiles: [.clock, .calendar]),
        IslandPage(tiles: [.shelf]),
    ])

    /// Builds the first layout from the old on/off toggles, so an upgrade keeps what people had.
    static func migrated(showMedia: Bool, showCalendar: Bool, showShelf: Bool, duo: Bool) -> IslandLayout {
        var pages: [IslandPage] = []
        if duo && showMedia && showCalendar {
            pages.append(IslandPage(tiles: [.media, .calendar]))
        } else {
            if showMedia { pages.append(IslandPage(tiles: [.media])) }
            if showCalendar { pages.append(IslandPage(tiles: [.calendar])) }
        }
        pages.append(IslandPage(tiles: [.clock]))
        if showShelf { pages.append(IslandPage(tiles: [.shelf])) }
        return IslandLayout(pages: pages)
    }

    func contains(_ tile: Tile) -> Bool {
        pages.contains { $0.tiles.contains(tile) }
    }

    func pageIndex(containing tile: Tile) -> Int? {
        pages.firstIndex { $0.tiles.contains(tile) }
    }

    /// Width of a page's row of tiles, before the island's own padding.
    static func contentWidth(of tiles: [Tile], customs: [CustomWidget]) -> CGFloat {
        guard !tiles.isEmpty else { return 0 }
        let widths = tiles.map { width(of: $0, customs: customs) }.reduce(0, +)
        let gaps = CGFloat(tiles.count - 1) * (tileSpacing * 2 + dividerWidth)
        return widths + gaps
    }

    static func width(of tile: Tile, customs: [CustomWidget]) -> CGFloat {
        switch tile {
        case .media: return 271
        case .calendar: return 271
        case .clock: return 200
        case .battery: return 130
        case .shelf: return 380
        case .rings: return 240
        case .smartStack: return 230
        case .system: return 250
        case .network: return 250
        case .speedTest: return 210
        case .batteryHealth: return 230
        case .storage: return 200
        case .health: return 240
        case .vitals: return VitalsTile.size.width
        case .mac: return MacTile.size.width
        case .today: return TodayTile.size.width
        case .controls: return ControlsPanel.size.width
        case .agents: return AgentsTile.size.width
        case .focus: return 230
        case .meeting, .clipboard: return 300
        case .custom(let id): return customs.first { $0.id == id }?.size.width ?? 160
        }
    }

    /// Drops tiles whose custom widget was deleted, and pages left empty.
    func pruned(customs: [CustomWidget]) -> IslandLayout {
        let ids = Set(customs.map(\.id))
        var copy = self
        for i in copy.pages.indices {
            copy.pages[i].tiles.removeAll {
                if case .custom(let id) = $0 { return !ids.contains(id) }
                return false
            }
        }
        copy.pages.removeAll { $0.tiles.isEmpty }
        return copy
    }
}

/// A widget the user built themselves in Settings.
struct CustomWidget: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case note, worldClock, countdown, launcher, script
        var id: String { rawValue }

        var title: String {
            switch self {
            case .note: return "Note"
            case .worldClock: return "World clock"
            case .countdown: return "Countdown"
            case .launcher: return "Launcher"
            case .script: return "Shell command"
            }
        }

        var defaultSymbol: String {
            switch self {
            case .note: return "note.text"
            case .worldClock: return "globe"
            case .countdown: return "hourglass"
            case .launcher: return "arrow.up.forward.app"
            case .script: return "terminal"
            }
        }
    }

    enum Size: String, Codable, CaseIterable, Identifiable {
        case small, medium, wide
        var id: String { rawValue }
        var width: CGFloat {
            switch self {
            case .small: return 130
            case .medium: return 190
            case .wide: return 280
            }
        }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    var symbol: String
    var size: Size = .medium

    /// Note text, a time zone identifier, a URL / app path, or a shell command, by kind.
    var text: String = ""
    /// Countdown target.
    var date: Date = Date().addingTimeInterval(7 * 86_400)
    /// Seconds between shell command runs.
    var refresh: Double = 60
}
