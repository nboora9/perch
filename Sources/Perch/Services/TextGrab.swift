import AppKit
import UniformTypeIdentifiers
import Vision

/// Reads the text in a picture (a screenshot on the Shelf, say) with Apple's on-device text
/// recognition. Nothing leaves the Mac.
enum TextGrab {
    /// Whether a file is a picture worth offering "Copy Text" for.
    static func canRead(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    /// The text in the picture, line by line, top to bottom; nil if there's none.
    static func text(in url: URL) -> String? {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return text(in: cg)
    }

    static func text(in image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        let lines = (request.results ?? [])
            .sorted { $0.boundingBox.minY > $1.boundingBox.minY }   // Vision's y runs upwards
            .compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Kept for compatibility; forwards to `TextGrabStatus.shared`.
    static func copy(from url: URL, done: @escaping (Int) -> Void = { _ in }) {
        TextGrabStatus.shared.copy(from: url, done: done)
    }
}

/// Holds the "No text found" message for one file, so it survives the Shelf menu closing and
/// reopening. It clears on the next attempt, or once after a short time (one timer, never repeating).
final class TextGrabStatus: ObservableObject {
    static let shared = TextGrabStatus()
    static let noText = "No text found"

    @Published private(set) var message: String?
    @Published private(set) var url: URL?       // which file the message belongs to
    private var generation = 0

    /// The message if it belongs to this file.
    func message(for url: URL) -> String? {
        self.url == url ? message : nil
    }

    /// Reads the picture off the main thread, then puts its text on `pasteboard`.
    /// `done` gets the number of lines copied (0: no text found; the pasteboard is left alone).
    func copy(from url: URL, pasteboard: NSPasteboard = .general, clearAfter: TimeInterval = 4,
              done: @escaping (Int) -> Void = { _ in }) {
        message = nil
        self.url = nil
        generation += 1
        let mine = generation
        DispatchQueue.global(qos: .userInitiated).async {
            let text = TextGrab.text(in: url)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let text {
                    pasteboard.clearContents()
                    pasteboard.setString(text, forType: .string)
                    done(text.split(separator: "\n").count)
                    return
                }
                if mine == self.generation {   // a newer attempt owns the message
                    self.url = url
                    self.message = Self.noText
                    DispatchQueue.main.asyncAfter(deadline: .now() + clearAfter) { [weak self] in
                        guard let self, self.generation == mine else { return }
                        self.message = nil
                        self.url = nil
                    }
                }
                done(0)
            }
        }
    }
}
