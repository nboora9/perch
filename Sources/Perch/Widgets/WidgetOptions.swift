import Foundation
import Combine

/// The few settings the Better widgets add. They live here, not in Preferences.
final class WidgetOptions: ObservableObject {
    static let shared = WidgetOptions()

    /// DEFAULT FOR UPGRADERS (decision 7): these start OFF for existing installs and ON for new
    /// ones. This list is the one place to change it. Clipboard is left out on purpose: its switch
    /// is the existing clipboard-history preference, so switching it off would silently stop the
    /// history upgraders already have. Add `.clipboard` here to include it anyway.
    static let featuresOffForUpgraders: [Feature] = [.focus, .meetingMode]

    /// Keys that only an install that has already run Perch can have. Not "layout" or "design":
    /// Preferences saves those itself while it is being created (page migrations), which happens
    /// before any launch code of ours, so on a new install they would look like an old one.
    /// "hasLaunchedBefore" is written by main.swift only after the first launch finished.
    static let existingInstallKeys = ["hasLaunchedBefore", "onboardingDone", "showNowPlaying", "compactLayout"]

    /// An install that has run Perch before, as opposed to a new install.
    static func isExistingInstall(defaults d: UserDefaults = .standard) -> Bool {
        existingInstallKeys.contains { d.object(forKey: $0) != nil }
    }

    private let d: UserDefaults

    @Published var focusUsesDoNotDisturb: Bool { didSet { d.set(focusUsesDoNotDisturb, forKey: "focusUsesDoNotDisturb") } }
    @Published var focusShortcutOn: String { didSet { d.set(focusShortcutOn, forKey: "focusShortcutOn") } }
    @Published var focusShortcutOff: String { didSet { d.set(focusShortcutOff, forKey: "focusShortcutOff") } }
    /// Bundle ids of apps whose copies are never recorded. App identifiers only, no clip content.
    @Published var clipboardExcludedApps: [String] { didSet { d.set(clipboardExcludedApps, forKey: "clipboardExcludedApps") } }

    init(defaults: UserDefaults = .standard) {
        d = defaults
        focusUsesDoNotDisturb = defaults.bool(forKey: "focusUsesDoNotDisturb")
        focusShortcutOn = defaults.string(forKey: "focusShortcutOn") ?? "Perch Do Not Disturb On"
        focusShortcutOff = defaults.string(forKey: "focusShortcutOff") ?? "Perch Do Not Disturb Off"
        clipboardExcludedApps = defaults.stringArray(forKey: "clipboardExcludedApps") ?? []
    }

    /// Once per install: an existing install gets `featuresOffForUpgraders` switched off; a new
    /// install changes nothing (everything on). Later choices stick. Part 2: call this first thing
    /// in `startServices`, as `applyDefaults(to: prefs, isExistingInstall: WidgetOptions.isExistingInstall())`.
    func applyDefaults(to prefs: Preferences, isExistingInstall: Bool,
                       features: [Feature] = WidgetOptions.featuresOffForUpgraders) {
        guard !d.bool(forKey: "widgetDefaultsApplied") else { return }
        d.set(true, forKey: "widgetDefaultsApplied")
        guard isExistingInstall else { return }
        for f in features { prefs.setOn(f, false) }
    }
}
