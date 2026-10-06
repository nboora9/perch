import Foundation

/// Which side of the paywall a capability sits on.
enum Tier: String { case free, paid }

/// Everything that's paid. The island itself is free (decision 12, 6 October 2026); the paid
/// tier is the AI layer, `Brand.intelligence`. Each capability declares its tier here and is
/// checked where it *starts*, never by touching saved data: on a downgrade, features pause
/// and data stays (P1-31).
///
/// Capabilities not listed are free, and anything already shipped free stays free
/// (RULES.md §8). `intelligence` is the placeholder for the AI features as they ship; nothing
/// in this build checks it yet. Gating is switched off in every build (`LicensePolicy.enforced`).
enum Capability: String, CaseIterable, Identifiable {
    case intelligence

    var id: String { rawValue }

    var tier: Tier {
        switch self {
        case .intelligence: return .paid
        }
    }

    /// The one inline line a locked capability shows (no modal, no nag: RULES.md §8).
    var lockedLine: String {
        switch self {
        case .intelligence: return "AI that understands and acts on your Mac is part of \(Brand.intelligence)."
        }
    }

    /// Short name, for the island when something locked is tried.
    var title: String {
        switch self {
        case .intelligence: return Brand.intelligence
        }
    }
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
