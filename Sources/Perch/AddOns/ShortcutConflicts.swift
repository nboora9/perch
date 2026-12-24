import AppKit
import Carbon.HIToolbox

/// The key combinations each add-on registers through `HotKeys`. Keep in step with the
/// `register` calls in WindowSnap, FinderNewFile and WindowSwitcher (a test checks that
/// every add-on with keys has entries; Finder cut uses an event tap, not a hot key).
extension AddOn {
    var hotKeyCombos: [HotKeys.Combo] {
        let ctrlOpt = HotKeys.control | HotKeys.option
        switch self {
        case .snapWindows:
            return [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Return]
                .map { HotKeys.Combo(key: $0, modifiers: ctrlOpt) }
        case .newFile:
            return [HotKeys.Combo(key: kVK_ANSI_N, modifiers: ctrlOpt)]
        case .windowSwitcher:
            return [HotKeys.Combo(key: kVK_Tab, modifiers: HotKeys.option),
                    HotKeys.Combo(key: kVK_Tab, modifiers: HotKeys.option | HotKeys.shift)]
        case .finderCut, .mouseScroll, .quitLastWindow:
            return []
        }
    }
}

enum ShortcutConflicts {
    /// Add-ons that are running and have a shortcut Carbon refused. New text file registers
    /// only while Finder is in front, so it is listed only then.
    static func conflicts(failed: Set<HotKeys.Combo>, running: Set<AddOn>, finderInFront: Bool) -> Set<AddOn> {
        Set(running.filter { addOn in
            if addOn == .newFile && !finderInFront { return false }
            return addOn.hotKeyCombos.contains(where: failed.contains)
        })
    }

    static var finderIsInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }
}
