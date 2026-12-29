//
//  HandoffPlanner.swift
//  openlist
//

import Foundation
import Observation

nonisolated struct HandoffCandidate: Codable, Equatable, Sendable {
    let taskID: UUID
    let listID: UUID
    let title: String
}

/// Starts only after a successful local save. One request at a time, so
/// capturing several tasks never launches a burst of simultaneous requests.
/// The eligibility check runs on both sides of each suspension.
@MainActor @Observable
final class HandoffPlanner {
    struct Entry: Identifiable {
        enum Phase {
            case checking, proposed(HandoffProposal), failed(ChatGPTError), noMatch
        }

        let id = UUID()
        let candidate: HandoffCandidate
        let automatic: Bool
        let created: Date
        var phase: Phase

        var brief: HandoffProposal? {
            guard case .proposed(let brief) = phase else { return nil }
            return brief
        }
    }

    private(set) var entries = [UUID: Entry]()
    private(set) var automatic = false

    /// Only unresolved questions and errors ask for attention. A suggestion
    /// someone can send as-is stays available without an unread badge.
    var needsInputCount: Int {
        entries.values.count {
            switch $0.phase {
            case .failed: true
            case .proposed(let brief): !brief.canSend
            case .checking, .noMatch: false
            }
        }
    }

    @ObservationIgnored private weak var connection: ChatGPTConnection?
    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored var eligible: (HandoffCandidate) -> Bool = { _ in true }
    @ObservationIgnored var check: ((String) async throws -> HandoffPlan)?
    @ObservationIgnored var delay: Duration = .milliseconds(700)

    init(connection: ChatGPTConnection) { self.connection = connection }

    /// The preference is specific to the connected workspace. A switch of
    /// accounts can't silently opt a different user into title sharing.
    func setAutomatic(_ enabled: Bool) {
        guard let connection, connection.connected else { return }
        guard connection.setPlanningPreference(enabled) else { return }
        automatic = enabled
        if !enabled {
            let waiting = entries.values.filter {
                guard $0.automatic, case .checking = $0.phase else { return false }
                return true
            }
            for item in waiting { dismiss(item.candidate.taskID) }
        }
    }

    func restore(automatic: Bool, briefs: [HandoffProposal]) {
        self.automatic = automatic
        for brief in briefs {
            let candidate = HandoffCandidate(taskID: brief.taskID, listID: brief.listID, title: brief.title)
            brief.changed = { [weak self] in self?.connection?.saveDraftSoon() }
            entries[brief.taskID] = Entry(candidate: candidate, automatic: false, created: brief.created, phase: .proposed(brief))
        }
    }

    func clear() {
        automatic = false
        generation = UUID()
        worker?.cancel()
        worker = nil
        processing = nil
        queue.removeAll()
        for entry in entries.values {
            if let id = entry.brief?.id { connection?.withdraw(id) }
        }
        entries.removeAll()
    }

    func dismiss(_ taskID: UUID) {
        guard let entry = entries.removeValue(forKey: taskID) else { return }
        queue.removeAll { $0 == taskID }
        if let id = entry.brief?.id { connection?.withdraw(id) }
        if processing == taskID {
            generation = UUID()
            worker?.cancel()
            worker = nil
            processing = nil
            startNext()
        }
        connection?.checkpoint()
    }

    /// Local capture and the explicit "Suggest" button meet here. No library
    /// traversal or retrospective processing when the user turns this on.
    @discardableResult
    func suggest(_ candidate: HandoffCandidate, automatic: Bool) -> Bool {
        let id = candidate.taskID
        guard let connection, connection.connected, !connection.busy,
              !automatic || self.automatic, entries[id] == nil, connection.handoffs[id] == nil,
              eligible(candidate), candidate.title.utf8.count <= 4096,
              !candidate.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let entry = Entry(candidate: candidate, automatic: automatic, created: .now, phase: .checking)
        entries[id] = entry
        if automatic { queue.append(id) } else { queue.insert(id, at: 0) }
        startNext()
        return true
    }

    @ObservationIgnored private var processing: UUID?

    /// A second request is composed on the sheet. Until the user sends
    /// it, keep their current draft and edits as the only saved result.
    func alternative(_ candidate: HandoffCandidate, replacing id: UUID) async throws -> Entry.Phase {
        guard let connection, let account = connection.active?.id else { throw ChatGPTError.signedOut }
        func valid() -> Bool {
            guard connection.connected, !connection.busy, connection.active?.id == account,
                  let job = connection.handoffs[candidate.taskID], job.id == id, eligible(candidate) else { return false }
            switch job.state {
            case .failed, .result: return true
            case .running, .questions: return false
            }
        }
        let proposal = try await propose(candidate, valid: valid)
        return proposal.map(Entry.Phase.proposed) ?? .noMatch
    }

    private func propose(_ candidate: HandoffCandidate, valid: () -> Bool) async throws -> HandoffProposal? {
        try Task.checkCancellation()
        guard valid(), let connection else { throw CancellationError() }
        let plan: HandoffPlan
        if let check {
            plan = try await check(candidate.title)
        } else {
            plan = try await connection.makePlan(for: candidate.title, valid: valid)
        }
        try Task.checkCancellation()
        guard valid() else { throw CancellationError() }
        guard plan.intent != .none else { return nil }
        return HandoffProposal(taskID: candidate.taskID, listID: candidate.listID, title: candidate.title,
                               plan: try plan.validated())
    }

    private func startNext() {
        guard worker == nil, let id = queue.first else { return }
        queue.removeFirst()
        guard let entry = entries[id] else { startNext(); return }
        let current = generation
        processing = id
        worker = Task { [weak self] in
            guard let self else { return }
            defer {
                if generation == current {
                    worker = nil
                    processing = nil
                    startNext()
                }
            }
            do {
                if entry.automatic { try await Task.sleep(for: delay) }
                guard let connection else { drop(entry); return }
                let proposal = try await propose(entry.candidate) { self.valid(entry) }
                guard let brief = proposal else {
                    if entry.automatic { drop(entry) }
                    else { entries[id]?.phase = .noMatch }
                    return
                }
                brief.changed = { [weak connection] in connection?.saveDraftSoon() }
                entries[id]?.phase = .proposed(brief)
                connection.checkpoint()
                if entry.automatic { connection.onSuggestion?(brief) }
            } catch {
                guard !Task.isCancelled, valid(entry) else { drop(entry); return }
                let failure = error as? ChatGPTError ?? .unavailable
                entries[id]?.phase = .failed(failure)
                if [.limit, .signedOut, .policy, .permission].contains(failure) {
                    // Don't spend the rest of a batch retrying a blocked plan.
                    for next in queue { entries[next] = nil }
                    queue.removeAll()
                }
            }
        }
    }

    private func drop(_ entry: Entry) {
        let id = entry.candidate.taskID
        if entries[id]?.id == entry.id { entries[id] = nil }
    }

    private func valid(_ entry: Entry) -> Bool {
        let id = entry.candidate.taskID
        guard let connection else { return false }
        return entries[id]?.id == entry.id && connection.connected && connection.handoffs[id] == nil
            && (!entry.automatic || automatic) && eligible(entry.candidate)
    }
}
