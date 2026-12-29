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
    chat.setEnabled(true)
    chat.signIn()
    chat.showWelcome = false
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
    check(env.agentTickets.filter { $0.taskID == hotel.id && $0.group == .needsYou }.count == 1, "a single row for a proposal with two questions")
    check(NXAgentsCorner.ids(env).contains(hotel.id), "the questions are reachable in the live sidebar")
    check(env.agentAttentionCount == desk.yours + 1, "both sidebar sizes count only one request for the hotel")
    check(HandoffTicket.Group.allCases == [.needsYou, .ready, .working, .suggestions],
          "answers and reviews precede running work and optional suggestions")
    planner.setAutomatic(false)

    let reply = try store.saveCapture(.init(title: "Plan the team welcome"), destinationID: home.id)
    let request = TaskHandoff(taskID: reply.id, listID: home.id, title: reply.text, note: nil,
                              instructions: "Prepare a checklist.", action: .checklist, agent: .dot, model: "")
    let settings = env.settings
    check(settings.defaultHarness == .automatic && !chat.codexDraftsEnabled, "a fresh library never opts into the Codex draft runner")
    check(!env.harnesses.contains(.draft(.dot)) && !env.harnesses.contains(.draft(.codex)), "unconnected or disabled harnesses stay out of the menu")
    settings.defaultHarness = .draft(.chatGPT)
    check(env.prefersDraft(reply) && NXCommandState(env: env, targets: [reply]).directHandoff == .start, "H and the Task menu use the selected draft harness")
    chat.dotAvailable = true
    settings.defaultHarness = .draft(.dot)
    check(env.prefersDraft(reply) && !env.opensProjectChooser(reply) && env.defaultDraftAgent == .dot && env.harnesses.contains(.draft(.dot)),
          "a new task offers the selected dot without sending or changing consent")
    check(!planner.automatic && chat.handoffs[reply.id] == nil, "choosing a default is never a send or title check")
    chat.dotAvailable = false
    check(env.defaultDraftAgent == .chatGPT && !env.harnesses.contains(.draft(.dot)) && settings.defaultHarness == .draft(.dot),
          "an offline destination isn't offered and reconnecting keeps its preference")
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
        check(ticket.preview.isEmpty && ticket.status == waiting.label,
              "the queue shows just the current dot status, leaving instructions inside details")
    }
    _ = try DotInbox(connection: chat).call(.claim, arguments: ["handoff_id": job.id.uuidString])
    guard let pickedUp = chat.handoffs[reply.id] else { return check(false, "missing claimed assignment") }
    check(pickedUp.isWorking && HandoffTicket(pickedUp).isWorking && desk.isAway(reply.id),
          "the task and queue rings turn together after a dot picks up")
    let draft = try HandoffDraft(text: #"{"tasks":["Meet the team","Walk through the project"]}"#, action: .checklist)
    chat.receive(pickedUp, state: .result(HandoffReview(draft)))
    check(desk.back(among: [reply]).map(\.id) == [reply.id] && !desk.isAway(reply.id), "a result returns for review")
    check(env.agentAttentionCount == desk.yours + 1 && chat.attentionCount == 2,
          "the returned draft counts once alongside the unanswered questions")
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
    review.excluded = [1]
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
    try checkDotTrip(chat, task: hotel)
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

/// Use the same brief, sample prices and four tools as the offline tour.
@MainActor
private func checkDotTrip(_ chat: ChatGPTConnection, task: Block) throws {
    guard let trip = chat.planner.entries[task.id]?.brief, let list = task.listID else {
        return check(false, "Missing Auckland brief")
    }
    trip.answers[0].choose(.pair)
    trip.answers[1].arrive(.now)
    trip.answers[1].setNights(4)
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
    }
    if let job = chat.handoffs[task.id] { chat.discard(job) }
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
    check(env.handoffs.replyRequest?.assignment == job.id, "the pending shortcut belongs to the dot")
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
