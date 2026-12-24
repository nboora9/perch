import Testing
import AppKit
import SwiftUI
import Vision
@testable import Perch

/// QA (W-8): look at the real rendered view through the accessibility tree.
@Suite("Feedback QA view")
struct FeedbackQAViewTests {
    @MainActor static func dump(_ e: Any, _ depth: Int = 0, _ out: inout [String]) {
        guard depth < 30, let el = e as? NSAccessibilityProtocol else { return }
        var bits = [el.accessibilityRole()?.rawValue ?? "?"]
        if let l = el.accessibilityLabel() { bits.append("label=\(l)") }
        if let v = el.accessibilityValue() { bits.append("value=\(v)") }
        out.append(String(repeating: " ", count: depth) + bits.joined(separator: " "))
        for c in el.accessibilityChildren() ?? [] { dump(c, depth + 1, &out) }
    }

    /// Renders the real view off-screen and reads the pixels back with text recognition.
    @MainActor static func ocr(_ model: SendFeedbackModel) -> String {
        let host = NSHostingView(rootView: SendFeedbackView(model: model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 640)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return "" }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let cg = rep.cgImage else { return "" }
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: "/private/tmp/claude-501/s/694256421171/scratchpad/w8/qa2/window.png"))
        }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    @Test @MainActor func QA_AC6b_renderedWindowShowsPictureLineAndPictureOff() {
        let r = SendFeedbackTests.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        #expect(!r.model.includePicture)
        let text = Self.ocr(r.model)
        try? text.write(toFile: "/private/tmp/claude-501/s/694256421171/scratchpad/w8/qa2/ocr.txt", atomically: true, encoding: .utf8)
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        #expect(flat.contains("what the island shows"))
        #expect(flat.contains("song") && flat.contains("meeting"))
    }

    /// Command-Return on the real window sends; plain Return does not.
    @Test @MainActor func QA_AC17_commandReturnSendsReturnDoesNot() {
        let r = SendFeedbackTests.rig(); defer { try? FileManager.default.removeItem(at: r.base) }
        r.model.text = "words"
        let host = NSHostingView(rootView: SendFeedbackView(model: r.model))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        window.makeKey()
        host.layoutSubtreeIfNeeded()
        func key(_ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        }
        let plain = window.performKeyEquivalent(with: key([]))
        #expect(r.mail.performed.count == 0, "plain Return must not send (handled=\(plain))")
        let handled = window.performKeyEquivalent(with: key(.command))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        window.orderOut(nil)
        #expect(handled && r.mail.performed.count == 1, "Command-Return handled=\(handled) sends=\(r.mail.performed.count)")
    }
}
