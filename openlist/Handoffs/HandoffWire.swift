//
//  HandoffWire.swift
//  openlist
//
//  What Openlist and the agents' side of a handoff leave for each other.
//  Compiled into the app and into `openlist-mcp`, which Claude Code and Codex
//  start: Openlist writes the one task a handoff is about, and the agent's
//  hooks and tools leave signals beside it, one file each, which wait there
//  while Openlist is closed.
//

import Foundation

/// The random text in a handoff's prompt that lets the agent read that one
/// task and report on it. About 130 random bits, and safe in a file's name.
nonisolated struct HandoffCode: Hashable, Sendable, Codable, CustomStringConvertible {
    let text: String
    var description: String { text }

    private static let prefix = "oh_"
    private static let length = 22
    private static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")

    /// Only the exact format is a code: it goes into a path.
    init?(_ text: String) {
        guard text.hasPrefix(Self.prefix) else { return nil }
        let rest = text.unicodeScalars.dropFirst(Self.prefix.unicodeScalars.count)
        guard rest.count == Self.length, rest.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || (48...57).contains($0.value)) })
        else { return nil }
        self.text = text
    }

    static func make() -> HandoffCode {
        HandoffCode(prefix + String((0..<length).map { _ in letters.randomElement()! }))!
    }

    /// The last code a prompt names. Openlist's own comes at the foot, after
    /// the note, which could quote an older one.
    static func last(in prompt: String) -> HandoffCode? {
        var found: HandoffCode?
        var rest = prompt[...]
        while let range = rest.range(of: prefix) {
            let word = rest[range.lowerBound...].prefix(prefix.count + length)
            let after = rest[word.endIndex...].unicodeScalars.first
            let ends = after.map { !($0.isASCII && ($0.properties.isAlphabetic || (48...57).contains($0.value))) } ?? true
            if ends, let code = HandoffCode(String(word)) { found = code }
            rest = rest[range.upperBound...]
        }
        return found
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let code = HandoffCode(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a handoff code"))
        }
        self = code
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// The task as its agent may read it: what the prompt says, in full and up to date.
nonisolated struct HandoffTask: Codable, Equatable, Sendable {
    struct File: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var type: String
    }

    var text: String
    var files: [File] = []
    /// The person has finished the task: a report still lands, nothing more is read.
    var isDone = false
}

/// One thing an agent did or said during a handoff.
nonisolated struct HandoffSignal: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// The prompt was sent, or another in the same chat.
        case prompt
        /// What it's doing now.
        case update
        /// It has what it asked for.
        case carriesOn
        /// It asks to be allowed something.
        case asks
        /// Its turn ended, with its last message.
        case ended
        case failed, interrupted, closed
        /// It said how the task went, through Openlist's own tool.
        case report
    }

    enum Outcome: String, Codable, Sendable, CaseIterable {
        case finished, question
        case cannotFinish = "cannot_finish"
    }

    var id = UUID()
    /// When it happened, by this Mac's clock.
    var at: Date
    var agent: String
    var code: HandoffCode
    var chat: String?
    var kind: Kind
    /// The update, what it asks for, its last message, the reason or the summary.
    var text: String?
    /// The exact command or address it asks to be allowed.
    var command: String?
    /// More about a failure, in the agent's own words.
    var detail: String?
    var outcome: Outcome?
    var links: [String]?
    var followUps: [String]?
    /// Answers it offers to its own question, the one it would pick first.
    var answers: [String]?
    /// Work of its own that wakes it up again is still running.
    var isStillWorking: Bool?
    /// When it can go on by itself, once a plan is used up.
    var resumesAt: Date?
    /// The app its chat is in, a terminal's or its own.
    var app: String?
}

/// Says a plugin is installed. Nothing about any chat.
nonisolated struct HandoffHello: Codable, Equatable, Sendable {
    var at: Date
    /// Openlist's version, whose `openlist-mcp` said it.
    var version: String
    /// The agent's own.
    var agentVersion: String?
}

/// The folder the two sides share, outside Openlist's sandbox, which has an
/// exception for it alone. `~/.openlist/handoffs`, readable by this Mac's user.
nonisolated struct HandoffFolder: Sendable {
    let root: URL

    /// The person's home folder. In the sandbox `NSHomeDirectory` is the app's own.
    static var home: String { getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) } ?? NSHomeDirectory() }

    /// `~/.openlist`, or `~/.openlist-dev` for Openlist Dev, as in the
    /// sandbox exceptions (`Config`). A review session has a folder of its own there.
    static func shared(session: String? = nil) -> HandoffFolder {
        #if OPENLIST_DEV
        let name = ".openlist-dev"
        #else
        let name = ".openlist"
        #endif
        let base = URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(name, isDirectory: true)
        let folder = session.map { base.appendingPathComponent("review-\($0)", isDirectory: true) } ?? base
        return HandoffFolder(root: folder.appendingPathComponent("handoffs", isDirectory: true))
    }

    /// Larger files aren't read, whoever left them.
    static let signalLimit = 256 * 1024
    static let taskLimit = 4 * 1024 * 1024
    /// Told when a signal is left. Notifications carry no content.
    #if OPENLIST_DEV
    static let notification = "solimanali.openlist.dev.handoffs"
    #else
    static let notification = "solimanali.openlist.handoffs"
    #endif

    var tasks: URL { root.appendingPathComponent("tasks", isDirectory: true) }
    var chats: URL { root.appendingPathComponent("chats", isDirectory: true) }
    var inbox: URL { root.appendingPathComponent("inbox", isDirectory: true) }
    var hellos: URL { root.appendingPathComponent("hello", isDirectory: true) }

    func taskFile(_ code: HandoffCode) -> URL { tasks.appendingPathComponent("\(code).json") }
    func files(_ code: HandoffCode) -> URL { tasks.appendingPathComponent("\(code)", isDirectory: true) }

    /// Which handoff a chat belongs to. Nil when its name couldn't be a file's.
    func chatFile(_ agent: String, _ chat: String) -> URL? {
        guard !chat.isEmpty, chat.count <= 128,
              chat.unicodeScalars.allSatisfy({ $0.isASCII && ($0.properties.isAlphabetic || (48...57).contains($0.value) || $0 == "-" || $0 == "_") })
        else { return nil }
        return chats.appendingPathComponent("\(agent)-\(chat)")
    }

    func helloFile(_ agent: String, hooks: Bool) -> URL { hellos.appendingPathComponent(agent + (hooks ? "-hooks" : "") + ".json") }

    func task(_ code: HandoffCode) -> HandoffTask? {
        Self.read(taskFile(code), limit: Self.taskLimit).flatMap { try? JSONDecoder().decode(HandoffTask.self, from: $0) }
    }

    func code(ofChat chat: String, agent: String) -> HandoffCode? {
        chatFile(agent, chat).flatMap { Self.read($0, limit: 64) }.flatMap { HandoffCode(String(decoding: $0, as: UTF8.self)) }
    }

    func hello(_ agent: String, hooks: Bool) -> HandoffHello? {
        Self.read(helloFile(agent, hooks: hooks), limit: 4096).flatMap { try? JSONDecoder().decode(HandoffHello.self, from: $0) }
    }

    /// Leaves `signal` for Openlist, in the order they happened.
    func post(_ signal: HandoffSignal) throws {
        let name = String(format: "%017.6f-", signal.at.timeIntervalSince1970) + signal.id.uuidString + ".json"
        try write(JSONEncoder().encode(signal), to: inbox.appendingPathComponent(name))
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(Self.notification as CFString), nil, nil, true)
    }

    /// Whether `folder` really is in this one: neither it nor a folder it's in
    /// is a link to somewhere else.
    func holds(_ folder: URL) -> Bool {
        var path = folder.path
        guard path == root.path || path.hasPrefix(root.path + "/") else { return false }
        while true {
            var facts = stat()
            guard lstat(path, &facts) == 0, facts.st_mode & S_IFMT == S_IFDIR else { return false }
            if path == root.path { return true }
            path = (path as NSString).deletingLastPathComponent
        }
    }

    /// What's in one of its folders under a name of Openlist's own, in order.
    /// Anything else there is left alone.
    func entries(_ folder: URL, _ isOurs: (String) -> Bool) -> [URL] {
        guard holds(folder), let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return names.filter(isOurs).sorted().map { folder.appendingPathComponent($0) }
    }

    /// A signal's file, as `post` names it.
    static func isSignal(_ name: String) -> Bool {
        name.count == 59 && name.hasSuffix(".json") && Double(name.prefix(17)) != nil && UUID(uuidString: String(name.dropFirst(18).dropLast(5))) != nil
    }

    /// A handoff's task, or the folder of its files.
    static func isTask(_ name: String) -> Bool { HandoffCode(name.hasSuffix(".json") ? String(name.dropLast(5)) : name) != nil }

    static func isChat(_ name: String) -> Bool { name.hasPrefix("claude-") || name.hasPrefix("codex-") }

    func remove(_ entry: URL) {
        if holds(entry.deletingLastPathComponent()) { try? FileManager.default.removeItem(at: entry) }
    }

    /// Whole or not at all, and only for this Mac's user.
    func write(_ data: Data, to file: URL) throws {
        let folder = file.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        guard holds(folder) else { throw CocoaError(.fileWriteInvalidFileName) }
        try data.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// A plain file no larger than `limit`: never a link to somewhere else.
    static func read(_ file: URL, limit: Int) -> Data? {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= limit else { return nil }
        return try? Data(contentsOf: file)
    }
}

/// What an agent sends is shown as it is, so it's cut to what fits and
/// cleaned of characters that could hide or reorder text.
nonisolated enum HandoffText {
    static let summary = 4_000
    static let line = 300
    static let answer = 40
    static let links = 10
    static let followUps = 20
    static let answers = 3

    /// Without control and formatting characters. The joiners that emoji,
    /// Persian and Indic scripts need stay.
    static func clean(_ text: String, keepsLines: Bool = true) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control:
                if scalar == "\n" || scalar == "\t" { scalars.append(keepsLines ? scalar : " ") }
            case .format:
                // Zero-width joiner and non-joiner, and a flag emoji's tag letters.
                if scalar.value == 0x200D || scalar.value == 0x200C { scalars.append(scalar) }
                else if (0xE0020...0xE007F).contains(scalar.value), scalars.contains(where: { $0.value == 0x1F3F4 }) { scalars.append(scalar) }
            case .lineSeparator, .paragraphSeparator: scalars.append(keepsLines ? "\n" : " ")
            case .privateUse, .surrogate, .unassigned: break
            default: scalars.append(scalar)
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One line of at most `limit` characters.
    static func oneLine(_ text: String, _ limit: Int = line) -> String {
        let words = clean(text, keepsLines: false).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return words.count <= limit ? words : words.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func summary(_ text: String) -> String {
        let clean = clean(text)
        return clean.count <= summary ? clean : clean.prefix(summary - 1) + "…"
    }

    /// Only `https` addresses, with a host and no name or password in them.
    static func link(_ text: String) -> URL? {
        guard text.count <= 2_000, let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, host.contains("."), parts.user == nil, parts.password == nil
        else { return nil }
        return parts.url
    }
}
