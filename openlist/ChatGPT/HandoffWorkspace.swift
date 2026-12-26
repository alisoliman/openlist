//
//  HandoffWorkspace.swift
//  openlist
//

import Foundation

extension ChatGPTConnection {
    var runningCount: Int {
        handoffs.values.filter { if case .running = $0.state { true } else { false } }.count
            + planner.entries.values.filter { if case .checking = $0.phase { true } else { false } }.count
    }

    var attentionCount: Int {
        handoffs.count + planner.entries.count - runningCount
    }

    var statusSummary: String {
        switch (attentionCount, runningCount) {
        case (0, 0): "No active handoffs"
        case (0, let running): "\(running) in progress"
        case (let waiting, 0): "\(waiting) to review"
        case (let waiting, let running): "\(waiting) to review · \(running) in progress"
        }
    }

    func makePlan(for title: String, valid: () -> Bool) async throws -> HandoffPlan {
        #if DEBUG
        if let sample = storage as? HandoffSample { return try await sample.plan(title) }
        #endif
        guard let id = active?.id, connected else { throw ChatGPTError.signedOut }
        try await loadModels()
        guard valid(), let model = selectedModel?.id else { throw CancellationError() }
        let bearer = try await access(for: id)
        try Task.checkCancellation()
        guard valid(), active?.id == id else { throw CancellationError() }
        return try await api.plan(title: title, model: model, bearer: bearer)
    }

    @discardableResult
    func updateWorkspaceAccount(_ change: (inout ChatGPTAccounts.Account) -> Void) -> Bool {
        guard connected, var account = active else { return false }
        change(&account)
        var next = accounts
        next.update(account)
        do {
            try persist(next)
            return true
        } catch {
            notice = ChatGPTError.keychain.errorDescription
            return false
        }
    }

    func setPlanningPreference(_ value: Bool) -> Bool {
        updateWorkspaceAccount { $0.suggestHandoffs = value }
    }

    func openWorkspace() {
        guard let account = active, connected else { return }
        workspaceNotice = nil
        var restored: [HandoffBrief] = []
        do {
            if let key = account.workspaceKey, let saved = try journal?.read(key: key, client: account.id) {
                let jobs = try saved.jobs.map { try $0.restored() }
                restored = try saved.briefs.map { try $0.restored() }
                for job in jobs {
                    attach(job.state)
                    handoffs[job.request.taskID] = job
                }
                recent = saved.recent
            }
        } catch {
            workspaceNotice = "Couldn’t open the handoffs saved on this device. Your tasks are still here."
        }
        planner.restore(automatic: account.suggestHandoffs == true, briefs: restored)
        reconcileWorkspace?()
        onDotChange?()
    }

    private func attach(_ state: Handoff.State) {
        switch state {
        case .result(let review): review.changed = { [weak self] in self?.saveDraftSoon() }
        case .questions(let brief): brief.changed = { [weak self] in self?.saveDraftSoon() }
        default: break
        }
    }

    func saveDraftSoon() {
        guard journal != nil else { return }
        draftSave?.cancel()
        draftSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.checkpoint()
        }
    }

    func checkpoint() {
        draftSave?.cancel()
        draftSave = nil
        guard let journal, connected, let id = active?.id else { return }
        do {
            let briefs = planner.entries.values.compactMap(\.brief).map(HandoffJournal.Brief.init)
            if handoffs.isEmpty, briefs.isEmpty, recent.isEmpty {
                try journal.clear()
            } else {
                if active?.workspaceKey == nil {
                    guard updateWorkspaceAccount({ $0.workspaceKey = HandoffJournal.makeKey() }) else {
                        throw ChatGPTError.keychain
                    }
                }
                guard let key = active?.workspaceKey else { throw ChatGPTError.keychain }
                let snapshot = HandoffJournal.Contents(client: id, jobs: handoffs.values.map(HandoffJournal.Job.init),
                                                        briefs: briefs, recent: recent)
                try journal.write(snapshot, key: key)
            }
            workspaceNotice = nil
        } catch {
            workspaceNotice = "Couldn’t save handoffs on this device. Review your results before quitting."
        }
    }

    func receive(_ job: Handoff, state: Handoff.State) {
        let taskID = job.request.taskID
        guard handoffs[taskID]?.id == job.id else { return }
        attach(state)
        handoffs[taskID]?.state = state
        checkpoint()
        if let updated = handoffs[taskID] { onAttention?(updated) }
    }

    func accepted(_ job: Handoff, outcome: String) {
        guard handoffs[job.request.taskID]?.id == job.id else { return }
        recent.insert(.init(id: job.id, taskID: job.request.taskID, title: job.request.title,
                            outcome: outcome, agent: job.request.agent, date: .now), at: 0)
        recent = Array(recent.prefix(20))
        discard(job)
    }

    func clearRecent() {
        recent.removeAll()
        checkpoint()
    }
}
