import Foundation
import AppKit
import Combine
import SwiftUI

/// Feedback for Claude (the assistant building Perch). Messages arrive by Siri — through a
/// Shortcut that dictates and opens `perch://feedback?text=…` — or from the menu bar,
/// and land in a plain Markdown inbox that Claude Code reads at the start of each prompt.
final class FeedbackService: ObservableObject {
    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let date: Date
        let source: String
        let text: String
    }

    @Published private(set) var recent: [Entry] = []

    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Perch/Feedback", isDirectory: true)
    static let inbox = directory.appendingPathComponent("inbox.md")
    static let shortcutName = "Tell Claude about Perch"

    var onReceive: (Entry) -> Void = { _ in }

    init() {
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: Self.inbox.path) {
            let header = "# \(Brand.name) feedback for Claude\n\nOne line per message, newest last. Sent by Siri (\"\(Self.shortcutName)\") or the \(Brand.name) menu.\n\n"
            try? header.write(to: Self.inbox, atomically: true, encoding: .utf8)
        }
        loadRecent()
    }

    /// Handles `perch://feedback?text=…&source=siri`. Returns false for other URLs.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard url.scheme == "perch", url.host == "feedback",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let text = items.first(where: { $0.name == "text" })?.value else { return false }
        submit(text, source: items.first(where: { $0.name == "source" })?.value ?? "link")
        return true
    }

    func submit(_ text: String, source: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let entry = Entry(date: Date(), source: source, text: clean)
        let stamp = ISO8601DateFormatter.string(from: entry.date, timeZone: .current,
                                                formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate, .withSpaceBetweenDateAndTime])
        let line = "- [\(stamp)] (\(source)) \(clean.replacingOccurrences(of: "\n", with: " "))\n"
        if let handle = try? FileHandle(forWritingTo: Self.inbox) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        }
        recent.append(entry)
        if recent.count > 20 { recent.removeFirst(recent.count - 20) }
        onReceive(entry)
    }

    // MARK: Siri

    /// Builds the "Tell Claude about Perch" shortcut — Dictate Text → URL Encode → Open
    /// perch://feedback — signs it with the system `shortcuts` tool, and hands it to the
    /// Shortcuts app to add. Siri then runs it by name.
    func installSiriShortcut(name: String = FeedbackService.shortcutName, path: String = "feedback",
                             completion: @escaping (String?) -> Void) {
        let dictate = UUID().uuidString, encode = UUID().uuidString
        let prefix = "perch://\(path)?source=siri&text="
        let workflow: [String: Any] = [
            "WFWorkflowClientVersion": "2607.0.2",
            "WFWorkflowMinimumClientVersion": 900,
            "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": 4282601983, "WFWorkflowIconGlyphNumber": 59511],
            "WFWorkflowImportQuestions": [],
            "WFWorkflowTypes": [],
            "WFWorkflowInputContentItemClasses": ["WFStringContentItem"],
            "WFWorkflowOutputContentItemClasses": [],
            "WFWorkflowHasShortcutInputVariables": false,
            "WFWorkflowActions": [
                ["WFWorkflowActionIdentifier": "is.workflow.actions.dictatetext",
                 "WFWorkflowActionParameters": ["UUID": dictate]],
                ["WFWorkflowActionIdentifier": "is.workflow.actions.urlencode",
                 "WFWorkflowActionParameters": [
                    "UUID": encode,
                    "WFInput": ["WFSerializationType": "WFTextTokenAttachment",
                                "Value": ["Type": "ActionOutput", "OutputUUID": dictate, "OutputName": "Dictated Text"]],
                 ]],
                ["WFWorkflowActionIdentifier": "is.workflow.actions.openurl",
                 "WFWorkflowActionParameters": [
                    "WFInput": ["WFSerializationType": "WFTextTokenString",
                                "Value": ["string": prefix + "\u{FFFC}",
                                          "attachmentsByRange": ["{\(prefix.utf16.count), 1}": [
                                            "Type": "ActionOutput", "OutputUUID": encode, "OutputName": "URL Encoded Text"]]]],
                 ]],
            ],
        ]
        DispatchQueue.global(qos: .userInitiated).async {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("perch-shortcut", isDirectory: true)
            try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let unsigned = work.appendingPathComponent("unsigned.shortcut")
            let signed = work.appendingPathComponent("\(name).shortcut")
            try? FileManager.default.removeItem(at: signed)
            do {
                let data = try PropertyListSerialization.data(fromPropertyList: workflow, format: .binary, options: 0)
                try data.write(to: unsigned)
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                process.arguments = ["sign", "--mode", "anyone", "--input", unsigned.path, "--output", signed.path]
                let pipe = Pipe()
                process.standardError = pipe
                process.standardOutput = pipe
                try process.run()
                process.waitUntilExit()
                let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: signed.path) else {
                    DispatchQueue.main.async { completion("Couldn't sign the shortcut: \(log.trimmingCharacters(in: .whitespacesAndNewlines))") }
                    return
                }
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(signed)
                    completion(nil)
                }
            } catch {
                DispatchQueue.main.async { completion(error.localizedDescription) }
            }
        }
    }

    func revealInbox() {
        NSWorkspace.shared.activateFileViewerSelecting([Self.inbox])
    }

    private func loadRecent() {
        guard let text = try? String(contentsOf: Self.inbox, encoding: .utf8) else { return }
        recent = text.split(separator: "\n").filter { $0.hasPrefix("- [") }.suffix(20).map { line in
            let body = line.split(separator: ")", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? String(line)
            let source = line.components(separatedBy: "(").dropFirst().first?.components(separatedBy: ")").first ?? "?"
            return Entry(date: .distantPast, source: source, text: body)
        }
    }
}

/// The menu bar's "Send Feedback to Claude…" window.
struct FeedbackComposer: View {
    var onSend: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("What should Claude change?", systemImage: "bubble.left.and.text.bubble.right.fill")
                .font(.headline)
            TextEditor(text: $text)
                .font(.body)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            HStack {
                Text("Press Fn twice to dictate. Or ask Siri: “\(FeedbackService.shortcutName)”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Send") { onSend(text) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .padding(.top, 14)
        .frame(width: 420, height: 200)
        .onAppear { focused = true }
    }
}
