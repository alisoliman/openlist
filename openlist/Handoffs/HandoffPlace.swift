//
//  HandoffPlace.swift
//  openlist
//
//  Where an agent works, and how a list's last handoff went. Kept on this Mac
//  only: a path differs between Macs, and can name a client or an employer.
//

import Foundation

/// A folder the person chose. The bookmark finds it again after it's moved or renamed.
nonisolated struct HandoffPlace: Codable, Equatable, Hashable, Sendable {
    var path: String
    var bookmark: Data?

    var name: String { (path as NSString).lastPathComponent }

    /// "~/Dev/lantern", from the person's own home folder rather than the sandbox's.
    var shortPath: String {
        let home = HandoffFolder.home
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    init(path: String, bookmark: Data? = nil) {
        self.path = path
        self.bookmark = bookmark
    }

    /// Straight from the open panel, which lets Openlist read it. Openlist never writes there.
    init(_ url: URL) {
        self.init(path: url.standardizedFileURL.path,
                  bookmark: try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]))
    }

    /// What Openlist looks up in the folder before it hands a task off.
    struct Facts: Equatable, Sendable {
        var path: String
        /// A Git repository begins in this folder. It may also begin above it, which Openlist can't see.
        var isRepository = false
        /// The branch that's checked out.
        var branch: String?
        /// Where it's pushed, "owner/name", for T3 Code's link.
        var repository: String?
    }

    /// The folder as it is now, or nil when it's gone.
    func facts() -> Facts? {
        var url = URL(fileURLWithPath: path, isDirectory: true)
        if let bookmark {
            var stale = false
            guard let found = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], bookmarkDataIsStale: &stale) else { return nil }
            url = found
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        var facts = Facts(path: url.standardizedFileURL.path)
        let git = url.appendingPathComponent(".git")
        facts.isRepository = FileManager.default.fileExists(atPath: git.path)
        if let head = HandoffFolder.read(git.appendingPathComponent("HEAD"), limit: 4096) {
            let line = String(decoding: head, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("ref: refs/heads/") { facts.branch = String(line.dropFirst("ref: refs/heads/".count)) }
        }
        if let config = HandoffFolder.read(git.appendingPathComponent("config"), limit: 1024 * 1024) {
            facts.repository = Self.repository(in: String(decoding: config, as: UTF8.self))
        }
        return facts
    }

    /// "owner/name" from the address `origin` is pushed to, on GitHub.
    static func repository(in config: String) -> String? {
        var isOrigin = false
        for line in config.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { isOrigin = line == #"[remote "origin"]"# }
            guard isOrigin, line.hasPrefix("url"), let address = line.split(separator: "=", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces),
                  let match = address.wholeMatch(of: /(?:https:\/\/(?:[^@\/]+@)?github\.com\/|git@github\.com:|ssh:\/\/git@github\.com\/)([\w.-]+)\/([\w.-]+?)(?:\.git)?\/?/)
            else { continue }
            return "\(match.1)/\(match.2)"
        }
        return nil
    }
}

/// How a list's last handoff went, which the next one repeats.
nonisolated struct HandoffChoices: Codable, Equatable, Sendable {
    var agent: HandoffAgent
    /// In the background, or in the agent's own window. Nil until the person
    /// says: in the background whenever Openlist can start the agent itself.
    var background: Bool?
    var place: HandoffPlace?
    /// "No Folder" was chosen, so none is asked for.
    var hasNoFolder = false
    var opensPullRequest = false
    var agentCompletes = false

    var knowsFolder: Bool { place != nil || hasNoFolder }
}
