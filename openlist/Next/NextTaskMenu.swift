import SwiftUI

/// Secondary click offers actions that don't need the task editor. Leave
/// visible controls on the row, including Focus in Up Next and File in a
/// meeting. The calendar's own menu already handles moving a session.
struct NXTaskMenu: View {
    enum Surface {
        case row, compact, listCard, upNext, meeting, calendar, details
    }

    let ids: [UUID]
    var surface: Surface = .compact
    /// A calendar session can belong to a previous occurrence of a repeat.
    var session: PlannedBlock?
    var showMain: (() -> Void)?
    /// A step's date picker belongs to its parent task's window.
    var dateAnchor: String?
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    private var workbench: Workbench { env.workbench }

    var body: some View {
        let tasks = workbench.tasks(ids)
        if tasks.count > 1 {
            selection(tasks)
        } else if let task = tasks.first {
            single(task)
        }
    }

    @ViewBuilder private func single(_ task: Block) -> some View {
        let done = workbench.isDoneOrClosing(task)
        if surface != .details {
            if let session, session.isCompleted || session.occurrenceID != task.occurrenceID {
                // Only the completed occurrence can be reopened here. The
                // calendar's reopen also restores its original time slots.
                if session.isCompleted, task.isCompleted, session.occurrenceID == task.occurrenceID {
                    Button("Reopen", systemImage: "arrow.uturn.backward.circle") { workbench.reopen(block: session) }
                }
            } else if done {
                Button("Reopen", systemImage: "arrow.uturn.backward.circle") { reopen([task.id]) }
            } else if surface != .upNext, env.calendar.validWorkTask(WorkTaskReference(task)) != nil {
                let running = env.calendar.activeSession?.taskID == task.id
                let paused = env.calendar.resumeTaskID == task.id
                Button(running ? "Open Focus" : paused ? "Resume Focus" : "Start Focus", systemImage: "play") {
                    showMain?()
                    workbench.openFocus(on: task.id)
                }
            }
            if !done, env.offersDraft(task),
               session == nil || session?.occurrenceID == task.occurrenceID {
                Button(env.chatGPT.handoffs[task.id]?.label ?? (env.handoffs.isOn ? "Ask for a Draft or Research…" : "Hand Off…"), systemImage: "paperplane") {
                    showMain?()
                    workbench.handoffRequest = task.id
                    workbench.inspect(task.id)
                }
            }
            Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                workbench.openInWindow(task.id)
            }
        }
        if !done { agent([task]) }
        if surface == .calendar {
            CopyItemLinkButton(target: .task(task.id), iconed: true)
        } else {
            if surface != .details { Divider() }
            if surface != .row, surface != .details, !done {
                // A list card always has its date chip, even for "No date".
                if surface != .listCard {
                    Button("Change Date…", systemImage: "calendar") {
                        workbench.openDatePanel([task.id], anchor: dateAnchor ?? NXDatePanelAnchor.row(task.id),
                                                hangsFromRow: dateAnchor == nil)
                    }
                }
                flag([task])
            }
            if surface != .meeting { move([task]) }
            if surface == .details {
                Menu("Copy", systemImage: "doc.on.doc") {
                    CopyItemLinkButton(target: .task(task.id), iconed: true)
                    Button("Copy Text", systemImage: "doc.on.clipboard") { workbench.copyText(task.id) }
                    Button("Copy Content and Subtasks", systemImage: "list.bullet.clipboard") { workbench.copyContent(task.id) }
                }
            } else {
                CopyItemLinkButton(target: .task(task.id), iconed: true)
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                showMain?()
                workbench.duplicate(task.id)
            }
            if surface == .details {
                Button("Use as Template…", systemImage: "doc.badge.plus") {
                    showMain?()
                    env.templateCopyRequest = TemplateCopyRequest(source: .task(task.id))
                }
            } else {
                trash([task.id])
            }
        }
    }

    /// The selection never exposes an operation that acts on just its first
    /// task. Mixed selections state which completion action affects how many.
    @ViewBuilder private func selection(_ tasks: [Block]) -> some View {
        let open = tasks.filter { !workbench.isDoneOrClosing($0) }.map(\.id)
        let done = tasks.filter(workbench.isDoneOrClosing).map(\.id)
        if !open.isEmpty {
            Button("Mark \(open.count) as Done", systemImage: "checkmark.circle") { workbench.complete(open) }
        }
        if !done.isEmpty {
            Button("Reopen \(done.count)", systemImage: "arrow.uturn.backward.circle") { reopen(done) }
        }
        Divider()
        if !open.isEmpty {
            Button("Change Date…", systemImage: "calendar") { workbench.openSelectBarDatePanel(open) }
        }
        agent(tasks.filter { !workbench.isDoneOrClosing($0) })
        flag(tasks)
        move(tasks)
        trash(tasks.map(\.id))
    }

    /// Handing tasks to an agent, or taking back the one an agent has.
    @ViewBuilder private func agent(_ tasks: [Block]) -> some View {
        let handoffs = env.handoffs
        if tasks.count == 1, let task = tasks.first, let handoff = handoffs.item(of: task) {
            Divider()
            if handoffs.canOpenChat(handoff) { Button("Open Chat", systemImage: "bubble.left") { handoffs.openChat(task.id) } }
            Button(handoff.background && !handoff.isYours ? "Stop \(handoff.agent.name)" : "Take Back from \(handoff.agent.name)", systemImage: "arrow.uturn.backward") {
                handoffs.takeBack(task.id)
            }
            if let other = handoffs.other(than: handoff.agent) {
                Button("Hand to \(other.name) Instead", systemImage: "arrowshape.turn.up.right") { showMain?(); handoffs.pass(task.id, to: other) }
            }
        } else if handoffs.isOn, !handoffs.agents.isEmpty, tasks.contains(where: { handoffs.refusal($0) == nil }) {
            Divider()
            Button("Hand to \(handoffs.agent(for: tasks.first).name)", systemImage: "arrowshape.turn.up.right") { showMain?(); handoffs.handOff(tasks.map(\.id)) }
            Button(env.chatGPT.connected ? "Choose Coding Agent…" : "Hand Off…") { showMain?(); handoffs.choose(tasks.map(\.id)) }
        }
    }

    private func flag(_ tasks: [Block]) -> some View {
        let unflag = tasks.allSatisfy(\.isFlagged)
        return Button(unflag ? "Unflag" : "Flag", systemImage: unflag ? "flag.slash" : "flag") {
            workbench.star(tasks.map(\.id))
        }
    }

    @ViewBuilder private func move(_ tasks: [Block]) -> some View {
        let destinations = library.lists.filter { list in tasks.contains { $0.listID != list.id } }
        if !destinations.isEmpty {
            Menu("Move to List", systemImage: "folder") {
                ForEach(destinations, id: \.id) { list in
                    NXListMenuButton(list: list) { workbench.move(tasks.map(\.id), to: list.id) }
                }
            }
        }
    }

    @ViewBuilder private func trash(_ targets: [UUID]) -> some View {
        Divider()
        Button(targets.count > 1 ? "Move \(targets.count) Tasks to Trash" : "Move to Trash", systemImage: "trash", role: .destructive) {
            workbench.trash(targets)
        }
    }

    private func reopen(_ ids: [UUID]) {
        let pending = ids.filter { workbench.closing[$0] != nil }
        if !pending.isEmpty { workbench.cancelClosing(pending) }
        workbench.reopen(ids)
    }
}

extension Workbench {
    /// Secondary click on an unselected task never operates on the last
    /// selection. For a selected row use the same order and scope as the bar.
    func menuTargets(for id: UUID) -> [UUID] {
        guard selection.count > 1, selection.contains(id) else { return [id] }
        let selected = selectedVisibleIDs
        return selected.contains(id) ? selected : [id]
    }
}
