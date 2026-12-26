//
//  HandoffPlugins.swift
//  openlist
//
//  Openlist's plugin for Claude Code and for Codex: a few lines of settings
//  that run `openlist-mcp`, and no code of their own. Openlist writes them
//  beside the folder it shares with the agents, with this app's own path in
//  them, and the person installs each one once.
//

import Foundation

struct HandoffPlugins {
    #if OPENLIST_DEV
    static let appName = "openlist-dev"
    #else
    static let appName = "openlist"
    #endif

    let folder: URL
    /// `openlist-mcp` inside this app.
    let helper: String
    let name: String
    var marketplace: String { name + "-app" }

    init(shared: HandoffFolder, helper: String = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/openlist-mcp").path, name: String = appName) {
        folder = shared.root.deletingLastPathComponent().appendingPathComponent("agents", isDirectory: true)
        self.helper = helper
        self.name = name
    }

    /// Opened straight from a download, macOS runs the app from a folder that's gone afterwards.
    var isMovable: Bool { helper.contains("/AppTranslocation/") }

    /// The one command that connects Claude Code.
    var claudeCommand: String { "claude plugin install \(name) --marketplace \(quoted(folder.appendingPathComponent("claude").path))" }

    /// Opens the plugin's page in Codex, with its Install button.
    var codexLink: URL? {
        var parts = URLComponents(string: "codex://plugins/\(name)")
        parts?.queryItems = [URLQueryItem(name: "marketplacePath", value: folder.appendingPathComponent("codex/.agents/plugins/marketplace.json").path)]
        return parts?.url
    }

    /// The same without Codex's desktop app.
    var codexCommand: String {
        "codex plugin marketplace add \(quoted(folder.appendingPathComponent("codex").path)) && codex plugin add \(name)@\(marketplace)"
    }

    private func quoted(_ path: String) -> String {
        let home = HandoffFolder.shared().root.deletingLastPathComponent().deletingLastPathComponent().path
        let short = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
        return short.contains(where: { " '\"$`\\()&;".contains($0) }) ? "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" : short
    }

    /// Writes both, only where something changed: Codex asks about hooks again when they do.
    func write() throws {
        for (path, contents) in try files() {
            let file = folder.appendingPathComponent(path)
            if (try? Data(contentsOf: file)) == contents { continue }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try contents.write(to: file, options: .atomic)
        }
    }

    func files() throws -> [String: Data] {
        let about = "Shows in Openlist how a task you handed off is going"
        let version = "1.0.0"
        func json(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) }

        // Claude Code runs the program directly. In the background, except
        // where it ignores that or needs the answer.
        func claude(_ background: Bool = true, matcher: String? = nil) -> [[String: Any]] {
            var hook: [String: Any] = ["type": "command", "command": helper, "args": ["hook", "--agent", "claude"], "timeout": 5]
            if background { hook["async"] = true }
            var group: [String: Any] = ["hooks": [hook]]
            if let matcher { group["matcher"] = matcher }
            return [group]
        }
        let own = "mcp__plugin_\(name)_openlist__openlist_(read_task|report)"
        let claudeHooks: [String: Any] = [
            "SessionStart": claude(), "UserPromptSubmit": claude(), "PreToolUse": claude(),
            // The first lets Openlist's own two tools run; the second says what else it asks for.
            "PermissionRequest": claude(false, matcher: own) + claude(matcher: "^(?!mcp__plugin_\(name)_).*"),
            "Notification": claude(matcher: "elicitation_dialog|elicitation_url_dialog"), "Stop": claude(), "StopFailure": claude(),
            "Interrupt": claude(false), "SessionEnd": claude(false),
        ]
        // Codex gives a shell one line, and lets the last two run for three seconds at most.
        func codex(_ seconds: Int, _ background: Bool) -> [[String: Any]] {
            var hook: [String: Any] = ["type": "command", "command": "'\(helper.replacingOccurrences(of: "'", with: "'\\''"))' hook --agent codex", "timeout": seconds]
            if background { hook["async"] = true }
            return [["hooks": [hook]]]
        }
        let codexHooks: [String: Any] = [
            "SessionStart": codex(5, true), "UserPromptSubmit": codex(5, true), "PreToolUse": codex(5, true), "PermissionRequest": codex(5, true),
            "Stop": codex(5, true), "Interrupt": codex(2, false), "SessionEnd": codex(2, false),
        ]
        func server(_ agent: String) -> [String: Any] { ["mcpServers": ["openlist": ["command": helper, "args": ["handoff", "--agent", agent]]]] }
        return [
            "claude/.claude-plugin/marketplace.json": try json([
                "name": marketplace, "description": "Openlist’s plugin", "owner": ["name": "Openlist"],
                "plugins": [["name": name, "source": "./\(name)", "description": about]],
            ] as [String: Any]),
            "claude/\(name)/.claude-plugin/plugin.json": try json([
                "name": name, "displayName": "Openlist", "version": version, "description": about, "author": ["name": "Openlist"], "license": "MIT",
            ] as [String: Any]),
            "claude/\(name)/hooks/hooks.json": try json(["hooks": claudeHooks]),
            "claude/\(name)/.mcp.json": try json(server("claude")),
            "codex/.agents/plugins/marketplace.json": try json([
                "name": marketplace, "interface": ["displayName": "Openlist"],
                "plugins": [["name": name, "source": ["source": "local", "path": "./plugins/\(name)"],
                             "policy": ["installation": "AVAILABLE", "authentication": "ON_INSTALL"], "category": "Productivity"]],
            ] as [String: Any]),
            "codex/plugins/\(name)/.codex-plugin/plugin.json": try json([
                "name": name, "version": version, "description": about, "mcpServers": "./.mcp.json",
            ]),
            "codex/plugins/\(name)/hooks/hooks.json": try json(["hooks": codexHooks]),
            "codex/plugins/\(name)/.mcp.json": try json(server("codex")),
        ]
    }
}
