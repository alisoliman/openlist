//
//  TaskSource.swift
//  openlist
//

import Foundation

/// Where a task came from: the Share sheet, a spoken capture, the Mac's quick
/// capture (with the browser page it attached), an agent through MCP, or a
/// meeting's action items, and later Linear, Slack or Mail. Stored as JSON on
/// `Block.sourceData`, so a kind a newer version adds still decodes here (its
/// `kind` is nil) and comes back unchanged when the task is saved again.
nonisolated struct TaskSource: Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case shareSheet, voice, quickCapture, browser, linear, slack, mail, meeting, agent

        /// How the Inbox names it: "Share sheet · 2 h ago", "From Safari".
        var title: String {
            switch self {
            case .shareSheet: "Share sheet"
            case .voice: "Voice"
            case .quickCapture: "Quick capture"
            case .browser: "Browser"
            case .linear: "Linear"
            case .slack: "Slack"
            case .mail: "Mail"
            case .meeting: "Meeting"
            case .agent: "Agent"
            }
        }
    }

    /// The raw kind as stored; `kind` reads it.
    var kindRaw: String
    /// What the source calls it: the page's title, "OPS-142", the meeting's name.
    var title: String?
    /// A link back to it: the shared or attached page, the issue, the thread.
    var url: URL?
    /// The app it came through: for `.agent` the MCP client's name
    /// ("Claude"), for `.browser` the browser ("Safari").
    var appName: String?

    init(_ kind: Kind, title: String? = nil, url: URL? = nil, appName: String? = nil) {
        kindRaw = kind.rawValue
        self.title = Self.trimmed(title)
        self.url = url
        self.appName = Self.trimmed(appName)
    }

    /// Nil for a kind this version doesn't know.
    var kind: Kind? { Kind(rawValue: kindRaw) }

    /// The agent that added the task, for `.agent`.
    var agentName: String? { kind == .agent ? appName : nil }

    static func shareSheet(title: String? = nil, url: URL? = nil) -> TaskSource { TaskSource(.shareSheet, title: title, url: url) }
    static let voice = TaskSource(.voice)
    static let quickCapture = TaskSource(.quickCapture)
    /// A page attached from the browser in front, as Mac quick capture's
    /// "From Safari" does.
    static func browser(title: String?, url: URL?, appName: String? = nil) -> TaskSource {
        TaskSource(.browser, title: title, url: url, appName: appName)
    }
    static func agent(_ name: String?) -> TaskSource { TaskSource(.agent, appName: name) }
    static func meeting(title: String? = nil) -> TaskSource { TaskSource(.meeting, title: title) }

    /// What a row or chip says: "Claude" for an agent, "Linear · OPS-142",
    /// "Share sheet", "Safari · TAP Air Portugal" for a page.
    var label: String {
        let name = kind == .agent || kind == .browser ? appName ?? kind!.title : kind?.title ?? kindRaw
        guard kind != .agent, let title else { return name }
        return "\(name) · \(title)"
    }

    // MARK: Storage

    var jsonData: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    static func decode(_ data: Data?) -> TaskSource? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(TaskSource.self, from: data)
    }

    private enum CodingKeys: String, CodingKey {
        case kindRaw = "kind", title, url, appName = "app"
    }

    private static func trimmed(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
