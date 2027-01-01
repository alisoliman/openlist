import AppKit
import Foundation
import QuartzCore
import SwiftData
import SwiftUI
@testable import OpenlistWorkbench

/// A single library, two independent opt-ins. All input is invented. The
/// command-line runner uses HandoffSample and no Dot listener or real plan.
@MainActor
func checkCombinedAgents(_ stage: Stage, home: TaskList, project: TaskList, assigned: Block) throws {
    let env = stage.env, store = stage.store, desk = stage.handoffs, workbench = stage.workbench
    let chat = env.chatGPT
    check(HandoffSample.current != nil && !chat.enabled && desk.isOn && env.showsAgents, "coding only has a destination")
    guard HandoffSample.current != nil else { return }
    checkRingMotion(stage)
    let reply = try store.saveCapture(.init(title: "Plan the team welcome"), destinationID: home.id)
    checkTaskSignIn(stage, task: reply)
    check(chat.connected && !chat.planner.automatic, "connecting does not enable either automatic title sharing or the dot")
    check(!chat.dotAvailable, "no dot connection is inferred")
    check(env.agentTickets.contains { $0.taskID == assigned.id && $0.coding != nil }, "the coding job appears in Agents")
    check(!env.offersDraft(assigned) && !desk.allowsDraft(assigned), "a coding job cannot also be handed to a dot")
    let planner = chat.planner
    planner.delay = .zero
    var titles: [String] = []
    planner.check = { title in
        titles.append(title)
        return HandoffPlan(intent: .research, ask: "Compare three stays by price and location.", questions: [
            .init(kind: .guests, label: "Who’s staying?"),
            .init(kind: .stay, label: "When are you staying?"),
        ])
    }
    planner.setAutomatic(true)
    let code = try store.saveCapture(.init(title: "Improve the search results page"), destinationID: project.id)
    let page = try store.saveCapture(.init(title: "A page from the web", source: .browser(title: "Forum", url: URL(string: "https://forum.example/1"), appName: "Safari")), destinationID: home.id)
    let hotel = try store.saveCapture(.init(title: "Find hotels in Auckland", note: "Private detail"), destinationID: home.id)
    check(desk.checksProject(code) && !desk.checksProject(hotel), "only the linked project delegates planning to the selected agent")
    stage.wait("a captured title gets its own adaptive proposal") { planner.entries[hotel.id]?.brief != nil }
    check(titles == [hotel.text] && planner.entries[code.id] == nil && planner.entries[page.id] == nil,
          "no double classification, project title, web clip or note shared")
    check(desk.suggests(hotel) && !desk.isAway(hotel.id), "a suggestion never removes a task from Today")
    check(env.agentTickets.filter { $0.taskID == hotel.id && $0.group == .suggestions }.count == 1, "a single row for a proposal with two questions")
    check(NXAgentsCorner.ids(env).contains(hotel.id), "the questions are reachable in the live sidebar")
    check(env.agentAttentionCount == 0 && desk.yours == 0, "an offer is never a task waiting on the user")
    check(HandoffTicket.Group.allCases == [.needsYou, .ready, .working, .suggestions],
          "answers and reviews precede running work and optional suggestions")
    planner.setAutomatic(false)

    let request = TaskHandoff(taskID: reply.id, listID: home.id, title: reply.text, note: nil,
                              instructions: "Prepare a checklist.", action: .checklist, agent: .dot, model: "")
    let settings = env.settings
    check(settings.defaultHarness == .automatic && !chat.codexDraftsEnabled, "a fresh library never opts into the Codex draft runner")
    check(!env.harnesses.contains(.draft(.dot)) && !env.harnesses.contains(.draft(.codex)), "unconnected or disabled harnesses stay out of the menu")
    check(env.prefersDraft(reply) && !env.opensProjectChooser(reply), "an ordinary task should not start a coding project")
    check(!env.prefersDraft(code) && env.opensProjectChooser(code), "respect a saved project on its own list")
    settings.defaultHarness = .draft(.chatGPT)
    check(env.prefersDraft(reply) && NXCommandState(env: env, targets: [reply]).directHandoff == .start, "H and the Task menu use the selected draft harness")
    chat.dotAvailable = true
    settings.defaultHarness = .draft(.dot)
    check(env.prefersDraft(reply) && !env.opensProjectChooser(reply) && env.defaultDraftAgent == .dot && env.harnesses.contains(.draft(.dot)),
          "a new task offers the selected dot without sending or changing consent")
    check(!planner.automatic && chat.handoffs[reply.id] == nil, "choosing a default is never a send or title check")
    check(env.dotPickupMode == .manual, "a local listener alone is never automatic pickup")
    chat.dotSubscribed = true
    check(env.dotPickupMode == .automatic, "a verified subscription enables automatic pickup")
    check(!env.dotPickupMode.allowsDelivery(shown: .manual) && env.dotPickupMode.allowsDelivery(shown: .automatic)
          && !AppEnvironment.PickupMode.manual.allowsDelivery(shown: .automatic)
          && !AppEnvironment.PickupMode.reconnect.allowsDelivery(shown: .reconnect),
          "the button must describe the current delivery mode")
    chat.dotSubscribed = false
    chat.dotAvailable = false
    check(env.dotPickupMode == .unavailable && env.defaultDraftAgent == .dot && !env.harnesses.contains(.draft(.dot)) && settings.defaultHarness == .draft(.dot),
          "an offline destination stays addressed to the user's dot until an explicit switch")
    chat.dotAvailable = true
    check(AppSettings().defaultHarness == .draft(.dot), "routing survives relaunch")
    settings.clearDraftDefault(for: .codex)
    check(settings.defaultHarness == .draft(.dot), "switching off another harness keeps the chosen default")
    settings.clearDraftDefault(for: .dot)
    check(AppSettings().defaultHarness == .automatic, "explicitly disabling the default returns to Automatic")
    settings.defaultHarness = .draft(.chatGPT)
    settings.clearDraftDefault()
    check(settings.defaultHarness == .automatic, "turning off the account clears draft defaults")
    check(HandoffHarness.draft(.codex).key != HandoffHarness.project(.codex).key &&
          env.harnesses.allSatisfy { HandoffHarness(key: $0.key) == $0 }, "project and draft harnesses persist independently")
    settings.defaultHarness = .project(.codex)
    check(!env.prefersDraft(reply) && env.opensProjectChooser(reply) && desk.proposal(for: [reply]).agent == .codex, "a fresh list uses the explicit project default")
    check(desk.proposal(for: [code]) == desk.choices(for: project.id), "the saved project agreement takes precedence")
    let opened = stage.outside.opened.count
    check(desk.openAccountApp(.codex) && stage.outside.opened.last == URL(fileURLWithPath: "/Applications/Stand-in.app"),
          "account entry opens the app itself without sending a task")
    desk.setEnabled(false, for: .codex)
    check(!desk.agents.contains(.codex) && settings.defaultHarness == .automatic && AppSettings().disabledProjectAgents.contains("codex"),
          "disabling a default persists and removes it from new choices")
    desk.handOff([reply.id], to: .codex)
    check(!desk.openAccountApp(.codex) && stage.outside.opened.count == opened + 1 && desk.live[reply.id] == nil && desk.sheet == nil,
          "a typed mention cannot open a disabled project agent")
    if let prior = desk.choices(for: project.id) {
        if prior.agent != .codex {
            desk.setEnabled(true, for: .codex)
            desk.setEnabled(false, for: prior.agent)
        }
        desk.handOff([code.id])
        check(desk.sheet?.needsClick == true && desk.sheet?.choices.agent != prior.agent && desk.agents.contains(desk.sheet?.choices.agent ?? prior.agent),
              "a disabled list destination must be replaced explicitly with an enabled agent")
        check(desk.sheet?.choices.opensPullRequest == false && desk.sheet?.choices.agentCompletes == false,
              "a replacement never inherits another provider's work permissions")
        desk.confirmSheet()
        check(desk.live[code.id] == nil && desk.choices(for: project.id) == prior, "Return cannot silently transfer a saved grant")
        desk.closeSheet()
        desk.setEnabled(true, for: prior.agent)
    }
    desk.setEnabled(true, for: .codex)
    check(!chat.codexDraftsEnabled && desk.agents.contains(.codex), "project Codex leaves the separate Codex draft switch alone")
    settings.defaultHarness = .draft(.dot)
    check(chat.send(request), "place an invented request in the fake queue")
    guard let job = chat.handoffs[reply.id] else { return }
    check(desk.refusal(reply) != nil && !desk.offers(reply), "a coding shortcut cannot reassign a running dot")
    desk.handOff([reply.id])
    check(desk.live[reply.id] == nil && chat.handoffs[reply.id]?.id == job.id, "attempting H keeps the assigned owner")
    workbench.dismissTray()
    check(desk.isAway(reply.id) && desk.away.contains(reply.id), "dot work leaves the person's day")
    check(NXAgentsCorner.ids(env, inPanel: true).contains(reply.id), "the menu bar also shows active dot work")
    let personal = desk.own((0, 1), day: [reply.id], all: [reply])
    check(personal.total == 0, "a delegated task is not counted in personal progress")
    workbench.go(.today)
    stage.spin(0.45)
    stage.picture("mixed-sidebar")
    settings.defaultHarness = .project(.codex)
    check(env.prefersDraft(reply) && chat.handoffs[reply.id]?.request.agent == .dot, "changing the default never changes a current assignment")
    settings.defaultHarness = .automatic
    check(NXCommandState(env: env, targets: [reply]).directHandoff == .resume, "the Task menu and command palette know a dot is assigned")
    check(env.prefersDraft(reply) && env.prefersDraft(hotel) && !env.prefersDraft(assigned), "H follows current assignments and proposals")
    env.handOffSelection([reply.id])
    stage.wait("H opens the current dot without reassigning it") { env.navigator.route == .handoffs }
    check(desk.live[reply.id] == nil && chat.handoffs[reply.id]?.id == job.id, "the keyboard reopens only the first request")
    chat.revealTaskID = nil
    stage.spin(0.5)
    check(workbench.inspectedTaskID == nil && env.agentTickets.contains { $0.taskID == reply.id && $0.group == .working },
          "one destination hosts the live queue without a second task inspector")
    let recent = desk.recentProjects.map(\.taskID)
    check(Set(recent).count == recent.count && Set(recent).isDisjoint(with: env.agentTickets.map(\.taskID)),
          "recent project rows are unique and never repeat live work")
    stage.picture("mixed-agents")
    for phase in [ChatGPTConnection.Handoff.DotStage.queued, .retry, .notified] {
        var waiting = job
        waiting.dot = phase
        let ticket = HandoffTicket(waiting)
        check(waiting.inProgress && !waiting.isWorking && !ticket.isWorking,
              "neither waiting nor notifying a dot means work has begun")
        check(ticket.group == (phase == .retry ? .needsYou : .working),
              "only a wake-up that needs help returns to the person")
        check(ticket.preview.isEmpty && ticket.status == waiting.label,
              "the queue shows just the current dot status, leaving instructions inside details")
    }
    chat.handoffs[reply.id]?.dot = .retry
    check(!desk.isAway(reply.id) && desk.back(among: [reply]).first?.id == reply.id &&
          desk.yours == 1 && chat.attentionCount == 1, "an undelivered notification cannot hide the task")
    _ = try DotInbox(connection: chat).call(.claim, arguments: ["handoff_id": job.id.uuidString])
    guard let pickedUp = chat.handoffs[reply.id] else { return check(false, "missing claimed assignment") }
    check(pickedUp.isWorking && HandoffTicket(pickedUp).isWorking && desk.isAway(reply.id),
          "the task and queue rings turn together after a dot picks up")
    let draft = try HandoffDraft(text: #"{"tasks":["Meet the team","Walk through the project"]}"#, action: .checklist)
    chat.receive(pickedUp, state: .result(HandoffReview(draft)))
    check(desk.back(among: [reply]).map(\.id) == [reply.id] && !desk.isAway(reply.id), "a result returns for review")
    check(env.agentAttentionCount == desk.yours && chat.attentionCount == 1,
          "only the returned draft needs attention")
    check(desk.own((0, 0), day: [], all: [reply]).total == 1 && !reply.isCompleted, "review does not complete a task")
    check(NXTodayProgress.of([reply], workbench: workbench, now: .now) == (0, 1),
          "sidebar and menu bar count a returned task even when it has no planned day")
    check(!NXAgentsCorner.ids(env, inPanel: true).contains(reply.id) && env.agentTickets.contains { $0.taskID == reply.id && $0.group == .ready },
          "the dot moved out of running work into review")
    env.showAgentTask(assigned.id)
    stage.wait("opening project work from Agents reveals its actual task") { workbench.inspectedTaskID == assigned.id }
    workbench.go(.today)
    stage.spin(0.4)
    stage.picture("mixed-return")
    // The same editor step owns the library changes and the handoff receipt.
    // The restored result stays closed to the dot, even after a second Undo.
    guard let returned = chat.handoffs[reply.id], case .result(let review) = returned.state else {
        return check(false, "missing returned checklist")
    }
    check(!returned.isWorking && !HandoffTicket(returned).isWorking, "both rings stop when a result returns")
    let sidebar = HandoffTicket(returned, includingPreview: false)
    check(sidebar.group == .ready && sidebar.preview.isEmpty, "the sidebar needs no result preview to show a return")
    check(returned.stepsInTask(store) === review, "the task and full review share one checklist")
    let prior = HandoffEdit(request: request, result: review.result, placement: .steps, excluded: [])
    review.asTasks = true
    check(returned.stepsInTask(store) == nil && !prior.save(for: returned, in: env),
          "a second window cannot turn separate tasks into steps")
    review.asTasks = false
    review.excluded = [1]
    check(!prior.save(for: returned, in: env) && store.children(of: reply.id, listID: home.id).isEmpty,
          "a stale Add button cannot re-include an unchecked step")
    if shots != nil {
        workbench.openHandoffTask(reply)
        stage.picture("task-steps")
        workbench.inspect(nil)
        stage.spin()
    }
    let edit = HandoffEdit(request: request, result: review.result, placement: .steps, excluded: review.excluded)
    let manager = UndoManager()
    manager.groupsByEvent = false
    manager.beginUndoGrouping()
    check(store.applyHandoff(edit, undoManager: manager, didRestore: chat.reviewRestoration(for: returned, outcome: edit.label)),
          "add just the selected step")
    manager.endUndoGrouping()
    chat.accepted(returned, outcome: edit.label)
    let steps = { store.children(of: reply.id, listID: home.id).map(\.text) }
    check(steps() == ["Meet the team"] && chat.recent.first?.id == job.id && chat.handoffs[reply.id] == nil,
          "saved result leaves review for Recently saved")
    manager.undo()
    check(steps().isEmpty && chat.recent.isEmpty && desk.refusal(reply) != nil, "Undo removes the receipt and keeps the work in review")
    guard case .result(let restored) = chat.handoffs[reply.id]?.state else { return check(false, "Undo lost the draft") }
    check(restored.excluded == [1] && restored.result == draft && !restored.asTasks, "Undo preserves selection, contents and placement")
    let ticket = env.agentTickets.first { $0.taskID == reply.id }
    check(ticket?.status == "My dot · 1 of 2 selected" && ticket?.preview == "Meet the team",
          "the queue previews only the selection restored by Undo")
    check((try? DotInbox(connection: chat).call(.claim, arguments: ["handoff_id": job.id.uuidString])) == nil,
          "Undo cannot cause a new dot pickup")
    manager.redo()
    check(steps() == ["Meet the team"] && chat.recent.map(\.id) == [job.id] && chat.handoffs[reply.id] == nil,
          "Redo applies the edit and restores a single receipt")
    manager.undo()
    guard case .result(let reopened) = chat.handoffs[reply.id]?.state else { return check(false, "second Undo lost the draft") }
    reopened.excluded.removeAll()
    manager.redo()
    check(chat.handoffs[reply.id]?.id == job.id && chat.recent.isEmpty && reopened.excluded.isEmpty,
          "Redo never wipes a revised draft")
    manager.undo()
    chat.discard(job)
    try checkDotMessages(stage, task: reply, request: request)
    check(desk.refusal(reply) == nil && !desk.isAway(reply.id), "discard releases ownership")
    checkAskFromTask(stage, task: reply)
    try checkDotTrip(stage, task: hotel)
    try checkImportedDotChange(stage, task: reply, request: request)
    check(titles == [hotel.text], "No classification for an imported task or title change")
    chat.dotAvailable = false
    planner.dismiss(hotel.id)
    chat.setEnabled(false)
    check(env.showsAgents && env.agentTickets.allSatisfy { $0.coding != nil || $0.codingSuggestion },
          "disconnecting ChatGPT preserves project work")
    workbench.go(.today)
}

/// Another writer changes a title while the dot has the old assignment.
@MainActor
private func checkImportedDotChange(_ stage: Stage, task: Block, request: TaskHandoff) throws {
    let chat = stage.env.chatGPT, inbox = DotInbox(connection: chat)
    guard chat.send(request), let job = chat.handoffs[task.id] else { return check(false, "No initial assignment") }
    let id = job.id.uuidString
    _ = try inbox.call(.claim, arguments: ["handoff_id": id])
    stage.env.sync.onRemoteChange?(false)
    check(chat.handoffs[task.id]?.id == job.id, "An own save leaves the claim alone")
    chat.planner.setAutomatic(true)
    defer { chat.planner.setAutomatic(false) }
    let writer = Store(context: ModelContext(stage.store.context.container))
    guard let remote = writer.block(id: task.id) else { return check(false, "Missing task for sync") }
    remote.text = "Plan the second welcome"
    let imported = try writer.saveCapture(.init(title: "Written on another device"), destinationID: request.listID)
    stage.env.sync.onImported?()
    stage.env.sync.onRemoteChange?(true)
    stage.spin(0.35)
    check(stage.store.block(id: task.id)?.text == remote.text && stage.store.block(id: imported.id) != nil,
          "The other writer's task and title came through")
    check(chat.planner.entries[imported.id] == nil && chat.planner.entries[task.id] == nil,
          "A remote write is never a local capture")
    check(chat.handoffs[task.id] == nil && !inbox.canUpdate(job), "A changed title retired the old dot from Agents")
    check((try? inbox.call(.submit, arguments: ["handoff_id": id, "tasks": ["Old task"]])) == nil,
          "An old reply cannot land on the new title")
}

/// Dismissing the first-use plan notice must give the *real* field editor
/// the first keystroke. SwiftUI can report focus before AppKit is ready.
@MainActor
private func checkTaskSignIn(_ stage: Stage, task: Block) {
    let desk = stage.workbench, chat = stage.env.chatGPT
    let title = task.text
    desk.openHandoffTask(task)
    desk.handoffRequest = task.id
    stage.spin(0.5)
    check(!chat.enabled && chat.offersTaskSignIn && !chat.hasWork, "Opening Ask on a fresh task doesn't connect or share")
    chat.connect()
    stage.wait("Show usage at first sign-in", 3) { chat.showWelcome && stage.window.attachedSheet != nil }
    guard let notice = stage.window.attachedSheet else { return }
    stage.spin(0.4)
    stage.post("return", to: notice)
    stage.wait("Return to the same task's request with a working keyboard", 4) {
        !chat.showWelcome && stage.window.attachedSheet == nil && !notice.isVisible &&
        stage.handoffs.writingReply == .request(task.id) && stage.window.firstResponder is NSText
    }
    let editor = stage.window.firstResponder as? NSText
    check(editor?.string.isEmpty == true && editor?.isEditable == true, "The new request is empty and editable")
    // An inactive accessory runner cannot make a window key by ordering
    // it alone. Reactivate the runner without changing the app's responder.
    if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    stage.window.makeKeyAndOrderFront(nil)
    stage.wait("The test window must receive keys in the original request editor", 4) {
        stage.window.isKeyWindow && stage.window.firstResponder === editor
    }
    stage.type("a date")
    check(desk.shownNewTask == nil, "Space opened a new task while writing")
    check(desk.inspectedTaskID == task.id && !task.isCompleted && task.text == title, "Typing edited or closed the task")
    check(!chat.hasWork, "Signing in or typing triggered an unrequested handoff")
    check(editor === stage.window.firstResponder, "A shortcut moved focus from the request to \(String(describing: stage.window.firstResponder.map { type(of: $0) }))")
    check(editor?.string == "a date", "Expected a date in the request, received \(String(describing: editor?.string))")
    desk.inspect(nil)
    stage.spin()
}

/// H starts an unsent request. Even with a default agent there is no
/// classification, delegation or edit until the person chooses an action.
@MainActor
private func checkAskFromTask(_ stage: Stage, task: Block) {
    let env = stage.env, workbench = env.workbench, chat = env.chatGPT
    let initial = task.text, initialNote = task.note
    stage.focus(task)
    stage.beginReply("add")
    stage.wait("H keeps the first letters in the open task’s request", 3) {
        workbench.inspectedTaskID == task.id && workbench.handoffRequest == nil &&
        env.handoffs.writingReply == .request(task.id) && (stage.window.firstResponder as? NSText)?.string == "add"
    }
    if stage.window.firstResponder is NSText {
        stage.type(" a lunch break")
        check((stage.window.firstResponder as? NSText)?.string == "add a lunch break", "Type directly into Ask")
    }
    workbench.inspect(nil)
    stage.spin()
    check(task.text == initial && task.note == initialNote && chat.planner.entries[task.id] == nil && chat.handoffs[task.id] == nil,
          "Typing a request or closing the task never shares it or changes the task")
}

/// Use the same brief, sample prices and four tools as the offline tour.
@MainActor
private func checkDotTrip(_ stage: Stage, task: Block) throws {
    let chat = stage.env.chatGPT
    guard let trip = chat.planner.entries[task.id]?.brief, let list = task.listID else {
        return check(false, "Missing Auckland brief")
    }
    stage.workbench.go(.list(list))
    stage.env.showAgentTask(task.id)
    stage.wait("A suggestion opens in its task without changing the list") {
        stage.workbench.inspectedTaskID == task.id && stage.env.navigator.route == .list(list)
    }
    // Let the outgoing inspector finish its transition before capture.
    if shots != nil { stage.spin(0.9) }
    stage.picture("task-suggestion")
    trip.answers[0].choose(.pair)
    trip.answers[1].arrive(.now)
    trip.answers[1].setNights(4)
    stage.picture("task-ready")
    let request = TaskHandoff(taskID: task.id, listID: list, title: task.text, note: nil,
                              instructions: trip.instructions, action: .research, agent: .dot, model: "")
    guard chat.send(request, brief: trip) else { return check(false, "Couldn't hand the completed brief to a dot") }
    let inbox = DotInbox(connection: chat)
    for (index, message) in ["", "Only free cancellation", "Cheapest"].enumerated() {
        if index > 0, let job = chat.handoffs[task.id] {
            check(inbox.update(job, with: message), "Can refine the comparison")
        }
        guard let job = chat.handoffs[task.id] else { return check(false, "Missing comparison") }
        let id = job.id.uuidString
        let claim = try inbox.call(.claim, arguments: ["handoff_id": id])
        let assignment = claim["assignment"] as? [String: String]
        check(assignment?["note"] == nil && assignment?["instructions"]?.contains("2 adults") == true,
              "Only the selected details leave the task")
        let sample = HandoffSample.stays(request, updates: claim["updates"] as? [String] ?? [])
        let sources = sample.sources.map { ["url": $0.url.absoluteString, "title": $0.title] }
        _ = try inbox.call(.submit, arguments: ["handoff_id": id, "text": sample.text, "sources": sources])
        guard case .result(let review) = chat.handoffs[task.id]?.state else { return check(false, "No comparison") }
        check(review.result.sources.count == 3 - index && review.result.note.contains("NZ$920"),
              "Four nights and each update affect the stays and their sources")
        if index == 0, let ready = chat.handoffs[task.id] {
            let before = task.note
            review.result.selection = [1]
            let edit = HandoffEdit(request: request, result: review.result, placement: .steps, excluded: [])
            let manager = UndoManager()
            manager.groupsByEvent = false
            manager.beginUndoGrouping()
            let restore = chat.reviewRestoration(for: ready, outcome: edit.label)
            check(stage.store.applyHandoff(edit, undoManager: manager, didRestore: restore), "Save a shortlist to the note")
            manager.endUndoGrouping()
            chat.accepted(ready, outcome: edit.label)
            check(task.note.hasPrefix(before) && task.note.contains("Kauri Court") && task.note.contains("stay-2.example")
                  && !task.note.contains("Quay House") && !task.note.contains("stay-1.example") && !task.isCompleted,
                  "Saving a single option changes only the note and keeps its own sources")
            manager.undo()
            guard let undone = chat.handoffs[task.id], case .result(let restored) = undone.state else {
                return check(false, "The shortlist disappeared on Undo")
            }
            check(undone.id == ready.id && restored.result.selection == [1] && task.note == before && !undone.inProgress,
                  "Undo recovers the selected options without resubmission")
            restored.result.selection = []
        }
    }
    if let job = chat.handoffs[task.id] { chat.discard(job) }
    stage.workbench.inspect(nil)
    try checkTaskRevision(stage, trip: trip, task: task)
}

/// Exercise the real direct path with a memory-only responder. Revisions
/// must preserve the user's choices across interrupted requests and Undo.
@MainActor
private func checkTaskRevision(_ stage: Stage, trip: HandoffProposal, task: Block) throws {
    let chat = stage.env.chatGPT
    guard chat.storage is HandoffSample else { return check(false, "Expected offline account") }
    Task { try await chat.loadModels() }
    stage.wait("The sample model is available") { chat.selectedModel != nil }
    guard let model = chat.selectedModel else { return }
    let request = TaskHandoff(taskID: trip.taskID, listID: trip.listID, title: trip.title, note: nil,
                              instructions: trip.instructions, action: .research, agent: .chatGPT, model: model.id)
    check(chat.send(request, brief: trip), "Start a direct comparison")
    guard let running = chat.handoffs[task.id], chat.stopAndEdit(running),
          let returned = chat.planner.entries[task.id]?.brief else { return check(false, "Couldn't return to the plan") }
    check(returned.instructions == trip.instructions && returned.answers == trip.answers && chat.runningCount == 0 &&
          chat.handoffs[task.id] == nil, "Stopping for a correction keeps the answers without a fresh check or request")
    check(chat.send(request, brief: returned), "Resubmit only after approval")
    chat.receive(running, state: .failed(.interrupted))
    check(chat.handoffs[task.id]?.inProgress == true && !chat.stopAndEdit(running), "A stale update cannot replace the new assignment")
    stage.wait("A comparison arrived") { chat.handoffs[task.id]?.readyToReview == true }
    guard let first = chat.handoffs[task.id], case .result(let review) = first.state else { return }
    check(!chat.stopAndEdit(first) && chat.handoffs[task.id]?.readyToReview == true,
          "A completed draft always wins over a late stop-and-edit action")
    check(review.result.sources.count == 3, "Missing initial sources")
    chat.banner = nil
    chat.announce("Ready", id: first.id, taskID: task.id)
    check(chat.banner?.id == first.id, "The comparison has an update before its task opens")
    stage.workbench.inspect(task.id)
    stage.wait("Opening an inline result clears its own notification", 2) {
        stage.workbench.inspectedTaskID == task.id && chat.banner == nil
    }
    let other = UUID()
    chat.announce("Other result", id: other, taskID: UUID())
    stage.spin(0.2)
    check(chat.banner?.id == other, "An open task leaves another task’s notification alone")
    chat.withdraw(other)
    if shots != nil {
        stage.spin(0.7)
        stage.picture("task-options")
        stage.env.showAgentTask(task.id)
        stage.spin(0.8)
        check(stage.env.navigator.route == .list(trip.listID) && stage.window.attachedSheet != nil,
              "Reviewing an inspected result leaves the list in place")
        if let sheet = stage.window.attachedSheet { stage.picture("task-comparison", showing: sheet) }
    }
    review.result.selection = [0, 1]
    check(review.preview == "Quay House · Kauri Court" && HandoffTicket(first).status.contains("2 selected"),
          "The task previews the shortlist, including after closing review")
    check(review.revisionText.contains("Kauri Court") && !review.revisionText.contains("Little Harbour"),
          "Only shortlisted options are used for a change")
    if shots != nil, let sheet = stage.window.attachedSheet { stage.picture("task-shortlist", showing: sheet) }
    check(chat.refine(first, change: "Only free cancellation"), "Refine from a direct review")
    stage.wait("A revised comparison arrived") { chat.handoffs[task.id]?.readyToReview == true }
    guard let latest = chat.handoffs[task.id], case .result(let revised) = latest.state else { return }
    check(revised.result.sources.count == 1 && revised.result.note.contains("Quay House")
          && !revised.result.note.contains("Kauri Court") && !revised.result.note.contains("Little Harbour")
          && latest.changes == ["Only free cancellation"], "Refinement did not affect the result")
    check(chat.restoreDraft(latest), "Restore the prior version locally")
    guard let restored = chat.handoffs[task.id], case .result(let prior) = restored.state else { return }
    check(prior.result == review.result && prior.result.selection == [0, 1] && restored.changes.isEmpty,
          "Restoring after a change lost an option or the original review")
    if shots != nil { stage.workbench.inspect(nil); stage.spin(0.5) }
    chat.discard(restored)
}

/// The inspector stays on this task for updates and changes after review.
@MainActor
private func checkDotMessages(_ stage: Stage, task: Block, request: TaskHandoff) throws {
    let env = stage.env, workbench = env.workbench, chat = env.chatGPT
    let inbox = DotInbox(connection: chat)
    guard chat.send(request), let job = chat.handoffs[task.id] else { return check(false, "Couldn't send a test dot request") }
    _ = try inbox.call(.claim, arguments: ["handoff_id": job.id.uuidString])
    workbench.openHandoffTask(task)
    stage.wait("the task with my dot opens in its list") { workbench.inspectedTaskID == task.id }
    stage.spin(0.5)
    env.handOffSelection([task.id])
    check(env.handoffs.replyRequest?.field == .assignment(job.id), "the pending shortcut belongs to the dot")
    NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
    stage.spin()
    check(env.handoffs.replyRequest == nil && env.handoffs.writingReply == nil && !(stage.window.firstResponder is NSText),
          "opening a menu cancels the shortcut before the field takes focus")
    stage.beginReply("add")
    stage.wait("the dot receives only its own burst of typing", 3) {
        (stage.window.firstResponder as? NSText)?.string == "add"
    }
    stage.type(" a lunch break")
    stage.picture("dot-message")
    stage.press("return")
    stage.wait("Return sends one update and stays on the task") {
        chat.handoffs[task.id]?.conversation?.updates == ["add a lunch break"] && workbench.inspectedTaskID == task.id
    }
    guard let next = chat.handoffs[task.id], next.id != job.id else { return check(false, "No replacement assignment") }
    check(next.dot == .queued && !next.isWorking && HandoffTicket(next).status == "Update queued for my dot",
          "the dot must pick up the revision before it is marked working")
    let key = next.id.uuidString
    _ = try inbox.call(.claim, arguments: ["handoff_id": key])
    _ = try inbox.call(.submit, arguments: ["handoff_id": key, "tasks": ["Reserve a table"]])
    stage.spin(0.4)
    stage.press("h")
    stage.type("make it a picnic")
    stage.press("return")
    stage.wait("H can ask the dot for a change after review") {
        chat.handoffs[task.id]?.conversation?.updates.last == "make it a picnic"
    }
    guard let last = chat.handoffs[task.id] else { return check(false, "Missing last assignment") }
    check(inbox.restorePrevious(last) && chat.handoffs[task.id]?.readyToReview == true, "the previous result is recoverable")
    if let current = chat.handoffs[task.id] { chat.discard(current) }
    workbench.inspect(nil)
    stage.spin(0.4)

    // A question should come back to the task in its list, even if the
    // previous assignment had a message field in focus.
    guard chat.send(request), let queued = chat.handoffs[task.id] else { return check(false, "Couldn't send a new question") }
    let token = queued.id.uuidString
    _ = try inbox.call(.claim, arguments: ["handoff_id": token])
    let choice: [String: Any] = ["kind": "choice", "label": "How will the team meet?",
                                 "required": true, "options": ["In person", "Video call", "Hybrid"]]
    _ = try inbox.call(.ask, arguments: ["handoff_id": token, "questions": [choice]])
    guard case .questions(let brief) = chat.handoffs[task.id]?.state else { return check(false, "Missing meeting question") }
    let route = env.navigator.route
    env.showAgentTask(task.id)
    stage.wait("A question stays inside the current list", 3) {
        workbench.inspectedTaskID == task.id && workbench.handoffRequest == nil && env.navigator.route == route
    }
    stage.spin(0.4)
    check(stage.window.attachedSheet == nil && !brief.canSend, "The task asks for one answer without showing a second sheet")
    brief.answers[0].picks = ["Video call"]
    stage.picture("task-reply")
    check(brief.canSend && chat.handoffs[task.id]?.id == queued.id && !task.isCompleted,
          "Picking an answer never sends it or completes the task")
    chat.discard(queued)
    workbench.inspect(nil)
}

/// A working ring uses a layer animation, so the whole task list stays
/// idle between changes. The still states should have no animation at all.
@MainActor
private func checkRingMotion(_ stage: Stage) {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 24, height: 24), styleMask: .borderless, backing: .buffered, defer: false)
    window.alphaValue = 0
    defer { window.orderOut(nil) }

    func turns(_ layer: CALayer) -> Bool {
        if layer is CAShapeLayer, let spin = layer.animation(forKey: "turn") as? CABasicAnimation {
            return spin.keyPath == "transform.rotation.z"
        }
        return layer.sublayers?.contains(where: turns) == true
    }
    func animates(active: Bool = true, motion: Bool = true, working: Bool = true, yours: Bool = false) -> Bool {
        let ring = NXHandoffRing(working: working, yours: yours, size: 14)
            .environment(\.nextStyle, NextStyle(slides: motion))
            .environment(\.controlActiveState, active ? .active : .inactive)
        let host = NSHostingView(rootView: ring)
        host.wantsLayer = true
        window.contentView = host
        window.orderBack(nil)
        window.layoutIfNeeded()
        window.displayIfNeeded()
        stage.spin()
        return host.layer.map(turns) == true
    }
    check(animates(), "only the progress arc rotates for active work")
    check(!animates(active: false), "an inactive sidebar stays still")
    check(!animates(motion: false), "Reduce Motion stops the arc")
    check(!animates(working: false, yours: true), "a returned task has a closed, still ring")
    check(!animates(working: false), "a queued dot doesn't look like it has started")
}
