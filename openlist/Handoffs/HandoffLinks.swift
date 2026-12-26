//
//  HandoffLinks.swift
//  openlist
//
//  The links that open an agent's own window with a prompt filled in, which
//  the person sends themselves. None of them sends anything.
//

import Foundation

nonisolated enum HandoffLink {
    /// The apps that can open each agent's links. Claude Code has two: the
    /// terminal's, which reports back, and the desktop app's.
    enum Target: String, CaseIterable, Sendable {
        case claudeTerminal, claudeDesktop, codex, t3

        /// Opened by whichever app has the agent. Never opened as it is.
        var probe: URL {
            switch self {
            case .claudeTerminal: URL(string: "claude-cli://open")!
            case .claudeDesktop: URL(string: "claude://code/new")!
            case .codex: URL(string: "codex://new")!
            case .t3: URL(string: "t3code://new")!
            }
        }

        /// How long a prompt its link carries.
        var limit: Int {
            switch self {
            case .claudeTerminal: 5_000
            case .claudeDesktop: 14_000
            case .codex, .t3: 8_000
            }
        }
    }

    static func targets(for agent: HandoffAgent) -> [Target] {
        switch agent {
        case .claude: [.claudeTerminal, .claudeDesktop]
        case .codex: [.codex]
        case .t3: [.t3]
        }
    }

    /// `folder` is a path; `repository` the "owner/name" T3 Code's link takes instead.
    static func url(_ target: Target, prompt: String, folder: String?, repository: String? = nil) -> URL? {
        var parts = URLComponents(url: target.probe, resolvingAgainstBaseURL: false)!
        parts.queryItems = switch target {
        case .claudeTerminal: [folder.map { URLQueryItem(name: "cwd", value: $0) }, URLQueryItem(name: "q", value: prompt)].compactMap(\.self)
        case .claudeDesktop: [folder.map { URLQueryItem(name: "folder", value: $0) }, URLQueryItem(name: "q", value: prompt)].compactMap(\.self)
        case .codex: [folder.map { URLQueryItem(name: "path", value: $0) }, URLQueryItem(name: "prompt", value: prompt)].compactMap(\.self)
        case .t3: [repository.map { URLQueryItem(name: "repo", value: $0) }, URLQueryItem(name: "prompt", value: prompt)].compactMap(\.self)
        }
        // A plus is a space to some readers of a query.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// Opens a chat that's there already. Nil where the agent has no such link.
    static func chat(_ handoff: Handoff) -> URL? {
        if let link = handoff.thread?.link { return thread(link) }
        guard handoff.agent == .codex, let chat = handoff.chat, chat.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return nil }
        return URL(string: "codex://threads/\(chat)")
    }

    /// T3 Code's own form of a thread's hosted link, which opens in the app
    /// instead of a browser. `prompt` fills in its next message, unsent.
    static func thread(_ link: String, prompt: String? = nil) -> URL? {
        guard let parts = URLComponents(string: link), let range = parts.percentEncodedPath.range(of: "/threads/") else { return nil }
        let ids = parts.percentEncodedPath[range.upperBound...].split(separator: "/")
        guard ids.count == 2, var url = URLComponents(string: "t3code://threads/\(ids[0])/\(ids[1])") else { return nil }
        if let prompt { url.queryItems = [URLQueryItem(name: "prompt", value: prompt)] }
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return url.url
    }

    /// What the chip on a task calls an address: "Pull request 214", or its site.
    static func title(_ url: URL) -> String {
        let path = url.pathComponents.filter { $0 != "/" }
        if let index = path.firstIndex(where: { ["pull", "pulls", "merge_requests"].contains($0) }), path.indices.contains(index + 1),
           Int(path[index + 1]) != nil {
            return "Pull request \(path[index + 1])"
        }
        return url.host()?.replacingOccurrences(of: "www.", with: "", options: .anchored) ?? "Link"
    }

    static func symbol(_ url: URL) -> String { title(url).hasPrefix("Pull request") ? "arrow.triangle.pull" : "link" }
}
