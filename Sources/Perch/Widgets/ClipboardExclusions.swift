import SwiftUI
import AppKit

/// Apps whose copies the Clipboard tile never records. Stores bundle ids only (in
/// `WidgetOptions.clipboardExcludedApps`), never clip content. Settings embeds `ClipboardExclusionsView`.
enum ClipboardExclusions {
    static func add(_ id: String, removeExisting: Bool,
                    options: WidgetOptions = .shared, store: ClipboardStore = .shared) {
        if !options.clipboardExcludedApps.contains(id) { options.clipboardExcludedApps.append(id) }
        if removeExisting { store.removeClips(from: id) }
    }

    /// Later copies only: nothing already recorded changes.
    static func remove(_ id: String, options: WidgetOptions = .shared) {
        options.clipboardExcludedApps.removeAll { $0 == id }
    }

    static func removeAll(options: WidgetOptions = .shared) { options.clipboardExcludedApps = [] }

    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

struct ClipboardExclusionsView: View {
    @ObservedObject private var options = WidgetOptions.shared
    @State private var alsoRemove = false

    private var running: [(id: String, name: String)] {
        let me = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .filter { $0.0 != me && !options.clipboardExcludedApps.contains($0.0) }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Copies made in these apps are never recorded.").font(.callout)
            if options.clipboardExcludedApps.isEmpty {
                Text("No apps left out.").foregroundStyle(.secondary)
            } else {
                ForEach(options.clipboardExcludedApps, id: \.self) { id in
                    HStack {
                        Text(ClipboardExclusions.appName(id))
                        Spacer()
                        Button("Remove") { ClipboardExclusions.remove(id) }
                            .accessibilityLabel("Stop leaving out \(ClipboardExclusions.appName(id))")
                    }
                }
            }
            HStack {
                Menu("Add app") {
                    ForEach(running, id: \.id) { app in
                        Button(app.name) { ClipboardExclusions.add(app.id, removeExisting: alsoRemove) }
                    }
                    Divider()
                    Button("Choose\u{2026}") { choose() }
                }
                .fixedSize()
                if !options.clipboardExcludedApps.isEmpty {
                    Button("Remove all") { ClipboardExclusions.removeAll() }
                }
            }
            Toggle("Also remove its existing copies when I add it", isOn: $alsoRemove)
            Text("Copies already in history stay until you clear them. Turn on the switch above to also remove an app\u{2019}s recent copies when you add it; pinned copies are kept either way. Taking an app off this list only affects later copies.")
                .font(.caption).foregroundStyle(.secondary)
            Text("Password managers and anything marked private are always left out, whatever is on this list.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier {
            ClipboardExclusions.add(id, removeExisting: alsoRemove)
        }
    }
}
