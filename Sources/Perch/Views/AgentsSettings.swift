import SwiftUI
import AppKit

// Settings › AI Agents: connect the tools, and choose what the notch does for them.

extension SettingsView {
    var agentsPane: some View {
        AgentsSettingsPane()
    }
}

struct AgentsSettingsPane: View {
    @EnvironmentObject var prefs: Preferences
    @ObservedObject private var agents = AgentCenter.shared
    /// Re-read after each change, since the files belong to other apps.
    @State private var status: [AgentTool: AgentIntegrations.Status] = [:]
    @State private var problem: String?
    @State private var copied = false
    @State private var copiedCommand = false
    @State private var copiedInstruction = false

    var body: some View {
        // 1. The tools.
        Section {
            toolRow(.claudeCode).setting("Claude Code")
            toolRow(.codex).setting("Codex")
            Toggle(isOn: $prefs.agentsWatchChatApps) {
                Text("Watch the Claude and ChatGPT apps")
                Text("Says when a reply is ready while you're in another app. Uses the Accessibility permission.")
            }
            .setting("Watch the Claude and ChatGPT apps")
            .onChange(of: prefs.agentsWatchChatApps) { _, _ in agents.updateChatWatch() }
        } header: {
            Text("Agents")
        } footer: {
            Footnote(problem ?? "Connect adds \(Brand.name)'s hooks to the tool's own settings; your other settings stay as they are, and a copy of the file is kept the first time. Codex runs a new hook only once you trust it: type /hooks in Codex, or open Settings › Hooks in the Codex app. Claude Code covers the terminal, VS Code and the Claude app's Code tab.")
        }

        // 2. What the notch does.
        Section {
            Toggle(isOn: $prefs.agentsApproveFromNotch) {
                Text("Allow and Deny from the notch")
                Text("Shows the exact command first. Nothing is ever approved by itself, and its own prompt still works.")
            }
            .setting("Allow and Deny from the notch")
            Toggle(isOn: $prefs.agentsShowDone) {
                Text("Say when an agent finishes")
                Text("What it did, in its own words, with Open to go straight to it.")
            }
            .setting("Say when an agent finishes")
            Picker(selection: $prefs.agentsWing) {
                ForEach(AgentWingStyle.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("While agents work")
                Text("What sits beside the camera when nothing else is on the island.")
            }
            .setting("While agents work")
        } header: {
            Text("In the notch")
        } footer: {
            Footnote("Agents never hide your music: beside music or a timer they show as a small badge, and on their own their count takes both sides of the island. Your Agents page lists them all. In Focus, on a call, in full screen or while sharing your screen nothing opens: a quiet count on the island waits for you. \(Brand.name) never plays a sound for agents. To stop agents opening the notch at all, turn off ★ Important for AI Agents in Features.")
        }

        // 3. Anything else.
        Section {
            Toggle(isOn: $prefs.agentsResultNotices) {
                Text("Result notices from agents and scripts")
                Text("Done, failed or needs your decision, sent with the command below. Failed and decisions show even when AI Agents isn't Important.")
            }
            .setting("Result notices from agents and scripts")
            LabeledContent {
                Button(copiedCommand ? "Copied" : "Copy") {
                    Self.copyToPasteboard(Self.resultCommand(launcher: launcherPath))
                    copiedCommand = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedCommand = false }
                }
            } label: {
                Text("Send a result")
                Text(Self.resultCommand(launcher: launcherPath)).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
            .setting("Send a result")
            LabeledContent {
                Button(copiedInstruction ? "Copied" : "Copy") {
                    Self.copyToPasteboard(Self.agentInstruction(launcher: launcherPath))
                    copiedInstruction = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedInstruction = false }
                }
            } label: {
                Text("Agent instruction")
                Text(Self.agentInstruction(launcher: launcherPath)).font(.caption).textSelection(.enabled)
            }
            .setting("Agent instruction")
            LabeledContent {
                Button(copied ? "Copied" : "Copy") {
                    Self.copyToPasteboard(notifyExample)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
            } label: {
                Text("Notify from a script")
                Text(notifyExample).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
            .setting("Notify from a script")
        } header: {
            Text("Other tools")
        } footer: {
            Footnote("Add it to the end of a build, a test run or any agent: \(Brand.name) says it's done. Add --failed when it went wrong. Set PERCH_NOTIFY=off in a project or script to keep it quiet.")
        }
        .onAppear(perform: refresh)
    }

    /// Works pasted into any shell: $HOME expands inside double quotes.
    private var launcherPath: String {
        AgentLink.launcher.path.replacingOccurrences(of: NSHomeDirectory(), with: "$HOME")
    }

    private var notifyExample: String { "\"\(launcherPath)\" notify \"Build finished\"" }

    /// The three result types, one command each.
    static func resultCommand(launcher: String) -> String {
        """
        "\(launcher)" notify --result success "Ready to commit"
        "\(launcher)" notify --result failed "Tests failed"
        "\(launcher)" notify --result needs-decision "Pick a database"
        """
    }

    /// One sentence to paste into an agent's own instructions. Only the pasteboard is written.
    static func agentInstruction(launcher: String) -> String {
        "When you finish a task, run \"\(launcher)\" notify --result success \"<one short line>\"; use --result failed if the build or tests failed, or --result needs-decision if you need me to decide before you can go on."
    }

    private static func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func refresh() {
        for tool in AgentTool.hooked { status[tool] = AgentIntegrations.status(tool) }
    }

    private func toolRow(_ tool: AgentTool) -> some View {
        LabeledContent {
            toolButton(tool)
        } label: {
            Text(tool.name)
            Text(statusLine(tool))
        }
    }

    @ViewBuilder
    private func toolButton(_ tool: AgentTool) -> some View {
        let s = status[tool] ?? .off
        switch s {
        case .on:
            Button("Disconnect") { change(tool, connect: false) }
        case .off:
            Button("Connect") { change(tool, connect: true) }
        case .needsReinstall:
            Button(Self.buttonTitle(s) ?? "Reinstall") { change(tool, connect: true) }
        case .notFound:
            Text("Not installed").foregroundStyle(.secondary)
        case .unreadable:
            Text("Can't read its settings").foregroundStyle(.secondary)
        }
    }

    private func statusLine(_ tool: AgentTool) -> String {
        Self.statusLine(status[tool] ?? .off, heard: agents.lastHeard[tool])
    }

    /// The button a status offers, if it offers one that changes the hooks.
    static func buttonTitle(_ status: AgentIntegrations.Status) -> String? {
        switch status {
        case .needsReinstall: return "Reinstall"
        case .off: return "Connect"
        case .on: return "Disconnect"
        case .notFound, .unreadable: return nil
        }
    }

    static func statusLine(_ status: AgentIntegrations.Status, heard: Date?) -> String {
        switch status {
        case .on:
            if let heard {
                return "Working · last heard \(heard.formatted(.relative(presentation: .named)))"
            }
            return "Working · start a new session to begin"
        case .needsReinstall: return "Update needed · some alerts won't show until you reinstall"
        case .off: return "Not connected"
        case .notFound: return "Not found on this Mac"
        case .unreadable: return "Its settings file isn't valid JSON, so \(Brand.name) leaves it alone"
        }
    }

    private func change(_ tool: AgentTool, connect: Bool) {
        AgentLink.writeLauncher()
        let result = connect ? AgentIntegrations.connect(tool) : AgentIntegrations.disconnect(tool)
        switch result {
        case .success: problem = nil
        case .failure(.notFound): problem = "\(tool.name) isn't set up on this Mac yet."
        case .failure(.unreadable): problem = "\(tool.name)'s settings file isn't valid JSON, so \(Brand.name) left it alone."
        case .failure(.writeFailed): problem = "\(Brand.name) couldn't save \(tool.name)'s settings."
        }
        refresh()
    }
}
