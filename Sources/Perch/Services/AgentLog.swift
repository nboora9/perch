import Foundation

/// Debug builds only: which path each agent request took (answerable or not, and why), in
/// $TMPDIR/perch-diagnostics/agent-log.txt. Never the command or question text: only event
/// names, tools, host bundle ids and reasons. In tests `tap` takes the lines instead of the file.
enum AgentLog {
    #if DEBUG
    private static let start = Date()
    private static let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("perch-diagnostics").appendingPathComponent("agent-log.txt")
    /// When set, lines go here and not to the file.
    static var tap: ((String) -> Void)? {
        get { tapLock.lock(); defer { tapLock.unlock() }; return tapStore }
        set { tapLock.lock(); defer { tapLock.unlock() }; tapStore = newValue }
    }
    private static let tapLock = NSLock()
    nonisolated(unsafe) private static var tapStore: ((String) -> Void)?
    static func note(_ line: String) {
        if let tap { tap(line); return }
        let t = String(format: "%7.3f", Date().timeIntervalSince(start))
        let data = Data("\(t) \(line)\n".utf8)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }
    #else
    @inline(__always) static func note(_ line: @autoclosure () -> String) {}
    #endif
}
