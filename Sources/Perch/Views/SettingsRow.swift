import SwiftUI

// How a single setting row behaves: search can scroll to it and flash it, resting the pointer on it
// shows a one-line tooltip, and the few settings that need more than a line carry an ⓘ.

private struct SettingsTargetKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    /// The setting search just jumped to; that row flashes once.
    var settingsTarget: String? {
        get { self[SettingsTargetKey.self] }
        set { self[SettingsTargetKey.self] = newValue }
    }
}

extension View {
    /// Marks a row as a named setting: search lands here, and its tooltip comes from `SettingsHelp`.
    func setting(_ label: String) -> some View {
        modifier(SettingAnchor(label: label))
    }
}

private struct SettingAnchor: ViewModifier {
    let label: String
    @Environment(\.settingsTarget) private var target

    func body(content: Content) -> some View {
        let lit = target == label
        content
            .id(label)
            .help(SettingsHelp.tips[label] ?? "")
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(lit ? 0.22 : 0))
                    .padding(.horizontal, -6)
                    .padding(.vertical, -3)
            )
            .animation(.easeOut(duration: lit ? 0.2 : 0.9), value: lit)
    }
}

/// A setting's name with an ⓘ beside it, for settings whose meaning isn't obvious from the name.
struct InfoLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            InfoButton(title: title)
        }
    }
}

/// Rest on it for one line; click it for two lines, the default and the recommended value.
struct InfoButton: View {
    let title: String
    @State private var shown = false

    var body: some View {
        let info = SettingsHelp.info[title]
        Button { shown.toggle() } label: {
            Image(systemName: shown ? "info.circle.fill" : "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(shown ? Color.accentColor : Color.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(SettingsHelp.tips[title] ?? "")
        .accessibilityLabel("More about \(title)")
        .accessibilityHint(info?.text ?? "")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            if let info {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.headline)
                    Text(info.text)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Divider()
                    HStack(spacing: 14) {
                        LabeledValue(name: "Default", value: info.byDefault)
                        LabeledValue(name: "Recommended", value: info.recommended)
                    }
                    .font(.caption)
                }
                .padding(14)
                .frame(width: 320, alignment: .leading)
            }
        }
    }

    private struct LabeledValue: View {
        let name: String, value: String
        var body: some View {
            HStack(spacing: 4) {
                Text(name).foregroundStyle(.secondary)
                Text(value).fontWeight(.semibold)
            }
        }
    }
}

/// "Restore Recommended Settings for <pane>…", only clickable when something there has changed;
/// laid out like the Vitals pane's own restore button.
struct RestoreRecommended: View {
    let pane: String
    let changes: Int
    let restore: () -> Void
    @State private var asking = false

    var body: some View {
        HStack(spacing: 8) {
            Text(changes == 0 ? "All as recommended" : changes == 1 ? "1 setting changed" : "\(changes) settings changed")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            Button("Restore Recommended Settings for \(pane)…") { asking = true }
                .disabled(changes == 0)
        }
        .setting("Restore Recommended Settings for \(pane)…")
        .confirmationDialog("Restore the recommended \(pane) settings?", isPresented: $asking) {
            Button("Restore") { restore() }
        } message: {
            Text("\(changes == 1 ? "The setting" : "The \(changes) settings") you changed in \(pane) go back to their recommended values. Nothing else changes.")
        }
    }
}
