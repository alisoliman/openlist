//
//  NextAgents.swift
//  openlist
//
//  The Mac has one place to follow delegated work. ChatGPT and Dots keep
//  their private drafts, and coding agents keep their own per-task grants.
//

import SwiftUI

/// A preference selects the first destination offered for a new task. It
/// conveys no access. Drafts and project work have separate consent paths.
nonisolated enum HandoffHarness: Equatable, Hashable {
    case automatic
    case draft(TaskHandoff.Agent)
    case project(HandoffAgent)

    init(key: String) {
        switch key {
        case "chatgpt": self = .draft(.chatGPT)
        case "dot": self = .draft(.dot)
        case "codex-draft": self = .draft(.codex)
        default: self = HandoffAgent(rawValue: key).map(Self.project) ?? .automatic
        }
    }

    var key: String {
        switch self {
        case .automatic: ""
        case .draft(.chatGPT): "chatgpt"
        case .draft(.dot): "dot"
        case .draft(.codex): "codex-draft"
        case .project(let agent): agent.rawValue
        }
    }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .draft(.codex): "Codex draft"
        case .draft(let agent): agent.rawValue
        case .project(.codex): "Codex project"
        case .project(let agent): agent.name
        }
    }
}

extension AppSettings {
    var defaultHarness: HandoffHarness {
        get { HandoffHarness(key: defaultHarnessRaw) }
        set { defaultHarnessRaw = newValue.key }
    }

    /// Clear a deliberate opt-out. Temporary loss of a session or a local
    /// connection must not forget the person's choice.
    func clearDraftDefault(for agent: TaskHandoff.Agent? = nil) {
        guard case .draft(let current) = defaultHarness, agent == nil || current == agent else { return }
        defaultHarness = .automatic
    }
}

extension AppEnvironment {
    /// A listening local queue is not evidence that a dot can wake up.
    /// Reuse the existing subscription lifecycle. No probe on opening a task.
    enum PickupMode {
        case unavailable, manual, automatic, reconnect

        var canSend: Bool { self == .manual || self == .automatic }

        // Revalidate on click. A queue must never become an automatic
        // delivery (or vice versa) under a button the person already saw.
        func allowsDelivery(shown: Self) -> Bool { canSend && self == shown }
    }
    var dotPickupMode: PickupMode {
        guard chatGPT.canDraft, chatGPT.dotAvailable else { return .unavailable }
        #if canImport(OpenlistMCP)
        if !chatGPT.dotSubscribed, dotHandoffs.site != nil { return .reconnect }
        #endif
        return chatGPT.dotSubscribed ? .automatic : .manual
    }

    var draftAgents: [TaskHandoff.Agent] {
        guard chatGPT.canDraft else { return [] }
        var agents: [TaskHandoff.Agent] = chatGPT.connected ? [.chatGPT] : []
        if chatGPT.dotAvailable { agents.append(.dot) }
        if chatGPT.connected && chatGPT.codexDraftsEnabled && CodexTaskAgent.installed { agents.append(.codex) }
        return agents
    }

    var defaultDraftAgent: TaskHandoff.Agent {
        // Losing a connection never changes the addressee of a request.
        if case .draft(let agent) = settings.defaultHarness { return agent }
        return !chatGPT.connected && chatGPT.dotAvailable ? .dot : .chatGPT
    }

    var harnesses: [HandoffHarness] {
        [.automatic] + draftAgents.map(HandoffHarness.draft) + handoffs.agents.map(HandoffHarness.project)
    }

    var showsAgents: Bool { chatGPT.showsHandoffs || handoffs.isOn }
    var agentAttentionCount: Int { handoffs.yours }

    /// Build these only for the page. The sidebar does not need to render
    /// results or validate every suggested coding task on each update.
    var agentTickets: [HandoffTicket] {
        var items = chatGPT.showsHandoffs ? HandoffTicket.all(chatGPT) : []
        guard handoffs.isOn else { return items }
        for id in handoffs.order {
            guard let task = store.block(id: id), let job = handoffs.item(of: task), !task.isTrashed else { continue }
            items.append(HandoffTicket(coding: job, task: task))
        }
        if handoffs.settings.suggestsHandoffs {
            for suggestion in handoffs.briefs.values where suggestion.isOffered {
                guard let task = store.block(id: suggestion.taskID), !task.isCompleted, !task.isTrashed,
                      let brief = handoffs.brief(for: task) else { continue }
                items.append(HandoffTicket(coding: brief, task: task))
            }
        }
        return items.sorted { $0.started > $1.started }
    }

    func showAgentTask(_ id: UUID) {
        let job = chatGPT.handoffs[id]
        let question: Bool
        if case .questions = job?.state { question = true } else { question = false }
        let offer = job == nil && chatGPT.planner.entries[id] != nil
        if (offer || question || (job?.readyToReview == true && workbench.inspectedTaskID == id)),
           let task = store.block(id: id), offersDraft(task) {
            // Answer a question or review the task in front of you without
            // trading the current list for a queue and another window.
            workbench.handoffRequest = id
            switch navigator.route {
            case .settings, .handoffs: workbench.openHandoffTask(task)
            default: workbench.inspect(id)
            }
        } else if chatGPT.handoffs[id] != nil || chatGPT.planner.entries[id] != nil {
            chatGPT.revealTaskID = id
            workbench.go(.handoffs)
        } else if let task = store.block(id: id) {
            // The Agents and Settings pages intentionally have no inspector.
            switch navigator.route {
            case .settings, .handoffs: workbench.openHandoffTask(task)
            default: workbench.inspect(id)
            }
        }
    }

    /// H returns to the current conversation before considering a new
    /// assignment. Shift-H still chooses a project when one is available.
    func prefersDraft(_ task: Block) -> Bool {
        guard offersDraft(task) else { return false }
        if handoffs.hasDraft(task.id) || handoffs.agents.isEmpty { return true }
        if handoffs.choices(for: task.listID) != nil || handoffs.brief(for: task) != nil { return false }
        // Enabling a project tool never routes an ordinary personal task
        // into it. An explicit project default still takes precedence.
        if case .project = settings.defaultHarness { return false }
        return true
    }

    /// Clicking Ask still opens a chooser before starting project work.
    func opensProjectChooser(_ task: Block) -> Bool {
        guard handoffs.isOn, !handoffs.agents.isEmpty, handoffs.refusal(task) == nil else { return false }
        return !prefersDraft(task)
    }

    func handOffSelection(_ ids: [UUID], choosing: Bool = false) {
        if ids.count == 1, let task = store.block(id: ids[0]), prefersDraft(task),
           !choosing || !handoffs.isOn || handoffs.agents.isEmpty || chatGPT.handoffs[task.id] != nil {
            if workbench.inspectedTaskID == task.id, let job = chatGPT.handoffs[task.id], job.dot != nil,
               DotInbox(connection: chatGPT).canUpdate(job) {
                handoffs.replyRequest = .init(field: .assignment(job.id))
            } else if handoffs.hasDraft(task.id) {
                showAgentTask(task.id)
            } else {
                handoffs.replyRequest = .init(field: .request(task.id))
                workbench.handoffRequest = task.id
                workbench.inspect(task.id)
            }
        } else if handoffs.isOn {
            if choosing { handoffs.choose(ids) }
            else { handoffs.press(ids) }
        } else if chatGPT.canDraft, ids.count > 1 {
            workbench.showTray("Choose one task for a handoff", icon: "paperplane")
        }
    }

    /// Do not offer a second executor for a task already assigned elsewhere.
    /// An existing draft is always reachable, even if its source has changed.
    func offersDraft(_ task: Block) -> Bool {
        (chatGPT.canDraft || chatGPT.draftAccount != nil && chatGPT.handoffs[task.id] != nil) && store.canHandOff(task)
            && (chatGPT.handoffs[task.id] != nil || handoffs.allowsDraft(task))
    }
}

extension HandoffTicket {
    /// Title checks run before an assignment exists. An assigned dot
    /// stays still until it has actually picked up the task.
    var isWorking: Bool {
        guard group == .working else { return false }
        return coding?.isWorking ?? running?.isWorking ?? true
    }

    init(coding job: Handoff, task: Block) {
        self.coding = job
        isProposal = false
        id = job.id
        taskID = task.id
        title = task.displayTitle
        started = job.handedOffAt
        status = [job.agent.name, job.folderName].compactMap(\.self).joined(separator: " · ")
        if !job.isYours {
            group = .working
            symbol = "terminal"
            preview = job.line(at: .now)
            action = "View"
        } else if job.state == .back {
            group = .ready
            symbol = "checkmark"
            preview = job.summary.map { HandoffText.oneLine($0, 220) } ?? job.line(at: .now)
            action = "Review"
        } else {
            group = .needsYou
            symbol = job.state == .stopped ? "exclamationmark.circle" : "questionmark.bubble"
            preview = job.line(at: .now)
            action = job.asksQuestion ? "Reply" : "Details"
        }
    }

    init(coding brief: HandoffBrief, task: Block) {
        isProposal = true
        codingSuggestion = true
        id = task.id
        taskID = task.id
        title = task.displayTitle
        started = brief.at
        symbol = "terminal"
        group = .suggestions
        status = [brief.agent.name, brief.foot].filter { !$0.isEmpty }.joined(separator: " · ")
        preview = brief.plan.first ?? brief.questions.first?.ask ?? "Review the task and choose a folder."
        action = "Review"
    }
}

extension HandoffCenter {
    /// Show only the last outcome for a task and never list a current
    /// assignment twice. Full project history stays in the task inspector.
    var recentProjects: [Handoff] {
        guard isOn else { return [] }
        var seen = Set(live.keys)
        var recent: [Handoff] = []
        for job in past.suffix(50).reversed() {
            guard seen.insert(job.taskID).inserted, !hasDraft(job.taskID),
                  let task = store.block(id: job.taskID), !task.isTrashed,
                  brief(for: task) == nil else { continue }
            recent.append(job)
            if recent.count == 10 { break }
        }
        return recent
    }

    /// The coding opt-in is explicitly scoped to lists with project folders.
    /// If both checks are on, ChatGPT still checks titles everywhere else.
    func checksProject(_ task: Block) -> Bool {
        isOn && settings.suggestsHandoffs && choices(for: task.listID)?.place != nil
    }

    func allowsDraft(_ task: Block) -> Bool {
        if isOn, reading == task.id || sheet?.ids.contains(task.id) == true { return false }
        // Turning off project controls doesn't stop agents already at work.
        // Respect loaded grants without loading any project data while off.
        guard !live.isEmpty else { return true }
        return live[task.id] == nil && !above(task).contains { live[$0.id] != nil }
            && !subtasks(of: task).contains { live[$0.block.id] != nil }
    }

    func draft(of task: Block) -> ChatGPTConnection.Handoff? {
        guard !task.isCompleted, !task.isTrashed else { return nil }
        return direct?.handoffs[task.id]
    }

    func hasDraft(_ id: UUID) -> Bool {
        direct?.handoffs[id] != nil || direct?.planner.entries[id] != nil
    }

    func draftOwner(_ task: Block) -> String? {
        guard let jobs = direct?.handoffs, !jobs.isEmpty else { return nil }
        if let job = jobs[task.id] { return job.request.agent.rawValue }
        if let job = above(task).compactMap({ jobs[$0.id] }).first { return job.request.agent.rawValue }
        return subtasks(of: task).compactMap { jobs[$0.block.id]?.request.agent.rawValue }.first
    }
}

extension ChatGPTConnection.Handoff {
    var readyToReview: Bool {
        if case .result = state { return true }
        return false
    }
}

/// Ended coding sessions remain in the task’s activity. Show a short recap
/// here without retaining a second copy of any prompt, file or result.
struct NXAgentHistory: View {
    @Environment(AppEnvironment.self) private var env

    let history: [Handoff]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent project work").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(history, id: \.id) { item in
                if let task = env.store.block(id: item.taskID), !task.isTrashed {
                    Button { env.workbench.openHandoffTask(task) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.ending == .completed ? "checkmark.circle" : "arrow.uturn.backward")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(task.displayTitle).font(HandoffStyle.label).foregroundStyle(NX.ink).lineLimit(2)
                                Text("\(item.agent.name) · \(item.ending == .completed ? "Completed" : "Taken back")")
                            }
                            Spacer()
                            Text(item.endedAt ?? item.handedOffAt, style: .relative)
                        }
                        .font(HandoffStyle.meta).foregroundStyle(NX.textSecondary)
                        .padding(.vertical, 6).frame(minHeight: HandoffStyle.hit).contentShape(.rect)
                    }
                    .handoffPress()
                }
            }
        }
    }
}

/// Like a coding agent's live line, this describes the actual return. A title
/// suggestion alone never reschedules the task or changes its completion ring.
struct NXDraftSaid: View {
    let job: ChatGPTConnection.Handoff
    var size = NXType.body

    var body: some View {
        let caption = job.runningLabel
        Text(verbatim: caption)
            .font(.system(size: size, weight: job.needsAttention ? .medium : .regular))
            .foregroundStyle(job.needsAttention ? NX.ink : NX.textSecondary)
            .lineLimit(1)
            .contentTransition(.opacity)
            .animation(NXMotion.fade, value: caption)
    }
}

/// A finished draft replaces the request in the task itself. Keep the
/// first comparison field lined up for a quick decision. Save research
/// only from full review, with all fields, caveats and sources.
struct NXTaskDraftResult: View {
    @Environment(AppEnvironment.self) private var env
    let job: ChatGPTConnection.Handoff
    @Bindable var review: HandoffReview
    let commit: () -> Void
    let open: () -> Void
    @FocusState private var field: HandoffField?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let steps = job.stepsInTask(env.store) {
                HandoffTaskChecklist(job: job, review: steps, commit: commit, open: open)
            } else if let rows = review.result.findings?.comparisonPreview {
                options(rows)
            } else {
                HandoffTicketRow(ticket: HandoffTicket(job), compact: true, open: open)
            }
            let chat = env.chatGPT
            if job.request.agent == .chatGPT, chat.connected, chat.currentTask?(job.request) == true {
                HandoffRefinement(connection: chat, job: job, review: review, field: $field)
            }
        }
    }

    private func options(_ rows: [HandoffFindings.Option]) -> some View {
        let ticket = HandoffTicket(job, includingPreview: false)
        return VStack(alignment: .leading, spacing: 2) {
            Button(action: open) {
                HStack {
                    Label(ticket.status, systemImage: ticket.symbol)
                        .foregroundStyle(NX.textSecondary)
                    Spacer(minLength: 4)
                    Text(rows.count == 1 ? "Review" : "Compare")
                    Image(systemName: "chevron.forward").font(HandoffStyle.meta)
                }
                .font(HandoffStyle.label)
                .frame(minHeight: 30)
                .contentShape(.rect)
            }
            .handoffPress()
            .accessibilityHint("All details, sources and save options")
            .accessibilityIdentifier("detail.handoffStatus")
            ForEach(rows) { row in
                NXHairline(NX.border)
                HStack(spacing: 8) {
                    Button(action: open) {
                        HStack(spacing: 10) {
                            Text(verbatim: row.title).lineLimit(2)
                            Spacer(minLength: 0)
                            if let fact = row.fields.first {
                                Text(verbatim: fact.label).font(HandoffStyle.meta)
                                    .foregroundStyle(NX.textSecondary).lineLimit(1)
                                Text(verbatim: fact.value).monospacedDigit().lineLimit(2)
                            }
                        }
                        .font(HandoffStyle.body)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: HandoffStyle.hit)
                        .contentShape(.rect)
                    }
                    .handoffPress()
                    .accessibilityIdentifier("detail.option.\(row.id)")
                    HandoffBookmark(row: row, selection: $review.result.selection)
                }
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) { NXHairline(NX.border) }
        .overlay(alignment: .bottom) { NXHairline(NX.border) }
    }
}
