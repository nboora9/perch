import SwiftUI

/// Settings > Layout > "Choose a Welcome Pack": the same packs as the welcome tour, each with
/// a "Use..." button. Nothing changes until the user confirms in the alert; a layout the user
/// has changed gets the three-way question (replace, keep mine and add missing, cancel).
struct WelcomePackList: View {
    var onEditIsland: () -> Void = {}
    /// Called after a pack was applied, so the pane can refresh "Put Back the Layout from Before".
    var onApplied: () -> Void = {}

    @State private var pending: Onboarding.Preset?
    /// Decided when the button is pressed, so the alert doesn't change shape while it is open.
    @State private var threeWay = false
    @State private var askText = ""

    var body: some View {
        // One container, so there is exactly one alert (a modifier on a ForEach lands on every row).
        VStack(alignment: .leading, spacing: 8) {
            rows
        }
        .alert(alertTitle, isPresented: showing) {
            if let preset = pending {
                if threeWay {
                    Button(WelcomePacks.replaceTitle, role: .destructive) { confirm(preset, .replace) }
                    Button(WelcomePacks.keepTitle) { confirm(preset, .addMissing) }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Use \(preset.title)") { confirm(preset, .replace) }
                        .keyboardShortcut(.defaultAction)
                }
                Button("Cancel", role: .cancel) { pending = nil }
            }
        } message: {
            Text(alertMessage)
        }
    }

    private var rows: some View {
        ForEach(Onboarding.Preset.allCases) { preset in
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 18))
                    .frame(width: 26)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(preset.title).font(.headline)
                    Text(preset.detail)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Self.pageList(preset))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Button("Use…") { choose(preset) }
                    .accessibilityLabel("Use the \(preset.title) pack")
            }
            .padding(.vertical, 2)
        }
    }

    static func pageList(_ preset: Onboarding.Preset) -> String {
        preset.pages.isEmpty
            ? "One empty page; Edit Island opens"
            : preset.pages.map(\.title).joined(separator: " · ")
    }

    private var showing: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }
    private var alertTitle: String {
        guard let p = pending else { return "" }
        return threeWay ? "Replace your island with \(p.title)?" : "Use the \(p.title) pack?"
    }
    private var alertMessage: String {
        threeWay ? askText : "Your current island layout will be replaced. \(WelcomePacks.undoHint)"
    }

    private func choose(_ preset: Onboarding.Preset) {
        let ask = WelcomePacks.askMessageNow(preset)
        threeWay = ask != nil
        askText = ask ?? ""
        pending = preset
    }

    private func confirm(_ preset: Onboarding.Preset, _ mode: PackMode) {
        pending = nil
        WelcomePacks.apply(preset, pages: preset.pages, mode: mode)
        onApplied()
        if preset == .scratch { onEditIsland() }
    }
}
