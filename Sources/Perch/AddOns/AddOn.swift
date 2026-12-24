import AppKit
import Combine
import SwiftUI

/// Small tools for things that are easy on Windows and awkward on a Mac. They aren't part of
/// the island, so each is an add-on: off until switched on (in the welcome tour or
/// Settings › Add-ons), and when off it runs nothing at all.
enum AddOn: String, CaseIterable, Identifiable {
    case finderCut, mouseScroll, quitLastWindow, snapWindows, newFile, windowSwitcher
    var id: String { rawValue }

    /// REQ-43: the one release switch. An add-on that isn't offered is hidden everywhere
    /// (Settings, the welcome tour, search, help) and never started, whatever `addonsOn`
    /// says; the saved value is left alone so it can return. Cut and paste files is held
    /// back for this release (it still fails hands-on checks in Finder).
    var isOffered: Bool { self != .finderCut }

    /// The add-ons on offer, in order. Use this, not `allCases`, wherever add-ons are listed or started.
    static var offered: [AddOn] { allCases.filter(\.isOffered) }

    var title: String {
        switch self {
        case .finderCut: return "Cut and paste files"
        case .mouseScroll: return "Mouse wheel scrolls its own way"
        case .quitLastWindow: return "Quit when the last window closes"
        case .snapWindows: return "Snap windows with the keyboard"
        case .newFile: return "New text file in Finder"
        case .windowSwitcher: return "Switch between windows"
        }
    }

    /// What it does, in a line.
    var summary: String {
        switch self {
        case .finderCut: return "In Finder, ⌘X then ⌘V moves files, as Ctrl+X and Ctrl+V do on Windows."
        case .mouseScroll: return "A mouse wheel scrolls the opposite way to the trackpad, so both feel right."
        case .quitLastWindow: return "Closing an app's last window quits it, like on Windows. Media players and Finder are left alone."
        case .snapWindows: return "⌃⌥← and ⌃⌥→ fill half the screen, ⌃⌥↑ and ⌃⌥↓ the top or bottom, ⌃⌥↩ all of it."
        case .newFile: return "⌃⌥N in a Finder window makes an empty text file there, ready to name."
        case .windowSwitcher: return "⌥Tab lists every open window, not just apps. Let go of ⌥ to switch."
        }
    }

    /// The keys it adds, shown beside its name.
    var keys: String? {
        switch self {
        case .finderCut: return "⌘X  ⌘V"
        case .mouseScroll, .quitLastWindow: return nil
        case .snapWindows: return "⌃⌥ arrows"
        case .newFile: return "⌃⌥N"
        case .windowSwitcher: return "⌥Tab"
        }
    }

    var symbol: String {
        switch self {
        case .finderCut: return "scissors"
        case .mouseScroll: return "computermouse.fill"
        case .quitLastWindow: return "xmark.app.fill"
        case .snapWindows: return "rectangle.split.2x1.fill"
        case .newFile: return "doc.badge.plus"
        case .windowSwitcher: return "rectangle.stack.fill"
        }
    }

    var tint: Color {
        switch self {
        case .finderCut: return PKTint.orange
        case .mouseScroll: return PKTint.teal
        case .quitLastWindow: return PKTint.red
        case .snapWindows: return PKTint.blue
        case .newFile: return PKTint.green
        case .windowSwitcher: return PKTint.purple
        }
    }

    /// What it needs from macOS beyond Accessibility, which every add-on uses.
    var needsFinderAutomation: Bool { self == .newFile }
}

extension Preferences {
    func isOn(_ addOn: AddOn) -> Bool { addonsOn.contains(addOn.rawValue) }

    func setOn(_ addOn: AddOn, _ on: Bool) {
        if on { if !addonsOn.contains(addOn.rawValue) { addonsOn.append(addOn.rawValue) } }
        else { addonsOn.removeAll { $0 == addOn.rawValue } }
    }
}

/// Starts and stops each add-on as it's switched on and off. Nothing runs for one that's off.
final class AddOnCenter: ObservableObject {
    static let shared = AddOnCenter()

    let finderCut = FinderCut()
    let mouseScroll = MouseScroll()
    let quitLastWindow = QuitOnLastWindow()
    let snapWindows = WindowSnap()
    let newFile = FinderNewFile()
    let windowSwitcher = WindowSwitcher()

    /// Which add-ons are running now (an add-on that's on but can't run yet, for want of
    /// Accessibility, isn't).
    @Published private(set) var running: Set<AddOn> = []

    private var subscription: AnyCancellable?
    private var axTimer: Timer?

    /// Shows a short message (the island, once the app has wired it up). Main thread.
    var notify: (_ title: String, _ detail: String) -> Void = { _, _ in }

    /// Whether Accessibility is granted; tests replace it.
    var isTrusted: () -> Bool = { AXIsProcessTrusted() }

    func start() {
        guard subscription == nil else { return }
        subscription = Preferences.shared.$addonsOn
            .map { Set($0.compactMap(AddOn.init(rawValue:))) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] wanted in self?.apply(wanted) }
    }

    /// Re-applies the switches, e.g. once Accessibility has been granted.
    func refresh() { apply(wantedProvider()) }

    /// The switches that are on; tests replace it.
    var wantedProvider: () -> Set<AddOn> = { Set(Preferences.shared.addonsOn.compactMap(AddOn.init(rawValue:))) }

    /// Tests replace starting and stopping, so no real tap or observer is ever made.
    var driver: ((AddOn, Bool) -> Void)?
    private var driven: Set<AddOn> = []

    private func apply(_ saved: Set<AddOn>) {
        let wanted = saved.filter(\.isOffered)   // REQ-43: a withheld add-on never starts
        let trusted = isTrusted()
        lastTrusted = trusted
        for addOn in AddOn.offered {
            let on = wanted.contains(addOn) && trusted
            if let driver { driver(addOn, on); if on { driven.insert(addOn) } else { driven.remove(addOn) }; continue }
            switch addOn {
            case .finderCut: on ? finderCut.start() : finderCut.stop()
            case .mouseScroll: on ? mouseScroll.start() : mouseScroll.stop()
            case .quitLastWindow: on ? quitLastWindow.start() : quitLastWindow.stop()
            case .snapWindows: on ? snapWindows.start() : snapWindows.stop()
            case .newFile: on ? newFile.start() : newFile.stop()
            case .windowSwitcher: on ? windowSwitcher.start() : windowSwitcher.stop()
            }
        }
        let now = Set(AddOn.offered.filter(isRunning))
        if now != running { running = now }
        updateWatching(wanted: wanted, trusted: trusted)
    }

    /// Notices Accessibility changing, as cheaply as possible. Nothing wanted: no timer, no
    /// observer. Wanted but not trusted: the 5 s re-check timer (it notices the grant). Wanted
    /// and trusted: no timer; the system's own "accessibility API changed" notification says
    /// when to look again (revoked, or toggled).
    private func updateWatching(wanted: Set<AddOn>, trusted: Bool) {
        if !wanted.isEmpty && !trusted {
            if axTimer == nil {
                axTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                    self?.recheckTrust()
                }
            }
        } else {
            axTimer?.invalidate(); axTimer = nil
        }
        if !wanted.isEmpty && trusted {
            if trustObserver == nil {
                trustObserver = DistributedNotificationCenter.default().addObserver(
                    forName: Self.trustNotification, object: nil, queue: .main
                ) { [weak self] _ in self?.trustNotificationArrived() }
            }
        } else {
            if let trustObserver { DistributedNotificationCenter.default().removeObserver(trustObserver) }
            trustObserver = nil
            pendingRecheck?.cancel(); pendingRecheck = nil
        }
    }

    static let trustNotification = Notification.Name("com.apple.accessibility.api")
    private var trustObserver: NSObjectProtocol?
    private var pendingRecheck: DispatchWorkItem?
    /// How long after the system's notification to look again (it fires before the answer settles).
    var recheckDelay: TimeInterval = 0.5

    /// Whether the 5 s re-check timer exists (tests).
    var isPolling: Bool { axTimer != nil }
    /// Whether the system notification is being listened for (tests).
    var isListening: Bool { trustObserver != nil }

    /// The system said Accessibility may have changed: look once, shortly, debounced. Main thread.
    func trustNotificationArrived() {
        pendingRecheck?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.pendingRecheck = nil; self?.recheckTrust() }
        pendingRecheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + recheckDelay, execute: work)
    }

    /// One look at Accessibility; re-applies the switches if it changed since the add-ons were
    /// last started or stopped.
    func recheckTrust() {
        let trusted = isTrusted()
        if trusted != lastTrusted { refresh() }
    }

    private var lastTrusted = true

    func isRunning(_ addOn: AddOn) -> Bool {
        if driver != nil { return driven.contains(addOn) }
        switch addOn {
        case .finderCut: return finderCut.isOn
        case .mouseScroll: return mouseScroll.isOn
        case .quitLastWindow: return quitLastWindow.isOn
        case .snapWindows: return snapWindows.isOn
        case .newFile: return newFile.isOn
        case .windowSwitcher: return windowSwitcher.isOn
        }
    }
}

// MARK: shared pieces

/// Posts a key press as if typed, marked so Perch's own taps let it through.
enum KeyPoster {
    static let marker: Int64 = 0x50455243   // "PERC"

    static func press(_ key: CGKeyCode, flags: CGEventFlags) {
        // The hardware's own state, not the session's: with the session's, macOS replaces the
        // flags with the keys actually held, so a posted ⌘⌥V arrives as ⌘V.
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            e.post(tap: .cghidEventTap)
        }
    }

    static func isOurs(_ event: CGEvent) -> Bool { event.getIntegerValueField(.eventSourceUserData) == marker }
}

/// Watches which app is in front, for add-ons that only matter in one app (Finder).
/// Workspace notifications only: no polling.
final class FrontAppWatch {
    private var observer: NSObjectProtocol?
    var onChange: (NSRunningApplication?) -> Void = { _ in }

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.onChange(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        onChange(NSWorkspace.shared.frontmostApplication)
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }

    static let finder = "com.apple.finder"
}
