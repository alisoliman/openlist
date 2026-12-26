//
//  HandoffServer.swift
//  openlist-mcp handoff --agent <claude|codex>
//
//  The small MCP server Openlist's plugins give an agent: two tools, one to
//  read the task it was handed and one to say how it went. It works from the
//  shared folder alone, so it uses no network and needs no token, and it
//  works while Openlist is closed. It can't reach the library.
//

import Foundation

enum HandoffTools {
    static let read = "openlist_read_task"
    static let report = "openlist_report"
    static let names = [read, report]

    static var catalog: [[String: Any]] { [
        [
            "name": read,
            "title": "Read the task from Openlist",
            "description": """
            Read the Openlist task this chat was handed, in full and up to date: its title, note, subtasks and link, and the names of its files. \
            Give a file's id to get that file. Only works with the handoff code from the prompt.
            """,
            "inputSchema": [
                "type": "object",
                "properties": [
                    "code": ["type": "string", "description": "The handoff code from the prompt, starting with oh_"],
                    "file": ["type": "string", "description": "A file's id, to read that file instead of the task"],
                ],
                "required": ["code"],
                "additionalProperties": false,
            ] as [String: Any],
            "annotations": ["readOnlyHint": true, "destructiveHint": false, "openWorldHint": false],
        ],
        [
            "name": report,
            "title": "Report to Openlist",
            "description": """
            Tell the person how their Openlist task went. Call it once each time you stop, as the last thing you do. \
            Say finished only when the whole task is done and checked. If you need something from them, say question, \
            and offer up to three short answers with the one you would pick first. \
            Write the summary for someone who hasn't seen this chat: what changed for them, then anything they should check. \
            Plain sentences, no Markdown, no file lists.
            """,
            "inputSchema": [
                "type": "object",
                "properties": [
                    "code": ["type": "string", "description": "The handoff code from the prompt, starting with oh_"],
                    "outcome": ["type": "string", "enum": HandoffSignal.Outcome.allCases.map(\.rawValue),
                                "description": "finished: the whole task is done. question: you need an answer to go on. cannot_finish: you had to give up, and the summary says why"],
                    "summary": ["type": "string", "description": "One to four plain sentences. For a question, the question itself, with what they need to know to answer it"],
                    "answers": ["type": "array", "items": ["type": "string"], "maxItems": HandoffText.answers,
                                "description": "For a question only: up to three answers of a few words each, the one you would pick first"],
                    "links": ["type": "array", "items": ["type": "string"], "maxItems": HandoffText.links,
                              "description": "https addresses of the work, such as its pull request"],
                    "follow_ups": ["type": "array", "items": ["type": "string"], "maxItems": HandoffText.followUps,
                                   "description": "Separate tasks you noticed and didn't do, each as a task's title. Leave it out if there are none"],
                ],
                "required": ["code", "outcome", "summary"],
                "additionalProperties": false,
            ] as [String: Any],
            "annotations": ["readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false],
        ],
    ] }
}

struct HandoffServer {
    let agent: String
    let folder: HandoffFolder
    static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    func run() {
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty else { continue }
            guard line.utf8.count <= 4 * 1024 * 1024,
                  let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Send one JSON-RPC message per line."]])
                continue
            }
            // Notifications, and answers to requests this server never makes, get none.
            guard let method = message["method"] as? String, let id = message["id"], !(id is NSNull) else { continue }
            switch answer(method, message["params"] as? [String: Any] ?? [:]) {
            case .success(let result): send(["jsonrpc": "2.0", "id": id, "result": result])
            case .failure(let error): send(["jsonrpc": "2.0", "id": id, "error": ["code": error.code, "message": error.message]])
            }
        }
    }

    struct Failure: Error {
        let code: Int
        let message: String
    }

    func answer(_ method: String, _ params: [String: Any]) -> Result<[String: Any], Failure> {
        switch method {
        case "initialize":
            let client = params["clientInfo"] as? [String: Any]
            HandoffHook.hello(agent, hooks: false, agentVersion: client?["version"] as? String, folder: folder)
            let asked = params["protocolVersion"] as? String ?? ""
            return .success([
                "protocolVersion": Self.versions.contains(asked) ? asked : Self.versions[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "openlist", "title": "Openlist",
                               "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"],
                "instructions": "Only for chats whose prompt has an Openlist handoff code, starting with oh_. Ignore these tools in any other chat.",
            ])
        case "ping": return .success([:])
        case "tools/list": return .success(["tools": HandoffTools.catalog])
        case "tools/call":
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            switch params["name"] as? String {
            case HandoffTools.read: return .success(read(arguments))
            case HandoffTools.report: return .success(report(arguments, meta: params["_meta"] as? [String: Any] ?? [:]))
            default: return .failure(Failure(code: -32602, message: "Openlist has no such tool."))
            }
        default: return .failure(Failure(code: -32601, message: "Openlist doesn't support \(method)."))
        }
    }

    // MARK: Tools

    private static func text(_ text: String, isError: Bool = false) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": isError]
    }

    private static let gone = "This handoff has ended, or the code isn't one of Openlist's. Check the code in the prompt. If it's right, the person took the task back, so stop here and tell them in the chat."

    func read(_ arguments: [String: Any]) -> [String: Any] {
        guard let code = (arguments["code"] as? String).flatMap(HandoffCode.init), let task = folder.task(code), !task.isDone
        else { return Self.text(Self.gone, isError: true) }
        guard let id = arguments["file"] as? String, !id.isEmpty else {
            let files = task.files.map { "- \($0.name) (id \($0.id))" }.joined(separator: "\n")
            return Self.text(task.text + (files.isEmpty ? "" : "\n\nFiles, each read with its id:\n" + files))
        }
        // The id is looked up in the task, never used as a path.
        guard let file = task.files.first(where: { $0.id == id }), UUID(uuidString: file.id) != nil,
              let data = HandoffFolder.read(folder.files(code).appendingPathComponent(file.id), limit: HandoffFolder.taskLimit)
        else { return Self.text("That file isn't here. The task's files are listed when you read it without an id.", isError: true) }
        if file.type.hasPrefix("image/") {
            return ["content": [["type": "image", "data": data.base64EncodedString(), "mimeType": file.type]], "isError": false]
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return Self.text("\(file.name) isn't text or a picture, so it can't be read here. Ask the person for what you need from it.", isError: true)
        }
        return Self.text(text)
    }

    func report(_ arguments: [String: Any], meta: [String: Any]) -> [String: Any] {
        guard let code = (arguments["code"] as? String).flatMap(HandoffCode.init), folder.task(code) != nil
        else { return Self.text(Self.gone, isError: true) }
        guard let outcome = (arguments["outcome"] as? String).flatMap(HandoffSignal.Outcome.init) else {
            return Self.text("Say how it went: finished, question or cannot_finish.", isError: true)
        }
        let summary = HandoffText.summary(HandoffLine.plain(arguments["summary"] as? String ?? ""))
        guard !summary.isEmpty else { return Self.text("Write a short summary for the person.", isError: true) }
        func list(_ key: String, _ limit: Int, _ length: Int) -> [String] {
            (arguments[key] as? [Any] ?? []).compactMap { $0 as? String }.map { HandoffText.oneLine($0, length) }
                .filter { !$0.isEmpty }.prefix(limit).map { $0 }
        }
        let chat = ProcessInfo.processInfo.environment["CLAUDE_CODE_SESSION_ID"] ?? meta["threadId"] as? String
        var signal = HandoffSignal(at: .now, agent: agent, code: code, chat: chat, kind: .report, text: summary)
        signal.outcome = outcome
        signal.links = (arguments["links"] as? [Any] ?? []).compactMap { $0 as? String }.compactMap(HandoffText.link)
            .prefix(HandoffText.links).map(\.absoluteString)
        signal.followUps = list("follow_ups", HandoffText.followUps, HandoffText.line)
        signal.answers = outcome == .question ? list("answers", HandoffText.answers, HandoffText.answer) : []
        do {
            try folder.post(signal)
        } catch {
            return Self.text("Openlist couldn't be told: \(error.localizedDescription) Give the person your summary in the chat instead.", isError: true)
        }
        return Self.text("Openlist has it. The person sees your summary on the task.")
    }

    private func send(_ message: [String: Any]) {
        guard var line = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
        line.append(0x0A)
        try? FileHandle.standardOutput.write(contentsOf: line)
    }
}
