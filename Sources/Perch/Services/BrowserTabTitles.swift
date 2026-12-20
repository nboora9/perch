import AppKit
import ApplicationServices

/// The titles of a browser's open tabs, read through Accessibility (which Perch already has),
/// so web media can be told apart: a YouTube Music tab is music, a YouTube or Netflix tab is video.
/// Only titles are read, never pages or addresses, and nothing is kept beyond a short cache.
enum BrowserTabTitles {
    private static var cache: (key: String, at: Date, titles: [String])?
    /// When the current song was first asked about.
    private static var firstAsked: (key: String, at: Date)?

    /// How long a reading holds. A tab naming the song holds a minute. Without one, look again
    /// every second for the first few seconds (a tab's title catches up with the song a moment
    /// after it changes), then only every half minute: walking a browser's windows on every
    /// now-playing update cost more CPU than anything else Perch does.
    static func freshFor(matched: Bool, songAge: TimeInterval) -> TimeInterval {
        matched ? 60 : (songAge < 6 ? 1 : 30)
    }

    static func titles(of bundleID: String, track: String) -> [String] {
        let key = bundleID + "\u{1}" + track
        let now = Date()
        if firstAsked?.key != key { firstAsked = (key, now) }
        if let c = cache, c.key == key {
            let matched = c.titles.contains { $0.localizedCaseInsensitiveContains(track) }
            let fresh = freshFor(matched: matched, songAge: now.timeIntervalSince(firstAsked?.at ?? now))
            if now.timeIntervalSince(c.at) < fresh { return c.titles }
        }
        guard AXIsProcessTrusted() else { return [] }
        var out: [String] = []
        // Every running copy (a second profile runs as its own process).
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 0.25)
            var budget = 1500
            for window in children(root, attribute: kAXWindowsAttribute) {
                collect(window, depth: 0, budget: &budget, into: &out)
            }
        }
        cache = (key, Date(), out)
        return out
    }

    /// Window titles and tab titles (tabs are radio buttons or tabs in every browser's tab
    /// strip). Web content is skipped: it's large and holds no tab titles.
    private static func collect(_ e: AXUIElement, depth: Int, budget: inout Int, into out: inout [String]) {
        guard depth < 12, budget > 0 else { return }
        budget -= 1
        let role = string(e, kAXRoleAttribute) ?? ""
        if role == "AXWebArea" { return }
        if role == kAXWindowRole || role == kAXRadioButtonRole || role == "AXTab" || role == kAXButtonRole {
            if let t = string(e, kAXTitleAttribute), !t.isEmpty { out.append(t) }
            else if role != kAXButtonRole, let d = string(e, kAXDescriptionAttribute), !d.isEmpty { out.append(d) }
        }
        for child in children(e, attribute: kAXChildrenAttribute) {
            collect(child, depth: depth + 1, budget: &budget, into: &out)
        }
    }

    private static func children(_ e: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
