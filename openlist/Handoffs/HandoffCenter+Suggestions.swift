//
//  HandoffCenter+Suggestions.swift
//  openlist
//
//  An agent of the person's choice reads tasks ahead of time, quietly, and
//  says which ones it could do, how it would go about them and what it has to
//  ask. It only reads. Handing one off is always the person's own doing.
//

import Foundation
import SwiftUI

extension HandoffCenter {
    /// A look is a real run on the person's plan, so a day has only so many.
    static let looksADay = 20
    /// A task still being written isn't read yet.
    static let settledAfter: TimeInterval = 20

    /// The agent's view of a task as it stands. Nothing once the task has
    /// changed, or when it doesn't suit an agent or the person.
    func brief(for task: Block) -> HandoffBrief? {
        guard isOn, settings.suggestsHandoffs, !hasDraft(task.id), let brief = briefs[task.id], brief.isOffered, live[task.id] == nil, brief.given == given(task) else { return nil }
        return brief
    }

    /// What was settled about the task as it stands, which its agent is told.
    func settled(_ task: Block) -> HandoffPrompt.Settled {
        guard settings.suggestsHandoffs, let brief = briefs[task.id], brief.isOffered, brief.given == given(task) else { return .init() }
        return brief.settled
    }

    /// Whether the row says so: an agent could take this one.
    func suggests(_ task: Block) -> Bool {
        !task.isCompleted && (direct?.planner.entries[task.id]?.brief != nil || brief(for: task) != nil)
    }

    /// The agent that reads them, while T3 Code has it. Never another in its
    /// place: that would send the person's tasks to a company they didn't choose.
    var suggestingAgent: HandoffAgent? { suggestingAgents.contains(settings.suggestingAgent) ? settings.suggestingAgent : nil }

    var suggestingAgents: [HandoffAgent] { [.claude, .codex].filter(canStart) }

    var looksToday: Int { looks[Calendar.current.startOfDay(for: system.now())] ?? 0 }

    /// Not this one, whatever becomes of its words. It isn't read again.
    func dismissSuggestion(_ id: UUID) {
        guard let title = store.block(id: id)?.displayTitle, briefs[id] != nil else { return }
        let label = "Won’t suggest “\(title)”"
        setDismissed(id, true)
        workbench?.registerUndo(label, undo: { [weak self] _ in self?.setDismissed(id, false) }, redo: { [weak self] _ in self?.setDismissed(id, true) })
        workbench?.snap(label, icon: "xmark", tone: .neutral, ids: [id])
        // Someone who doesn't want this one may not want any.
        offerSettings()
    }

    private func setDismissed(_ id: UUID, _ dismissed: Bool) {
        withAnimation(NXMotion.snappy) { briefs[id]?.isDismissed = dismissed }
        save()
    }

    /// The next task worth a look: open, in a list with a folder, in the
    /// person's own words, and not read as it stands. Today's come first, then
    /// the newest.
    func nextToRead() -> Block? {
        let now = system.now()
        let tomorrow = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        let active = ActiveTaskPolicy(hierarchy: store.listHierarchy())
        var found: [(task: Block, isToday: Bool)] = []
        for list in store.allLists() where choices(for: list.id)?.place != nil {
            // Each list is read once, however many tasks it has.
            let blocks = store.blocks(inList: list.id)
            let index = BlockTree.childIndex(of: blocks), tasks = Set(blocks.lazy.filter(\.isTask).map(\.id))
            for task in blocks where task.isTask && !task.isCompleted && !task.text.isEmpty && active.includes(task) {
                guard live[task.id] == nil, !hasDraft(task.id), workbench?.closing[task.id] == nil, now.timeIntervalSince(task.updatedAt) > Self.settledAfter,
                      task.parentID.map({ !tasks.contains($0) }) ?? true, briefs[task.id]?.isDismissed != true else { continue }
                let below = Self.subtasks(of: task, index)
                guard briefs[task.id]?.given != given(task, below), !below.contains(where: { live[$0.block.id] != nil || hasDraft($0.block.id) }),
                      outsideSource(task, below: below) == nil else { continue }
                found.append((task, task.dueDate.map { $0 < tomorrow } ?? false))
            }
        }
        return found.max { $0.isToday != $1.isToday ? !$0.isToday : $0.task.updatedAt < $1.task.updatedAt }?.task
    }

    /// Reads one task at a time, while the person is about and there's room in the day.
    func lookSoon() {
        guard isOn, settings.suggestsHandoffs, looking == nil, system.now() >= looksAgainAt else { return }
        looking = Task { [weak self] in
            defer { self?.looking = nil }
            try? await Task.sleep(for: .seconds(self?.lookPause ?? 3))
            while let self, !Task.isCancelled, isOn, settings.suggestsHandoffs, looksToday < Self.looksADay, let agent = suggestingAgent, let task = nextToRead() {
                let day = Calendar.current.startOfDay(for: system.now())
                looks = [day: looksToday + 1]
                reading = task.id
                let given = given(task)
                let result = await look(at: task, with: agent)
                reading = nil
                guard !Task.isCancelled, isOn, settings.suggestsHandoffs, settings.suggestingAgent == agent else { return }
                switch result {
                case .success(let brief):
                    // One that changed meanwhile is read again as it is now.
                    withAnimation(NXMotion.snappy) { briefs[task.id] = brief ?? HandoffBrief(taskID: task.id, agent: agent, given: given, at: system.now(), isSuited: false) }
                    save()
                case .failure:
                    // T3 Code is closed or had a problem: not again for a while.
                    looks = [day: max(0, looksToday - 1)]
                    looksAgainAt = system.now().addingTimeInterval(600)
                    return
                }
            }
        }
    }

    /// Stops reading, as when it's turned off.
    func stopLooking() {
        looking?.cancel()
        looking = nil
        reading = nil
    }

    /// One look: a chat of its own in the list's folder that can't change
    /// anything there, put away in T3 Code once it has answered. Nil when the
    /// agent didn't answer in shape.
    private func look(at task: Block, with agent: HandoffAgent) async -> Result<HandoffBrief?, any Error> {
        guard let facts = choices(for: task.listID)?.place?.facts() else { return .success(nil) }
        // By name, or T3 Code would take the project's own agent.
        guard let selection = selection(for: agent, quick: true) else { return .failure(T3Failure.closed) }
        let given = given(task)
        do {
            let project = try await project(facts)
            guard !Task.isCancelled, suggestingAgent == agent else { throw CancellationError() }
            var words = HandoffPrompt(title: task.text, note: task.note)
            words.subtasks = subtasks(of: task).map { HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth) }
            let arguments: [String: Any] = [
                "projectId": project.id, "title": "Openlist is reading: \(HandoffText.oneLine(task.text, 80))", "message": HandoffBrief.prompt(words.task),
                // It may read, and has to ask for anything else, which nobody answers.
                "runtimeMode": "approval-required", "workspaceStrategy": ["type": "root"], "outputSchema": HandoffBrief.schema,
                "clientRequestId": "openlist-look-\(UUID().uuidString)", "modelSelection": selection,
            ]
            let started = try await t3.call("t3_thread_launch", arguments)
            guard let threadID = started["threadId"] as? String else { throw T3Failure(message: "T3 Code didn’t start a chat.") }
            defer { Task { await putAway(threadID) } }
            let answer = try await answer(of: threadID)
            return .success(HandoffBrief(answer, taskID: task.id, agent: agent, given: given, at: system.now()))
        } catch {
            return .failure(error)
        }
    }

    /// What it answered, or nil when it gave up, asked for something or took too long.
    private func answer(of threadID: String) async throws -> Any? {
        try Task.checkCancellation()
        let (updates, wake) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        suggestionStream = (id, threadID, wake)
        observeT3(resume: true)
        let limit = ContinuousClock.now.advanced(by: .seconds(300))
        let timeout = Task {
            try? await Task.sleep(until: limit, clock: .continuous)
            if !Task.isCancelled { wake.finish() }
        }
        defer {
            timeout.cancel()
            wake.finish()
            if suggestionStream?.id == id {
                suggestionStream = nil
                observeT3()
            }
        }
        guard t3Events.threads[id] == threadID else { throw T3Failure.closed }
        for await _ in updates {
            try Task.checkCancellation()
            if t3Events.legacy { return try await legacyAnswer(of: threadID, until: limit) }
            guard let facts = try await t3.call("t3_thread_read", ["threadId": threadID, "limit": 1])["thread"] as? [String: Any],
                  (facts["pendingRequestCount"] as? Int ?? 0) == 0 else { return nil }
            switch facts["status"] as? String {
            case "completed":
                return try await t3.call("t3_thread_wait", ["threadId": threadID, "timeoutMs": 2_000, "untilOutput": true])["output"]
            case "failed", "cancelled", "interrupted", "rolled_back", "idle": return nil
            default: continue
            }
        }
        try Task.checkCancellation()
        if ContinuousClock.now < limit { throw T3Failure.closed }
        return nil
    }

    private func legacyAnswer(of threadID: String, until limit: ContinuousClock.Instant) async throws -> Any? {
        while ContinuousClock.now < limit, !Task.isCancelled {
            let next = min(limit, ContinuousClock.now.advanced(by: .seconds(20)))
            let state = try await t3.call("t3_thread_wait", ["threadId": threadID, "timeoutMs": 20_000, "untilOutput": true])
            if let output = state["output"] { return output }
            if state["timedOut"] as? Bool != true { return nil }
            let facts = try await t3.call("t3_thread_read", ["threadId": threadID, "limit": 1])["thread"] as? [String: Any]
            guard let facts, let status = facts["status"] as? String, T3Client.isActive(status),
                  (facts["pendingRequestCount"] as? Int ?? 0) == 0 else { return nil }
            try await Task.sleep(until: next, clock: .continuous)
        }
        return nil
    }
}
