//
//  HandoffJournal.swift
//  openlist
//

import CryptoKit
import Foundation

/// A local workspace outside the synced library. The key stays with the
/// account's device-only Keychain record and is removed on sign-out.
struct HandoffJournal {
    let url: URL

    static func local(library: UUID?) -> Self? {
        guard ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return nil }
        #if OPENLIST_DEV
        let folder = "Openlist Dev/Handoffs"
        #else
        let folder = "Handoffs"
        #endif
        return Self(url: URL.applicationSupportDirectory.appending(path: folder, directoryHint: .isDirectory)
            .appending(path: (library?.uuidString ?? "local") + ".workspace"))
    }

    static func makeKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    struct Contents: Codable {
        let client: String
        let jobs: [Job]
        let briefs: [Brief]
        let recent: [HandoffReceipt]
    }

    struct Brief: Codable {
        let id, task, list: UUID
        let title: String
        let created: Date
        let plan: HandoffPlan
        let ask, extra: String
        let answers: [HandoffFieldValue]

        init(_ value: HandoffProposal) {
            id = value.id
            task = value.taskID
            list = value.listID
            title = value.title
            created = value.created
            plan = value.plan
            ask = value.ask
            extra = value.extra
            answers = value.answers
        }

        func restored() throws -> HandoffProposal {
            guard plan.questions.count == answers.count else { throw ChatGPTError.invalidReply }
            let brief = HandoffProposal(taskID: task, listID: list, title: title, plan: try plan.validated(), created: created, id: id)
            brief.answers = answers
            brief.ask = ask
            brief.extra = extra
            return brief
        }
    }

    struct Job: Codable {
        let id: UUID
        let started: Date
        let request: TaskHandoff
        let dot: ChatGPTConnection.Handoff.DotStage?
        var result: HandoffDraft?
        var excluded: Set<Int>?
        var asTasks: Bool?
        var error: ChatGPTError?
        var question: Brief?
        var sentBrief: Brief?
        var changes: [String]?
        var previous: HandoffReview.Version?
        #if os(macOS)
        var pickupID: UUID?
        var conversation: DotConversation?
        #endif

        init(_ job: ChatGPTConnection.Handoff) {
            id = job.id
            started = job.started
            request = job.request
            dot = job.dot
            sentBrief = job.sentBrief
            changes = job.changes.isEmpty ? nil : job.changes
            previous = job.previous
            #if os(macOS)
            pickupID = job.pickupID
            conversation = job.conversation
            #endif
            switch job.state {
            case .running: break
            case .failed(let reason): error = reason
            case .questions(let brief): question = Brief(brief)
            case .result(let review):
                result = review.result
                excluded = review.excluded
                asTasks = review.asTasks
            }
        }

        func restored() throws -> ChatGPTConnection.Handoff {
            var job = ChatGPTConnection.Handoff(id: id, started: started, request: request)
            job.dot = dot
            job.sentBrief = sentBrief
            if request.agent == .chatGPT {
                job.changes = changes ?? []
                job.previous = previous
            }
            #if os(macOS)
            if request.agent == .dot {
                job.pickupID = pickupID
                job.conversation = conversation
            }
            #endif
            if let result {
                let review = HandoffReview(result)
                review.excluded = excluded ?? []
                review.asTasks = asTasks ?? false
                job.state = .result(review)
            } else if let question {
                job.state = .questions(try question.restored())
            } else if let error {
                job.state = .failed(error)
            } else if request.agent != .dot {
                // A stream cannot resume across launches. Never bill a retry silently.
                job.state = .failed(.interrupted)
            }
            return job
        }
    }

    func read(key: Data, client: String) throws -> Contents? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let data = try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data(client.utf8))
        let snapshot = try JSONDecoder().decode(Contents.self, from: data)
        guard snapshot.client == client else { throw ChatGPTError.identity }
        return snapshot
    }

    func write(_ value: Contents, key: Data) throws {
        let data = try JSONEncoder().encode(value)
        let box = try AES.GCM.seal(data, using: SymmetricKey(data: key), authenticating: Data(value.client.utf8))
        guard let encrypted = box.combined else { throw ChatGPTError.keychain }
        var folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        #if os(macOS)
        // The iOS complete-protection class can reject writes on a Mac
        // without the data-protection entitlement. Only sealed bytes enter
        // this private directory. The key stays in the unlocked Keychain.
        try encrypted.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #else
        try encrypted.write(to: url, options: [.atomic, .completeFileProtection])
        #endif
    }

    func clear() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

nonisolated struct HandoffReceipt: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let taskID: UUID
    let title: String
    let outcome: String
    let agent: TaskHandoff.Agent
    let date: Date
}
