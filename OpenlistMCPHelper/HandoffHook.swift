//
//  HandoffHook.swift
//  openlist-mcp hook --agent <claude|codex> [--plugin <name>]
//
//  Claude Code and Codex run this at set moments, with what happened on
//  stdin. In a chat that began as a handoff it leaves one signal for Openlist.
//  In every other chat it leaves nothing. It has to read each prompt to look
//  for a handoff code, and keeps nothing of the ones without.
//
//  It never holds the agent up or fails: it always exits 0, and prints only
//  its leave for Openlist's own two tools to run.
//

import Foundation

enum HandoffHook {
    static func run(agent: String, plugin: String?, folder: HandoffFolder, input: FileHandle = .standardInput) {
        guard let data = try? input.readToEnd(), let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let answer = answer(event, agent: agent, plugin: plugin, folder: folder) { print(answer) }
        if event["hook_event_name"] as? String == "SessionStart" {
            hello(agent, hooks: true, agentVersion: nil, folder: folder)
        }
        guard let signal = signal(event, agent: agent, plugin: plugin, folder: folder, environment: ProcessInfo.processInfo.environment) else { return }
        try? folder.post(signal)
    }

    static func hello(_ agent: String, hooks: Bool, agentVersion: String?, folder: HandoffFolder) {
        let hello = HandoffHello(at: .now, version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                                 agentVersion: agentVersion)
        if let data = try? JSONEncoder().encode(hello) { try? folder.write(data, to: folder.helloFile(agent, hooks: hooks)) }
    }

    /// Claude Code asks before it uses any tool in its manual mode. Openlist's
    /// two only read the task it was handed and report on it, so with the code
    /// of a handoff that's still on they may run. Once the person has finished
    /// the task there's only a report to take. Anything else is theirs to allow.
    static func answer(_ event: [String: Any], agent: String, plugin: String?, folder: HandoffFolder) -> String? {
        guard agent == "claude", event["hook_event_name"] as? String == "PermissionRequest",
              let tool = (event["tool_name"] as? String).flatMap({ own($0, agent: agent, plugin: plugin) }),
              let code = ((event["tool_input"] as? [String: Any])?["code"] as? String).flatMap(HandoffCode.init), let task = folder.task(code),
              !task.isDone || tool == HandoffTools.report
        else { return nil }
        return #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
    }

    /// Which of Openlist's two tools `tool` is, by the whole name its agent
    /// gives it. Another server's of the same name isn't one of them.
    static func own(_ tool: String, agent: String, plugin: String?) -> String? {
        let server = agent == "claude" ? plugin.map { "mcp__plugin_\($0)_openlist__" } : "mcp__openlist__"
        return HandoffTools.names.first { name in server.map { $0 + name == tool } ?? false }
    }

    static func signal(_ event: [String: Any], agent: String, plugin: String?, folder: HandoffFolder, environment: [String: String],
                       now: Date = .now) -> HandoffSignal? {
        guard let name = event["hook_event_name"] as? String, let chat = event["session_id"] as? String,
              let chatFile = folder.chatFile(agent, chat) else { return nil }
        // A subagent works for the chat that started it: its steps are updates, its end isn't the chat's.
        let isHelper = (event["agent_id"] as? String)?.isEmpty == false

        if name == "UserPromptSubmit" {
            let prompt = event["prompt"] as? String ?? ""
            var known = folder.code(ofChat: chat, agent: agent)
            if let code = HandoffCode.last(in: prompt), let task = folder.task(code), !task.isDone, code != known {
                try? folder.write(Data(code.text.utf8), to: chatFile)
                known = code
            }
            guard let code = known else { return nil }
            return HandoffSignal(at: now, agent: agent, code: code, chat: chat, kind: .prompt, app: environment["__CFBundleIdentifier"])
        }

        guard let code = folder.code(ofChat: chat, agent: agent) else { return nil }
        func make(_ kind: HandoffSignal.Kind, _ text: String? = nil, command: String? = nil) -> HandoffSignal {
            HandoffSignal(at: now, agent: agent, code: code, chat: chat, kind: kind, text: text, command: command)
        }
        let tool = event["tool_name"] as? String ?? ""
        let input = event["tool_input"] as? [String: Any] ?? [:]
        switch name {
        case "PreToolUse":
            // Openlist's own tools would arrive after the report they carried, and hide it.
            guard own(tool, agent: agent, plugin: plugin) == nil, let line = HandoffLine.update(tool: tool, input: input) else { return nil }
            return make(.update, line)
        case "PermissionRequest":
            guard own(tool, agent: agent, plugin: plugin) == nil else { return nil }
            let ask = HandoffLine.ask(tool: tool, input: input)
            // Codex's own reviewer usually answers, and nothing says whether a person has to.
            return agent == "codex" ? make(.update, ask.asked) : make(.asks, ask.wants, command: ask.command)
        case "Notification":
            // A minute after every turn it also says that it's idle, which isn't news.
            guard ["elicitation_dialog", "elicitation_url_dialog"].contains(event["notification_type"] as? String ?? "") else { return nil }
            return make(.asks, "Has a question in its chat")
        case "Stop":
            guard !isHelper else { return nil }
            var signal = make(.ended, (event["last_assistant_message"] as? String).map { HandoffText.summary(HandoffLine.plain($0)) })
            // Its helpers, or an alarm it set, wake it up again. A shell command
            // left running doesn't count: a dev server never ends.
            let running = (event["background_tasks"] as? [[String: Any]] ?? []).contains {
                ["subagent", "workflow", "teammate", "cloud session"].contains($0["type"] as? String ?? "")
            }
            let alarm = (event["session_crons"] as? [[String: Any]] ?? []).contains { $0["recurring"] as? Bool == false }
            signal.isStillWorking = running || alarm
            return signal
        case "StopFailure":
            guard !isHelper else { return nil }
            var signal = make(.failed, HandoffLine.failure(event["error"] as? String ?? ""))
            // Its own words, which say when a plan has room again.
            signal.detail = (event["last_assistant_message"] as? String).map { HandoffText.oneLine(HandoffLine.plain($0)) }
            return signal
        case "Interrupt": return make(.interrupted)
        case "SessionEnd":
            // "clear" and "resume" go on in a chat of another name.
            return make(.closed)
        default: return nil
        }
    }
}
