//
//  HandoffWorkspace.swift
//  openlist
//

import Foundation

extension ChatGPTConnection {
    #if os(macOS)
    static let destinationTitle = "Agents"
    #else
    static let destinationTitle = "Handoffs"
    #endif

    /// Use the assignment or brief ID, never a library identifier. Briefs
    /// retain this ID when restored, while a replacement has a new one.
    func taskForAlert(_ id: UUID) -> UUID? {
        guard showsHandoffs else { return nil }
        if let job = handoffs.values.first(where: { $0.id == id }) { return job.request.taskID }
        return planner.entries.values.first(where: { $0.brief?.id == id })?.candidate.taskID
    }

    func withdraw(_ id: UUID) {
        if banner?.id == id { banner = nil }
        onWithdraw?(id)
    }

    func acknowledge(_ taskID: UUID) {
        if let id = handoffs[taskID]?.id ?? planner.entries[taskID]?.brief?.id { withdraw(id) }
    }

    func announce(_ message: String, id: UUID, taskID: UUID) {
        if let prior = banner, prior.taskID != taskID {
            banner = Banner(id: UUID(), text: "Updates in \(Self.destinationTitle)", taskID: nil)
        } else {
            banner = Banner(id: id, text: message, taskID: taskID)
        }
    }

    private var activeRequestCount: Int {
        handoffs.values.count { !$0.needsAttention }
    }

    var runningCount: Int {
        activeRequestCount + planner.entries.values.count { $0.isExplicitCheck }
    }

    /// Only work the person actually started can ask for attention.
    var attentionCount: Int {
        handoffs.count - activeRequestCount
    }

    var statusSummary: String {
        var waiting = 0, working = 0, ready = 0, suggested = 0, checking = 0
        for job in handoffs.values {
            switch job.state {
            case .running where job.needsAttention: waiting += 1
            case .running: working += 1
            case .failed, .questions: waiting += 1
            case .result: ready += 1
            }
        }
        for item in planner.entries.values {
            switch item.phase {
            case .checking: if item.isExplicitCheck { checking += 1 }
            case .failed, .proposed: suggested += 1
            case .noMatch: break
            }
        }
        var pieces = [String]()
        if waiting > 0 { pieces.append(waiting == 1 ? "1 needs you" : "\(waiting) need you") }
        if ready > 0 { pieces.append("\(ready) ready to review") }
        if working > 0 { pieces.append("\(working) in progress") }
        if suggested > 0 { pieces.append(suggested == 1 ? "1 suggestion" : "\(suggested) suggestions") }
        if checking > 0 { pieces.append(checking == 1 ? "Checking a title" : "Checking \(checking) titles") }
        return pieces.isEmpty ? "No active handoffs" : pieces.joined(separator: " · ")
    }

    func makePlan(for title: String, direction: String = "", valid: () -> Bool) async throws -> HandoffPlan {
        #if DEBUG
        if let sample = storage as? HandoffSample { return try await sample.plan([title, direction].joined(separator: " ")) }
        #endif
        guard let id = active?.id, connected else { throw ChatGPTError.signedOut }
        try await loadModels()
        guard valid(), let model = selectedModel?.id else { throw CancellationError() }
        let bearer = try await access(for: id)
        try Task.checkCancellation()
        guard valid(), active?.id == id else { throw CancellationError() }
        return try await api.plan(title: title, model: model, bearer: bearer, direction: direction)
    }

    @discardableResult
    func updateWorkspaceAccount(_ change: (inout ChatGPTAccounts.Account) -> Void) -> Bool {
        guard var account = draftAccount else { return false }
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
        connected && updateWorkspaceAccount { $0.suggestHandoffs = value }
    }

    func openWorkspace() {
        guard let account = draftAccount else { return }
        workspaceNotice = nil
        var restored: [HandoffProposal] = []
        do {
            if let key = account.workspaceKey, let saved = try journal?.read(key: key, client: account.journalClient) {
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
        onActivityChange?()
        draftSave?.cancel()
        draftSave = nil
        guard let journal, let id = draftAccount?.journalClient else { return }
        do {
            let briefs = planner.entries.values.compactMap(\.brief).map(HandoffJournal.Brief.init)
            if handoffs.isEmpty, briefs.isEmpty, recent.isEmpty {
                try journal.clear()
            } else {
                if draftAccount?.workspaceKey == nil {
                    guard updateWorkspaceAccount({ $0.workspaceKey = HandoffJournal.makeKey() }) else {
                        throw ChatGPTError.keychain
                    }
                }
                guard let key = draftAccount?.workspaceKey else { throw ChatGPTError.keychain }
                let snapshot = HandoffJournal.Contents(client: id, jobs: handoffs.values.map(HandoffJournal.Job.init),
                                                        briefs: briefs, recent: recent)
                try journal.write(snapshot, key: key)
            }
            workspaceNotice = nil
        } catch {
            workspaceNotice = "Couldn’t save handoffs on this device. Review your results before quitting."
        }
    }

    /// Replace the assignment before notifying the queue. An old claim is
    /// already invalid by the time a client can see the replacement.
    func install(_ job: Handoff) {
        let id = job.request.taskID
        let old = handoffs[id]
        if let old { withdraw(old.id) }
        attach(job.state)
        var installed = job
        #if os(macOS)
        // Pairing or changing a Site never broadcasts an older manual queue.
        if job.dot == .queued && dotSubscribed { installed.pickupID = draftAccount?.dotSite?.id }
        #endif
        handoffs[id] = installed
        planner.dismiss(id)
        checkpoint()
        if job.dot != nil || old?.dot != nil { onDotChange?() }
    }

    func receive(_ job: Handoff, state: Handoff.State) {
        let taskID = job.request.taskID
        guard handoffs[taskID]?.id == job.id else { return }
        attach(state)
        handoffs[taskID]?.state = state
        checkpoint()
        if let updated = handoffs[taskID] { onAttention?(updated) }
    }

    #if os(macOS)
    func notifyAgain(_ job: Handoff) {
        guard DotInbox(connection: self).pickup(for: job) == .retry else { return }
        let task = job.request.taskID
        withdraw(job.id)
        // Preserve the occurrence ID so an earlier late delivery is harmless.
        handoffs[task]?.dot = .queued
        checkpoint()
        onDotChange?()
    }
    #endif

    func accepted(_ job: Handoff, outcome: String) {
        guard handoffs[job.request.taskID]?.id == job.id else { return }
        recent.insert(.init(id: job.id, taskID: job.request.taskID, title: job.request.title,
                            outcome: outcome, agent: job.request.agent, date: .now), at: 0)
        if recent.count > 20 {
            let evicted = recent.removeLast()
            forgetReviewBackups(for: evicted.id)
        }
        discard(job)
    }

    /// Only the undo stack retains the snapshot. Clearing history or
    /// changing accounts can release it even when the library edit remains.
    @MainActor final class ReviewBackup {
        var snapshot: HandoffJournal.Job?
        init(_ job: Handoff) { snapshot = HandoffJournal.Job(job) }
    }

    func forgetReviewBackups(for id: UUID? = nil) {
        for backup in reviewBackups.allObjects where id == nil || backup.snapshot?.id == id {
            backup.snapshot = nil
        }
    }

    /// Undo returns a finished draft to review without sending anything.
    /// Never reclaim a task another request or project has since taken over.
    func reviewRestoration(for job: Handoff, outcome: String) -> @MainActor (_ isRedo: Bool) -> Void {
        let backup = ReviewBackup(job)
        reviewBackups.add(backup)
        return { [weak self] isRedo in
            guard let self, let snapshot = backup.snapshot, let result = snapshot.result else { return }
            let id = snapshot.request.taskID
            if isRedo {
                // Preserve any edits made to the reopened draft since Undo.
                guard let current = handoffs[id], current.id == snapshot.id,
                      case .result(let review) = current.state, review.result == result,
                      review.excluded == snapshot.excluded, review.asTasks == snapshot.asTasks else { return }
                accepted(current, outcome: outcome)
                return
            }
            guard let index = recent.firstIndex(where: { $0.id == snapshot.id }) else { return }
            recent.remove(at: index)
            if draftAccount != nil, handoffs[id] == nil, planner.entries[id] == nil,
               currentTask?(snapshot.request) == true, let restored = try? snapshot.restored() {
                attach(restored.state)
                handoffs[id] = restored
            }
            checkpoint()
        }
    }

    func clearRecent() {
        forgetReviewBackups()
        recent.removeAll()
        checkpoint()
    }
}

extension ChatGPTConnection.Handoff {
    /// Revisions can reorder, add or remove rows. Carry local choices to
    /// matching items without modifying the draft a dot can claim.
    @MainActor
    func review(of draft: HandoffDraft) -> HandoffReview {
        let review = HandoffReview(draft)
        if let previous {
            review.keepChoices(from: previous.result, excluded: previous.excluded, asTasks: previous.asTasks)
        }
        #if os(macOS)
        if let prior = conversation?.previous {
            review.keepChoices(from: prior.edited, excluded: prior.excluded, asTasks: prior.asTasks, submitted: prior.submitted)
        }
        #endif
        return review
    }
}

private extension HandoffReview {
    func keepChoices(from prior: HandoffDraft, excluded skipped: Set<Int>, asTasks: Bool, submitted: HandoffDraft? = nil) {
        if !result.tasks.isEmpty {
            self.asTasks = asTasks
            // A dot sees its original steps. Direct revisions see the user's edited titles.
            let titles = submitted?.tasks ?? prior.tasks
            let old = Dictionary(grouping: titles.indices) { HandoffDraft.key(titles[$0]) }
            for (index, title) in result.tasks.enumerated() {
                guard let matches = old[HandoffDraft.key(title)], matches.count == 1, let row = matches.first,
                      prior.tasks.indices.contains(row) else { continue }
                if skipped.contains(row) { excluded.insert(index) }
                // Keep a private rename only if the dot left the step unchanged.
                if titles[row] == title, prior.tasks[row] != title { result.tasks[index] = prior.tasks[row] }
            }
        } else if !prior.selection.isEmpty, let before = prior.findings, let after = result.findings {
            func uniqueRows(_ findings: HandoffFindings) -> [String: Int] {
                Dictionary(grouping: findings.options) { HandoffDraft.key($0.title) }
                    .compactMapValues { $0.count == 1 ? $0.first?.id : nil }
            }
            let rows = uniqueRows(after)
            result.selection = Set(uniqueRows(before).compactMap { title, id in
                prior.selection.contains(id) ? rows[title] : nil
            })
        }
    }
}
