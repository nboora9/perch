import Testing
import AppKit
import SwiftUI
import CoreGraphics
@testable import Perch

@Suite("Island picture")
@MainActor
struct IslandPictureTests {
    // AC-7 (REQ-7): the picture is the island's size, not the screen's.
    @Test func AC7_sizeMatchesIslandNotScreen() throws {
        let host = NSHostingView(rootView: Color.blue.frame(width: 200, height: 32))
        host.frame = CGRect(x: 0, y: 0, width: 600, height: 80)
        host.layoutSubtreeIfNeeded()
        let rect = CGRect(x: 0, y: 0, width: 200, height: 32)
        let before = CGPreflightScreenCaptureAccess()
        let image = try #require(IslandPicture.capture(view: host, rect: rect))
        #expect(image.size == rect.size)
        let png = try #require(IslandPicture.png(view: host, rect: rect))
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(CGFloat(rep.pixelsWide) >= rect.width && CGFloat(rep.pixelsWide) < 600)
        #expect(CGFloat(rep.pixelsHigh) >= rect.height && CGFloat(rep.pixelsHigh) < 80)
        #expect(CGPreflightScreenCaptureAccess() == before)
    }

    // AC-7 (REQ-7): the source never reads the screen.
    @Test func AC7_sourceDoesNotCaptureScreen() throws {
        let path = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Perch/Services/IslandPicture.swift")
        let src = try String(contentsOf: path, encoding: .utf8)
        for word in ["CGWindowListCreateImage", "CGDisplayCreateImage", "SCScreenshotManager", "SCShareableContent", "ScreenCaptureKit"] {
            #expect(!src.contains(word))
        }
    }
}
