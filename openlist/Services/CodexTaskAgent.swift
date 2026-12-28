//
//  CodexTaskAgent.swift
//  openlist
//

import Foundation
import Security

/// One ephemeral Codex thread per handoff. No PATH lookup, personal Codex
/// profile, shell, plugins, MCP servers, working tree or shared conversation.
nonisolated enum CodexTaskAgent {
    private static let candidates = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
    ]

    static var installed: Bool { candidates.contains { FileManager.default.isExecutableFile(atPath: $0) } }

    private static func executable() throws -> URL {
        let policy = #"anchor apple generic and certificate leaf[subject.OU] = "2DC432GLL2" and identifier "codex""#
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(policy as CFString, [], &requirement) == errSecSuccess,
              let requirement else { throw ChatGPTError.codex }
        for path in candidates {
            let url = URL(fileURLWithPath: path)
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
                  SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { continue }
            return url
        }
        throw ChatGPTError.codex
    }

    /// The OAuth token belongs only to the signed child. Never add it to
    /// command-line arguments, config, the prompt or the inherited environment.
    static func arguments(research: Bool) -> [String] {
        let config = [
            "model_provider=\"openai_chatgpt_plan\"",
            "model_providers.openai_chatgpt_plan.name=\"ChatGPT plan\"",
            "model_providers.openai_chatgpt_plan.base_url=\"https://api.openai.com/v1\"",
            "model_providers.openai_chatgpt_plan.env_key=\"ACCESS_TOKEN\"",
            "model_providers.openai_chatgpt_plan.wire_api=\"responses\"",
            "model_providers.openai_chatgpt_plan.requires_openai_auth=false",
            "model_providers.openai_chatgpt_plan.supports_websockets=false",
            "web_search=\"\(research ? "live" : "disabled")\"",
            "shell_environment_policy.inherit=\"none\"", "analytics.enabled=false",
            "history.persistence=\"none\"", "check_for_update_on_startup=false",
            "include_environment_context=false", "project_doc_max_bytes=0",
            "cli_auth_credentials_store=\"file\"", "agents.max_threads=1",
        ] + ["apps", "plugins", "shell_tool", "shell_snapshot", "computer_use", "view_image", "multi_agent",
             "code_mode", "code_mode_host", "remote_plugin", "unified_exec", "in_app_browser"]
            .map { "features.\($0)=false" }
        return ["app-server", "--listen", "stdio://"] + config.flatMap { ["-c", $0] }
    }

    @concurrent static func run(_ work: TaskHandoff, bearer: String, progress: TaskHandoff.Report? = nil) async throws -> HandoffDraft {
        let process = Process()
        process.executableURL = try executable()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Openlist-Agent-\(UUID().uuidString)")
        let home = root.appendingPathComponent("home")
        let folder = root.appendingPathComponent("task")
        defer { try? FileManager.default.removeItem(at: root) }
        for dir in [root, home, folder] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        }
        process.arguments = arguments(research: work.action == .research)
        process.environment = ["HOME": home.path, "CODEX_HOME": home.path, "TMPDIR": root.path,
                               "PATH": "/usr/bin:/bin", "ACCESS_TOKEN": bearer]
        process.currentDirectoryURL = folder
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        do { try process.run() } catch { throw ChatGPTError.codex }
        let deadline = Task {
            try await Task.sleep(for: .seconds(300))
            if process.isRunning { process.terminate() }
        }
        defer {
            deadline.cancel()
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        return try await withTaskCancellationHandler {
            var turn = CodexTurn(work: work, folder: folder.path)
            func send(_ message: [String: Any]) throws {
                try Task.checkCancellation()
                let data = try JSONSerialization.data(withJSONObject: message) + Data([10])
                try input.fileHandleForWriting.write(contentsOf: data)
            }
            try send(turn.initialize)
            for try await line in output.fileHandleForReading.bytes.lines {
                try Task.checkCancellation()
                guard line.utf8.count <= 2_000_000,
                      let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
                else { throw ChatGPTError.codex }
                let prior = turn.stage
                if let result = try turn.receive(object, send: send) { return result }
                if prior != turn.stage { await progress?(turn.stage) }
            }
            throw ChatGPTError.codex
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

/// Newline-delimited JSON-RPC for the documented app-server handshake.
nonisolated struct CodexTurn {
    let work: TaskHandoff
    let folder: String
    private(set) var thread: String?
    private(set) var turnID: String?
    private(set) var finalMessage = ""
    private(set) var searched = false

    var stage: TaskHandoff.Stage {
        if !finalMessage.isEmpty { return .drafting }
        if searched { return .searching }
        return turnID == nil ? .contacting : .working
    }

    var initialize: [String: Any] {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        return ["id": 1, "method": "initialize",
                "params": ["clientInfo": ["name": "Openlist", "title": "Openlist", "version": version]]]
    }

    mutating func receive(_ object: [String: Any], send: ([String: Any]) throws -> Void) throws -> HandoffDraft? {
        guard object["error"] == nil else { throw ChatGPTError.codex }
        if let method = object["method"] as? String {
            // No client tools, interactive requests or approvals in this flow.
            guard object["id"] == nil else { throw ChatGPTError.unsupported }
            guard let params = object["params"] as? [String: Any], let thread, params["threadId"] as? String == thread
            else { return nil }
            switch method {
            case "item/completed":
                guard let turnID, params["turnId"] as? String == turnID, let item = params["item"] as? [String: Any] else { break }
                if item["type"] as? String == "webSearch" { searched = true }
                if item["type"] as? String == "agentMessage", item["phase"] as? String != "commentary" {
                    finalMessage = item["text"] as? String ?? ""
                }
            case "turn/completed":
                guard let turnID, let turn = params["turn"] as? [String: Any], turn["id"] as? String == turnID else { break }
                guard turn["status"] as? String == "completed" else {
                    let failure = (turn["error"] as? [String: Any])?["message"] as? String ?? ""
                    if failure.contains("subscription_sharing_usage_limit_exceeded") { throw ChatGPTError.limit }
                    throw ChatGPTError.interrupted
                }
                let sources = searched ? Self.links(in: finalMessage) : []
                return try HandoffDraft(text: finalMessage, action: work.action, sources: sources, searched: searched)
            default: break
            }
            return nil
        }
        guard let result = object["result"] as? [String: Any], let id = object["id"] as? Int else { return nil }
        switch id {
        case 1:
            try send(["method": "initialized"])
            let params: [String: Any] = ["model": work.model, "modelProvider": "openai_chatgpt_plan",
                                          "ephemeral": true, "cwd": folder, "approvalPolicy": "never",
                                          "sandbox": "read-only", "baseInstructions": work.system]
            try send(["id": 2, "method": "thread/start", "params": params])
        case 2:
            guard let id = (result["thread"] as? [String: Any])?["id"] as? String,
                  result["modelProvider"] as? String == "openai_chatgpt_plan",
                  (result["sandbox"] as? [String: Any])?["type"] as? String == "readOnly"
            else { throw ChatGPTError.codex }
            thread = id
            var params: [String: Any] = ["threadId": id, "input": [["type": "text", "text": try work.input()]]]
            if work.action == .checklist { params["outputSchema"] = TaskHandoff.checklistSchema }
            try send(["id": 3, "method": "turn/start", "params": params])
        case 3:
            turnID = (result["turn"] as? [String: Any])?["id"] as? String
        default: break
        }
        return nil
    }

    private static func links(in text: String) -> [HandoffDraft.Source] {
        text.matches(of: /https?:\/\/[^\s<>\])]+/).compactMap { match in
            HandoffDraft.Source(String(match.output), title: nil, end: text.distance(from: text.startIndex, to: match.range.upperBound))
        }
    }
}
