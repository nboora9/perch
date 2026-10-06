import AppKit
import EventKit
import SwiftUI

/// The welcome tour (P1-14, P1-15, P1-16). A small card under the notch teaches the island by
/// doing: each step moves on when the person actually does it. Then a starting layout, then
/// permissions one at a time, each with why and a live status.
final class Onboarding: ObservableObject {
    static let shared = Onboarding()

    enum Step: Int, CaseIterable {
        case hover, open, pages, controls, layout, accessibility, calendar, done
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
        withAnimation(.easeInOut(duration: 0.25)) { self.step = following }
        watchPermissions()
    }

    func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        poll?.invalidate()
        step = nil
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: layouts (P1-16)

    enum Preset: String, CaseIterable, Identifiable {
        case minimal, music, productive
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var detail: String {
            switch self {
            case .minimal: return "Just the notch, with music while it plays. Clock and calendar inside."
            case .music: return "Song and controls beside the camera; Now Playing, Smart Stack, Shelf."
            case .productive: return "Timers beside the camera; calendar, system and network, Shelf."
            }
        }
        var symbol: String {
            switch self {
            case .minimal: return "circle.dotted"
            case .music: return "music.note"
            case .productive: return "calendar.badge.clock"
            }
        }
        var compact: CompactLayout {
            switch self {
            case .minimal: return CompactLayout(leading: [.artwork], trailing: [.playPause], below: [])
            case .music: return CompactLayout(leading: [.artwork, .title], trailing: [.previous, .playPause, .next], below: [])
            case .productive: return CompactLayout(leading: [.liveActivity], trailing: [.battery], below: [])
            }
        }
        var layout: IslandLayout {
            switch self {
            case .minimal: return IslandLayout(pages: [IslandPage(tiles: [.clock]), IslandPage(tiles: [.calendar])])
            case .music: return IslandLayout(pages: [IslandPage(tiles: [.media]), IslandPage(tiles: [.smartStack]), IslandPage(tiles: [.shelf])])
            case .productive: return IslandLayout(pages: [IslandPage(tiles: [.calendar, .clock]), IslandPage(tiles: [.system, .network]), IslandPage(tiles: [.shelf])])
            }
        }
    }

    /// Applies a starting layout; the Controls, Glance and lock/unlock layouts are kept.
    func choose(_ preset: Preset) {
        var design = CanvasGeometry.design(compact: preset.compact, layout: preset.layout, customs: prefs.customWidgets)
        design.controls = prefs.design.controls
        design.hover = prefs.design.hover
        design.hoverMusic = prefs.design.hoverMusic
        design.unlock = prefs.design.unlock
        design.lock = prefs.design.lock
        prefs.layout = preset.layout
        prefs.design = design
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
        let size = NSSize(width: 400, height: 250)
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
                        "The island swells into a Glance: what's playing, the date, volume and time.")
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
                Text("Pick a starting layout").font(.headline)
                HStack(spacing: 8) {
                    ForEach(Onboarding.Preset.allCases) { preset in
                        Button { tour.choose(preset) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: preset.symbol).font(.system(size: 18))
                                Text(preset.title).font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help(preset.detail)
                    }
                }
                Text("Change anything later with Edit Island in the menu bar icon.")
                    .font(.caption).foregroundStyle(.white.opacity(0.6))
                if tour.isRerun {
                    Button("Keep My Current Layout") { tour.advance() }.buttonStyle(.plain).font(.caption).foregroundStyle(.blue)
                }
            }
        case .accessibility:
            permission(symbol: "keyboard", title: "Let \(Brand.name) handle the volume and brightness keys",
                       why: "\(Brand.name) shows the level on the island instead of the grey box, and your gestures and shortcuts work everywhere. It reads only those keys.",
                       granted: tour.accessibilityGranted, action: ("Open Accessibility Settings", tour.openAccessibility),
                       hint: "Switch on \(Brand.name) in the list. This card notices the moment you do.")
        case .calendar:
            permission(symbol: "calendar", title: "Show your next event?",
                       why: "The calendar widget and the Glance can show what's next. Events stay on your Mac.",
                       granted: tour.calendarStatus == .fullAccess, action: ("Allow Calendar", tour.allowCalendar), hint: nil)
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
