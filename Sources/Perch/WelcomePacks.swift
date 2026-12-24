import Foundation
import CoreGraphics

/// What a welcome pack touches, as plain values, so it can be tested without Preferences.
struct PackState: Equatable {
    var design: IslandDesign
    /// UserDefaults `ScreenTimeStyle.key` (nil: never set).
    var screenTimeStyle: String?
    var agentsWing: AgentWingStyle
    var featuresOff: [String]
}

/// Replace everything, or keep the user's pages and add the pack's missing ones.
enum PackMode { case replace, addMissing }

/// Saved with each apply, for the one-step undo. The design itself is saved under
/// `WelcomePacks.beforeKey` in the format the tour always used.
struct PackBefore: Codable, Equatable {
    var screenTimeStyle: String?
    var agentsWing: String
    /// Only the switches this apply turned on.
    var featuresTurnedOn: [String]
}

enum WelcomePacks {
    static let beforeKey = "designBeforeTour"
    static let beforeExtrasKey = "packBefore"
    static let appliedKey = "packAppliedDesign"

    // MARK: pure

    /// Is `current` what the last pack produced (or, with none, a fresh Standard)?
    static func isUntouched(_ current: IslandDesign, lastApplied: IslandDesign?) -> Bool {
        current.sameArrangement(as: lastApplied ?? Onboarding.Preset.standard.design(customs: []))
    }

    /// Ask before applying when the user has changed the layout or has custom widgets.
    static func needsAsk(current: IslandDesign, lastApplied: IslandDesign?, customs: [CustomWidget]) -> Bool {
        !isUntouched(current, lastApplied: lastApplied) || !customs.isEmpty
    }

    /// Why the ask is needed, so the wording is true in each case.
    enum AskReason: Equatable { case changedSincePack, customWidgetsOnly, neverApplied }

    static func askReason(current: IslandDesign, lastApplied: IslandDesign?, customs: [CustomWidget]) -> AskReason? {
        if isUntouched(current, lastApplied: lastApplied) { return customs.isEmpty ? nil : .customWidgetsOnly }
        return lastApplied != nil ? .changedSincePack : .neverApplied
    }

    static let replaceTitle = "Replace Everything"
    static let keepTitle = "Keep My Pages and Add the Missing Ones"
    static let undoHint = "You can undo this in Settings > Layout."

    /// The ask text, shared by the tour and Settings. Says only what is true for `reason`.
    static func askMessage(_ preset: Onboarding.Preset, reason: AskReason, hasCustoms: Bool) -> String {
        let why: String
        switch reason {
        case .changedSincePack: why = "You've changed your island since a pack was applied."
        case .customWidgetsOnly: why = "You have custom widgets of your own."
        case .neverApplied: why = "Your island is different from Perch's starting layout."
        }
        var replace = "\(replaceTitle) swaps your pages for \(preset.title)'s."
        if hasCustoms { replace += " Your custom widgets stay in Edit Island but lose their place on the island." }
        return "\(why) \(replace) \(keepTitle) removes nothing. \(undoHint)"
    }

    /// Is this page already on the island (hidden pages count)?
    static func isPresent(_ page: Onboarding.PageChoice, in design: IslandDesign) -> Bool {
        switch page {
        case .screenTime:
            return design.pages.contains { $0.contains(.tile(.rings)) && !$0.contains(.tile(.smartStack)) }
        case .smartStack: return design.pageIndex(containing: .tile(.smartStack)) != nil
        case .media: return design.pageIndex(containing: .tile(.media)) != nil
        case .shelf: return design.pageIndex(containing: .tile(.shelf)) != nil
        case .today: return design.pageIndex(containing: .tile(.today)) != nil
        case .calendar: return design.pageIndex(containing: .tile(.calendar)) != nil
        case .mac: return design.pageIndex(containing: .tile(.mac)) != nil
        case .vitals: return design.pageIndex(containing: .tile(.vitals)) != nil
        case .agents: return design.pageIndex(containing: .tile(.agents)) != nil
        }
    }

    /// The feature switch a page needs on, as its `Feature` raw value.
    static func featureKey(for page: Onboarding.PageChoice) -> String? {
        switch page {
        case .vitals: return Feature.vitals.rawValue
        case .mac: return Feature.mac.rawValue
        case .today: return Feature.today.rawValue
        case .agents: return Feature.agents.rawValue
        default: return nil
        }
    }

    /// The state after applying a pack, and what undo needs. Never reads or writes custom widgets.
    static func applied(_ preset: Onboarding.Preset, pages: [Onboarding.PageChoice], mode: PackMode,
                        to state: PackState, customs: [CustomWidget]) -> (state: PackState, before: PackBefore) {
        var new = state
        switch mode {
        case .replace:
            new.design = preset.design(pages: pages, customs: customs)
        case .addMissing:
            for page in pages where !isPresent(page, in: new.design) {
                new.design.addPage(page.canvas(customs: customs))
            }
        }
        new.screenTimeStyle = preset.screenTimeStyle.rawValue
        new.agentsWing = preset.agentsWing
        var turnedOn: [String] = []
        for page in pages {
            guard let key = featureKey(for: page), new.featuresOff.contains(key) else { continue }
            new.featuresOff.removeAll { $0 == key }
            if !turnedOn.contains(key) { turnedOn.append(key) }
        }
        let before = PackBefore(screenTimeStyle: state.screenTimeStyle, agentsWing: state.agentsWing.rawValue,
                                featuresTurnedOn: turnedOn)
        return (new, before)
    }

    /// Puts the saved layout back. `extras` nil (a save from before packs had them): design only.
    static func undone(_ state: PackState, before design: IslandDesign, extras: PackBefore?,
                       customs: [CustomWidget]) -> PackState {
        var s = state
        s.design = design.pruned(customs: customs)
        if let extras {
            s.screenTimeStyle = extras.screenTimeStyle
            if let wing = AgentWingStyle(rawValue: extras.agentsWing) { s.agentsWing = wing }
            for key in extras.featuresTurnedOn where !s.featuresOff.contains(key) { s.featuresOff.append(key) }
        }
        return s
    }

    // MARK: live (Preferences.shared + UserDefaults.standard; main thread)

    private static func decodeDesign(forKey key: String) -> IslandDesign? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(IslandDesign.self, from: data)
    }

    private static func currentState(_ prefs: Preferences) -> PackState {
        PackState(design: prefs.design,
                  screenTimeStyle: UserDefaults.standard.string(forKey: ScreenTimeStyle.key),
                  agentsWing: prefs.agentsWing, featuresOff: prefs.featuresOff)
    }

    private static func write(_ s: PackState, to prefs: Preferences) {
        prefs.design = s.design
        if let style = s.screenTimeStyle { UserDefaults.standard.set(style, forKey: ScreenTimeStyle.key) }
        else { UserDefaults.standard.removeObject(forKey: ScreenTimeStyle.key) }
        prefs.agentsWing = s.agentsWing
        prefs.featuresOff = s.featuresOff
    }

    /// True when applying a pack must ask first (changed layout or custom widgets).
    static var needsAskNow: Bool {
        let prefs = Preferences.shared
        return needsAsk(current: prefs.design, lastApplied: decodeDesign(forKey: appliedKey), customs: prefs.customWidgets)
    }

    /// The ask text for the layout as it is now; nil when no ask is needed.
    static func askMessageNow(_ preset: Onboarding.Preset) -> String? {
        let prefs = Preferences.shared
        guard let reason = askReason(current: prefs.design, lastApplied: decodeDesign(forKey: appliedKey),
                                     customs: prefs.customWidgets) else { return nil }
        return askMessage(preset, reason: reason, hasCustoms: !prefs.customWidgets.isEmpty)
    }

    /// What to save for undo. When a saved "before" exists and the island is unchanged since the last
    /// pack, the older saved layout is the user's own: keep it, and only add the switches this apply turned on.
    static func undoSave(savedDesign: IslandDesign?, savedExtras: PackBefore?, lastApplied: IslandDesign?,
                         current: PackState, before: PackBefore) -> (design: IslandDesign, extras: PackBefore?) {
        if let savedDesign, let lastApplied, current.design.sameArrangement(as: lastApplied) {
            guard var kept = savedExtras else { return (savedDesign, nil) }
            for key in before.featuresTurnedOn where !kept.featuresTurnedOn.contains(key) { kept.featuresTurnedOn.append(key) }
            return (savedDesign, kept)
        }
        return (current.design, before)
    }

    static func apply(_ preset: Onboarding.Preset, pages: [Onboarding.PageChoice], mode: PackMode, saveUndo: Bool = true) {
        let prefs = Preferences.shared
        let old = currentState(prefs)
        let (new, before) = applied(preset, pages: pages, mode: mode, to: old, customs: prefs.customWidgets)
        let defaults = UserDefaults.standard
        if saveUndo {
            let savedExtras = defaults.data(forKey: beforeExtrasKey).flatMap { try? JSONDecoder().decode(PackBefore.self, from: $0) }
            let save = undoSave(savedDesign: decodeDesign(forKey: beforeKey), savedExtras: savedExtras,
                                lastApplied: decodeDesign(forKey: appliedKey), current: old, before: before)
            if let data = try? JSONEncoder().encode(save.design) { defaults.set(data, forKey: beforeKey) }
            if let extras = save.extras, let data = try? JSONEncoder().encode(extras) { defaults.set(data, forKey: beforeExtrasKey) }
            else { defaults.removeObject(forKey: beforeExtrasKey) }
        }
        write(new, to: prefs)
        if let data = try? JSONEncoder().encode(new.design) { defaults.set(data, forKey: appliedKey) }
    }

    static var canUndo: Bool { UserDefaults.standard.data(forKey: beforeKey) != nil }

    static func undo() {
        guard let design = decodeDesign(forKey: beforeKey) else { return }
        let prefs = Preferences.shared
        let defaults = UserDefaults.standard
        let extras = defaults.data(forKey: beforeExtrasKey).flatMap { try? JSONDecoder().decode(PackBefore.self, from: $0) }
        write(undone(currentState(prefs), before: design, extras: extras, customs: prefs.customWidgets), to: prefs)
        defaults.removeObject(forKey: beforeKey)
        defaults.removeObject(forKey: beforeExtrasKey)
        defaults.removeObject(forKey: appliedKey)
    }
}

extension IslandDesign {
    /// Same items in the same places on every canvas, ignoring ids (0.5 pt tolerance).
    func sameArrangement(as other: IslandDesign) -> Bool {
        func same(_ a: IslandCanvas, _ b: IslandCanvas) -> Bool {
            guard (a.hidden ?? false) == (b.hidden ?? false), a.placements.count == b.placements.count else { return false }
            func near(_ x: CGFloat?, _ y: CGFloat?) -> Bool {
                switch (x, y) {
                case (nil, nil): return true
                case let (x?, y?): return abs(x - y) <= 0.5
                default: return false
                }
            }
            return zip(a.placements, b.placements).allSatisfy { p, q in
                p.item == q.item && near(p.x, q.x) && near(p.y, q.y) && abs(p.scale - q.scale) <= 0.005
                    && near(p.w, q.w) && near(p.h, q.h)
            }
        }
        guard pages.count == other.pages.count else { return false }
        let pairs = [(resting, other.resting), (controls, other.controls), (hover, other.hover),
                     (unlock, other.unlock), (lock, other.lock), (hoverMusic, other.hoverMusic)]
        return pairs.allSatisfy { same($0, $1) } && zip(pages, other.pages).allSatisfy { same($0, $1) }
    }
}
