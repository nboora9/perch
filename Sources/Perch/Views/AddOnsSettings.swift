import SwiftUI

// Settings › Add-ons: the tools for things that are easy on Windows. Each is off until
// switched on here (or in the welcome tour), and runs nothing while off.

extension SettingsView {
    var addonsPane: some View {
        AddOnsSettingsPane(onRequestAccessibility: onRequestAccessibility)
    }
}

struct AddOnsSettingsPane: View {
    var onRequestAccessibility: () -> Void = {}
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var center = AddOnCenter.shared
    @ObservedObject private var hotKeys = HotKeys.shared
    @State private var finderFront = ShortcutConflicts.finderIsInFront
    @State private var trusted = AXIsProcessTrusted()

    /// REQ-44: the tip for moving files in Finder.
    static let moveTip = "In Finder, copy a file, then press ⌥⌘V to move it."

    var body: some View {
        if !trusted && prefs.addonsOn.contains(where: { AddOn(rawValue: $0) != nil }) {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text("Add-ons need Accessibility, which \(Brand.name) doesn't have yet.")
                    Spacer()
                    Button("Allow in Accessibility Settings", action: onRequestAccessibility)
                }
            }
        }
        Section {
            let conflicts = ShortcutConflicts.conflicts(failed: hotKeys.failed, running: center.running,
                                                        finderInFront: finderFront)
            ForEach(AddOn.allCases) {
                AddOnCard(addOn: $0, running: center.running.contains($0), conflict: conflicts.contains($0))
            }
                .setting("Add-ons")
        } header: {
            Text("Add-ons")
        } footer: {
            Footnote("All are off to begin with, and an add-on that's off does nothing at all. They use the Accessibility permission \(Brand.name) already has; New text file also asks once to control Finder.")
        }
        Section {
            // REQ-44: plain text, always shown, read by VoiceOver as it stands; not a switch.
            Text(Self.moveTip)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .setting("Move files in Finder")
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            finderFront = ShortcutConflicts.finderIsInFront
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            let now = AXIsProcessTrusted()
            if now != trusted { trusted = now; AddOnCenter.shared.refresh() }
        }
    }
}

/// One add-on: what it does, its keys, its switch.
private struct AddOnCard: View {
    let addOn: AddOn
    let running: Bool
    var conflict = false
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        let on = prefs.isOn(addOn)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: addOn.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(addOn.tint.gradient))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(addOn.title).font(.body.weight(.semibold))
                    if let keys = addOn.keys {
                        Text(keys).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                    }
                }
                Text(addOn.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if conflict {
                    Text("Shortcut in use").font(.caption).foregroundStyle(.orange)
                }
                if on && !running {
                    Text("Waiting for Accessibility").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { on }, set: { prefs.setOn(addOn, $0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .help(on ? "Switch \(addOn.title) off" : "Switch \(addOn.title) on")
                .accessibilityLabel(addOn.title)
        }
        .padding(.vertical, 3)
    }
}
