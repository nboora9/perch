import SwiftUI
import AppKit

// MARK: - Custom widget builder

struct CustomWidgetEditor: View {
    @State var widget: CustomWidget
    var onSave: (CustomWidget) -> Void
    var onCancel: () -> Void

    private static let zones = TimeZone.knownTimeZoneIdentifiers.sorted()
    private static let symbols = ["star.fill", "heart.fill", "bolt.fill", "globe", "airplane", "house.fill",
                                  "briefcase.fill", "cup.and.saucer.fill", "gamecontroller.fill", "terminal",
                                  "note.text", "hourglass", "flag.checkered", "bell.fill", "link", "cloud.sun.fill"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(widget.name.isEmpty ? "New widget" : widget.name).font(.title3.bold())

            Form {
                TextField("Name", text: $widget.name)
                Picker("Type", selection: $widget.kind) {
                    ForEach(CustomWidget.Kind.allCases) { Text($0.title).tag($0) }
                }
                Picker("Size", selection: $widget.size) {
                    ForEach(CustomWidget.Size.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)

                HStack {
                    TextField("SF Symbol", text: $widget.symbol)
                    Image(systemName: widget.symbol).frame(width: 20)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.symbols, id: \.self) { symbol in
                            Button { widget.symbol = symbol } label: {
                                Image(systemName: symbol).frame(width: 22, height: 22)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                kindFields
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") { onSave(widget) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(widget.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440, height: 520)
        .onChange(of: widget.kind) { _, kind in
            // Keep the symbol and the type-specific field sensible when the type changes.
            if CustomWidget.Kind.allCases.contains(where: { $0.defaultSymbol == widget.symbol }) {
                widget.symbol = kind.defaultSymbol
            }
            if kind == .worldClock, TimeZone(identifier: widget.text) == nil { widget.text = "Europe/London" }
            if kind != .worldClock, TimeZone(identifier: widget.text) != nil { widget.text = "" }
        }
    }

    @ViewBuilder
    private var kindFields: some View {
        switch widget.kind {
        case .note:
            TextEditor(text: $widget.text)
                .font(.body)
                .frame(height: 90)
        case .worldClock:
            Picker("Time zone", selection: $widget.text) {
                ForEach(Self.zones, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
            }
        case .countdown:
            DatePicker("Counts down to", selection: $widget.date)
        case .launcher:
            HStack {
                TextField("URL or app path", text: $widget.text)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        widget.text = url.path
                        if widget.name == CustomWidget.Kind.launcher.title {
                            widget.name = url.deletingPathExtension().lastPathComponent
                        }
                    }
                }
            }
        case .script:
            TextField("Command (runs in zsh)", text: $widget.text)
                .font(.system(.body, design: .monospaced))
            Stepper("Every \(Int(widget.refresh)) s", value: $widget.refresh, in: 5...3600, step: 5)
            Text("Runs only while the tile is on screen. Output is trimmed to fit.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
