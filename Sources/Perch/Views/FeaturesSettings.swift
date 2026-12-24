import SwiftUI

// Settings › Features: which of Perch's special tools run at all, and which may interrupt you.
// What shows on the island, and in what order, is arranged in the island editor.

extension SettingsView {
    var featuresPane: some View {
        FeaturesSettingsPane(onEditIsland: onEditIsland)
    }
}

struct FeaturesSettingsPane: View {
    var onEditIsland: () -> Void = {}
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        Section {
            ForEach(Feature.allCases.filter { !$0.comingSoon }) { FeatureCard(feature: $0) }
                .setting("Special tools")
        } header: {
            Text("Special tools")
        } footer: {
            Footnote("Switching one off takes away its page and widgets and stops its background work. Your arrangement is kept for when you switch it back on.")
        }

        Section {
            ForEach(Feature.allCases.filter(\.comingSoon)) { FeatureCard(feature: $0) }
                .setting("Coming soon")
        } header: {
            Text("Coming")
        }

        Section {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pages on the island")
                    Text("Hide, reorder and star pages, and arrange widgets on them, in the island editor.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Edit Island…", action: onEditIsland)
            }
            .setting("Pages on the island")
        } footer: {
            Footnote("★ Important features may open the notch by themselves: a call about to start, memory running out. Everything else waits until you open the island.")
        }
    }
}

/// One feature: what it does and costs, its switch, and whether it may interrupt.
private struct FeatureCard: View {
    let feature: Feature
    @EnvironmentObject var prefs: Preferences

    var body: some View {
        let on = prefs.isOn(feature)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: feature.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(feature.tint.gradient))
                    .opacity(feature.comingSoon ? 0.55 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(feature.title).font(.body.weight(.semibold))
                        if feature.comingSoon {
                            Text("SOON").font(.system(size: 9, weight: .heavy)).tracking(0.5)
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Capsule().fill(feature.tint.opacity(0.22)))
                                .foregroundStyle(feature.tint)
                        }
                    }
                    Text(feature.summary).font(.callout).foregroundStyle(.secondary)
                    Text(feature.cost).font(.caption).foregroundStyle(.tertiary)
                    if !feature.isSupported {
                        Text("Needs macOS 14.2 or later").font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { on }, set: { prefs.setOn(feature, $0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .disabled(feature.comingSoon || !feature.isSupported)
                    .help(feature.comingSoon ? "\(feature.title) isn't ready yet" : on ? "Switch \(feature.title) off" : "Switch \(feature.title) on")
            }
            if feature.canAlert && !feature.comingSoon {
                Toggle(isOn: Binding(get: { prefs.featuresImportant.contains(feature.rawValue) },
                                     set: { prefs.setImportant(feature, $0) })) {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption)
                        Text("Important").font(.callout.weight(.medium))
                        Text("· \(feature.alertExample)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(!on)
                .padding(.leading, 42)
                .help("Let \(feature.title) open the notch to tell you")
            }
            if on {
                switch feature {
                case .focus: FocusOptionsRow().padding(.leading, 42)
                case .clipboard: ClipboardOptionsRow().padding(.leading, 42)
                default: EmptyView()
                }
            }
        }
        .padding(.vertical, 3)
        .setting("\(feature.title) tool")
    }
}

/// Focus: optionally turn Do Not Disturb on for a block, through the user's own Shortcuts.
private struct FocusOptionsRow: View {
    @ObservedObject private var options = WidgetOptions.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Turn on Do Not Disturb during a block", isOn: $options.focusUsesDoNotDisturb)
                .toggleStyle(.checkbox)
                .setting("Turn on Do Not Disturb during a block")
            if options.focusUsesDoNotDisturb {
                HStack {
                    Text("Shortcut to turn on").font(.callout).foregroundStyle(.secondary)
                    TextField("", text: $options.focusShortcutOn).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                }
                HStack {
                    Text("Shortcut to turn off").font(.callout).foregroundStyle(.secondary)
                    TextField("", text: $options.focusShortcutOff).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                }
                HStack(spacing: 8) {
                    Button("Add the Shortcuts…") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                    }
                    Text("Make two shortcuts with these names. Perch runs only them.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Clipboard: apps whose copies are never recorded.
private struct ClipboardOptionsRow: View {
    var body: some View {
        DisclosureGroup("Apps left out") { ClipboardExclusionsView().padding(.top, 4) }
            .font(.callout)
            .setting("Apps left out")
    }
}
