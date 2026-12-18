import SwiftUI

/// Perch's special tools: each one can be switched off as a whole (its pages, widgets and
/// background work go with it), and marked Important, which lets it open the notch by
/// itself to tell you something. Everything else waits until you open the island.
enum Feature: String, CaseIterable, Identifiable {
    case vitals, mac, today, meetings, markets, agents
    var id: String { rawValue }

    var title: String {
        switch self {
        case .vitals: return "Vitals"
        case .mac: return "Your Mac"
        case .today: return "Today"
        case .meetings: return "Meetings"
        case .markets: return "Markets"
        case .agents: return "AI Agents"
        }
    }

    /// What it does, in a few words.
    var summary: String {
        switch self {
        case .vitals: return "Which apps cost battery, memory and CPU"
        case .mac: return "Processor, memory, disk and Wi-Fi in plain words"
        case .today: return "Time, your next event, batteries and quick actions"
        case .meetings: return "Countdowns and one-click Join for video calls"
        case .markets: return "Your stocks and indices, India first"
        case .agents: return "Know when Claude Code or Codex is done or needs you"
        }
    }

    /// What it costs to keep on, honestly.
    var cost: String {
        switch self {
        case .vitals: return "Checks your apps in the background · about 0.3% CPU"
        case .mac: return "Works only while its page is open"
        case .today: return "Works only while its page is open"
        case .meetings: return "Reads your calendar · no background cost"
        case .markets: return "Needs your own market-data key"
        case .agents: return "Listens for your agents · no background cost"
        }
    }

    var symbol: String {
        switch self {
        case .vitals: return "waveform.path.ecg"
        case .mac: return "laptopcomputer"
        case .today: return "sun.max.fill"
        case .meetings: return "video.fill"
        case .markets: return "chart.line.uptrend.xyaxis"
        case .agents: return "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .vitals: return PKTint.green
        case .mac: return PKTint.blue
        case .today: return PKTint.orange
        case .meetings: return PKTint.teal
        case .markets: return PKTint.purple
        case .agents: return Color(hex: "D97757")
        }
    }

    /// Not built yet: shown so people know it's coming, but can't be switched on.
    var comingSoon: Bool { self == .markets }

    /// Whether it has anything worth interrupting you for. Only these can be Important.
    var canAlert: Bool { self == .vitals || self == .meetings || self == .agents }

    /// What Important means for this one, in a line.
    var alertExample: String {
        switch self {
        case .vitals: return "Memory running out, running hot, an app draining battery"
        case .meetings: return "A call with a Join link is about to start"
        case .agents: return "An agent finished, or needs your answer"
        default: return ""
        }
    }

    /// The full-page widget that is this feature's page, if it has one.
    var pageTile: Tile? {
        switch self {
        case .vitals: return .vitals
        case .mac: return .mac
        case .today: return .today
        case .agents: return .agents
        default: return nil
        }
    }

    /// The feature a widget belongs to, if it belongs to one.
    static func owning(_ item: Item) -> Feature? {
        if item == .part(.agents) { return .agents }
        guard case .tile(let t) = item else { return nil }
        return allCases.first { $0.pageTile == t }
    }

    /// On out of the box, and Important for the ones worth an interruption.
    static let defaultImportant: [Feature] = [.vitals, .meetings, .agents]
}

extension Preferences {
    func isOn(_ f: Feature) -> Bool { !f.comingSoon && !featuresOff.contains(f.rawValue) }

    func setOn(_ f: Feature, _ on: Bool) {
        guard !f.comingSoon else { return }
        if on { featuresOff.removeAll { $0 == f.rawValue } } else if !featuresOff.contains(f.rawValue) { featuresOff.append(f.rawValue) }
        if on, let tile = f.pageTile, design.pageIndex(containing: .tile(tile)) == nil {
            // Switching a page feature on with no page for it: give it one, at the end.
            design.addPage(CanvasGeometry.fullPage(tile))
        }
    }

    /// May it open the notch by itself? Only when it's on, can alert, and is marked Important.
    func isImportant(_ f: Feature) -> Bool { isOn(f) && f.canAlert && featuresImportant.contains(f.rawValue) }

    func setImportant(_ f: Feature, _ important: Bool) {
        if important { if !featuresImportant.contains(f.rawValue) { featuresImportant.append(f.rawValue) } }
        else { featuresImportant.removeAll { $0 == f.rawValue } }
    }

    /// Whether an item can show at all: a switched-off feature's widgets don't.
    func isAvailable(_ item: Item) -> Bool { Feature.owning(item).map(isOn) ?? true }

    /// Whether a page appears in the open island: not hidden, and not left empty by a
    /// feature that's switched off.
    func isShown(_ page: IslandCanvas) -> Bool {
        guard page.hidden != true else { return false }
        return page.placements.isEmpty || page.placements.contains { isAvailable($0.item) }
    }

    /// The pages the open island shows, in order. Page numbers everywhere outside the
    /// editor count these.
    var shownPages: [IslandCanvas] { design.pages.filter(isShown) }

    func shownPageIndex(containing item: Item) -> Int? { shownPages.firstIndex { $0.contains(item) } }
}
