import AppKit
import Darwin

/// Which apps are using the network right now, for Your Mac's Network view. Reads macOS's
/// own `nettop` once every few seconds, and only while that view is on screen. Helpers
/// are counted under the app they belong to (a browser's tabs under the browser).
final class NetworkUsage: ObservableObject {
    static let shared = NetworkUsage()

    struct App: Identifiable, Equatable {
        let id: String       // the app's bundle path when known, else its process name
        let name: String
        var down: Double     // bytes per second
        var up: Double
    }

    @Published private(set) var apps: [App] = []
    @Published private(set) var sampled = false

    private var viewers = 0
    private var timer: Timer?
    private var running = false
    private let queue = DispatchQueue(label: "perch.network-usage", qos: .utility)

    func attach() {
        viewers += 1
        guard viewers == 1 else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.sample() }
    }

    func detach() {
        viewers = max(viewers - 1, 0)
        guard viewers == 0 else { return }
        timer?.invalidate(); timer = nil
    }

    private func sample() {
        guard !running else { return }
        running = true
        let owners = Dictionary(VitalsMonitor.shared.apps.flatMap { app in app.pids.map { ($0, (app.id, app.name)) } },
                                uniquingKeysWith: { a, _ in a })
        queue.async { [weak self] in
            let rows = Self.read()
            var merged: [String: App] = [:]
            for r in rows where r.down + r.up > 0 {
                let (id, name) = owners[r.pid] ?? Self.owner(of: r.pid, fallback: r.name)
                merged[id, default: App(id: id, name: name, down: 0, up: 0)].down += r.down
                merged[id]?.up += r.up
            }
            let sorted = merged.values.sorted { $0.down + $0.up > $1.down + $1.up }
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                self.sampled = true
                if sorted != self.apps { self.apps = sorted }
            }
        }
    }

    struct Row: Equatable { let name: String; let pid: pid_t; let down: Double; let up: Double }

    /// Two one-second samples; the second holds the bytes moved in that second.
    private static func read() -> [Row] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        task.arguments = ["-P", "-L", "2", "-s", "1", "-d", "-x", "-n", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// Takes the last block of `nettop -L 2 -d` output: "name.pid,bytes_in,bytes_out,".
    static func parse(_ text: String) -> [Row] {
        let blocks = text.components(separatedBy: ",bytes_in,bytes_out,")
        guard let last = blocks.last, blocks.count >= 2 else { return [] }
        return last.split(separator: "\n").compactMap { line in
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 3, let dot = f[0].lastIndex(of: "."),
                  let pid = pid_t(f[0][f[0].index(after: dot)...]),
                  let down = Double(f[1]), let up = Double(f[2]) else { return nil }
            return Row(name: String(f[0][..<dot]), pid: pid, down: down, up: up)
        }
    }

    /// The app a process belongs to, or the process's full name.
    private static func owner(of pid: pid_t, fallback: String) -> (String, String) {
        if let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL {
            return (url.path, app.localizedName ?? fallback)
        }
        var buf = [CChar](repeating: 0, count: 256)
        let n = proc_name(pid, &buf, UInt32(buf.count))
        let name = n > 0 ? String(cString: buf) : fallback
        return (name, name)
    }
}
