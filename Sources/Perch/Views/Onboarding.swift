import AppKit
import EventKit
import SwiftUI

/// The welcome tour (P1-14, P1-15, P1-16). A small card under the notch teaches the island by
/// doing: each step moves on when the person actually does it. Then a starting layout, then
/// permissions one at a time, each with why and a live status.
final class Onboarding: ObservableObject {
    static let shared = Onboarding()

    enum Step: Int, CaseIterable {
        case hover, open, pages, controls, layout, accessibility, calendar, addons, done
    }

    @Published private(set) var step: Step?
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var calendarStatus = EKEventStore.authorizationStatus(for: .event)
    /// A re-run (from Settings) offers to keep the current layout.
    private(set) var isRerun = false

    private(set) var panel: NSPanel?
    private var poll: Timer?
    private let prefs = Preferences.shared
    private static let doneKey = "onboardingDone"

    static var hasRun: Bool { UserDefaults.standard.bool(forKey: doneKey) }
    /// Someone has arranged pages already: the tour mustn't replace them without asking.
    static var hasCustomLayout: Bool { Preferences.shared.design.pages.count > 1 }

    func start(rerun: Bool = false) {
        isRerun = rerun
        step = .hover
        show()
    }

    /// Called for every action Perch performs; the tour moves on when it's the one it asked for.
    func saw(_ action: PerchAction) {
        guard let step else { return }
        let next: Bool
        switch step {
        case .hover: next = action == .peek
        case .open: next = action == .openIsland || action == .toggleIsland
        case .pages: next = action == .nextPage || action == .previousPage
        case .controls: next = action == .showControls
        default: next = false
        }
        if next { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.advance() } }
    }

    func advance() {
        guard let step else { return }
        guard let following = Step(rawValue: step.rawValue + 1) else { finish(); return }
        // Skip a permission step that's already settled.
        if following == .accessibility, AXIsProcessTrusted() { self.step = .accessibility; advance(); return }
        if following == .calendar, EKEventStore.authorizationStatus(for: .event) != .notDetermined { self.step = .calendar; advance(); return }
        // The Standard pack is picked to begin with: Continue is enough.
        if following == .layout, picked == nil { pick(.standard) }
        withAnimation(.easeInOut(duration: 0.25)) { self.step = following }
        watchPermissions()
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        poll?.invalidate()
        step = nil
        panel?.orderOut(nil)
        panel = nil
        if editWhenDone {
            editWhenDone = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.onEditIsland?() }
        }
    }

    // MARK: layouts (P1-16)

    /// A page the tour can put on the island. Each is the page as Perch designs it.
    enum PageChoice: String, CaseIterable, Identifiable {
        case media, shelf, today, screenTime, smartStack, calendar, mac, vitals, agents
        var id: String { rawValue }
        var title: String {
            switch self {
            case .media: return "Music"
            case .shelf: return "Shelf"
            case .today: return "Today"
            case .smartStack: return "Smart Stack"
            case .calendar: return "Calendar"
            case .mac: return "Your Mac"
            case .vitals: return "Vitals"
            case .screenTime: return "Screen Time"
            case .agents: return "AI Agents"
            }
        }
        var symbol: String {
            switch self {
            case .media: return "music.note"
            case .shelf: return "tray.full"
            case .today: return "sun.max.fill"
            case .smartStack: return "square.stack.fill"
            case .calendar: return "calendar"
            case .mac: return "laptopcomputer"
            case .vitals: return "waveform.path.ecg"
            case .screenTime: return "hourglass"
            case .agents: return "sparkles"
            }
        }
        func canvas(customs: [CustomWidget]) -> IslandCanvas {
            switch self {
            // Music a little smaller than its natural size, under the camera: the Standard's.
            case .media: return IslandCanvas(placements: [Placement(item: .tile(.media), x: 0, y: 112.41, scale: 0.8134)])
            case .screenTime: return CanvasGeometry.screenTimePages([CanvasGeometry.page(from: [.rings], customs: customs)])[0]
            case .agents: return CanvasGeometry.fullPage(.agents)
            case .shelf: return CanvasGeometry.page(from: [.shelf], customs: customs)
            case .today: return CanvasGeometry.fullPage(.today)
            case .smartStack: return CanvasGeometry.page(from: [.smartStack, .rings], customs: customs)
            case .calendar: return CanvasGeometry.page(from: [.calendar, .clock], customs: customs)
            case .mac: return CanvasGeometry.fullPage(.mac)
            case .vitals: return CanvasGeometry.fullPage(.vitals)
            }
        }
    }

    /// The welcome packs: a whole island to start from (its pages in order, what rests
    /// beside the camera, what a hover shows, music, lock and unlock, Controls) for one
    /// kind of person. Standard is Perch as its makers use it; Your Own starts empty for
    /// building by drag and drop. Any page can then be added or taken away.
    enum Preset: String, CaseIterable, Identifiable {
        case standard, music, builder, focus, minimal, scratch
        var id: String { rawValue }
        var title: String {
            switch self {
            case .standard: return "Standard"
            case .music: return "Music"
            case .builder: return "Developer"
            case .focus: return "Focus"
            case .minimal: return "Minimal"
            case .scratch: return "Your Own"
            }
        }
        var detail: String {
            switch self {
            case .standard: return "Perch as we use it: music, the Shelf, Today, Screen Time, your Mac, Vitals and AI Agents."
            case .music: return "For music and making things: the song and its controls beside the camera, the Shelf for files, your day, your calendar, and screen time as rings."
            case .builder: return "For building with AI: your agents first and what they're doing beside the camera, then Vitals and your Mac, Today, the Shelf and music."
            case .focus: return "For students and deep work: Today first, your calendar, your screen time against a goal, the Smart Stack and music."
            case .minimal: return "Quiet and small: Today, music, your calendar and screen time. Only the song or clock beside the camera."
            case .scratch: return "Start empty and drag in only what you want. Edit Island opens when the tour ends."
            }
        }
        var symbol: String {
            switch self {
            case .standard: return "sparkles"
            case .music: return "music.note"
            case .minimal: return "circle.dotted"
            case .builder: return "chevron.left.forwardslash.chevron.right"
            case .focus: return "graduationcap.fill"
            case .scratch: return "square.dashed"
            }
        }
        var pages: [PageChoice] {
            switch self {
            case .standard: return [.media, .shelf, .today, .screenTime, .mac, .vitals, .agents]
            case .music: return [.media, .shelf, .today, .screenTime, .calendar]
            case .builder: return [.agents, .vitals, .mac, .today, .shelf, .media]
            case .focus: return [.today, .calendar, .screenTime, .smartStack, .media]
            case .minimal: return [.today, .media, .calendar, .screenTime]
            case .scratch: return []
            }
        }
        /// How much the Screen Time page shows, and what sits beside the camera while agents work.
        var screenTimeStyle: ScreenTimeStyle {
            switch self { case .music: return .rings; case .focus: return .detailed; default: return .summary }
        }
        var agentsWing: AgentWingStyle {
            switch self { case .builder: return .words; case .minimal: return .nothing; default: return .bird }
        }

        /// The whole island for this pack, with these pages (in the pack's order).
        func design(pages chosen: [PageChoice], customs: [CustomWidget]) -> IslandDesign {
            var d = IslandDesign(resting: CanvasGeometry.defaultResting(),
                                 pages: chosen.map { $0.canvas(customs: customs) },
                                 controls: CanvasGeometry.defaultControls(),
                                 hover: CanvasGeometry.defaultHover())
            d.hoverMusic = CanvasGeometry.defaultHoverMusic()
            d.lock = CanvasGeometry.defaultLock()
            d.unlock = CanvasGeometry.defaultUnlock()
            switch self {
            case .music:
                d.resting = CanvasGeometry.resting(from: CompactLayout(leading: [.artwork, .title], trailing: [.previous, .playPause, .next], below: []),
                                                   customs: customs)
            case .scratch:
                // Nothing beside the camera and nothing on hover: one empty page to build on.
                d.resting = IslandCanvas(placements: [])
                d.hover = IslandCanvas(placements: [])
                if d.pages.isEmpty { d.pages = [IslandCanvas(placements: [])] }
            default:
                break
            }
            return d
        }

        func design(customs: [CustomWidget]) -> IslandDesign { design(pages: pages, customs: customs) }
    }

    /// The style and pages picked on the layout step. Nothing changes until it's confirmed.
    @Published var picked: Preset?
    @Published var pickedPages: [PageChoice] = []

    /// True while the card asks how to apply a pack onto a layout the user has changed.
    @Published var askingPack = false

    func pick(_ preset: Preset) {
        askingPack = false
        picked = preset
        pickedPages = preset.pages
    }

    func toggle(_ page: PageChoice) {
        askingPack = false
        if let i = pickedPages.firstIndex(of: page) { pickedPages.remove(at: i) }
        // In the style's order when it has one, else after the rest.
        else { pickedPages.append(page); let order = (picked?.pages ?? []) + PageChoice.allCases
               pickedPages.sort { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! } }
    }

    /// Opens Edit Island; set by the app, used after "Your Own".
    var onEditIsland: (() -> Void)?
    private var editWhenDone = false

    /// Applies the picked pack: the whole island, its pages, and its Screen Time and agents
    /// styles. The layout before is saved, so a wrong pick can be undone (Settings › Layout).
    func applyPicked() {
        guard let preset = picked, preset == .scratch || !pickedPages.isEmpty else { return }
        // A changed layout or custom widgets: ask first, inside the card. Nothing is written yet.
        if WelcomePacks.needsAskNow { askingPack = true; return }
        confirmPack(.replace)
    }

    /// Applies the picked pack in the chosen mode, then moves on.
    func confirmPack(_ mode: PackMode) {
        guard let preset = picked, preset == .scratch || !pickedPages.isEmpty else { return }
        askingPack = false
        WelcomePacks.apply(preset, pages: pickedPages, mode: mode)
        editWhenDone = preset == .scratch
        advance()
    }

    // MARK: permissions (P1-15)

    func openAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func allowCalendar() {
        EKEventStore().requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.calendarStatus = EKEventStore.authorizationStatus(for: .event) }
        }
    }

    /// While a permission step is showing, its status updates the moment it changes.
    private func watchPermissions() {
        poll?.invalidate()
        guard step == .accessibility || step == .calendar else { return }
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let ax = AXIsProcessTrusted()
            if ax != self.accessibilityGranted { self.accessibilityGranted = ax }
            let cal = EKEventStore.authorizationStatus(for: .event)
            if cal != self.calendarStatus { self.calendarStatus = cal }
        }
        accessibilityGranted = AXIsProcessTrusted()
    }

    // MARK: the card

    private func show() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let size = NSSize(width: 400, height: 460)
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - 330 - size.height,
                           width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: OnboardingCard().environmentObject(self).environmentObject(prefs))
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

struct OnboardingCard: View {
    @EnvironmentObject var tour: Onboarding
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let step = tour.step {
                HStack {
                    Text(stepLabel(step)).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Button("Skip Tour") { tour.finish() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                content(step)
            }
        }
        .padding(18)
        .frame(width: 400, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
    }

    private func stepLabel(_ step: Onboarding.Step) -> String {
        "Welcome to \(Brand.name) · \(step.rawValue + 1) of \(Onboarding.Step.allCases.count)"
    }

    @ViewBuilder
    private func content(_ step: Onboarding.Step) -> some View {
        switch step {
        case .hover:
            instruction("cursorarrow.motionlines", "Rest the pointer on the notch",
                        "The island swells to show the date and the time, and the song while music plays.")
        case .open:
            instruction("cursorarrow.click", "Now click it",
                        "Or pull down on it with two fingers. The island opens into pages.")
        case .pages:
            instruction("hand.draw", "Swipe \(Preferences.shared.swipeRightForNext ? "right" : "left") with two fingers",
                        "On the open island, to go to the next page. The dots show where you are.")
        case .controls:
            instruction("switch.2", "Pull down on the right end of the notch",
                        "That's Controls: brightness, volume and keyboard light. Or press ⌃⌥C anywhere.")
        case .layout:
            VStack(alignment: .leading, spacing: 10) {
                Text("Pick a welcome pack").font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(Onboarding.Preset.allCases) { preset in
                        let on = tour.picked == preset
                        Button { withAnimation(.easeOut(duration: 0.15)) { tour.pick(preset) } } label: {
                            VStack(spacing: 5) {
                                Image(systemName: preset.symbol).font(.system(size: 16))
                                Text(preset.title).font(.caption.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(RoundedRectangle(cornerRadius: 11).fill(on ? Color.accentColor.opacity(0.35) : .white.opacity(0.08)))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Color.accentColor : .clear, lineWidth: 1.2))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(preset.detail)
                        .accessibilityLabel("\(preset.title) pack")
                        .accessibilityHint(preset.detail)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                    }
                }
                if let preset = tour.picked {
                    Text(preset.detail).font(.caption).foregroundStyle(.white.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("PAGES · CLICK TO ADD OR REMOVE").font(.system(size: 9, weight: .bold)).tracking(0.5)
                        .foregroundStyle(.white.opacity(0.45))
                    FlowChips(items: Onboarding.PageChoice.allCases) { page in
                        let on = tour.pickedPages.contains(page)
                        Button { withAnimation(.easeOut(duration: 0.15)) { tour.toggle(page) } } label: {
                            HStack(spacing: 4) {
                                Image(systemName: on ? "checkmark" : page.symbol).font(.system(size: 9, weight: .bold))
                                Text(page.title).font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 9).frame(height: 24)
                            .background(Capsule().fill(on ? Color.white.opacity(0.18) : .clear))
                            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                            .foregroundStyle(.white.opacity(on ? 1 : 0.6))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(page.title)
                        .accessibilityAddTraits(on ? [.isSelected] : [])
                    }
                }
                if tour.askingPack, let preset = tour.picked {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(WelcomePacks.askMessageNow(preset) ?? "")
                            .font(.caption).fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Button(WelcomePacks.replaceTitle) { tour.confirmPack(.replace) }
                                .accessibilityLabel("Replace everything with \(preset.title)")
                            Button(WelcomePacks.keepTitle) { tour.confirmPack(.addMissing) }
                                .keyboardShortcut(.defaultAction)
                                .accessibilityLabel("Keep my pages and add the missing ones")
                            Button("Cancel") { tour.askingPack = false }
                                .keyboardShortcut(.cancelAction)
                                .accessibilityLabel("Cancel, change nothing")
                        }
                        .controlSize(.small)
                    }
                } else {
                    HStack {
                        if tour.isRerun || Onboarding.hasCustomLayout {
                            Button("Keep My Current Layout") { tour.advance() }
                                .buttonStyle(.plain).font(.caption.weight(.semibold)).foregroundStyle(.blue)
                                .accessibilityLabel("Keep my current layout")
                        }
                        Spacer()
                        Button(tour.picked == .scratch ? "Start Empty" : "Use This Pack") { tour.applyPicked() }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                            .keyboardShortcut(.defaultAction)
                            .accessibilityLabel(tour.picked == .scratch ? "Start with an empty island" : "Use the \(tour.picked?.title ?? "") pack")
                            .disabled(tour.picked == nil || (tour.picked != .scratch && tour.pickedPages.isEmpty))
                    }
                }
                Text("Change anything later with Edit Island in the menu bar icon.")
                    .font(.caption).foregroundStyle(.white.opacity(0.5))
            }
        case .accessibility:
            permission(symbol: "keyboard", title: "Let \(Brand.name) handle the volume and brightness keys",
                       why: "\(Brand.name) shows the level on the island instead of the grey box, and your gestures and shortcuts work everywhere. It reads only those keys.",
                       granted: tour.accessibilityGranted, action: ("Open Accessibility Settings", tour.openAccessibility),
                       hint: "Switch on \(Brand.name) in the list. This card notices the moment you do.")
        case .calendar:
            permission(symbol: "calendar", title: "Show your next event?",
                       why: "Today and the calendar widget can show what's next, with Join for calls. Events stay on your Mac.",
                       granted: tour.calendarStatus == .fullAccess, action: ("Allow Calendar", tour.allowCalendar), hint: nil)
        case .addons:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 26)).foregroundStyle(.blue).frame(width: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Add-ons from Windows").font(.headline)
                        Text("Small tools for things that are easy on Windows. All off to begin with; switch on what you miss.")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(spacing: 2) {
                    ForEach(AddOn.allCases) { addOn in
                        HStack(spacing: 8) {
                            Image(systemName: addOn.symbol).font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white).frame(width: 22, height: 22)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(addOn.tint.gradient))
                            Text(addOn.title).font(.subheadline.weight(.medium)).lineLimit(1)
                            if let keys = addOn.keys {
                                Text(keys).font(.caption.monospaced()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Toggle("", isOn: Binding(get: { prefs.isOn(addOn) }, set: { prefs.setOn(addOn, $0) }))
                                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                                .accessibilityLabel(addOn.title)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(addOn.summary)
                    }
                }
                HStack {
                    Text("Change them any time in Settings › Add-ons.").font(.caption).foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Button("Continue") { tour.advance() }.buttonStyle(.borderedProminent).controlSize(.small)
                }
            }
        case .done:
            VStack(alignment: .leading, spacing: 10) {
                instruction("checkmark.circle.fill", "You're set",
                            "Settings and Edit Island are in the \(Brand.name) icon in the menu bar, near the clock.")
                Toggle("Start \(Brand.name) at login", isOn: $prefs.launchAtLogin).toggleStyle(.switch)
                HStack { Spacer(); Button("Finish") { tour.finish() }.buttonStyle(.borderedProminent) }
            }
        }
    }

    private func instruction(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(.blue).frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                if tour.step.map({ $0.rawValue < Onboarding.Step.layout.rawValue }) ?? false {
                    Button("Skip this step") { tour.advance() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(.white.opacity(0.5)).padding(.top, 4)
                }
            }
        }
    }

    private func permission(symbol: String, title: String, why: String, granted: Bool,
                            action: (String, () -> Void), hint: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: granted ? "checkmark.circle.fill" : symbol)
                    .font(.system(size: 26)).foregroundStyle(granted ? .green : .blue).frame(width: 34)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(why).font(.subheadline).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                    if let hint, !granted { Text(hint).font(.caption).foregroundStyle(.white.opacity(0.5)) }
                }
            }
            HStack {
                Button(granted ? "Continue" : "Not Now") { tour.advance() }.buttonStyle(.plain).foregroundStyle(.white.opacity(0.7))
                Spacer()
                if !granted { Button(action.0, action: action.1).buttonStyle(.borderedProminent) }
                else { Text("Allowed").foregroundStyle(.green).font(.subheadline.weight(.semibold)) }
            }
        }
    }
}

/// Chips that wrap onto as many lines as they need.
struct FlowChips<Item: Hashable, Chip: View>: View {
    let items: [Item]
    @ViewBuilder let chip: (Item) -> Chip

    var body: some View {
        FlowLayout(spacing: 6) { ForEach(items, id: \.self) { chip($0) } }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? 360, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in rows(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return (points, CGSize(width: maxX, height: y + rowH))
    }
}
