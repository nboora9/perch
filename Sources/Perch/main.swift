import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = NotchController()
    private var statusItem: NSStatusItem?
    private var updateItem: NSMenuItem?
    private var reportItem: NSMenuItem?
    private var skinWatch: AnyCancellable?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // perch:// links — how the Siri shortcut hands over dictated feedback.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string) else { return }
        controller.handle(url)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
        buildStatusItem()
        UpdateService.shared.start()
        // The skin's icon becomes Perch's icon while it runs (About, alerts, Settings), and its
        // symbol the menu bar icon. The app's files aren't touched, so its signature and
        // permissions stay intact.
        skinWatch = Preferences.shared.$skinID.removeDuplicates().sink { [weak self] id in
            DispatchQueue.main.async { self?.applySkinIcon(id) }
        }

        // First run: the welcome tour teaches the island and asks for permissions one at a time.
        UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
        Onboarding.shared.onEditIsland = { [weak self] in self?.controller.editIsland() }
        if !Onboarding.hasRun {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { Onboarding.shared.start() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "\(Brand.name)"
        )
        item.button?.image?.isTemplate = true

        let menu = NSMenu()
        menu.addItem(withTitle: "Open the island", action: #selector(toggleIsland), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Edit Island…", action: #selector(editIsland), keyEquivalent: "e")
            .target = self
        menu.addItem(withTitle: "Send Feedback…", action: #selector(sendFeedback), keyEquivalent: "")
            .target = self
        let report = menu.addItem(withTitle: "Send Crash Report…", action: #selector(sendReport), keyEquivalent: "")
        report.target = self
        reportItem = report
        #if DEBUG
        menu.addItem(withTitle: "Tell Claude…", action: #selector(tellClaude), keyEquivalent: "")
            .target = self
        #endif
        menu.addItem(.separator())
        let update = menu.addItem(withTitle: "Check for Updates…", action: #selector(checkOrInstallUpdate), keyEquivalent: "")
        update.target = self
        updateItem = update
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Brand.name)", action: #selector(quit), keyEquivalent: "q")
            .target = self
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    @MainActor
    private func applySkinIcon(_ id: String) {
        // The official Perch skin is the app as designed: its own icon and menu bar symbol.
        let skin = Skin.find(id).flatMap { $0.collection == .perch ? nil : $0 }
        NSApp.applicationIconImage = skin.flatMap { SkinArtIcon(skin: $0).image(pixels: 512) }   // nil: the app's own icon
        let symbol = skin?.symbol ?? "rectangle.topthird.inset.filled"
        statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: Brand.name)
        statusItem?.button?.image?.isTemplate = true
    }

    @objc private func toggleIsland() { controller.toggleIsland() }
    @objc private func editIsland() { controller.editIsland() }
    @objc private func sendFeedback() { ReportService.shared.sendFeedback() }
    @objc private func sendReport() { ReportService.shared.sendReports() }
    #if DEBUG
    @objc private func tellClaude() { controller.showFeedbackComposer() }
    #endif
    @objc private func openSettings() { controller.showSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// The menu names what the update item will do right now.
    func menuNeedsUpdate(_ menu: NSMenu) {
        reportItem?.isHidden = ReportService.shared.pending.isEmpty
        if case .available(let r) = UpdateService.shared.phase {
            updateItem?.title = "Install Update (\(r.version), build \(r.build))…"
        } else if case .downloading = UpdateService.shared.phase {
            updateItem?.title = "Downloading Update…"
        } else {
            updateItem?.title = "Check for Updates…"
        }
    }

    @objc private func checkOrInstallUpdate() {
        if case .available = UpdateService.shared.phase { UpdateService.shared.install() } else {
            UpdateService.shared.check()
            controller.showSettings()   // General shows the result
        }
    }
}

// Run as an AI agent's hook (`perch-hook claude`): pass the event to the running Perch and
// exit, before anything of the app starts.
if let i = CommandLine.arguments.firstIndex(of: "--agent-hook") {
    AgentHookClient.run(Array(CommandLine.arguments[(i + 1)...]))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
