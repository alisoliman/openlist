//
//  HandoffCenter.swift
//  openlist
//
//  Handing tasks to coding agents: who has which, what they say, and what the
//  person does about it. In beta, off until it's turned on in Settings ›
//  Agents, and kept in a file on this Mac beside `AgentChanges.json`.
//

import AppKit
import Foundation
import Observation
import SwiftUI
import UserNotifications

@Observable
@MainActor
final class HandoffCenter {
    /// What it does outside Openlist, apart so checks can stand in for it.
    struct System {
        var open: (URL) -> Bool = { NSWorkspace.shared.open($0) }
        var appFor: (URL) -> URL? = { NSWorkspace.shared.urlForApplication(toOpen: $0) }
        var bringForward: (String) -> Bool = { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }?.activate() ?? false
        }
        var copy: (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        /// macOS's own panel, which also lets Openlist read what's chosen.
        var chooseFolder: (String) async -> URL? = { message in
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.message = message
            panel.prompt = "Choose"
            return await panel.begin() == .OK ? panel.url : nil
        }
        var notify: (HandoffNews) -> Void = { news in Task { await NotificationService.shared.post(news) } }
        var isInFront: () -> Bool = { NSApp.isActive }
        var now: () -> Date = { .now }
    }

    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored weak var workbench: Workbench?
    @ObservationIgnored var system: System
    @ObservationIgnored let shared: HandoffFolder
    @ObservationIgnored let t3: T3Client
    @ObservationIgnored private let fileURL: URL?
    /// Who has what has changed, for what's drawn outside the window.
    @ObservationIgnored var onChange: () -> Void = {}
    /// A task an agent changed through MCP, waiting for the person's review.
    @ObservationIgnored var isAwaitingReview: (UUID) -> Bool = { _ in false }

    /// With an agent or back from one, by task, in the order they were handed off.
    var live: [UUID: Handoff] = [:]
    private(set) var order: [UUID] = []
    /// Over: their results stay in the task's history.
    private(set) var past: [Handoff] = []
    /// How each list's last handoff went, and the last of all.
    private(set) var choices: [UUID: HandoffChoices] = [:]
    private(set) var lastChoices: HandoffChoices?
    private(set) var recentPlaces: [HandoffPlace] = []
    /// What an agent made of tasks nobody has handed off yet.
    var briefs: [UUID: HandoffBrief] = [:]
    /// How many it has looked at on a day, so it never uses up a plan.
    var looks: [Date: Int] = [:]
    /// The task it's reading now.
    var reading: UUID?

    /// The person's turn again, and still in the sidebar for the beat in which
    /// its ring closes, or until they're done with what they're in the middle of.
    private(set) var landing: Set<UUID> = []
    /// Handed off, and not started while the toast still offers Change and Undo.
    private(set) var waiting: Set<UUID> = []
    /// The sentence that says how, or the agent's questions, open over the page.
    var sheet: HandoffSheet?
    /// Where what the sheet hangs from is in the window.
    var sheetAnchor: CGRect = .zero
    /// Asks a task's details to put the keyboard in its reply.
    var replyRequest: UUID?
    /// The toast up now that offers Change, by its log batch.
    private(set) var changeable: (batch: Int, ids: [UUID])?

    private(set) var installed: Set<HandoffLink.Target> = []
    private(set) var hellos: [HandoffAgent: HandoffHello] = [:]
    /// Live updates arrive too: Codex runs a plugin's hooks only once they're trusted.
    private(set) var hookHellos: [HandoffAgent: HandoffHello] = [:]
    var t3State = T3State.off
    var t3Providers: [T3Provider] = []

    @ObservationIgnored var followers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var looking: Task<Void, Never>?
    @ObservationIgnored var looksAgainAt = Date.distantPast
    @ObservationIgnored private var starts: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var beat: Task<Void, Never>?
    @ObservationIgnored private var reconciling: Task<Void, Never>?
    @ObservationIgnored private var news: Task<Void, Never>?
    @ObservationIgnored private var untold: [UUID] = []
    @ObservationIgnored private var isListening = false
    @ObservationIgnored private var givens: [UUID: Handoff.Given] = [:]
    /// How often a working agent's chat is read, in seconds, and how long a
    /// look waits for the library to settle. Shorter in checks.
    @ObservationIgnored var followEvery = 3.0
    @ObservationIgnored var lookPause = 3.0
    /// How long Undo has, at least, before a background agent starts. As long
    /// as a toast stays, and longer while the pointer rests on it.
    @ObservationIgnored var grace = 5.3

    init(store: Store, settings: AppSettings, workbench: Workbench? = nil, shared: HandoffFolder = .shared(session: ReviewSession.identifier),
         fileURL: URL? = HandoffCenter.defaultURL, t3: T3Client? = nil, system: System = System()) {
        self.store = store
        self.settings = settings
        self.workbench = workbench
        self.shared = shared
        self.fileURL = fileURL
        self.t3 = t3 ?? T3Client(storage: T3KeychainStorage())
        self.system = system
        load()
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }

    nonisolated static var defaultURL: URL { StoreLocation.privateDirectory.appendingPathComponent("Handoffs.json") }

    // MARK: Reading

    @ObservationIgnored private(set) lazy var plugins = HandoffPlugins(shared: shared)

    /// Whether any of it shows. While it's off nothing about agents does.
    var isOn: Bool { settings.handsOffTasks }

    /// How it's going with the agent that has the task. Nothing once it's done.
    func item(of task: Block) -> Handoff? {
        guard isOn, !task.isCompleted, let handoff = live[task.id], handoff.occurrenceID == task.occurrenceID else { return nil }
        return handoff
    }

    func item(_ id: UUID) -> Handoff? { isOn ? live[id] : nil }

    /// An agent has it now, so it isn't on the person's page.
    func isAway(_ id: UUID) -> Bool { isOn && (live[id].map { !$0.isYours } == true || landing.contains(id)) }

    /// With agents now, in the order they were handed off.
    var away: [UUID] { isOn ? order.filter(isAway) : [] }

    /// Back with the person: what holds an agent up first, then in the order
    /// they came, so a new one never moves the rest.
    func back(among tasks: [Block]) -> [Block] {
        guard isOn, !live.isEmpty else { return [] }
        var mine: [(task: Block, holdsUp: Bool, at: Date)] = []
        for task in tasks {
            guard let handoff = item(of: task), handoff.isYours, !landing.contains(task.id) else { continue }
            mine.append((task, handoff.state != .back, handoff.stateAt))
        }
        return mine.sorted { $0.holdsUp != $1.holdsUp ? $0.holdsUp : $0.at < $1.at }.map(\.task)
    }

    /// Today's count is the person's own: what agents have isn't in it, and
    /// what's back is, whatever day it's planned for. `day` is Today's open tasks.
    func own(_ progress: (done: Int, total: Int), day: [UUID], all tasks: [Block]) -> (done: Int, total: Int) {
        guard isOn, !live.isEmpty else { return progress }
        let day = Set(day)
        let back = back(among: tasks).count { !day.contains($0.id) }
        return (progress.done, progress.total + back - day.count(where: isAway))
    }

    /// How many wait for the person, for the menu bar's ring.
    var yours: Int { isOn ? live.values.count { $0.isYours && store.block(id: $0.taskID)?.isCompleted == false } : 0 }

    /// "Claude Code is still on one task.", once the person's own day is done.
    var stillOn: String? {
        let away = away.compactMap { live[$0] }
        guard let first = away.first else { return nil }
        guard away.allSatisfy({ $0.agent == first.agent }) else { return "Agents are still on \(away.count) tasks." }
        return away.count == 1 ? "\(first.agent.name) is still on one task." : "\(first.agent.name) is still on \(away.count) tasks."
    }

    /// The agent H hands a task to: its list's, or the last one used, or the first on this Mac.
    func agent(for task: Block?) -> HandoffAgent {
        let known = task.flatMap { choices(for: $0.listID) }?.agent ?? lastChoices?.agent
        return known.flatMap { agents.contains($0) ? $0 : nil } ?? agents.first ?? .claude
    }

    /// The agents that can be handed something on this Mac.
    var agents: [HandoffAgent] {
        HandoffAgent.allCases.filter { agent in canStart(agent) || HandoffLink.targets(for: agent).contains(where: installed.contains) }
    }

    /// Why a task can't be handed off, said in the toast. Nil when it can.
    func refusal(_ task: Block) -> String? {
        guard task.isTask, !task.isCompleted, task.trashID == nil else { return "It’s already done" }
        guard !task.displayTitle.trimmingCharacters(in: .whitespaces).isEmpty, !task.text.isEmpty else { return "Give the task a title first" }
        guard ActiveTaskPolicy(hierarchy: store.listHierarchy()).includes(task) else { return "Its list is archived" }
        if let handoff = live[task.id] { return "\(handoff.agent.name) already has it" }
        // One agent for a task and everything under it.
        var parent = task.parentID.flatMap { store.block(id: $0) }
        while let above = parent {
            if let handoff = live[above.id] { return "\(handoff.agent.name) has the task it’s part of" }
            parent = above.parentID.flatMap { store.block(id: $0) }
        }
        if let taken = subtasks(of: task).first(where: { live[$0.block.id] != nil }) {
            return "\(live[taken.block.id]!.agent.name) has one of its subtasks"
        }
        return nil
    }

    /// Whether a row and its details offer it without being asked: everywhere
    /// until the first handoff, then only in lists that have handed something
    /// off, or where an agent said it could. Buying milk never offers it.
    func offers(_ task: Block) -> Bool {
        guard isOn, !agents.isEmpty, task.isTask, !task.isCompleted, live[task.id] == nil else { return false }
        return lastChoices == nil || choices(for: task.listID) != nil || brief(for: task) != nil
    }

    /// A list's choices, or its parent's until it has its own. Never the Inbox's.
    func choices(for listID: UUID?) -> HandoffChoices? {
        var id = listID
        var seen: Set<UUID> = []
        while let current = id, seen.insert(current).inserted, let list = store.list(id: current), !list.isSystemInbox {
            if let own = choices[list.id] { return own }
            id = list.parentListID
        }
        return nil
    }

    func subtasks(of task: Block) -> [(block: Block, depth: Int)] {
        guard let listID = task.listID else { return [] }
        return Self.subtasks(of: task, BlockTree.childIndex(of: store.blocks(inList: listID)))
    }

    static func subtasks(of task: Block, _ index: [UUID?: [Block]]) -> [(block: Block, depth: Int)] {
        func below(_ id: UUID, _ depth: Int) -> [(block: Block, depth: Int)] {
            (index[id] ?? []).flatMap { child in (child.isTask ? [(child, depth)] : []) + below(child.id, child.isTask ? depth + 1 : depth) }
        }
        return below(task.id, 0)
    }

    /// The task's words as an agent gets them. Kept until the library changes,
    /// because a row asks each time it's drawn.
    func given(_ task: Block) -> Handoff.Given {
        if let known = givens[task.id], known.title == task.text, known.note == task.note { return known }
        let given = Self.given(task, subtasks(of: task))
        givens[task.id] = given
        return given
    }

    static func given(_ task: Block, _ subtasks: [(block: Block, depth: Int)]) -> Handoff.Given {
        Handoff.Given(title: task.text, note: task.note, subtasks: subtasks.map { ($0.block.isCompleted ? "x " : "  ") + $0.block.text })
    }

    /// Where a task's words came from, when that may not be the person: a web
    /// page, a message, a meeting or an agent. An agent never gets those unread.
    func outsideSource(_ task: Block) -> String? {
        for block in [task] + subtasks(of: task).map(\.block) {
            if isAwaitingReview(block.id) { return "An AI client changed this task" }
            guard let source = block.source else { continue }
            switch source.kind {
            case .voice, .quickCapture: continue
            case .shareSheet: return "This came from the Share sheet"
            case .browser: return "This came from a web page"
            case .meeting: return "This came from a meeting’s notes"
            case .agent: return "\(source.appName ?? "An agent") wrote this"
            case .linear, .slack, .mail, nil: return "This came from \(source.kind?.title ?? "outside Openlist")"
            }
        }
        return nil
    }

    // MARK: Handing off

    /// H. On a task an agent has it writes to that agent, or opens the chat
    /// where Openlist can't write to it.
    func press(_ ids: [UUID]) {
        guard isOn else { return }
        if ids.count == 1, let handoff = live[ids[0]] {
            workbench?.inspect(ids[0])
            if handoff.background { replyRequest = ids[0] } else { openChat(ids[0]) }
            return
        }
        handOff(ids)
    }

    /// At once, the way the list did last time. The sheet opens only for what
    /// Openlist can't know.
    func handOff(_ ids: [UUID], to agent: HandoffAgent? = nil) {
        guard isOn, let tasks = handable(ids) else { return }
        guard !agents.isEmpty else { return say("Install Claude Code, Codex or T3 Code first", ids: []) }
        var choices = proposal(for: tasks)
        if let agent {
            // Another agent than last time goes its own best way.
            if choices.agent != agent { choices.background = nil }
            choices.agent = agent
        }
        let reason = reason(tasks, choices)
        if reason != nil || tasks.count == 1 && brief(for: tasks[0])?.open.isEmpty == false {
            return present(tasks, choices, reason: reason, wantsSentence: reason != nil)
        }
        begin(tasks, choices)
    }

    /// `@claude` in Quick capture or the menu bar, over another app: at once
    /// when there's nothing to ask, and otherwise Openlist comes forward to ask it.
    func handOffFromOutside(_ id: UUID, to agent: HandoffAgent) {
        guard isOn, let task = store.block(id: id) else { return }
        var choices = proposal(for: [task])
        if choices.agent != agent { choices.background = nil }
        choices.agent = agent
        if reason([task], choices) != nil, let workbench, let list = store.list(id: task.listID) {
            workbench.go(workbench.route(for: list))
            workbench.focusID = id
            NSApp.activate(ignoringOtherApps: true)
        }
        handOff([id], to: agent)
    }

    /// ⇧H, or the toast's Change: the sentence, to say how.
    func choose(_ ids: [UUID], above: Bool = false) {
        guard isOn, let tasks = handable(ids) else { return }
        guard !agents.isEmpty else { return say("Install Claude Code, Codex or T3 Code first", ids: []) }
        let choices = proposal(for: tasks)
        present(tasks, choices, reason: reason(tasks, choices), wantsSentence: true, above: above)
    }

    /// The tasks of `ids` that can go. When none can, the toast says why.
    private func handable(_ ids: [UUID]) -> [Block]? {
        let tasks = ids.compactMap { store.block(id: $0) }
        // A subtask picked with its parent goes along with it.
        let chosen = Set(tasks.map(\.id))
        let able = tasks.filter { refusal($0) == nil && !isUnder($0, chosen) }
        if able.isEmpty, let first = tasks.first, let why = refusal(first) { say(why, ids: []) }
        return able.isEmpty ? nil : able
    }

    private func isUnder(_ task: Block, _ ids: Set<UUID>) -> Bool {
        var parent = task.parentID
        while let id = parent {
            if ids.contains(id) { return true }
            parent = store.block(id: id)?.parentID
        }
        return false
    }

    private func say(_ text: String, ids: [UUID]) { workbench?.showTray(text, icon: "arrowshape.turn.up.right") }

    /// The list's last choices. For a list without any, the last ones made
    /// anywhere, apart from the folder.
    func proposal(for tasks: [Block]) -> HandoffChoices {
        let lists = Set(tasks.map(\.listID))
        if lists.count == 1, let known = choices(for: tasks[0].listID) { return known }
        var fresh = lastChoices ?? HandoffChoices(agent: agent(for: tasks.first))
        if !agents.contains(fresh.agent) { (fresh.agent, fresh.background) = (agents.first ?? .claude, nil) }
        (fresh.place, fresh.hasNoFolder, fresh.background) = (nil, false, fresh.background == false ? false : nil)
        return fresh
    }

    /// What the sheet has to ask, if anything.
    private func reason(_ tasks: [Block], _ choices: HandoffChoices) -> HandoffSheet.Reason? {
        for task in tasks { if let source = outsideSource(task) { return .outsideWords(source) } }
        if !choices.knowsFolder { return .noFolder }
        if let place = choices.place, place.facts() == nil { return .folderGone(place.name) }
        if !canGo(choices) { return .cannotRun }
        if tasks.count > 1, !runsInBackground(choices) { return .severalWindows }
        return nil
    }

    /// In the background whenever Openlist can start the agent itself, unless the person said otherwise.
    func runsInBackground(_ choices: HandoffChoices) -> Bool { choices.background != false && canStart(choices.agent) }

    private func canGo(_ choices: HandoffChoices) -> Bool {
        runsInBackground(choices) || choices.background != true && HandoffLink.targets(for: choices.agent).contains(where: installed.contains)
    }

    // MARK: The sheet

    private func present(_ tasks: [Block], _ choices: HandoffChoices, reason: HandoffSheet.Reason?, wantsSentence: Bool, above: Bool = false) {
        workbench?.closeDatePanel()
        var sheet = HandoffSheet(ids: tasks.map(\.id), choices: choices, reason: reason, wantsSentence: wantsSentence, isAbove: above)
        if case .outsideWords = reason { sheet.words = tasks.map { prompt(for: $0, choices: choices, background: runsInBackground(choices)).whole }.joined(separator: "\n\n\n") }
        if tasks.count == 1, let first = brief(for: tasks[0])?.open.first { sheet.answer = HandoffAnswer(first) }
        // Its row says where it is, if the page has it.
        sheetAnchor = .zero
        withAnimation(NXMotion.snappy) { self.sheet = sheet }
    }

    func closeSheet() { withAnimation(NXMotion.snappy) { sheet = nil } }

    /// Return: the answer under the keyboard, then the next question, then the
    /// sentence if it has something to ask, and it goes.
    func confirmSheet(byButton: Bool = false) {
        guard var sheet else { return }
        if let answer = sheet.answer, let id = sheet.ids.first {
            guard let said = answer.said, var brief = briefs[id] else { return }
            if let index = brief.questions.firstIndex(where: { $0.id == answer.question.id }) { brief.questions[index].answer = said }
            briefs[id] = brief
            save()
            sheet.answer = brief.open.first.map(HandoffAnswer.init)
            if sheet.answer != nil || sheet.wantsSentence { return withAnimation(NXMotion.snappy) { self.sheet = sheet } }
        } else {
            guard sheet.choices.knowsFolder else { return chooseFolder() }
            // Words that may be someone else's take a deliberate click.
            if sheet.needsClick, !byButton { return }
            guard canGo(sheet.choices), sheet.ids.count == 1 || runsInBackground(sheet.choices) else { return }
        }
        let tasks = sheet.ids.compactMap { store.block(id: $0) }.filter { refusal($0) == nil }
        withAnimation(NXMotion.snappy) { self.sheet = nil }
        guard !tasks.isEmpty else { return }
        begin(tasks, sheet.choices)
    }

    /// Back to the question before, with what was said to it.
    func previousQuestion() {
        guard var sheet, let id = sheet.ids.first, var brief = briefs[id] else { return }
        let current = sheet.answer?.question.id ?? brief.questions.count
        guard current > 0, brief.questions.indices.contains(current - 1) else { return }
        brief.questions[current - 1].answer = nil
        briefs[id] = brief
        sheet.answer = HandoffAnswer(brief.questions[current - 1])
        withAnimation(NXMotion.snappy) { self.sheet = sheet }
    }

    /// Every question left gets the agent's own pick.
    func takePicks() {
        while let answer = sheet?.answer {
            guard answer.said != nil else { return }
            confirmSheet()
            if sheet?.answer?.question.id == answer.question.id { return }
        }
    }

    func chooseFolder() {
        guard sheet != nil else { return }
        Task {
            guard let url = await system.chooseFolder("Choose the folder \(sheet?.choices.agent.name ?? "the agent") works in."), sheet != nil else { return }
            withAnimation(NXMotion.snappy) {
                sheet?.choices.place = HandoffPlace(url)
                sheet?.choices.hasNoFolder = false
                if case .outsideWords = sheet?.reason {} else { sheet?.reason = nil }
            }
        }
    }

    // MARK: Going

    private func begin(_ tasks: [Block], _ choices: HandoffChoices) {
        let now = system.now()
        let background = runsInBackground(choices)
        let made = tasks.map { task in
            var handoff = Handoff(taskID: task.id, occurrenceID: task.occurrenceID, agent: choices.agent, background: background, at: now, choices: choices)
            handoff.canReport = background || isConnected(choices.agent)
            handoff.given = given(task)
            return handoff
        }
        remember(choices, for: tasks)
        // The calendar's clock is the person's own: an agent's time never counts as theirs.
        if let running = workbench?.calendar.activeSession?.taskID, tasks.contains(where: { $0.id == running }) { workbench?.toggleWorkPause() }

        let ids = tasks.map(\.id)
        let label = (tasks.count == 1 ? "Handed to \(choices.agent.name)" : "Handed \(tasks.count) tasks to \(choices.agent.name)")
            + (choices.place.map { ", in \($0.name)" } ?? "")
        moveOn(from: ids)
        // It leaves to the left, to the sidebar, as a task filed in a list does.
        let leaves = workbench.map { workbench in ids.contains(where: workbench.visibleIDs.contains) } ?? false
        if leaves, let workbench { withAnimation(workbench.style.ease(300)) { workbench.flying.formUnion(ids) } }
        put(made, after: leaves ? 0.2 : 0)
        guard let workbench else { return start(made.map(\.taskID)) }
        workbench.clearSelection()
        workbench.registerUndo(label, undo: { [weak self] _ in self?.takeBack(ids, quietly: true) },
                               redo: { [weak self] _ in self?.redo(ids, choices) })
        workbench.snap(label, icon: "arrowshape.turn.up.right", tone: .accent, ids: ids)
        guard let batch = workbench.latestBatch else { return start(ids) }
        changeable = (batch, ids)
        if background {
            waiting.formUnion(ids)
            startWhenSettled(ids, batch: batch)
        } else {
            start(ids)
        }
        save()
    }

    private func redo(_ ids: [UUID], _ choices: HandoffChoices) {
        guard let tasks = handable(ids) else { return }
        begin(tasks, choices)
    }

    /// The focus goes to the next row, so H, H, H hands off three.
    private func moveOn(from ids: [UUID]) {
        guard let workbench, let focus = workbench.focusID, ids.contains(focus) else { return }
        let next = Workbench.neighbour(of: focus, leaving: Set(ids), in: workbench.visibleIDs)
        if workbench.navigator.openTaskID.map(ids.contains) == true { workbench.navigator.closeTask() }
        workbench.focusID = next
    }

    private func put(_ made: [Handoff], after delay: Double) {
        let ids = made.map(\.taskID)
        func add() {
            withAnimation(NXMotion.snappy) {
                for handoff in made {
                    if let before = live[handoff.taskID] { past.append(before) }
                    live[handoff.taskID] = handoff
                    order.removeAll { $0 == handoff.taskID }
                    order.append(handoff.taskID)
                    landing.remove(handoff.taskID)
                }
            }
        }
        // The record is there at once; only its look waits for the row to leave.
        if delay == 0 { add() } else {
            for handoff in made { live[handoff.taskID] = handoff }
            Task {
                try? await Task.sleep(for: .seconds(delay))
                withAnimation(NXMotion.snappy) { order = order.filter { !ids.contains($0) } + ids.filter { live[$0] != nil } }
            }
        }
        // Gone before it's let back, so nothing of it shows as it leaves.
        Task { [weak workbench] in
            try? await Task.sleep(for: .seconds(delay + 0.5))
            workbench?.flying.subtract(ids)
        }
    }

    private func remember(_ choices: HandoffChoices, for tasks: [Block]) {
        lastChoices = choices
        for list in Set(tasks.compactMap(\.listID)).compactMap({ store.list(id: $0) }) where !list.isSystemInbox { self.choices[list.id] = choices }
        if let place = choices.place {
            recentPlaces.removeAll { $0.path == place.path }
            recentPlaces.insert(place, at: 0)
            recentPlaces = Array(recentPlaces.prefix(8))
        }
        save()
    }

    /// The toast's Change: the task comes back, with the sentence open on it.
    func change() {
        guard let ids = changeable?.ids else { return }
        workbench?.dismissTray()
        takeBack(ids, quietly: true)
        changeable = nil
        // Once the row is back for the sentence to hang from.
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            choose(ids)
        }
    }

    var offersChange: Bool { changeable != nil && workbench?.tray?.batch == changeable?.batch }

    /// Nothing starts until the toast, and with it Change and Undo, has gone.
    /// Another handoff's toast in its place takes no time from this one: H, H,
    /// H gives each its own.
    private func startWhenSettled(_ ids: [UUID], batch: Int) {
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.grace ?? 0))
            while !Task.isCancelled && self?.workbench?.tray?.batch == batch { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled, let self else { return }
            start(ids.filter { self.waiting.contains($0) })
        }
        for id in ids { starts[id] = task }
    }

    var hasUnstarted: Bool { !waiting.isEmpty }

    /// Openlist is quitting: what was handed off starts now.
    func startBeforeQuitting() async {
        let ids = Array(waiting)
        waiting = []
        for id in ids { starts.removeValue(forKey: id)?.cancel() }
        for id in ids where live[id] != nil { await launch(id) }
        saveNow()
    }

    private func start(_ ids: [UUID]) {
        waiting.subtract(ids)
        for id in ids { starts[id] = nil }
        for id in ids {
            guard let handoff = live[id] else { continue }
            if handoff.background {
                Task { await launch(id) }
            } else {
                openWindow(id)
            }
        }
    }

    /// The agent's own window, with the prompt ready for the person to send.
    private func openWindow(_ id: UUID) {
        guard var handoff = live[id], let task = store.block(id: id) else { return }
        guard let target = HandoffLink.targets(for: handoff.agent).first(where: installed.contains) else { return fail(id, "Can’t find \(handoff.agent.name)") }
        let facts = handoff.choices.place?.facts()
        let prompt = prompt(for: task, choices: handoff.choices, background: false, code: handoff.canReport && handoff.agent != .t3 ? handoff.code : nil)
        let (text, isShortened) = prompt.made
        handoff.prompt = text
        live[id] = handoff
        if handoff.canReport { publish(id) }
        if isShortened, !handoff.canReport { system.copy(prompt.whole) }
        if handoff.agent == .t3, t3.isConnected() {
            Task { await openThread(id, prompt: text, facts: facts) }
            return
        }
        guard let url = HandoffLink.url(target, prompt: text, folder: facts?.path, repository: facts?.repository), system.open(url) else {
            return fail(id, "\(handoff.agent.name) didn’t open")
        }
        if isShortened, !handoff.canReport { say("The note is long. The whole prompt is copied, so paste it instead", ids: []) }
        save()
    }

    /// What this task's agent is told, by the way it goes.
    func prompt(for task: Block, choices: HandoffChoices, background: Bool, code: HandoffCode? = nil) -> (whole: String, made: (text: String, isShortened: Bool)) {
        var prompt = HandoffPrompt(title: task.text, note: task.note)
        prompt.subtasks = subtasks(of: task).map { HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth) }
        prompt.parent = task.parentID.flatMap { store.block(id: $0) }.flatMap { $0.isTask ? $0.text : nil }
        prompt.link = task.source?.url
        // Only files the agent can really get are named.
        if background || code != nil { prompt.files = store.attachments(for: task.id).prefix(8).map(\.displayName) }
        prompt.settled = settled(task)
        let reporting: HandoffPrompt.Reporting = background
            ? .background(leaves: choices.place?.facts()?.isRepository != true ? .files : choices.opensPullRequest ? .pullRequest : .branch)
            : code.map { .tools($0) } ?? .lastMessage
        let limit = background ? nil : HandoffLink.targets(for: choices.agent).first(where: installed.contains)?.limit
        return (prompt.text(reporting).text, prompt.text(reporting, limit: limit))
    }

    /// Puts the one task where its agent can read it, and keeps it up to date.
    func publish(_ id: UUID) {
        guard let handoff = live[id], handoff.canReport, !handoff.background, handoff.agent != .t3, let task = store.block(id: id) else { return }
        var prompt = HandoffPrompt(title: task.text, note: task.note)
        prompt.subtasks = subtasks(of: task).map { HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth) }
        prompt.link = task.source?.url
        prompt.settled = settled(task)
        var shown = HandoffTask(text: prompt.task)
        for file in store.attachments(for: id).prefix(20) {
            let source = MediaStore.shared.url(for: file.filename)
            guard let data = HandoffFolder.read(source, limit: HandoffFolder.taskLimit) else { continue }
            let kept = shared.files(handoff.code).appendingPathComponent(file.id.uuidString)
            if !FileManager.default.fileExists(atPath: kept.path) { try? shared.write(data, to: kept) }
            shown.files.append(HandoffTask.File(id: file.id.uuidString, name: file.displayName, type: file.contentType))
        }
        guard shown != shared.task(handoff.code), let data = try? JSONEncoder().encode(shown) else { return }
        do { try shared.write(data, to: shared.taskFile(handoff.code)) } catch { fail(id, "Openlist can’t reach its shared folder") }
    }

    /// Takes away what an agent could read. Finished by the person first, a
    /// task still takes one report, for a week at most.
    private func unpublish(_ handoff: Handoff, stillReports: Bool) {
        try? FileManager.default.removeItem(at: shared.files(handoff.code))
        if stillReports, shared.task(handoff.code) != nil, let data = try? JSONEncoder().encode(HandoffTask(text: "", isDone: true)) {
            try? shared.write(data, to: shared.taskFile(handoff.code))
        } else {
            try? FileManager.default.removeItem(at: shared.taskFile(handoff.code))
        }
        if let chat = handoff.chat, let file = shared.chatFile(handoff.agent.rawValue, chat), !stillReports { try? FileManager.default.removeItem(at: file) }
    }

    /// What was left for handoffs that are over: a week after the task was
    /// done nothing reports on it any more.
    private func tidy() {
        let files = FileManager.default
        let kept = Set(live.values.map(\.code.text)), old = system.now().addingTimeInterval(-7 * 86_400)
        func age(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        for file in (try? files.contentsOfDirectory(at: shared.tasks, includingPropertiesForKeys: nil)) ?? [] {
            guard !kept.contains(file.deletingPathExtension().lastPathComponent), age(file) < old else { continue }
            try? files.removeItem(at: file)
        }
        for file in (try? files.contentsOfDirectory(at: shared.chats, includingPropertiesForKeys: nil)) ?? [] where age(file) < old {
            if let code = HandoffFolder.read(file, limit: 64), !kept.contains(String(decoding: code, as: UTF8.self)) { try? files.removeItem(at: file) }
        }
    }

    /// Shown on the task, which is the person's again.
    func fail(_ id: UUID, _ need: String, detail: String? = nil) {
        guard let handoff = live[id] else { return }
        var signal = HandoffSignal(at: system.now(), agent: handoff.agent.rawValue, code: handoff.code, chat: handoff.chat, kind: .failed, text: need)
        signal.detail = detail
        hear(signal)
    }

    // MARK: What the person does

    /// Stop, for an agent Openlist started, or Take Back for one the person
    /// did. The task is theirs again, and its work so far stays where it is.
    func takeBack(_ id: UUID) {
        guard let handoff = live[id] else { return }
        let wasWorking = handoff.background && !handoff.isYours
        takeBack([id], quietly: true)
        let label = wasWorking ? "Stopped \(handoff.agent.name)" : "Taken back from \(handoff.agent.name)"
        workbench?.showTray(wasWorking && handoff.thread != nil ? label + ". Its work so far is in T3 Code" : label, icon: "arrow.uturn.backward")
    }

    func takeBack(_ ids: [UUID], quietly: Bool) {
        for id in ids {
            starts.removeValue(forKey: id)?.cancel()
            guard var handoff = live[id] else { continue }
            // Undone before anything started: there was no handoff.
            let neverStarted = waiting.remove(id) != nil
            if !neverStarted, handoff.background, !handoff.isYours { interrupt(handoff) }
            followers.removeValue(forKey: id)?.cancel()
            handoff.end(.takenBack, at: system.now())
            unpublish(handoff, stillReports: false)
            remove(id)
            if !neverStarted { past.append(handoff) }
        }
        save()
    }

    private func remove(_ id: UUID) {
        withAnimation(NXMotion.snappy) {
            live[id] = nil
            order.removeAll { $0 == id }
            landing.remove(id)
        }
    }

    /// ⌘↵ and Complete Task. Completing one that was back opens the next.
    func complete(_ id: UUID) {
        let wasBack = live[id]?.isYours == true
        workbench?.toggleCompletion([id])
        guard wasBack else { return }
        Task { [weak self] in
            // Once it's struck through, and only if the person hasn't gone elsewhere.
            try? await Task.sleep(for: .seconds(1.1))
            guard let self, let workbench, workbench.navigator.openTaskID == id,
                  workbench.closing[id] != nil || store.block(id: id)?.isCompleted == true else { return }
            let next = back(among: order.compactMap { store.block(id: $0) }).first { $0.id != id && workbench.closing[$0.id] == nil }
            if let next { workbench.inspect(next.id) }
        }
    }

    /// The person's words to the agent: an answer, a change, or how to go on.
    func reply(_ id: UUID, _ text: String) {
        let words = HandoffText.clean(text)
        guard !words.isEmpty, let handoff = live[id], handoff.background else { return }
        send(words, for: id, line: handoff.asksQuestion ? "Reading your answer" : "Reading your message")
    }

    /// 1 to 3 on a question: one of the answers it offers.
    func answer(_ id: UUID, _ number: Int) -> Bool {
        guard isOn, let handoff = live[id], handoff.asksQuestion, handoff.background, handoff.answers.indices.contains(number - 1) else { return false }
        send(handoff.answers[number - 1], for: id, line: "Reading your answer")
        return true
    }

    func tryAgain(_ id: UUID) {
        guard let handoff = live[id] else { return }
        // It never got going, so it starts over.
        if handoff.background, handoff.thread == nil {
            live[id]?.carryOn("Starting", at: system.now())
            Task { await launch(id) }
        } else {
            send("Go on from where you stopped.", for: id, line: "Picking up where it stopped")
        }
    }

    /// The task has changed since the agent got it, so it's told what it says now.
    func tellChange(_ id: UUID) {
        guard let task = store.block(id: id), let handoff = live[id], handoff.background else { return }
        live[id]?.given = given(task)
        send("The task has changed. It now says:\n\n" + HandoffPrompt(title: task.text, note: task.note, subtasks: subtasks(of: task).map {
            HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth)
        }).task, for: id, line: handoff.isWorking ? "Reading your changes" : "Reading your changes")
    }

    func hasChanged(_ task: Block) -> Bool { live[task.id]?.given.map { $0 != given(task) } ?? false }

    /// Another agent takes over, in the background or its own window.
    func pass(_ id: UUID, to agent: HandoffAgent) {
        guard live[id] != nil, let task = store.block(id: id) else { return }
        takeBack([id], quietly: true)
        var choices = proposal(for: [task])
        (choices.agent, choices.background) = (agent, nil)
        guard reason([task], choices) == nil else { return present([task], choices, reason: reason([task], choices), wantsSentence: true) }
        begin([task], choices)
    }

    /// The agent another one could take over from, on this Mac.
    func other(than agent: HandoffAgent) -> HandoffAgent? { agents.first { $0 != agent && $0 != .t3 } }

    func wait(_ id: UUID) {
        guard live[id]?.hasRoomAt != nil else { return }
        withAnimation(NXMotion.snappy) { live[id]?.wait(at: system.now()) }
        tick()
        save()
    }

    /// Adds a task it suggests to the same list, once.
    func add(_ suggestion: UUID, of id: UUID) {
        guard let index = live[id]?.followUps.firstIndex(where: { $0.id == suggestion }), let item = live[id]?.followUps[index], item.taskID == nil,
              let list = store.block(id: id)?.listID else { return }
        let task = store.appendBlock(kind: .task, text: item.title, to: DocumentContext(listID: list))
        task.source = .agent(live[id]?.agent.name)
        store.save()
        withAnimation(NXMotion.bouncy) { live[id]?.followUps[index].taskID = task.id }
        workbench?.registerCreationUndo("Added “\(item.title)”", taskIDs: [task.id], opened: [])
        save()
    }

    func canOpenChat(_ handoff: Handoff) -> Bool { HandoffLink.chat(handoff) != nil || handoff.agent == .claude && handoff.chat != nil }

    func openChat(_ id: UUID) {
        guard let handoff = live[id] ?? past.last(where: { $0.taskID == id }) else { return }
        if let url = HandoffLink.chat(handoff) { _ = system.open(url); return }
        guard handoff.agent == .claude, let chat = handoff.chat else { return }
        // While the chat is open its terminal comes forward: opening it twice loses messages.
        let isOpen = handoff.need != "The chat was closed"
        if isOpen, let app = handoff.chatApp, system.bringForward(app) { return }
        guard installed.contains(.claudeTerminal), UUID(uuidString: chat) != nil else { return }
        if let url = HandoffLink.url(.claudeTerminal, prompt: "/resume \(chat)", folder: handoff.choices.place?.facts()?.path) { _ = system.open(url) }
    }

    // MARK: What agents say

    /// Reads what the agents' hooks and tools left, in the order it happened.
    func drain() {
        guard let names = try? FileManager.default.contentsOfDirectory(at: shared.inbox, includingPropertiesForKeys: nil), !names.isEmpty else { return }
        for file in names.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).prefix(2_000) where file.pathExtension == "json" {
            if let data = HandoffFolder.read(file, limit: HandoffFolder.signalLimit), let signal = try? JSONDecoder().decode(HandoffSignal.self, from: data) {
                hear(signal)
            }
            // Read or not, it's never read twice.
            try? FileManager.default.removeItem(at: file)
        }
        saveNow()
    }

    func hear(_ signal: HandoffSignal) {
        if let id = live.first(where: { $0.value.code == signal.code })?.key {
            var handoff = live[id]!
            let before = handoff
            handoff.apply(signal)
            guard handoff != before else { return }
            settle(id, from: before, to: handoff, byReport: signal.kind == .report && signal.outcome == .finished)
        } else if let index = past.lastIndex(where: { $0.code == signal.code && $0.ending == .completed }) {
            past[index].apply(signal)
            // Its one report is in.
            if signal.kind == .report { unpublish(past[index], stillReports: false) }
        }
        save()
    }

    private func settle(_ id: UUID, from before: Handoff, to after: Handoff, byReport: Bool) {
        let comesBack = after.isYours && !before.isYours
        if comesBack { landing.insert(id) }
        withAnimation(comesBack ? NXMotion.smooth : NXMotion.snappy) { live[id] = after }
        guard comesBack else { return }
        if byReport, after.agentCompletes, completes(id, after) { return }
        land(id)
        tell(id)
    }

    /// The person let the agent complete it: only when it says it finished, and
    /// it's still the same open task with nothing added under it.
    private func completes(_ id: UUID, _ handoff: Handoff) -> Bool {
        guard let task = store.block(id: id), task.trashID == nil, !task.isCompleted, task.occurrenceID == handoff.occurrenceID,
              let given = handoff.given, self.given(task).subtasks.count <= given.subtasks.count else { return false }
        landing.remove(id)
        workbench?.complete([id], clearsSelection: false)
        if !system.isInFront(), handoff.background, settings.notifiesHandoffs {
            system.notify(HandoffNews(taskIDs: [id], title: "\(handoff.agent.name) finished “\(task.displayTitle)”", body: handoff.summary ?? ""))
        }
        return true
    }

    /// Its ring closes where it was; then it comes back to the page, once
    /// nobody's in the middle of something there: writing, picking a date,
    /// dragging or selecting. Until then it waits in the sidebar, marked.
    private func land(_ id: UUID) {
        Task { [weak self] in
            repeat { try? await Task.sleep(for: .seconds(1.25)) } while self?.isBusy == true
            guard let self, landing.contains(id) else { return }
            withAnimation(NXMotion.smooth) { _ = self.landing.remove(id) }
        }
    }

    private var isBusy: Bool {
        guard let workbench else { return false }
        return workbench.shownNewTask != nil || workbench.datePanel != nil || !workbench.selection.isEmpty || sheet != nil
            || NSEvent.pressedMouseButtons != 0
    }

    /// News for someone who isn't looking at Openlist, about work it started.
    /// What holds an agent up comes at once. Results a few minutes apart share one.
    private func tell(_ id: UUID) {
        guard let handoff = live[id], handoff.background, settings.notifiesHandoffs, !system.isInFront(), let task = store.block(id: id) else { return }
        if handoff.state != .back {
            let said = handoff.asksQuestion ? handoff.summary ?? "" : handoff.command ?? handoff.detail ?? handoff.summary ?? ""
            let need = handoff.need ?? "needs you"
            system.notify(HandoffNews(taskIDs: [id], title: handoff.asksQuestion ? "\(handoff.agent.name) has a question" : "\(handoff.agent.name): \(need)",
                                      body: "\(task.displayTitle)\n\(said)"))
            return
        }
        untold.append(id)
        news?.cancel()
        news = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.untold.count == 1 ? 3 : 90))
            guard !Task.isCancelled, let self else { return }
            let ready = untold.filter { self.live[$0]?.state == .back }
            untold = []
            guard !system.isInFront(), let first = ready.first, let handoff = live[first] else { return }
            system.notify(ready.count == 1
                ? HandoffNews(taskIDs: ready, title: "\(handoff.agent.name) is ready for you to check", body: store.block(id: first)?.displayTitle ?? "")
                : HandoffNews(taskIDs: ready, title: "\(ready.count) tasks are ready to check",
                              body: ready.compactMap { self.store.block(id: $0)?.displayTitle }.joined(separator: "\n")))
        }
    }

    // MARK: Keeping up with the library

    /// The library changed: a task may be done, gone or different, here or on
    /// another device whose Openlist knows nothing about handoffs.
    func libraryChanged() {
        givens = [:]
        guard isOn, !live.isEmpty || !past.isEmpty || settings.suggestsHandoffs else { return }
        reconciling?.cancel()
        reconciling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.reconcile()
        }
    }

    func reconcile() {
        let now = system.now()
        for (id, handoff) in live {
            guard let task = store.block(id: id) else {
                if store.blockIncludingTrash(id: id) != nil {
                    // In Trash with its task. A background agent stops, and the task comes back as stopped if it's restored.
                    guard handoff.background, handoff.state != .stopped, handoff.state != .back else { continue }
                    if waiting.remove(id) != nil { starts.removeValue(forKey: id)?.cancel() } else { interrupt(handoff) }
                    var stopped = handoff
                    stopped.apply(HandoffSignal(at: now, agent: handoff.agent.rawValue, code: handoff.code, chat: handoff.chat, kind: .interrupted))
                    live[id] = stopped
                } else {
                    if handoff.background, !handoff.isYours { interrupt(handoff) }
                    followers.removeValue(forKey: id)?.cancel()
                    unpublish(handoff, stillReports: false)
                    remove(id)
                }
                continue
            }
            // Done, or on its next time round.
            if task.isCompleted || task.occurrenceID != handoff.occurrenceID {
                followers.removeValue(forKey: id)?.cancel()
                if waiting.remove(id) != nil { starts.removeValue(forKey: id)?.cancel() }
                var ended = handoff
                ended.end(.completed, at: now)
                unpublish(handoff, stillReports: handoff.canReport && !handoff.background && handoff.summary == nil)
                remove(id)
                past.append(ended)
                continue
            }
            publish(id)
        }
        // A completion just undone puts the handoff back where it was. Only the
        // last hour's, which are the newest, so this stays quick.
        for (index, handoff) in past.enumerated().reversed() {
            guard let ended = handoff.endedAt, now.timeIntervalSince(ended) < 60 * 60 else { break }
            guard handoff.ending == .completed, live[handoff.taskID] == nil, let task = store.block(id: handoff.taskID), !task.isCompleted,
                  task.occurrenceID == handoff.occurrenceID else { continue }
            var again = past.remove(at: index)
            again.reopen()
            again.given = given(task)
            put([again], after: 0)
            publish(again.taskID)
            if again.background { follow(again.taskID) }
        }
        save()
        lookSoon()
    }

    /// Forgets what belongs to tasks that are gone for good.
    private func forgetErased() {
        past.removeAll { store.blockIncludingTrash(id: $0.taskID) == nil }
        briefs = briefs.filter { store.block(id: $0.key).map { !$0.isCompleted } == true }
    }

    // MARK: Agents on this Mac

    /// Which agents are here, and which have said hello through Openlist's plugin.
    func lookForAgents() {
        installed = Set(HandoffLink.Target.allCases.filter { system.appFor($0.probe) != nil })
        for agent in [HandoffAgent.claude, .codex] {
            hellos[agent] = shared.hello(agent.rawValue, hooks: false)
            hookHellos[agent] = shared.hello(agent.rawValue, hooks: true)
        }
        if t3.credential == nil { t3State = .off } else if t3State == .off { t3State = .on }
    }

    /// Its plugin has reported from this Mac, so it can say how a task is going.
    func isConnected(_ agent: HandoffAgent) -> Bool {
        switch agent {
        case .claude, .codex: hellos[agent] != nil || hookHellos[agent] != nil
        case .t3: t3.isConnected(at: system.now())
        }
    }

    func forgetPlugin(_ agent: HandoffAgent) {
        for hooks in [true, false] { try? FileManager.default.removeItem(at: shared.helloFile(agent.rawValue, hooks: hooks)) }
        lookForAgents()
    }

    func forgetFolder(of listID: UUID) {
        choices[listID] = nil
        save()
    }

    // MARK: Running

    /// Once the library is ready, and again when it's turned on in Settings.
    func activate() {
        guard isOn else { return }
        lookForAgents()
        // Already connected, the plugins follow this copy of the app.
        if !hellos.isEmpty || !hookHellos.isEmpty { try? plugins.write() }
        tidy()
        listen()
        drain()
        forgetErased()
        reconcile()
        for (id, handoff) in live where handoff.background {
            if handoff.thread == nil, handoff.state == .working { Task { await launch(id) } } else { follow(id) }
        }
        tick()
        Task { await refreshT3() }
    }

    /// Openlist came to the front.
    func didBecomeActive() {
        guard isOn else { return }
        lookForAgents()
        drain()
        lookSoon()
    }

    /// Turned off: nothing shows and nothing new starts. Agents that are
    /// working carry on, and what they do is there when it's turned on again.
    func deactivate() {
        // Handed off a moment ago and not started: it stays the person's.
        takeBack(Array(waiting), quietly: true)
        for task in followers.values { task.cancel() }
        followers = [:]
        stopLooking()
        sheet = nil
        beat?.cancel()
    }

    private func listen() {
        guard !isListening else { return }
        isListening = true
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(), { _, observer, _, _, _ in
            guard let observer else { return }
            let center = Unmanaged<HandoffCenter>.fromOpaque(observer).takeUnretainedValue()
            Task { @MainActor in
                guard center.isOn else { return }
                center.lookForAgents()
                center.drain()
            }
        }, HandoffFolder.notification as CFString, nil, .deliverImmediately)
    }

    /// Now and then while agents have something: a line that says it's been
    /// quiet for an hour, and a plan that has room again.
    private func tick() {
        beat?.cancel()
        beat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled, !live.isEmpty else { return }
                drain()
                for (id, handoff) in live where handoff.waits && handoff.hasRoomAt.map({ $0 <= self.system.now() }) == true { tryAgain(id) }
            }
        }
    }

    // MARK: Saving

    private struct Saved: Codable {
        var live: [Handoff]
        var past: [Handoff]
        var choices: [UUID: HandoffChoices]
        var last: HandoffChoices?
        var places: [HandoffPlace]
        var briefs: [HandoffBrief]?
        var looks: [Date: Int]?
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        live = Dictionary(saved.live.map { ($0.taskID, $0) }, uniquingKeysWith: { _, last in last })
        order = saved.live.map(\.taskID)
        past = saved.past
        choices = saved.choices
        lastChoices = saved.last
        recentPlaces = saved.places
        briefs = Dictionary((saved.briefs ?? []).map { ($0.taskID, $0) }, uniquingKeysWith: { _, last in last })
        looks = saved.looks ?? [:]
    }

    /// Soon, together with whatever else is changing.
    func save() {
        onChange()
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saving?.cancel()
        guard let fileURL else { return }
        past = Array(past.suffix(500))
        let saved = Saved(live: order.compactMap { live[$0] } + live.filter { !order.contains($0.key) }.map(\.value), past: past, choices: choices,
                          last: lastChoices, places: recentPlaces, briefs: Array(briefs.values), looks: looks)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: fileURL, options: .atomic)
        } catch {
            store.actionError = "What agents are doing couldn’t be saved on this Mac. \(error.localizedDescription)"
        }
    }

    /// Clear All Activity History takes the handoffs that are over with it.
    func clearHistory() {
        past = []
        saveNow()
    }

    /// Delete Everything: agents stop, and nothing of any handoff stays.
    func deleteEverything() {
        for (_, handoff) in live where handoff.background && !handoff.isYours { interrupt(handoff) }
        deactivate()
        for handoff in Array(live.values) + past { unpublish(handoff, stillReports: false) }
        (live, order, past, choices, lastChoices, recentPlaces, briefs, looks, landing, waiting) = ([:], [], [], [:], nil, [], [:], [:], [], [])
        saveNow()
    }
}

/// The sheet over the page: the agent's questions one at a time, then the
/// sentence that says how it's handed off, or either one alone.
struct HandoffSheet: Equatable {
    /// Why it opened by itself.
    enum Reason: Equatable {
        case noFolder
        case folderGone(String)
        case cannotRun
        case severalWindows
        /// Where the words came from: "This came from a web page".
        case outsideWords(String)
    }

    var ids: [UUID]
    var choices: HandoffChoices
    var reason: Reason?
    /// The sentence was asked for, or has something to ask.
    var wantsSentence: Bool
    /// Over what it hangs from, as from the details' foot.
    var isAbove = false
    /// The question being answered. The sentence shows once there's none.
    var answer: HandoffAnswer?
    /// What the agent would be told, when it may be someone else's words.
    var words: String?

    var needsClick: Bool { if case .outsideWords = reason { true } else { false } }
}

/// One notification's worth.
nonisolated struct HandoffNews: Equatable, Sendable {
    var taskIDs: [UUID]
    var title: String
    var body: String
}

extension NotificationService {
    /// News from an agent Openlist started, while Openlist isn't in front. A
    /// click opens the task. It has no other buttons, because reading what the
    /// agent did comes first. Asks for permission at the first one.
    func post(_ news: HandoffNews) async {
        guard ReviewSession.identifier == nil, let first = news.taskIDs.first else { return }
        if await authorizationStatus() == .notDetermined { _ = await requestAuthorization() }
        let content = UNMutableNotificationContent()
        content.title = news.title
        content.body = news.body
        content.threadIdentifier = "openlist.agents"
        content.userInfo = ["blockID": first.uuidString]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "openlist.agent.\(first.uuidString)", content: content, trigger: nil))
    }
}
