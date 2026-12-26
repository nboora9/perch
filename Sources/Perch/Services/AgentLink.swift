import Foundation
import Darwin

// How agents reach Perch: a Unix socket only this user can open. A hook connects, sends one
// line of JSON and, when it's asking for approval, waits for one line back.
//
// Never in the way: if Perch isn't running, or doesn't answer, the hook exits at once with
// no output and the tool carries on exactly as it would without Perch.

enum AgentLink {
    /// ~/Library/Application Support/Perch: the socket and the hook launcher live here.
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Perch", isDirectory: true)
    }
    static var socketPath: String { folder.appendingPathComponent("agents.sock").path }
    /// The small script every hook runs. It finds Perch wherever it's installed, and does
    /// nothing at all if Perch has been removed.
    static var launcher: URL { folder.appendingPathComponent("bin/perch-hook") }

    /// The hook command written into a tool's settings.
    static func command(for tool: AgentTool) -> String {
        "'\(launcher.path)' \(tool.rawValue)"
    }

    /// (Re)writes the launcher so it points at this copy of Perch.
    static func writeLauncher() {
        guard let exe = Bundle.main.executablePath else { return }
        let script = """
        #!/bin/sh
        # Written by Perch: passes an AI agent's event to Perch. Does nothing if Perch is gone.
        P='\(exe.replacingOccurrences(of: "'", with: "'\\''"))'
        [ -x "$P" ] || exit 0
        exec "$P" --agent-hook "$@"

        """
        let url = launcher
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? String(contentsOf: url, encoding: .utf8)) != script {
            try? script.write(to: url, atomically: true, encoding: .utf8)
        }
        chmod(url.path, 0o755)
    }

    /// The process's ancestors, nearest first: the agent, its shell, the terminal or editor.
    static func ancestors(of pid: pid_t = getpid(), limit: Int = 16) -> [Int32] {
        var out: [Int32] = []
        var current = pid
        while out.count < limit {
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, current]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { break }
            let parent = info.kp_eproc.e_ppid
            guard parent > 1 else { break }
            out.append(parent)
            current = parent
        }
        return out
    }

    static func sockaddr(_ path: String) -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return addr
    }
}

// MARK: - The hook, run as `Perch --agent-hook <tool>`

enum AgentHookClient {
    /// Runs the hook and exits. Never prints anything but an answer, never fails loudly.
    static func run(_ args: [String]) -> Never {
        let tool = args.first.flatMap(AgentTool.init(rawValue:)) ?? .script
        var payload: [String: Any]
        if tool == .script {
            // PERCH_NOTIFY=off: nothing is sent, nothing is printed.
            guard let p = notifyPayload(Array(args.dropFirst())) else { exit(0) }
            payload = p
        } else {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            payload = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
        }
        let waits = shouldWait(payload)
        let envelope: [String: Any] = ["tool": tool.rawValue, "payload": payload, "ancestors": AgentLink.ancestors()]
        guard var line = try? JSONSerialization.data(withJSONObject: envelope) else { exit(0) }
        line.append(0x0A)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var addr = AgentLink.sockaddr(AgentLink.socketPath) else { exit(0) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { exit(0) }   // Perch isn't running: carry on without it
        let sent = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard sent == line.count, waits else { close(fd); exit(0) }

        // Wait for Allow or Deny; a little under the 600 s the hook is given, then step back
        // and let the tool's own prompt ask.
        var answer = Data()
        let deadline = Date().addingTimeInterval(585)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&p, 1, 1000)
            if ready < 0 { break }
            if ready == 0 { continue }
            let n = read(fd, &buffer, buffer.count)
            if n <= 0 { break }
            answer.append(contentsOf: buffer[0..<n])
            if answer.contains(0x0A) { break }
        }
        close(fd)
        if let text = String(data: answer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), text.hasPrefix("{") {
            FileHandle.standardOutput.write(Data((text + "\n").utf8))
        }
        exit(0)
    }

    /// Whether the hook waits for an answer: only for a real permission request. A question or a
    /// plan is the app's to answer, so the hook writes and leaves at once and prints nothing.
    static func shouldWait(_ payload: [String: Any]) -> Bool {
        guard payload["hook_event_name"] as? String == "PermissionRequest" else { return false }
        if let name = payload["tool_name"] as? String, AgentHookConfig.questionTools.contains(name) { return false }
        return true
    }

    /// `perch-hook notify --result failed --title Deploy "It broke"`. Old flags are aliases:
    /// `--failed`/`--error` = failed, `--needs`/`--waiting` = needs-decision, no flag = success.
    /// Returns nil when `PERCH_NOTIFY` is exactly `off` (send nothing, exit 0). An unknown result
    /// type gives `["status": "unknown"]` alone, so no text or folder leaves the process.
    static func notifyPayload(_ args: [String],
                              env: [String: String] = ProcessInfo.processInfo.environment,
                              cwd: String = FileManager.default.currentDirectoryPath) -> [String: Any]? {
        if env["PERCH_NOTIFY"] == "off" { return nil }
        var status = "success", unknown = false, title: String?, words: [String] = []
        func result(_ value: String?) {
            switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "success": status = "success"; unknown = false
            case "failed": status = "failed"; unknown = false
            case "needs-decision": status = "needs-decision"; unknown = false
            default: unknown = true
            }
        }
        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--result":
                if i + 1 < args.count { i += 1; result(args[i]) } else { result(nil) }
            case "--failed", "--error": status = "failed"; unknown = false
            case "--needs", "--waiting": status = "needs-decision"; unknown = false
            case "--started", "--working": status = "started"; unknown = false
            case "--title" where i + 1 < args.count: i += 1; title = args[i]
            default:
                if arg.hasPrefix("--result=") { result(String(arg.dropFirst("--result=".count))) } else { words.append(arg) }
            }
            i += 1
        }
        if unknown { return ["status": "unknown"] }
        var out: [String: Any] = ["status": status, "message": words.joined(separator: " "), "cwd": cwd]
        if let title { out["title"] = title }
        return out
    }
}

// MARK: - The listening end, inside Perch

/// What Perch needs from a hook's connection to answer a request: tests use a stub, never a socket.
protocol AgentReplyChannel: AnyObject {
    /// The hook is still there to receive an answer.
    var isOpen: Bool { get }
    /// The hook went away without an answer.
    var onClose: () -> Void { get set }
    /// Sends the answer (or nothing, to step back) and closes.
    func reply(_ text: String?)
}

/// One hook that's connected. Approval hooks stay open until they're answered.
final class AgentConnection: AgentReplyChannel {
    private let fd: Int32
    private let queue: DispatchQueue
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var finished = false
    /// The hook went away without an answer: the tool was answered somewhere else, or quit.
    var onClose: () -> Void = {}

    init(fd: Int32, queue: DispatchQueue) {
        self.fd = fd
        self.queue = queue
    }

    fileprivate func start(onLine: @escaping (Data) -> Void) {
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        var delivered = false
        s.setEventHandler { [weak self] in
            guard let self else { return }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = read(self.fd, &chunk, chunk.count)
            if n <= 0 {
                self.shut()
                DispatchQueue.main.async { self.onClose() }
                return
            }
            guard !delivered else { return }
            self.buffer.append(contentsOf: chunk[0..<n])
            if self.buffer.count > 4_000_000 { self.shut(); return }
            if let nl = self.buffer.firstIndex(of: 0x0A) {
                delivered = true
                let line = self.buffer[..<nl]
                onLine(Data(line))
            }
        }
        s.setCancelHandler { [fd] in close(fd) }
        source = s
        s.resume()
    }

    /// Whether the hook is still there. A peek, never a read; called when a button is pressed.
    var isOpen: Bool {
        queue.sync { !finished && peerStillThere() }
    }

    private func peerStillThere() -> Bool {
        var byte: UInt8 = 0
        let n = recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
        if n == 0 { return false }                       // the peer closed
        if n > 0 { return true }                         // data waiting, so still there
        return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR
    }

    /// Sends the answer (or nothing, to step back) and closes.
    func reply(_ text: String?) {
        queue.async { [weak self] in
            guard let self, !self.finished else { return }
            if let text {
                let data = Array((text + "\n").utf8)
                _ = data.withUnsafeBytes { write(self.fd, $0.baseAddress, $0.count) }
            }
            self.shut()
        }
    }

    private func shut() {
        guard !finished else { return }
        finished = true
        source?.cancel()
    }
}

final class AgentSocketServer {
    private let queue = DispatchQueue(label: "com.nishant.perch.agents")
    private var listenFD: Int32 = -1
    private var source: DispatchSourceRead?
    /// A line arrived, on the main thread.
    var onMessage: (_ envelope: [String: Any], _ connection: AgentConnection) -> Void = { _, c in c.reply(nil) }

    var isListening: Bool { listenFD >= 0 }

    func start() {
        guard listenFD < 0 else { return }
        let path = AgentLink.socketPath
        try? FileManager.default.createDirectory(at: AgentLink.folder, withIntermediateDirectories: true)
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, var addr = AgentLink.sockaddr(path) else { return }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, listen(fd, 32) == 0 else { close(fd); return }
        chmod(path, 0o600)   // only you
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        listenFD = fd
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        s.setEventHandler { [weak self] in self?.acceptAll() }
        s.setCancelHandler { close(fd) }
        source = s
        s.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        listenFD = -1
        unlink(AgentLink.socketPath)
    }

    private func acceptAll() {
        while true {
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else { return }
            // Only the same user's processes: the socket's mode already says so; check anyway.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { close(client); continue }
            var one: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            let connection = AgentConnection(fd: client, queue: queue)
            connection.start { [weak self] line in
                guard let json = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else {
                    connection.reply(nil); return
                }
                DispatchQueue.main.async { self?.onMessage(json, connection) }
            }
        }
    }
}
