import SwiftUI
import Combine

/// A background service behind one of the Better widgets. `isRunning` is false whenever
/// its feature is off: no timers, observers or listeners.
protocol WidgetService: AnyObject {
    var isRunning: Bool { get }
}

// MARK: - Privacy while sharing

/// While the screen is shared or recorded the island steps aside. If you call it back, personal
/// content (clipboard text, calendar titles, a call's title) is replaced with a line.
enum PersonalShield {
    static let text = "Hidden while you share your screen"

    /// Only sharing hides it; full-screen quiet steps aside like any other widget.
    static func hides(_ quiet: IslandState.Quiet?) -> Bool { quiet == .sharing }
}

private struct PersonalModifier: ViewModifier {
    @EnvironmentObject var state: IslandState
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        if PersonalShield.hides(state.quiet) {
            VStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 16, weight: .semibold))
                Text(PersonalShield.text).islandLabel(.medium, size: 11).multilineTextAlignment(.center)
            }
            .foregroundStyle(.primary.opacity(0.6))
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(solid ? AnyShapeStyle(Color(white: 0.16)) : AnyShapeStyle(Color.primary.opacity(0.08))))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PersonalShield.text)
        } else {
            content
        }
    }
}

extension View {
    /// Marks a widget's content as personal: replaced while the screen is shared.
    func personal() -> some View { modifier(PersonalModifier()) }
}

// MARK: - Permission, asked in Perch's own words first

/// Ask in plain words first, then the system. Nothing here asks by itself: the system request
/// runs only after `continueTapped()`.
final class PermissionGate: ObservableObject {
    enum State: Equatable { case notAsked, explaining, granted, denied }

    @Published private(set) var state: State = .notAsked
    private let status: () -> Bool?
    private let requester: (@escaping (Bool) -> Void) -> Void

    /// `status`: true granted, false denied, nil not asked yet.
    init(status: @escaping () -> Bool?, requester: @escaping (@escaping (Bool) -> Void) -> Void) {
        self.status = status
        self.requester = requester
        refresh()
    }

    /// Re-reads the system's answer (for instance after the user changed it in Settings).
    func refresh() {
        switch status() {
        case true?: state = .granted
        case false?: state = .denied
        case nil: if state != .explaining { state = .notAsked }
        }
    }

    /// The user turned the option on: show Perch's reason. No system request yet.
    func begin() {
        refresh()
        if state == .notAsked { state = .explaining }
    }

    /// Continue: now the system asks.
    func continueTapped() {
        guard state == .explaining else { return }
        requester { [weak self] ok in
            let state: State = ok ? .granted : .denied
            if Thread.isMainThread { self?.state = state } else { DispatchQueue.main.async { self?.state = state } }
        }
    }

    func notNow() { if state == .explaining { state = .notAsked } }
}

/// The plain-words sheet for a `PermissionGate`: the reason, Continue, Not Now; and when denied,
/// one line and a way to Privacy Settings.
struct PermissionAsk: View {
    @ObservedObject var gate: PermissionGate
    let reason: String
    let deniedLine: String
    var settingsURL = "x-apple.systempreferences:com.apple.preference.security"

    var body: some View {
        switch gate.state {
        case .explaining:
            VStack(alignment: .leading, spacing: 8) {
                Text(reason).islandLabel(.medium, size: 11).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Continue") { gate.continueTapped() }
                    Button("Not Now") { gate.notNow() }
                }
            }
        case .denied:
            VStack(alignment: .leading, spacing: 6) {
                Text(deniedLine).islandLabel(.medium, size: 11).fixedSize(horizontal: false, vertical: true)
                Button("Open Privacy Settings") {
                    if let url = URL(string: settingsURL) { NSWorkspace.shared.open(url) }
                }
            }
        case .notAsked, .granted:
            EmptyView()
        }
    }
}

// MARK: - Which features are on

extension Preferences {
    /// Emits whether a feature is on, and again when that changes, so a service can start and
    /// stop itself. (`@Published` fires before the value lands, so this reads what it is sent.)
    func featureIsOn(_ f: Feature) -> AnyPublisher<Bool, Never> {
        let supported = f.isSupported && !f.comingSoon
        if f == .clipboard {
            return $clipboardHistory.map { supported && $0 }.removeDuplicates().eraseToAnyPublisher()
        }
        return $featuresOff.map { supported && !$0.contains(f.rawValue) }.removeDuplicates().eraseToAnyPublisher()
    }
}
