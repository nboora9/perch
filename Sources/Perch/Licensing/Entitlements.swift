import Foundation

/// Which side of the paywall a capability sits on.
enum Tier: String { case free, paid }

/// Everything Perch gates. Each capability declares its tier here and nowhere else, and is
/// checked where it *starts* (opening the editor, starting a timer, adding to the Shelf),
/// never by touching saved data: on a downgrade, features pause and data stays (P1-31).
///
/// Capabilities not listed are free. That is deliberate: anything already free must stay
/// free (RULES.md §8), so a feature only becomes paid by being added here on purpose.
///
/// PROVISIONAL: these tiers follow the proposal in docs/product/Perch Capability Map.html.
/// The free/paid map is decision P1-30 (week 3); until it is made, gating is switched off
/// in every build users receive (`LicensePolicy.enforced`).
enum Capability: String, CaseIterable, Identifiable {
    case layoutEditing
    case universalNowPlaying
    case timers
    case unlimitedShelf
    case deviceBatteries

    var id: String { rawValue }

    var tier: Tier {
        switch self {
        case .layoutEditing, .universalNowPlaying, .timers, .unlimitedShelf, .deviceBatteries: return .paid
        }
    }

    /// The one inline line a locked capability shows (no modal, no nag: RULES.md §8).
    var lockedLine: String {
        switch self {
        case .layoutEditing: return "Arranging the island freely is part of Perch."
        case .universalNowPlaying: return "Now Playing from every app is part of Perch. Music and Spotify stay free."
        case .timers: return "Timers and Pomodoro are part of Perch."
        case .unlimitedShelf: return "Perch Free keeps \(Self.freeShelfLimit) things on the Shelf. Perch keeps as many as you like."
        case .deviceBatteries: return "Battery for each AirPod, the case and your iPhone is part of Perch."
        }
    }

    /// Short name, for the island when something locked is tried.
    var title: String {
        switch self {
        case .layoutEditing: return "Layout editing"
        case .universalNowPlaying: return "Every app's Now Playing"
        case .timers: return "Timers"
        case .unlimitedShelf: return "Bigger Shelf"
        case .deviceBatteries: return "Device batteries"
        }
    }

    static let freeShelfLimit = 5
    /// Apps whose Now Playing is free at every tier.
    static let freeNowPlayingApps: Set<String> = ["com.apple.Music", "com.spotify.client"]
}

/// The three licence states (P1-12).
enum LicenseState: Equatable {
    case trial(until: Date)
    case free
    case licensed(License)

    static let trialLength: TimeInterval = 14 * 24 * 3600

    /// Works the state out from the facts. A valid licence always wins; otherwise the
    /// trial runs 14 days from its start, then Perch settles into Perch Free.
    static func resolve(trialStarted: Date?, now: Date, license: License?) -> LicenseState {
        if let license { return .licensed(license) }
        guard let start = trialStarted else { return .trial(until: now.addingTimeInterval(trialLength)) }
        let end = start.addingTimeInterval(trialLength)
        return now < end ? .trial(until: end) : .free
    }

    /// The single gate (P1-29). The trial is an override that allows everything.
    func allows(_ capability: Capability) -> Bool {
        switch self {
        case .trial, .licensed: return true
        case .free: return capability.tier == .free
        }
    }
}
