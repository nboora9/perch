import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = NotchController()
    private var statusItem: NSStatusItem?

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

        // First run: point people at the permission they'll want.
        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            controller.showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled",
            accessibilityDescription: "Perch"
        )
        item.button?.image?.isTemplate = true

        let menu = NSMenu()
        menu.addItem(withTitle: "Open the island", action: #selector(toggleIsland), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Edit Island…", action: #selector(editIsland), keyEquivalent: "e")
            .target = self
        menu.addItem(withTitle: "Send Feedback to Claude…", action: #selector(sendFeedback), keyEquivalent: "")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
            .target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Perch", action: #selector(quit), keyEquivalent: "q")
            .target = self
        item.menu = menu
        statusItem = item
    }

    @objc private func toggleIsland() { controller.toggleIsland() }
    @objc private func editIsland() { controller.editIsland() }
    @objc private func sendFeedback() { controller.showFeedbackComposer() }
    @objc private func openSettings() { controller.showSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
