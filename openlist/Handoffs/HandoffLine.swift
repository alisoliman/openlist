//
//  HandoffLine.swift
//  openlist
//
//  An agent's step in the few words a row has room for: "Running swift test",
//  "Editing LoginView.swift". Compiled into the app, which reads T3 Code's
//  steps, and into `openlist-mcp`, which reads Claude Code's and Codex's.
//

import Foundation

/// What an agent is doing, in the few words a row has room for.
nonisolated enum HandoffLine {
    static func update(tool: String, input: [String: Any]) -> String? {
        switch tool {
        case "Bash", "shell", "exec_command", "local_shell", "unified_exec":
            return command(shell(input))
        case "Edit", "Write", "MultiEdit", "NotebookEdit":
            return "Editing " + (file(input["file_path"] ?? input["notebook_path"]) ?? "a file")
        case "apply_patch":
            let files = patched(input["command"] as? String ?? input["input"] as? String ?? "")
            return files.count == 1 ? "Editing \(files[0])" : files.isEmpty ? "Editing" : "Editing \(files.count) files"
        case "Read", "NotebookRead", "view_image":
            return "Reading " + (file(input["file_path"] ?? input["notebook_path"] ?? input["path"]) ?? "a file")
        case "Grep", "Glob", "LS":
            guard tool != "LS", let pattern = input["pattern"] as? String, !pattern.isEmpty else { return "Looking around the project" }
            return "Searching for " + HandoffText.oneLine(pattern, 40)
        case "WebFetch":
            return "Reading " + ((input["url"] as? String).flatMap { URLComponents(string: $0)?.host } ?? "a web page")
        case "WebSearch", "web_search": return "Searching the web"
        case "Task", "Agent", "Workflow", "spawn_agent": return "Working with a helper"
        // Its own notes, and tools for finding tools, say nothing about the task.
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch", "Skill", "update_plan", "ExitPlanMode",
             "EnterPlanMode", "AskUserQuestion", "": return nil
        default:
            guard tool.hasPrefix("mcp__") else { return nil }
            let parts = tool.components(separatedBy: "__")
            return parts.count > 2 ? "Using " + HandoffText.oneLine(parts[1].replacingOccurrences(of: "_", with: " "), 40) : nil
        }
    }

    /// What it asks to be allowed: for a row, for its own log, and the command itself.
    static func ask(tool: String, input: [String: Any]) -> (wants: String, asked: String, command: String?) {
        switch tool {
        case "Bash", "shell", "exec_command", "local_shell", "unified_exec":
            let command = shell(input).trimmingCharacters(in: .whitespacesAndNewlines)
            return ("Wants to run a command", "Asked to run " + (gist(command) ?? "a command"), HandoffText.summary(covered(command)))
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "apply_patch":
            let files = tool == "apply_patch" ? patched(input["command"] as? String ?? "") : []
            let name = files.count == 1 ? files[0] : files.count > 1 ? "\(files.count) files"
                : file(input["file_path"] ?? input["notebook_path"]) ?? "a file"
            return ("Wants to edit \(name)", "Asked to edit \(name)", nil)
        case "WebFetch":
            let address = covered(HandoffText.oneLine(input["url"] as? String ?? ""))
            let host = URLComponents(string: address)?.host ?? "a web page"
            return ("Wants to open \(host)", "Asked to open \(host)", address.isEmpty ? nil : address)
        case "AskUserQuestion", "ExitPlanMode": return ("Has a question in its chat", "Asked a question", nil)
        default:
            let parts = tool.components(separatedBy: "__")
            let name = HandoffText.oneLine((parts.last ?? tool).replacingOccurrences(of: "_", with: " "), 40)
            return ("Wants to use \(name)", "Asked to use \(name)", nil)
        }
    }

    /// "Plan used up", or what else the agent calls its trouble.
    static func failure(_ error: String) -> String {
        switch error {
        case "rate_limit": "Its plan is used up"
        case "authentication_failed", "oauth_org_not_allowed", "account_on_hold", "cloud_credential_error": "It has to sign in again"
        case "billing_error": "There’s a problem with its billing"
        case "server_error": "Its service had a problem"
        case "max_output_tokens": "Its answer grew too long"
        default: "Something went wrong"
        }
    }

    // MARK: Commands

    private static let reads: Set<String> = ["cat", "head", "tail", "less", "nl", "sed"]
    private static let looks: Set<String> = ["rg", "grep", "ls", "find", "fd", "tree", "pwd", "wc", "which", "echo", "printf", "true", "xxd", "sort", "uniq",
                                             "cut", "awk", "jq", "file", "stat", "du", "basename", "dirname"]
    private static let scripts: Set<String> = ["for", "while", "until", "if", "case", "test", "[", "[[", "{", "(", "eval"]
    private static let languages: Set<String> = ["python", "python3", "node", "ruby", "perl", "bash", "sh", "zsh", "osascript", "swift", "bun", "deno"]

    static func shell(_ input: [String: Any]) -> String {
        input["command"] as? String ?? (input["command"] as? [String])?.last ?? input["cmd"] as? String ?? ""
    }

    /// A command's own first line, its program and what comes after that.
    private static func parsed(_ text: String) -> (line: String, program: String, rest: [String])? {
        var line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("#") } ?? ""
        // "cd app && swift test": where it runs isn't the news.
        while let range = line.range(of: #"^(?:cd|export|source|set)\s[^&;]*(?:&&|;)\s*"#, options: .regularExpression) {
            line.removeSubrange(range)
        }
        let words = line.split(separator: " ").map(String.init)
        guard let first = words.first(where: { !$0.contains("=") }) else { return nil }
        return (line, (first as NSString).lastPathComponent, Array(words.drop { $0 != first }.dropFirst()))
    }

    /// "swift test", "npm run build": what a command is known by. It ends at the
    /// first option, quote or address, where a password or a key could be.
    static func gist(_ text: String) -> String? {
        guard let (_, program, rest) = parsed(text) else { return nil }
        let named = rest.prefix { word in !word.hasPrefix("-") && word.allSatisfy { $0.isLetter || $0.isNumber || "._-/:".contains($0) } && !word.contains("://") }
        return HandoffText.oneLine(([program] + named.prefix(2)).joined(separator: " "), 60)
    }

    /// `text` with what looks like a password or a key covered. The agent's own
    /// window, where a command is allowed, has it as it is.
    static func covered(_ text: String) -> String {
        let name = #"[\w-]*(?:token|secret|passw(?:or)?d|api[-_]?key|access[-_]?key|private[-_]?key|credentials?)[\w-]*"#
        let value = #"(?:"[^"]*"|'[^']*'|(?:(?:bearer|basic|token)\s+)?[^\s"'&;|]+)"#
        return [
            // "Authorization: Bearer x", "API_KEY=x", "?token=x"
            ("(?i)((?:proxy-)?authorization|" + name + #")(["']?\s*[:=]\s*)"# + value, "$1$2•••"),
            // "--token x", "-u sam:x"
            ("(?i)(--?" + name + #")(\s+)"# + value, "$1$2•••"),
            (#"(\s(?:-u|--user)[\s=]+["']?[^\s:"']+):[^\s"']+"#, "$1:•••"),
            // "https://sam:x@example.com"
            (#"(://[^/\s:@]+):[^/\s@]+@"#, "$1:•••@"),
            // Some services' keys, by the look of them.
            (#"\b(?:[spr]k[-_][\w-]{16,}|gh[a-z]_\w{20,}|github_pat_\w{20,}|xox[a-z]-[\w-]{10,}|AKIA[0-9A-Z]{16}|eyJ[\w-]{10,}\.[\w.-]+)"#, "•••"),
        ].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }

    /// "Running swift test", or what a plain look around amounts to.
    static func command(_ text: String) -> String? {
        guard let (line, program, rest) = parsed(text) else { return nil }
        let named = rest.last { !$0.hasPrefix("-") && !$0.hasPrefix("'") && !$0.hasPrefix("\"") && !["|", "&&", ";"].contains($0) }
        if scripts.contains(program) || (languages.contains(program) && (line.contains("<<") || rest.contains("-c") || rest.contains("-e"))) {
            return "Running a script"
        }
        // "cat > notes.md <<EOF" writes what it names.
        if ["cat", "echo", "printf", "tee"].contains(program), let mark = rest.lastIndex(where: { $0 == ">" || $0 == ">>" }),
           rest.indices.contains(mark + 1) {
            return "Editing " + (file(rest[mark + 1]) ?? "a file")
        }
        if reads.contains(program), rest.contains("-i") { return "Editing " + (file(named) ?? "a file") }
        // "cat a.swift; echo ---; rg b": one look around, however it's strung together.
        let parts = line.split(whereSeparator: { ";|&".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let programs = parts.compactMap { $0.split(separator: " ").first.map { ($0 as NSString).lastPathComponent } }
        if !line.contains(">"), !programs.isEmpty, programs.allSatisfy({ reads.contains($0) || looks.contains($0) }) {
            guard reads.contains(program) else { return "Looking around the project" }
            let words = parts[0].split(separator: " ").dropFirst().map(String.init)
            return "Reading " + (words.last { !$0.hasPrefix("-") && !$0.hasPrefix("'") && !$0.hasPrefix("\"") }.flatMap(file) ?? "a file")
        }
        switch program {
        case "git":
            // "git -C app -c a=b commit": the first two take a value.
            let verb = zip([""] + rest, rest).first { !$1.hasPrefix("-") && !["-c", "-C"].contains($0) }?.1 ?? ""
            switch verb {
            case "status", "diff", "log", "show", "branch", "blame", "rev-parse", "ls-files", "remote": return "Looking at the changes"
            case "add", "commit": return "Committing"
            case "push": return "Pushing its branch"
            case "worktree", "checkout", "switch": return "Setting up a branch"
            default: break
            }
        case "gh" where rest.first == "pr" && rest.dropFirst().first == "create": return "Opening a pull request"
        default: break
        }
        return "Running " + (gist(text) ?? "a command")
    }

    static func file(_ path: Any?) -> String? {
        (path as? String).map { HandoffText.oneLine(($0 as NSString).lastPathComponent, 60) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The files a patch names, "*** Update File: Sources/App.swift".
    static func patched(_ patch: String) -> [String] {
        var names: [String] = []
        for line in patch.split(whereSeparator: \.isNewline) {
            for verb in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] where line.hasPrefix(verb) {
                if let name = file(String(line.dropFirst(verb.count))), !names.contains(name) { names.append(name) }
            }
        }
        return names
    }

    /// A last message without its Markdown marks, which Openlist would show as they are.
    static func plain(_ markdown: String) -> String {
        var text = markdown
        for (pattern, template) in [(#"```[a-zA-Z0-9]*\n?"#, ""), (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"), (#"(?m)^#{1,6}\s+"#, ""),
                                    (#"\*\*([^*]+)\*\*"#, "$1"), (#"`([^`]*)`"#, "$1")] {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text
    }
}
