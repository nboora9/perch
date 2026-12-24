import Foundation

/// Connects Perch to Claude Code and Codex by adding its hooks to their settings files, and
/// disconnects it by taking them out again. Your own settings and hooks are never changed:
/// the file is read, Perch's entries are added or removed, and it's written back. A copy of
/// the file as it was is kept beside it the first time.
enum AgentIntegrations {
    enum Status: Equatable {
        /// The tool isn't on this Mac (no settings folder).
        case notFound
        case off
        case on
        /// Perch's hooks are there but incomplete or out of date.
        case needsReinstall
        /// The settings file couldn't be read as JSON: Perch won't touch it.
        case unreadable
    }

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// The settings file Perch's hooks go into.
    static func settingsFile(_ tool: AgentTool) -> URL? {
        switch tool {
        case .claudeCode:
            let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".claude")
            return dir.appendingPathComponent("settings.json")
        case .codex:
            let dir = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
                ?? home.appendingPathComponent(".codex")
            return dir.appendingPathComponent("hooks.json")
        default:
            return nil
        }
    }

    static func status(_ tool: AgentTool, file: URL? = nil) -> Status {
        guard let url = file ?? settingsFile(tool) else { return .notFound }
        guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) else { return .notFound }
        guard let root = read(url) else { return .unreadable }
        switch AgentHookConfig.installState(root, tool: tool) {
        case .none: return .off
        case .current: return .on
        case .stale: return .needsReinstall
        }
    }

    /// The file as JSON; an absent or empty file is an empty object. nil: it isn't JSON.
    static func read(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        if data.allSatisfy({ [0x20, 0x0A, 0x0D, 0x09].contains($0) }) { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    enum Failure: Error, Equatable { case notFound, unreadable, writeFailed }

    @discardableResult
    static func connect(_ tool: AgentTool, file: URL? = nil, command: String? = nil) -> Result<Void, Failure> {
        change(tool, file: file) { AgentHookConfig.install(into: $0, tool: tool, command: command ?? AgentLink.command(for: tool)) }
    }

    @discardableResult
    static func disconnect(_ tool: AgentTool, file: URL? = nil) -> Result<Void, Failure> {
        change(tool, file: file) { AgentHookConfig.remove(from: $0) }
    }

    private static func change(_ tool: AgentTool, file: URL?, _ edit: ([String: Any]) -> [String: Any]) -> Result<Void, Failure> {
        guard let url = file ?? settingsFile(tool) else { return .failure(.notFound) }
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.deletingLastPathComponent().path) else { return .failure(.notFound) }
        guard let root = read(url) else { return .failure(.unreadable) }
        let changed = edit(root)
        if NSDictionary(dictionary: changed).isEqual(to: root) { return .success(()) }
        // The first time Perch changes it, keep the file as it was.
        let backup = url.appendingPathExtension("before-perch")
        if fm.fileExists(atPath: url.path), !fm.fileExists(atPath: backup.path) {
            try? fm.copyItem(at: url, to: backup)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: changed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              (try? (data + Data("\n".utf8)).write(to: url, options: .atomic)) != nil else { return .failure(.writeFailed) }
        return .success(())
    }
}
