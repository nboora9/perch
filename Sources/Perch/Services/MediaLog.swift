import Foundation

/// Debug builds only: a timeline of what the player reported and what the island did with it,
/// in $TMPDIR/perch-diagnostics/media-log.txt, for checking track changes step by step.
enum MediaLog {
    #if DEBUG
    private static let start = Date()
    private static let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("perch-diagnostics").appendingPathComponent("media-log.txt")
    static func clear() { try? "".write(to: url, atomically: true, encoding: .utf8) }
    static func note(_ line: String) {
        let t = String(format: "%7.3f", Date().timeIntervalSince(start))
        let data = Data("\(t) \(line)\n".utf8)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }
    #else
    static func clear() {}
    @inline(__always) static func note(_ line: @autoclosure () -> String) {}
    #endif
}
