import SwiftUI
import AppKit
import Combine

/// "The Agents page isn't on your island — add it?": shown when a click leads to a page you
/// don't have (or have hidden).
struct PagePrompt: Identifiable, Equatable {
    let id = UUID()
    let tile: Tile
    let name: String
    let symbol: String
    /// The page is there but hidden: the button shows it instead of adding one.
    let hidden: Bool

    static func size(notch: CGSize) -> CGSize {
        CGSize(width: max(notch.width + 300, 490), height: max(notch.height, 32) + 54)
    }
}

/// What the island is currently doing.
enum IslandMode: Equatable {
    case collapsed      // matches the notch exactly
    case peek           // hovered: a hair wider, shows a hint of the activity
    case expanded       // full widget surface
    case controls       // the Control Center panel
    case activity       // a Live Activity, opened up with its controls
    case agents         // AI agents, opened up: who's working, waiting, done
}

/// One battery on a device: AirPods have three (left, right, case).
struct DeviceBattery: Equatable, Hashable {
    let label: String
    let percent: Int
}

/// A short scene the island plays for a system event, laid out in Edit Island.
enum Moment: String, CaseIterable, Identifiable {
    case unlock, lock
    var id: String { rawValue }
    var title: String { self == .unlock ? "Unlock" : "Lock" }
    /// Where the editor keeps this moment's canvas.
    var editPage: Int { self == .unlock ? IslandState.unlockPage : IslandState.lockPage }
    init?(editPage: Int?) {
        switch editPage {
        case IslandState.unlockPage: self = .unlock
        case IslandState.lockPage: self = .lock
        default: return nil
        }
    }
    func canvas(_ design: IslandDesign) -> IslandCanvas { self == .unlock ? design.unlock : design.lock }
    func style(_ prefs: Preferences) -> HoverStyle { self == .unlock ? prefs.unlockStyle : prefs.lockStyle }
    func duration(_ prefs: Preferences) -> Double { self == .unlock ? prefs.unlockDuration : prefs.lockDuration }
}

/// A transient thing shown in place of everything else (HUDs, system alerts).
struct Transient: Equatable, Identifiable {
    enum Kind: Equatable {
        case volume(Double, muted: Bool)
        case brightness(Double)
        case alert(symbol: String, title: String, detail: String?, tint: TintColor)
        /// Plugged in: a battery filling to its level, with time to full.
        case charging(percent: Int, minutesToFull: Int?)
        /// AirPods or another device connected, with each part's battery.
        case device(name: String, symbol: String, batteries: [DeviceBattery])
    }
    enum TintColor: Equatable { case neutral, green, yellow, red, blue }

    let id = UUID()
    let kind: Kind
    var duration: TimeInterval = 1.7
    /// Where clicking it goes: an alert you can act on opens the place to act.
    var target: Target? = nil

    enum Target: Equatable {
        /// The Vitals page, on one app's details (or just the page).
        case vitals(app: String?)
        /// A link: a meeting's Join.
        case open(URL)
        /// The Send feedback window, with the crash file ticked.
        case sendFeedback
    }

    /// The marker an alert you can click carries after its title.
    static let opensMarker = " ›"

    /// An alert that opens somewhere when clicked; its title says so with a ›.
    static func actionable(symbol: String, title: String, detail: String?, tint: TintColor,
                           target: Target, duration: TimeInterval) -> Transient {
        Transient(kind: .alert(symbol: symbol, title: title + opensMarker, detail: detail, tint: tint),
                  duration: duration, target: target)
    }

    static func == (a: Transient, b: Transient) -> Bool { a.id == b.id }

    /// Width of one wing for an alert: as wide as its words need (icon + title on the
    /// left, detail on the right, whichever is longer), never wider than the menu bar
    /// can spare — so a short "Look · Glass" doesn't cover the menu bar items.
    /// An alert whose title is much longer than its detail would leave one side of the
    /// island empty; those put the title on its own line under the camera instead.
    static func alertIsStacked(title: String, detail: String?) -> Bool {
        guard let detail, !detail.isEmpty else { return false }
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let t = (title as NSString).size(withAttributes: [.font: font]).width + 27
        let d = (detail as NSString).size(withAttributes: [.font: font]).width
        return t - d > 44
    }

    /// Wings for a stacked alert hold only the icon and the detail.
    static func stackedWing(detail: String?) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let d = ceil(((detail ?? "") as NSString).size(withAttributes: [.font: font]).width * 1.04)
        return min(max(d, 40), 170)
    }
    static let stackedLine: CGFloat = 20

    /// The island width the stacked title line needs (12 pt, with the side margins).
    static func stackedTitleWidth(_ title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width * 1.04) + 48
    }

    static func alertWing(title: String, detail: String?) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        func width(_ s: String) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: font]).width * 1.04)
        }
        let left = 20 + 7 + width(title)
        let right = detail.map(width) ?? 0
        return min(max(left, right, 56), 170)
    }

    static func chargingDetail(_ percent: Int, _ minutes: Int?) -> String {
        guard let m = minutes, m > 0, percent < 100 else { return "\(percent)%" }
        return "\(percent)% · full in \(m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m")"
    }

    /// A wing's content keeps this far from the island's frame: the 10 pt flare, then the
    /// rounded corner's inset, so icons and words sit in the rounded end, not against it.
    static let edgeInset: CGFloat = 10 + CanvasGeometry.cornerInset
    /// Padding the root view puts around transients, plus the gap kept from the camera.
    static let alertChrome: CGFloat = edgeInset + 8 + 6
}

/// The single source of truth the SwiftUI layer renders from.
/// Only ever touched on the main thread.
final class IslandState: ObservableObject {
    @Published var mode: IslandMode = .collapsed {
        didSet {
            guard oldValue != mode else { return }
            previousMode = oldValue
            MediaLog.note("mode \(oldValue) -> \(mode)")
            // Settings › Island: start on page 1 each time, unless it should remember.
            if mode == .collapsed, !Preferences.shared.openToLastPage, page != 0 { page = 0 }
        }
    }
    /// Where the island just came from, so leaving the Glance animates like entering it.
    private(set) var previousMode: IslandMode = .collapsed
    @Published var transient: Transient?

    /// Why the island has stepped aside, if it has (P1-17, P1-18).
    enum Quiet: Equatable { case fullScreen, sharing }
    @Published var quiet: Quiet?
    /// Quiet, but called back: the pointer reached the top edge above it, the way the menu bar
    /// comes back in full screen. It works normally until you move away with it closed.
    @Published var summoned = false
    /// Stepped aside right now: quiet, not called back, and nothing showing.
    var steppedAside: Bool { quiet != nil && !summoned && mode == .collapsed && transient == nil && !editing }
    /// Alerts that arrived while quiet; summarised when it ends (P1-19).
    var held: [Transient] = []
    /// Which page of `Preferences.design` the expanded island is showing.
    @Published var page: Int = 0
    /// Arranging items directly on the island.
    @Published var editing = false
    /// What is being arranged: the resting island (nil), the controls panel
    /// (`IslandState.controlsPage`) or an open page.
    @Published var editPage: Int?
    static let controlsPage = -1
    static let hoverPage = -2
    static let unlockPage = -3
    static let lockPage = -4
    static let hoverMusicPage = -5
    /// You clicked through to a page that isn't on the island: offer to add it.
    @Published var pagePrompt: PagePrompt?
    private var pagePromptWork: DispatchWorkItem?

    /// An agent finished or needs you: its card, in place of the resting island.
    @Published var agentCard: AgentCard?
    private var agentCardWork: DispatchWorkItem?
    /// A question, plan, form or idle card that folded into the waiting count after its minute.
    /// Hovering or clicking the island brings it back. Only the card's identity is kept; the
    /// text is read live from the ledger.
    private(set) var foldedWait: AgentCard?
    /// How long a wait card stays full size before it folds (REQ-17).
    static var foldDelay: TimeInterval = 60
    /// After a hover brings the card back it folds again this soon (and only once the pointer
    /// has left, as the fold retries while the pointer is on the island).
    static var hoverRefold: TimeInterval = 2
    /// Wait cards you put away yourself: a hover doesn't bring those back. Kept per session AND
    /// per kind (a question, a needs-decision notice), so clearing one doesn't wipe the other's mark.
    private struct ClosedWait: Hashable { let session: String; let decision: Bool }
    private var closedWaits: Set<ClosedWait> = []
    /// Test hook: the sessions with any closed wait mark.
    var closedWaitSessions: Set<String> { Set(closedWaits.map(\.session)) }
    /// The lock or unlock moment playing right now.
    @Published var moment: Moment?
    /// A file is being dragged near this island: it opens into a drop target to catch it.
    @Published var fileDragNear = false
    /// This island is showing the voice assistant.
    @Published var showsVoice = false
    /// Recent hover/gesture events, for diagnostics.
    var eventLog: [String] = []
    /// The message is an autoclosure so Release builds never even format it.
    func log(_ s: @autoclosure () -> String) {
        // Hover and gesture traces, for the Debug test channel only.
        #if DEBUG
        eventLog.append("\(Date().formatted(date: .omitted, time: .standard)) \(s())")
        if eventLog.count > 20 { eventLog.removeFirst() }
        #endif
    }
    /// Width of the screen this island lives on, so edit mode can use the room there is.
    @Published var screenWidth: CGFloat = 1440

    /// The edit canvas: wide enough to place things anywhere along the top of the screen.
    var editSize: CGSize { CGSize(width: min(screenWidth - 40, 900), height: 390) }
    static let editToolbarHeight: CGFloat = 76
    @Published var notchSize: CGSize = CGSize(width: 190, height: 32)
    @Published var hasPhysicalNotch: Bool = false
    @Published var screenLocked: Bool = false

    private var transientWork: DispatchWorkItem?

    // MARK: sizing

    /// Items on a canvas that have something to show right now, where they sit on this screen.
    func shown(_ canvas: IslandCanvas, prefs: Preferences, live: LiveContext) -> [Placement] {
        CanvasGeometry.resolved(canvas.placements.filter { live.isVisible($0.item, customs: prefs.customWidgets) && prefs.isAvailable($0.item) },
                                notch: notchSize, physical: hasPhysicalNotch, customs: prefs.customWidgets)
    }

    /// The Hover items, each nudged to the nearest free spot if a resting item that's
    /// showing right now (music controls, say) sits where it was placed.
    func hoverShown(resting: [Placement], prefs: Preferences, live: LiveContext) -> [Placement] {
        var taken = resting
        let bounds = CGRect(x: -screenWidth / 2 + 8, y: 0, width: screenWidth - 16, height: 300)
        return shown(prefs.design.hover, prefs: prefs, live: live).map { p in
            let q = CanvasGeometry.settled(p, among: taken, notch: notchSize, customs: prefs.customWidgets,
                                           bounds: bounds, maxRings: 120)
            taken.append(q)
            return q
        }
    }

    /// The music Glance's items, when music is playing and it has any.
    func musicGlance(prefs: Preferences, live: LiveContext) -> [Placement]? {
        guard live.showMusic, !prefs.design.hoverMusic.placements.isEmpty else { return nil }
        let items = shown(prefs.design.hoverMusic, prefs: prefs, live: live)
        if items.isEmpty { return nil }
        // Agents at work stay in sight while you look at the music.
        guard live.hasAgents, !editing, !prefs.design.hoverMusic.contains(.part(.agents)) else { return items }
        return items + [agentsBadge(beside: items, prefs: prefs)]
    }

    func currentPage(prefs: Preferences) -> IslandCanvas? {
        let pages = prefs.shownPages
        guard !pages.isEmpty else { return nil }
        return pages[min(page, pages.count - 1)]
    }

    /// Size of the drawn island for the current mode.
    func size(prefs: Preferences, live: LiveContext, isDropTarget: Bool) -> CGSize {
        let base = baseSize(prefs: prefs, live: live, isDropTarget: isDropTarget)
        // An alert inside an open island: widen it for as long as the alert shows, so
        // the words fit beside the camera instead of being cut short.
        if isOpenPanel, let transient, let needed = Self.transientWidth(transient, notch: notchSize) {
            return CGSize(width: max(base.width, needed), height: base.height)
        }
        return base
    }

    /// The width a transient needs on one row beside the camera.
    static func transientWidth(_ t: Transient, notch: CGSize) -> CGFloat? {
        switch t.kind {
        case .alert(_, let title, let detail, _):
            return notch.width + 2 * (Transient.alertWing(title: title, detail: detail) + Transient.alertChrome)
        case .charging(let percent, let minutes):
            return notch.width + 2 * (Transient.alertWing(title: "Charging  ", detail: Transient.chargingDetail(percent, minutes)) + Transient.alertChrome)
        case .device(let name, _, let batteries):
            let wing = min(max(Transient.alertWing(title: name, detail: nil), CGFloat(batteries.count) * 46, 56), 190)
            return notch.width + 2 * (wing + Transient.alertChrome)
        case .volume, .brightness:
            return notch.width + 190
        }
    }

    private func baseSize(prefs: Preferences, live: LiveContext, isDropTarget: Bool) -> CGSize {
        if editing { return editSize }
        if showsVoice {
            let phase = VoiceService.shared.phase
            let extra: CGFloat = phase.isConfirm ? 66 : (phase.isIdle ? 0 : 30)
            return CGSize(width: max(notchSize.width + 300, 460), height: max(notchSize.height, 32) + extra)
        }
        if isDropTarget || fileDragNear {
            return CGSize(width: max(notchSize.width + 200, 380), height: max(notchSize.height, 32) + 92)
        }
        // An open island keeps its size; HUDs and alerts show along its top edge instead.
        if let transient, !isOpenPanel {
            switch transient.kind {
            case .alert(_, let title, let detail, _):
                if Transient.alertIsStacked(title: title, detail: detail) {
                    let wing = Transient.stackedWing(detail: detail)
                    // Wide enough for the line underneath too, so a long title isn't cut short.
                    let title = Transient.stackedTitleWidth(title)
                    return CGSize(width: min(max(notchSize.width + 2 * (wing + Transient.alertChrome), title), 640),
                                  height: max(notchSize.height, 32) + Transient.stackedLine + 6)
                }
                let wing = Transient.alertWing(title: title, detail: detail)
                return CGSize(width: notchSize.width + 2 * (wing + Transient.alertChrome), height: max(notchSize.height, 36))
            case .charging(let percent, let minutes):
                let wing = Transient.alertWing(title: "Charging  ", detail: Transient.chargingDetail(percent, minutes))
                return CGSize(width: notchSize.width + 2 * (wing + Transient.alertChrome), height: max(notchSize.height, 36))
            case .device(let name, _, let batteries):
                let left = Transient.alertWing(title: name, detail: nil)
                let right = CGFloat(batteries.count) * 46
                return CGSize(width: notchSize.width + 2 * (min(max(left, right, 56), 190) + Transient.alertChrome),
                              height: max(notchSize.height, 36))
            default: break
            }
            return CGSize(width: notchSize.width + 190, height: max(notchSize.height, 36))
        }
        if pagePrompt != nil, !isOpenPanel { return PagePrompt.size(notch: notchSize) }
        if let agentCard, !isOpenPanel { return AgentStyle.cardSize(agentCard.kind, notch: notchSize) }
        let customs = prefs.customWidgets
        if let moment {
            let items = shown(moment.canvas(prefs.design), prefs: prefs, live: live)
            return CanvasGeometry.size(of: items, notch: notchSize, physical: hasPhysicalNotch, customs: customs, open: false)
        }
        let resting = restingShown(prefs: prefs, live: live)
        let rest = CanvasGeometry.size(of: resting, notch: notchSize, physical: hasPhysicalNotch, customs: customs, open: false)
        switch mode {
        case .collapsed:
            if agentsTakeOver(prefs: prefs, live: live) {
                return CGSize(width: notchSize.width + 2 * (AgentStyle.takeoverWing(prefs.agentsWing) + Transient.alertChrome), height: max(notchSize.height, 32))
            }
            if let a = takeover(prefs: prefs) {
                return CGSize(width: notchSize.width + 2 * (Self.activityWing(a) + Transient.alertChrome),
                              height: max(notchSize.height, 32))
            }
            return rest
        case .activity:
            return CGSize(width: max(notchSize.width + 200, 380), height: max(notchSize.height, 32) + 112)
        case .agents:
            return AgentStyle.listSize(rows: AgentCenter.shared.ledger.sessions.count, notch: notchSize)
        case .peek:
            // While music plays, the music Glance; otherwise the resting island plus
            // whatever is arranged on the Hover canvas.
            let items = musicGlance(prefs: prefs, live: live) ?? (resting + hoverShown(resting: resting, prefs: prefs, live: live))
            return CanvasGeometry.size(of: items, notch: notchSize, physical: hasPhysicalNotch, customs: customs, open: false)
        case .controls:
            let items = shown(prefs.design.controls, prefs: prefs, live: live)
            return CanvasGeometry.size(of: items, notch: notchSize, physical: hasPhysicalNotch, customs: customs, open: false)
        case .expanded:
            let items = currentPage(prefs: prefs).map { shown($0, prefs: prefs, live: live) } ?? []
            return CanvasGeometry.size(of: items, notch: notchSize, physical: hasPhysicalNotch, customs: customs, open: true)
        }
    }

    /// Whether what's open right now should stay a while after the pointer leaves
    /// (Settings › Shelf › Keep open longer).
    func lingers(prefs: Preferences) -> Bool {
        switch mode {
        case .controls: return prefs.lingerItems.contains("controls")
        case .expanded:
            guard let page = currentPage(prefs: prefs) else { return false }
            return page.placements.contains { prefs.lingerItems.contains($0.item.token) }
        default: return false
        }
    }

    /// The island is open as a panel (a page, Controls, an activity): transients show
    /// inside it, along the camera row, instead of replacing it.
    var isOpenPanel: Bool { [.expanded, .controls, .activity, .agents].contains(mode) && !editing }

    // MARK: live activities

    /// The activity that has taken over the resting island, if any.
    func takeover(prefs: Preferences) -> LiveActivity? {
        guard prefs.liveActivitiesTakeOver, !editing else { return nil }
        // Placed on the resting island as a part instead? Then it lives there, not here.
        if prefs.design.resting.contains(.part(.liveActivity)) { return nil }
        return ActivityCenter.shared.top
    }

    /// How things share the resting island: nothing hides anything else.
    /// - Agents alone: their count takes both wings (working on the left, waiting or done on the right).
    /// - Agents with music, a timer or anything you placed: a small agents badge joins them, on
    ///   the side with more room. Music keeps its place.
    /// - Needing you still opens a card over everything, unless it's a quiet time.
    func agentsTakeOver(prefs: Preferences, live: LiveContext, resting: IslandCanvas? = nil) -> Bool {
        let resting = resting ?? prefs.design.resting
        guard live.hasAgents, !editing, !resting.contains(.part(.agents)) else { return false }
        return shown(resting, prefs: prefs, live: live).isEmpty && takeover(prefs: prefs) == nil
    }

    /// The badge's identity stays the same, so it doesn't re-animate on every change.
    static let agentsBadgeID = UUID(uuidString: "A6E17500-0000-4000-8000-000000000001")!

    /// The resting island's items, plus the agents badge when agents are active beside
    /// something else.
    func restingShown(prefs: Preferences, live: LiveContext, resting: IslandCanvas? = nil) -> [Placement] {
        let resting = resting ?? prefs.design.resting
        let items = shown(resting, prefs: prefs, live: live)
        guard live.hasAgents, !editing, !items.isEmpty, !resting.contains(.part(.agents)) else { return items }
        if live.showMusic, let music = musicWithAgents(items, prefs: prefs) { return music }
        return items + [agentsBadge(beside: items, prefs: prefs)]
    }

    static let previousID = UUID(uuidString: "A6E17500-0000-4000-8000-000000000002")!
    static let nextID = UUID(uuidString: "A6E17500-0000-4000-8000-000000000003")!

    /// Music on the resting island and agents at work: the island has to grow for the agents'
    /// ring, so the room is used. The ring sits beside the album art; the other side gets
    /// previous · play/pause · next. Only for a resting island of plain music controls; any
    /// other arrangement keeps itself and gains the badge.
    private func musicWithAgents(_ items: [Placement], prefs: Preferences) -> [Placement]? {
        let music: Set<Item> = [.part(.artwork), .part(.playPause), .part(.previous), .part(.next)]
        guard items.allSatisfy({ music.contains($0.item) }),
              let art = items.first(where: { $0.item == .part(.artwork) }) else { return nil }
        let artSide: CGFloat = art.x < 0 ? -1 : 1
        func id(_ item: Item, _ fallback: UUID) -> UUID { items.first { $0.item == item }?.id ?? fallback }

        // Each wing is listed from the camera outward.
        var near = CanvasGeometry.wing([.part(.artwork), .part(.agents)], side: artSide, notch: notchSize)
        let controls: [Item] = artSide < 0 ? [.part(.previous), .part(.playPause), .part(.next)]
                                           : [.part(.next), .part(.playPause), .part(.previous)]
        var far = CanvasGeometry.wing(controls, side: -artSide, notch: notchSize)
        // Outer edges line up, so neither side ends in an empty strip: the ring and the last
        // control are pinned to the outside.
        let nearEdge = near.map { abs($0.x) + $0.size(customs: []).width / 2 }.max() ?? 0
        let farEdge = far.map { abs($0.x) + $0.size(customs: []).width / 2 }.max() ?? 0
        let outer = max(nearEdge, farEdge)
        if farEdge < outer { for i in far.indices { far[i].x -= artSide * (outer - farEdge) } }
        // The album art sits midway between the camera and the ring, not pushed up against it.
        if let r = near.firstIndex(where: { $0.item == .part(.agents) }),
           let a = near.firstIndex(where: { $0.item == .part(.artwork) }) {
            let ringWidth = near[r].size(customs: []).width
            near[r].x = artSide * (outer - ringWidth / 2)
            let camera = notchSize.width / 2 + CanvasGeometry.cameraClearance
            near[a].x = artSide * ((camera + outer - ringWidth) / 2)
        }

        let bar = CanvasGeometry.bar(notchSize)
        var all = near + far
        for i in all.indices {
            all[i].y = bar / 2
            switch all[i].item {
            case .part(.artwork): all[i].id = art.id
            case .part(.agents): all[i].id = Self.agentsBadgeID
            case .part(.playPause): all[i].id = id(.part(.playPause), UUID())
            case .part(.previous): all[i].id = id(.part(.previous), Self.previousID)
            case .part(.next): all[i].id = id(.part(.next), Self.nextID)
            default: break
            }
        }
        return CanvasGeometry.resolved(all, notch: notchSize, physical: hasPhysicalNotch, customs: prefs.customWidgets)
    }

    /// The agents badge, in the top row just outside `items`, on the side with more room.
    private func agentsBadge(beside items: [Placement], prefs: Preferences) -> Placement {
        let customs = prefs.customWidgets
        let left = items.map { -$0.frame(customs: customs).minX }.max() ?? 0
        let right = items.map { $0.frame(customs: customs).maxX }.max() ?? 0
        let side: CGFloat = left < right ? -1 : 1
        let width = Item.part(.agents).baseSize(customs: customs).width
        var badge = Placement(item: .part(.agents), x: side * (max(left, right, notchSize.width / 2) + 8 + width / 2),
                              y: CanvasGeometry.bar(notchSize) / 2)
        badge.id = Self.agentsBadgeID
        return badge
    }

    /// Shows an agent's card; results go by themselves, a request stays until it's answered.
    func showAgentCard(_ card: AgentCard) {
        agentCardWork?.cancel()
        // Another kind of card (a result, a request) doesn't lose the folded wait.
        if card.halts || foldedWait?.session.id == card.session.id { foldedWait = nil }
        if card.halts { closedWaits.remove(ClosedWait(session: card.session.id, decision: card.kind == .result(.needsDecision))) }
        withAnimation(.island) { agentCard = card }
        // A request stays until it's answered. A card for something that halts the agent stays
        // until it clears, but folds into the waiting count after a minute (one shot).
        if card.halts { scheduleFold(card.id, after: Self.foldDelay); return }
        let stay: TimeInterval? = card.kind == .approval ? nil : (card.kind == .done || card.kind == .result(.success) ? 9 : 14)
        guard let stay else { return }
        scheduleCardDismiss(card.id, after: stay)
    }

    private func scheduleFold(_ id: UUID, after delay: TimeInterval) {
        agentCardWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let card = self.agentCard, card.id == id else { return }
            // Not while you're reading it.
            if self.pointerInside() { self.scheduleFold(id, after: 2); return }
            self.foldedWait = card
            withAnimation(.island) { self.agentCard = nil }
        }
        agentCardWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Hover or click on the island while a wait card is folded: show it again, for a full
    /// minute. False when there is nothing folded (or its wait has cleared meanwhile).
    /// `fallback` names the oldest still-waiting session that isn't in the given set, for when
    /// the folded card itself was lost. A hover shows it only briefly; a click, a full minute.
    @discardableResult
    func unfoldWait(byHover: Bool = false, stillWaiting: (String) -> Bool,
                    fallback: (_ excluding: Set<String>) -> AgentCard? = { _ in nil }) -> Bool {
        guard agentCard == nil, !isOpenPanel else { return false }
        var found = foldedWait
        if let f = found, !stillWaiting(f.session.id) { foldedWait = nil; found = nil }
        guard let card = found ?? fallback(closedWaitSessions) else { return false }
        showAgentCard(card)
        if byHover { scheduleFold(card.id, after: Self.hoverRefold) }
        return true
    }
    private func scheduleCardDismiss(_ id: UUID, after delay: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.agentCard?.id == id else { return }
            // Not while you're reading it.
            if self.pointerInside() { self.scheduleCardDismiss(id, after: 2); return }
            withAnimation(.island) { self.agentCard = nil }
        }
        agentCardWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func showPagePrompt(_ prompt: PagePrompt) {
        pagePromptWork?.cancel()
        withAnimation(.island) {
            mode = .collapsed
            pagePrompt = prompt
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pagePrompt?.id == prompt.id else { return }
            if self.pointerInside() { self.showPagePromptLater(prompt); return }
            withAnimation(.island) { self.pagePrompt = nil }
        }
        pagePromptWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func showPagePromptLater(_ prompt: PagePrompt) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pagePrompt?.id == prompt.id else { return }
            if self.pointerInside() { self.showPagePromptLater(prompt); return }
            withAnimation(.island) { self.pagePrompt = nil }
        }
        pagePromptWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func dismissPagePrompt() {
        pagePromptWork?.cancel()
        withAnimation(.island) { pagePrompt = nil }
    }

    /// The session's wait is over: a wait card for it goes.
    func dismissAgentCard(session key: String) {
        if let f = foldedWait, f.session.id == key, f.kind == .question { foldedWait = nil }
        closedWaits.remove(ClosedWait(session: key, decision: false))
        guard let card = agentCard, card.kind == .question, card.session.id == key else { return }
        agentCardWork?.cancel()
        withAnimation(.island) { agentCard = nil }
    }

    /// A needs-decision notice is over (put away, a new prompt, the session or its app ended):
    /// its folded card and its open card go. A wait card of the same session stays.
    func dismissDecisionCard(session key: String) {
        if let f = foldedWait, f.session.id == key, f.kind == .result(.needsDecision) { foldedWait = nil }
        closedWaits.remove(ClosedWait(session: key, decision: true))
        guard let card = agentCard, card.kind == .result(.needsDecision), card.session.id == key else { return }
        agentCardWork?.cancel()
        withAnimation(.island) { agentCard = nil }
    }

    func dismissAgentCard(_ id: UUID? = nil) {
        guard let card = agentCard, id == nil || card.id == id || card.approvalID == id else { return }
        if card.halts { closedWaits.insert(ClosedWait(session: card.session.id, decision: card.kind == .result(.needsDecision))) }
        if foldedWait?.session.id == card.session.id { foldedWait = nil }
        agentCardWork?.cancel()
        withAnimation(.island) { agentCard = nil }
    }

    /// Wing width for an activity's compact view: room for its value, nothing more.
    static func activityWing(_ a: LiveActivity) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let text = ceil((a.value as NSString).size(withAttributes: [.font: font]).width * 1.05)
        return min(max(text + 18, 52), 120)
    }

    // MARK: folding away

    /// Set by the controller: is the pointer over this island right now?
    var pointerInside: () -> Bool = { false }
    private var collapseWork: DispatchWorkItem?

    func cancelCollapse() { collapseWork?.cancel(); collapseWork = nil }

    /// Folds the island away once the pointer has really gone — never while a mouse
    /// button is held (a drag in or out of the shelf), a file is being dragged near, or
    /// the pointer is back over the island.
    func scheduleCollapse(after delay: Double, prefs: Preferences = .shared) {
        collapseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode != .collapsed, !self.editing else { return }
            if NSEvent.pressedMouseButtons != 0 || self.fileDragNear {
                self.scheduleCollapse(after: 0.3, prefs: prefs)
            } else if self.pointerInside() {
                self.scheduleCollapse(after: self.lingers(prefs: prefs) ? prefs.lingerTime : max(prefs.hoverGrace, 0.3), prefs: prefs)
            } else {
                withAnimation(self.mode == .peek ? .hover : .island) { self.mode = .collapsed }
            }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: transients

    func present(_ t: Transient) {
        // While quiet, levels you're changing still show; everything else waits.
        if quiet != nil {
            switch t.kind {
            case .volume, .brightness: break
            default: held.append(t); return
            }
        }
        transientWork?.cancel()
        withAnimation(.island) { transient = t }
        Self.announce(t)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.transient?.id == t.id else { return }
            withAnimation(.island) { self.transient = nil }
        }
        transientWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + t.duration, execute: work)
    }

    /// VoiceOver reads alerts out as they appear; level HUDs are left to the slider sound.
    private static func announce(_ t: Transient) {
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        let text: String
        switch t.kind {
        case .alert(_, let title, let detail, _):
            let name = t.target == nil ? title : String(title.dropLast(Transient.opensMarker.count))
            text = [name, detail].compactMap { $0 }.joined(separator: ", ") + (t.target == nil ? "" : ". Click the island to see more.")
        case .device(let name, _, let batteries):
            text = ([name + " connected"] + batteries.map { "\($0.label.isEmpty ? "" : $0.label + " ")\($0.percent) percent" }).joined(separator: ", ")
        case .charging(let percent, _): text = "Charging, \(percent) percent"
        default: return
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// The side the page now showing came in from: it follows your fingers on a swipe, and
    /// otherwise comes from the side of the page you went to (a dot to the right: from the right).
    @Published var pageEdge: Edge = .trailing
    /// The Shelf showing its clipboard history instead of files.
    @Published var shelfShowsClips = false
    /// Set by a swipe just before it turns the page: the side the fingers came from.
    var swipeEdge: Edge?

    func cyclePage(forward: Bool, prefs: Preferences = .shared) {
        let count = prefs.shownPages.count
        guard count > 1 else { return }
        let next = forward ? (page + 1) % count : (page - 1 + count) % count
        pageEdge = swipeEdge ?? (forward ? .trailing : .leading)
        swipeEdge = nil
        withAnimation(.island) { page = next }
    }

    /// Straight to a page (its dot): it comes in from the side it's on.
    func show(page index: Int) {
        guard index != page else { return }
        pageEdge = index > page ? .trailing : .leading
        withAnimation(.island) { page = index }
    }

    /// Keeps the shown page legal after the layout changes.
    func clampPage(prefs: Preferences) {
        let count = prefs.shownPages.count
        if page >= count { withAnimation(.island) { page = max(count - 1, 0) } }
    }
}
