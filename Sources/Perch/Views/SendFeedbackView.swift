import SwiftUI
import AppKit

/// W-8: the "Send feedback" window.
struct SendFeedbackView: View {
    @ObservedObject var model: SendFeedbackModel
    var onClose: () -> Void = {}
    @State private var showPreview = false

    /// Every control and its accessibility label (REQ-18), listed so a test can check them.
    static let controlLabels = [
        "Type", "Describe what happened", "Include a picture of the island", "Include the activity log",
        "Include the crash file", "See exactly what will be sent", "Cancel", "Send",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .saved(let url, let note)? = model.outcome {
                savedNote(url: url, note: note)
            } else {
                form
            }
        }
        .padding(20)
        .frame(width: 480)
        .onReceive(model.$outcome) { if $0 == .emailOpened { onClose() } }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Type", selection: $model.kind) {
                ForEach(FeedbackKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Type")

            FeedbackTextEditor(text: $model.text)
                .frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .accessibilityLabel("Describe what happened")

            Toggle("A picture of the island", isOn: $model.includePicture)
                .accessibilityLabel("Include a picture of the island")
            Text(SendFeedbackModel.pictureNote)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("The activity log (last 10 minutes)", isOn: $model.includeLog)
                .accessibilityLabel("Include the activity log")
            if model.showsCrashBox {
                Toggle("The crash file", isOn: $model.includeCrash)
                    .accessibilityLabel("Include the crash file")
                Text(SendFeedbackModel.crashNote)
                    .font(.caption).foregroundStyle(.secondary)
            }

            Text(SendFeedbackModel.collectedLine)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if case .failed(let message)? = model.outcome {
                Text(message).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Button("See exactly what will be sent") { showPreview = true }
                    .accessibilityLabel("See exactly what will be sent")
                Spacer()
                Button("Cancel") { onClose() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Cancel")
                Button("Send") { model.send() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canSend)
                    .accessibilityLabel("Send")
            }
        }
        .sheet(isPresented: $showPreview) { preview.onAppear { model.freezeSentTime() }.onDisappear { model.unfreezeSentTime() } }
    }

    private func savedNote(url: URL, note: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Saved").font(.headline)
            Text(note).fixedSize(horizontal: false, vertical: true)
            Text(url.lastPathComponent).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Copy address") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Brand.feedbackEmail, forType: .string)
                }
                .accessibilityLabel("Copy address")
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Done")
            }
        }
    }

    /// Exactly what Send will use: the same `plan`.
    private var preview: some View {
        let plan = model.plan
        return VStack(alignment: .leading, spacing: 10) {
            Text("What will be sent").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(plan.readableText).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    if let data = plan.picture, let image = NSImage(data: data) {
                        Text("Picture of the island").font(.subheadline.bold())
                        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 120)
                            .accessibilityLabel("Picture of the island")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button("Close") { showPreview = false }.keyboardShortcut(.defaultAction) }
        }
        .padding(20)
        .frame(width: 440, height: 380)
    }
}

/// A text box where Return makes a new line and Tab / Shift-Tab move to the next / previous
/// control instead of typing a tab (W-8 REQ-18).
final class TabLeavingTextView: NSTextView {
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }
}

struct FeedbackTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let view = TabLeavingTextView()
        view.isRichText = false
        view.allowsUndo = true
        view.font = .preferredFont(forTextStyle: .body)
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 4, height: 6)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Describe what happened")
        view.string = text
        scroll.documentView = view
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: FeedbackTextEditor
        init(_ parent: FeedbackTextEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }
    }
}
