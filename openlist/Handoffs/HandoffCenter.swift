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

@Observable
@MainActor
final class HandoffCenter {
    /// What it does outside Openlist, apart so checks can stand in for it.
    struct System {
        #if DEBUG
        /// For an isolated, offline review library with no T3 listener.
        var previewReply: ((Handoff, String) -> Void)?
        #endif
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
        var notify: (HandoffNews) -> Void = { $0.post() }
        var withdraw: ([UUID]) -> Void = { HandoffNews.withdraw($0) }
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
    @ObservationIgnored weak var direct: ChatGPTConnection?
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
    /// A new request belongs to its task. Once it is sent, address the
    /// specific assignment in case it changes while the card is opening.
    enum MessageField: Equatable {
        case request(UUID)
        case assignment(UUID)
    }
    struct ReplyRequest: Equatable {
        let field: MessageField
        // Opening the inspector can take several frames on a busy Mac.
        // The field and the keys waiting for it share this fallback deadline.
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        var recent: Bool { ContinuousClock.now < deadline }
    }
    var replyRequest: ReplyRequest?
    @ObservationIgnored private(set) var writingReply: MessageField?

    func setWriting(_ focused: Bool, in field: MessageField) {
        if focused { writingReply = field }
        else if writingReply == field { writingReply = nil }
        if replyRequest?.field == field { replyRequest = nil }
    }

    /// What the toast up now offers beside Undo, by its log batch.
    private var offer: TrayOffer?

    struct TrayOffer {
        let batch: Int
        let title: String
        let act: @MainActor () -> Void
    }

    private(set) var installed: Set<HandoffLink.Target> = []
    private(set) var hellos: [HandoffAgent: HandoffHello] = [:]
    /// Live updates arrive too: Codex runs a plugin's hooks only once they're trusted.
    private(set) var hookHellos: [HandoffAgent: HandoffHello] = [:]
    var t3State = T3State.off
    var t3Providers: [T3Provider] = []

    /// Key by assignment, since taking a task back can replace its thread.
    var sendingReplies: Set<UUID> = []
    @ObservationIgnored var followers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var pendingReads: Set<UUID> = []
    @ObservationIgnored let t3Events = T3Events()
    @ObservationIgnored var suggestionStream: (id: UUID, thread: String, wake: AsyncStream<Void>.Continuation)?
    @ObservationIgnored var reconnect: Task<Void, Never>?
    @ObservationIgnored var looking: Task<Void, Never>?
    @ObservationIgnored var looksAgainAt = Date.distantPast
    @ObservationIgnored private var starts: [UUID: Task<Void, Never>] = [:]
    /// Nothing is read or written until the feature is on.
    @ObservationIgnored private var isLoaded = false
    /// Changes not in the file yet.
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private let writer = DispatchQueue(label: "openlist.handoffs", qos: .utility)
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var retryAt: Date?
    @ObservationIgnored private var reconciling: Task<Void, Never>?
    @ObservationIgnored private var news: Task<Void, Never>?
    @ObservationIgnored private var untold: [UUID] = []
    @ObservationIgnored private var isListening = false
    @ObservationIgnored private var givens: [UUID: Handoff.Given] = [:]
    /// A long wait during an active turn on T3s without MCP Events. Shorter in checks.
    @ObservationIgnored var legacyWait = 15.0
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
    func isAway(_ id: UUID) -> Bool {
        if direct?.handoffs[id]?.inProgress == true { return true }
        return isOn && (live[id].map { !$0.isYours } == true || landing.contains(id))
    }

    /// With agents now, in the order they were handed off.
    var away: [UUID] {
        let coding = isOn ? order.filter(isAway) : []
        guard let jobs = direct?.handoffs, !jobs.isEmpty else { return coding }
        return coding + jobs.values.filter { $0.inProgress && !coding.contains($0.request.taskID) }
            .sorted { $0.started < $1.started }.map(\.request.taskID)
    }

    var hasAssignments: Bool { (isOn && !live.isEmpty) || direct?.handoffs.isEmpty == false }

    /// Back with the person: what holds an agent up first, then in the order
    /// they came, so a new one never moves the rest.
    func back(among tasks: [Block]) -> [Block] {
        guard hasAssignments else { return [] }
        var mine: [(task: Block, holdsUp: Bool, at: Date)] = []
        for task in tasks {
            if let job = direct?.handoffs[task.id], !job.inProgress, !task.isCompleted, !task.isTrashed {
                mine.append((task, !job.readyToReview, job.started))
                continue
            }
            guard let handoff = item(of: task), handoff.isYours, !landing.contains(task.id) else { continue }
            mine.append((task, handoff.state != .back, handoff.stateAt))
        }
        return mine.sorted { $0.holdsUp != $1.holdsUp ? $0.holdsUp : $0.at < $1.at }.map(\.task)
    }

    /// Today's count is the person's own: what agents have isn't in it, and
    /// what's back is, whatever day it's planned for. `day` is Today's open tasks.
    func own(_ progress: (done: Int, total: Int), day: [UUID], all tasks: [Block]) -> (done: Int, total: Int) {
        guard hasAssignments else { return progress }
        let day = Set(day)
        let back = back(among: tasks).count { !day.contains($0.id) }
        return (progress.done, progress.total + back - day.count(where: isAway))
    }

    /// How many wait for the person, for the menu bar's ring.
    var yours: Int {
        let coding = isOn ? live.values.count { $0.isYours && store.block(id: $0.taskID)?.isCompleted == false } : 0
        return coding + (direct?.handoffs.values.count { !$0.inProgress } ?? 0)
    }

    /// "Claude Code is still on one task.", once the person's own day is done.
    var stillOn: String? {
        let names = away.compactMap { direct?.handoffs[$0]?.request.agent.rawValue ?? live[$0]?.agent.name }
        guard let first = names.first else { return nil }
        guard names.allSatisfy({ $0 == first }) else { return "Agents are still on \(names.count) tasks." }
        return names.count == 1 ? "\(first) is still on one task." : "\(first) is still on \(names.count) tasks."
    }

    /// A list's saved destination is specific to that list. A new list
    /// starts at the selected default, then the last usable project choice.
    func agent(for task: Block?) -> HandoffAgent {
        let available = agents
        if let task, let choice = choices(for: task.listID), available.contains(choice.agent) { return choice.agent }
        if case .project(let agent) = settings.defaultHarness, available.contains(agent) { return agent }
        if let last = lastChoices?.agent, available.contains(last) { return last }
        return available.first ?? .claude
    }

    func isEnabled(_ agent: HandoffAgent) -> Bool {
        isOn && !settings.disabledProjectAgents.contains(agent.rawValue)
    }

    /// The first switch opts into just that harness. An older all-on setup
    /// has no exclusions until the person turns off a particular harness.
    func setEnabled(_ enabled: Bool, for agent: HandoffAgent) {
        guard isEnabled(agent) != enabled else { return }
        if enabled {
            if !isOn {
                settings.disabledProjectAgents = Set(HandoffAgent.allCases.filter { $0 != agent }.map(\.rawValue))
                settings.handsOffTasks = true
                activate()
            } else {
                settings.disabledProjectAgents.remove(agent.rawValue)
                if agent == .t3 { Task { await refreshT3() } }
                lookSoon()
            }
        } else {
            settings.disabledProjectAgents.insert(agent.rawValue)
            if settings.defaultHarness == .project(agent) { settings.defaultHarness = .automatic }
            if agent == .t3 || settings.suggestingAgent == agent { stopLooking() }
            if sheet?.choices.agent == agent { closeSheet() }
            if !HandoffAgent.allCases.contains(where: isEnabled) {
                settings.handsOffTasks = false
                deactivate()
            }
        }
        observeT3()
        scheduleRetry()
    }

    func installedLocally(_ agent: HandoffAgent) -> Bool {
        HandoffLink.targets(for: agent).contains(where: installed.contains)
    }

    /// T3 can provide a harness even when its own app isn't installed.
    func isAvailable(_ agent: HandoffAgent) -> Bool {
        installedLocally(agent) || (isEnabled(.t3) && providedByT3(agent))
    }

    var agents: [HandoffAgent] {
        guard isOn else { return [] }
        return HandoffAgent.allCases.filter { isEnabled($0) && isAvailable($0) }
    }

    /// Why a task can't be handed off, said in the toast. Nil when it can.
    func refusal(_ task: Block) -> String? {
        guard task.isTask, !task.isCompleted, task.trashID == nil else { return "It’s already done" }
        guard !task.displayTitle.trimmingCharacters(in: .whitespaces).isEmpty, !task.text.isEmpty else { return "Give the task a title first" }
        guard ActiveTaskPolicy(hierarchy: store.listHierarchy()).includes(task) else { return "Its list is archived" }
        if let owner = draftOwner(task) { return "Finish the handoff with \(owner) first" }
        if let handoff = live[task.id] { return "\(handoff.agent.name) already has it" }
        guard !live.isEmpty else { return nil }
        // One agent for a task and everything under it.
        if let handoff = above(task).lazy.compactMap({ self.live[$0.id] }).first { return "\(handoff.agent.name) has the task it’s part of" }
        if let handoff = subtasks(of: task).lazy.compactMap({ self.live[$0.block.id] }).first { return "\(handoff.agent.name) has one of its subtasks" }
        return nil
    }

    /// What a block is under, the nearest first. Moves made on two Macs at
    /// once can leave a loop in the library, so each is met once.
    func above(_ task: Block) -> [Block] {
        var seen: Set<UUID> = [task.id], found: [Block] = []
        while let id = (found.last ?? task).parentID, seen.insert(id).inserted, let block = store.block(id: id) { found.append(block) }
        return found
    }

    /// The task a subtask is part of, whose title goes along with it.
    private func parent(of task: Block) -> Block? { task.parentID.flatMap { store.block(id: $0) }.flatMap { $0.isTask ? $0 : nil } }

    /// Whether a row and its details offer it without being asked: everywhere
    /// until the first handoff, then only in lists that have handed something
    /// off, or where an agent said it could. Buying milk never offers it.
    func offers(_ task: Block) -> Bool {
        guard isOn, !agents.isEmpty, task.isTask, !task.isCompleted, live[task.id] == nil, draftOwner(task) == nil else { return false }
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
        let given = given(task, subtasks(of: task))
        givens[task.id] = given
        return given
    }

    func given(_ task: Block, _ subtasks: [(block: Block, depth: Int)]) -> Handoff.Given {
        Handoff.Given(title: task.text, note: task.note, subtasks: subtasks.map { ($0.block.isCompleted ? "x " : "  ") + $0.block.text },
                      parent: parent(of: task)?.text)
    }

    /// Where a task's words came from, when that may not be the person: a web
    /// page, a message, a meeting or an agent. An agent never gets those
    /// unread. `below` is its subtasks, for whoever has them already.
    func outsideSource(_ task: Block, below: [(block: Block, depth: Int)]? = nil) -> String? {
        for block in [task] + [parent(of: task)].compactMap(\.self) + (below ?? subtasks(of: task)).map(\.block) {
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

    /// Whether the agent may have the task as it stands: it's the person's own
    /// words, or what they looked through as they handed it off. Someone
    /// else's change since then waits until they've seen it.
    private func isAgreed(_ task: Block, _ handoff: Handoff) -> Bool { handoff.given == given(task) || outsideSource(task) == nil }

    // MARK: Handing off

    /// H. On a task an agent has it writes to that agent, or opens the chat
    /// where Openlist can't write to it.
    func press(_ ids: [UUID]) {
        guard isOn else { return }
        if ids.count == 1, let handoff = live[ids[0]] {
            workbench?.inspect(ids[0])
            if !handoff.background { openChat(ids[0]) }
            else if canReply(to: handoff) { replyRequest = ReplyRequest(field: .assignment(handoff.id)) }
            return
        }
        handOff(ids)
    }

    /// At once, the way the list did last time. The sheet opens only for what
    /// Openlist can't know.
    func handOff(_ ids: [UUID], to agent: HandoffAgent? = nil) {
        // An explicit typed @mention wins over a title queued on save,
        // including when the chosen client is not installed.
        if isOn, agent != nil {
            for id in ids where direct?.planner.entries[id]?.automatic == true {
                if case .checking = direct?.planner.entries[id]?.phase { direct?.planner.dismiss(id) }
            }
        }
        guard isOn, let tasks = handable(ids) else { return }
        if let agent, !isEnabled(agent) { return say("Turn on \(agent.name) in Settings › Agents", ids: []) }
        guard !agents.isEmpty else { return say("Enable a coding agent in Settings › Agents", ids: []) }
        var choices = proposal(for: tasks)
        if let agent {
            // Another agent than last time goes its own best way.
            if choices.agent != agent { choices.background = nil }
            choices.agent = agent
        }
        let reason = reason(tasks, choices)
        if reason != nil || tasks.count == 1 && brief(for: tasks[0])?.questions.isEmpty == false {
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
        guard !agents.isEmpty else { return say("Enable a coding agent in Settings › Agents", ids: []) }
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

    private func isUnder(_ task: Block, _ ids: Set<UUID>) -> Bool { ids.count > 1 && above(task).contains { ids.contains($0.id) } }

    private func say(_ text: String, ids: [UUID]) { workbench?.showTray(text, icon: "arrowshape.turn.up.right") }

    /// The list's last choices. For a list without any, the last ones made
    /// anywhere, apart from the folder.
    func proposal(for tasks: [Block]) -> HandoffChoices {
        let lists = Set(tasks.map(\.listID))
        if lists.count == 1, let known = choices(for: tasks[0].listID) {
            if isEnabled(known.agent) { return known }
            // Never inherit a disabled agent's automatic completion or
            // publishing agreement. A different provider needs a fresh click.
            return HandoffChoices(agent: agent(for: tasks[0]), place: known.place, hasNoFolder: known.hasNoFolder)
        }
        let selected = agent(for: lists.count == 1 ? tasks.first : nil)
        var fresh = lastChoices ?? HandoffChoices(agent: selected)
        if selected != fresh.agent { fresh = HandoffChoices(agent: selected) }
        (fresh.place, fresh.hasNoFolder, fresh.background) = (nil, false, fresh.background == false ? false : nil)
        return fresh
    }

    /// What the sheet has to ask, if anything.
    private func reason(_ tasks: [Block], _ choices: HandoffChoices) -> HandoffSheet.Reason? {
        for task in tasks { if let source = outsideSource(task) { return .outsideWords(source) } }
        if !choices.knowsFolder { return .noFolder }
        if let place = choices.place, place.facts() == nil { return .folderGone(place.name) }
        if !canGo(choices) { return .cannotRun }
        if let prior = tasks.first.flatMap({ self.choices(for: $0.listID)?.agent }),
           choices.agent != prior, !isEnabled(prior) { return .disabled(prior) }
        if tasks.count > 1, !runsInBackground(choices) { return .severalWindows }
        return nil
    }

    /// In the background whenever Openlist can start the agent itself, unless the person said otherwise.
    func runsInBackground(_ choices: HandoffChoices) -> Bool { choices.background != false && canStart(choices.agent) }

    func canGo(_ choices: HandoffChoices) -> Bool {
        isEnabled(choices.agent) && (runsInBackground(choices) || choices.background != true && installedLocally(choices.agent))
    }

    /// Where it's about to go, beside the button that sends it: "Codex works
    /// in lantern and leaves a branch."
    func destination(_ choices: HandoffChoices) -> String {
        let name = choices.agent.name, place = choices.place.map { " in \($0.name)" } ?? ""
        guard runsInBackground(choices) else { return "Opens \(name)\(place). You press Return there." }
        guard choices.place != nil else { return "\(name) works without a folder." }
        guard choices.place?.facts()?.isRepository == true else { return "\(name) works\(place)." }
        return "\(name) works\(place) and \(choices.opensPullRequest ? "opens a draft pull request" : "leaves a branch")."
    }

    // MARK: The sheet

    private func present(_ tasks: [Block], _ choices: HandoffChoices, reason: HandoffSheet.Reason?, wantsSentence: Bool, above: Bool = false) {
        workbench?.closeDatePanel()
        var sheet = HandoffSheet(ids: tasks.map(\.id), choices: choices, reason: reason, wantsSentence: wantsSentence, isAbove: above)
        if case .outsideWords = reason { sheet.words = words(tasks) }
        // Asked again each time, with what was said before in place.
        if tasks.count == 1, let first = brief(for: tasks[0])?.questions.first { sheet.answer = HandoffAnswer(first) }
        // Its row says where it is, if the page has it.
        sheetAnchor = .zero
        withAnimation(NXMotion.snappy) { self.sheet = sheet }
    }

    func closeSheet() { withAnimation(NXMotion.snappy) { sheet = nil } }

    /// The tasks as an agent will read them, for the person to look through.
    private func words(_ tasks: [Block]) -> String { tasks.map { told($0, files: true).task }.joined(separator: "\n\n\n") }

    /// Return: the answer under the keyboard, then the next question, then the
    /// sentence if it has something to ask, and it goes.
    func confirmSheet(byButton: Bool = false) {
        guard var sheet, isOn else { return }
        if let answer = sheet.answer, let id = sheet.ids.first {
            guard answer.said != nil, let count = keep(answer, of: id) else { return }
            let next = answer.question.id + 1
            sheet.answer = next < count ? briefs[id].map { HandoffAnswer($0.questions[next]) } : nil
            if sheet.answer != nil || sheet.wantsSentence { return withAnimation(NXMotion.snappy) { self.sheet = sheet } }
        } else {
            guard sheet.choices.knowsFolder else { return chooseFolder() }
            // Words that may be someone else's take a deliberate click.
            if sheet.needsClick, !byButton { return }
            guard canGo(sheet.choices), sheet.ids.count == 1 || runsInBackground(sheet.choices) else { return }
        }
        let tasks = sheet.ids.compactMap { store.block(id: $0) }.filter { refusal($0) == nil }
        guard !tasks.isEmpty else { return closeSheet() }
        // Someone else's words have to be the ones just read, even if they changed as the sheet was open.
        if let source = tasks.lazy.compactMap({ self.outsideSource($0) }).first {
            let now = words(tasks)
            if sheet.words != now {
                (sheet.reason, sheet.words, sheet.wantsSentence) = (.outsideWords(source), now, true)
                return withAnimation(NXMotion.snappy) { self.sheet = sheet }
            }
        }
        withAnimation(NXMotion.snappy) { self.sheet = nil }
        begin(tasks, sheet.choices)
    }

    /// Keeps what was said to a question, and says how many there are.
    @discardableResult
    private func keep(_ answer: HandoffAnswer, of id: UUID) -> Int? {
        guard let count = briefs[id]?.questions.count, answer.question.id < count else { return nil }
        briefs[id]?.questions[answer.question.id].reply = answer.reply
        save()
        return count
    }

    /// Back to the question before, with what was said to it.
    func previousQuestion() {
        guard let sheet, let id = sheet.ids.first, let questions = briefs[id]?.questions else { return }
        let current = sheet.answer?.question.id ?? questions.count
        guard questions.indices.contains(current - 1) else { return }
        // What's half said to this one is there again on the way back.
        if let answer = sheet.answer, answer.said != nil, answer != HandoffAnswer(questions[current]) { keep(answer, of: id) }
        withAnimation(NXMotion.snappy) { self.sheet?.answer = HandoffAnswer(questions[current - 1]) }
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
        // An Undo, Redo or question can outlive a harness switch.
        guard canGo(choices) else { return }
        // A draft can have started while a folder picker or Undo was open.
        guard tasks.allSatisfy({ draftOwner($0) == nil }) else { return }
        for task in tasks { direct?.planner.dismiss(task.id) }
        let now = system.now()
        let background = runsInBackground(choices)
        let made = tasks.map { task in
            var handoff = Handoff(taskID: task.id, occurrenceID: task.occurrenceID, agent: choices.agent, background: background, at: now, choices: choices)
            handoff.canReport = background || isConnected(choices.agent)
            handoff.given = given(task)
            handoff.settled = settled(task)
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
        offer = TrayOffer(batch: batch, title: "Change") { [weak self] in self?.change(ids) }
        if background {
            waiting.formUnion(ids)
            startWhenSettled(ids, batch: batch)
        } else {
            start(ids)
        }
        save()
    }

    private func redo(_ ids: [UUID], _ choices: HandoffChoices) {
        guard isOn, let tasks = handable(ids) else { return }
        // Someone else's words may not be the ones that were agreed to any more.
        if let reason = reason(tasks, choices) { return present(tasks, choices, reason: reason, wantsSentence: true) }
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
    private func change(_ ids: [UUID]) {
        workbench?.dismissTray()
        takeBack(ids, quietly: true)
        // Once the row is back for the sentence to hang from.
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            choose(ids)
        }
    }

    /// What the toast that's up now can do besides Undo.
    var trayOffer: TrayOffer? { offer.flatMap { $0.batch == workbench?.tray?.batch ? $0 : nil } }

    /// Puts Settings in the toast just shown.
    func offerSettings() {
        guard let batch = workbench?.latestBatch else { return }
        offer = TrayOffer(batch: batch, title: "Settings…") { [weak self] in
            self?.workbench?.dismissTray()
            self?.openSettings()
        }
    }

    /// Settings › Agents.
    func openSettings() {
        // Settings opens on the pane it was last on.
        ReviewSession.defaults.set(NXSettingsTab.agents.rawValue, forKey: NextSettingsWindow.paneKey)
        workbench?.go(.settings)
    }

    /// Nothing starts until the toast, and with it Change and Undo, has gone.
    /// Another handoff's toast in its place takes no time from this one: H, H,
    /// H gives each its own. Each of several handed off at once has its own
    /// wait too, so taking one back leaves the rest to go.
    private func startWhenSettled(_ ids: [UUID], batch: Int) {
        for id in ids {
            starts[id] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(self?.grace ?? 0))
                // Ticked off, it may still be unticked before it's written.
                while !Task.isCancelled, self?.workbench?.tray?.batch == batch || self?.workbench?.closing[id] != nil { try? await Task.sleep(for: .milliseconds(150)) }
                guard !Task.isCancelled, let self, waiting.contains(id) else { return }
                start([id])
            }
        }
    }

    var hasUnstarted: Bool { isOn && !waiting.isEmpty }

    /// Openlist is quitting: what was handed off starts now, apart from tasks
    /// just finished or thrown away.
    func startBeforeQuitting() async {
        guard isOn else { return }
        if !waiting.isEmpty {
            reconcile()
            let ids = Array(waiting)
            waiting = []
            for id in ids { starts.removeValue(forKey: id)?.cancel() }
            for id in ids { await launch(id) }
        }
        if saving != nil { saveNow() }
    }

    /// Whether an agent should still start on it: in the meantime the person
    /// may have taken it back, finished it, thrown it away or turned this off.
    func isWanted(_ id: UUID, _ handoff: Handoff) -> Bool {
        guard isOn, let now = live[id], now.id == handoff.id, now.isWorking || now.state == .opened, let task = store.block(id: id) else { return false }
        return !task.isCompleted && task.occurrenceID == handoff.occurrenceID
    }

    /// True once it's safe to send the task. Otherwise it comes back with why.
    func mayGo(_ id: UUID, _ handoff: Handoff) -> Bool {
        guard isWanted(id, handoff), let task = store.block(id: id) else {
            standDown(id, handoff)
            return false
        }
        guard isEnabled(handoff.agent), !handoff.background || isEnabled(.t3) else {
            fail(id, "The selected harness is off")
            return false
        }
        guard draftOwner(task) == nil else {
            fail(id, "Finish the other handoff first")
            return false
        }
        guard isAgreed(task, handoff) else {
            fail(id, "Someone changed it before it started")
            return false
        }
        return true
    }

    /// Nobody is on a task that was finished or thrown away. It says so only
    /// if the task comes back.
    func standDown(_ id: UUID, _ handoff: Handoff) {
        guard live[id]?.id == handoff.id else { return }
        live[id]?.apply(HandoffSignal(at: system.now(), agent: handoff.agent.rawValue, code: handoff.code, chat: handoff.chat, kind: .interrupted))
    }

    private func start(_ ids: [UUID]) {
        waiting.subtract(ids)
        for id in ids { starts[id] = nil }
        for id in ids {
            guard isOn, let handoff = live[id] else { continue }
            if handoff.background {
                Task { await launch(id) }
            } else {
                openWindow(id)
            }
        }
    }

    /// The agent's own window, with the prompt ready for the person to send.
    private func openWindow(_ id: UUID) {
        guard var handoff = live[id], let task = store.block(id: id), mayGo(id, handoff) else { return }
        guard let target = HandoffLink.targets(for: handoff.agent).first(where: installed.contains) else { return fail(id, "Can’t find \(handoff.agent.name)") }
        let facts = handoff.choices.place?.facts()
        let prompt = prompt(for: task, handoff)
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

    /// The task as an agent is told it. `files` names its files, for one that can really get them.
    private func told(_ task: Block, settled: HandoffPrompt.Settled? = nil, files: Bool = false) -> HandoffPrompt {
        var prompt = HandoffPrompt(title: task.text, note: task.note)
        prompt.subtasks = subtasks(of: task).map { HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth) }
        prompt.parent = parent(of: task)?.text
        prompt.link = task.source?.url
        if files { prompt.files = store.attachments(for: task.id).prefix(8).map(\.displayName) }
        prompt.settled = settled ?? self.settled(task)
        return prompt
    }

    /// What this task's agent is told, by the way it goes.
    func prompt(for task: Block, _ handoff: Handoff) -> (whole: String, made: (text: String, isShortened: Bool)) {
        let choices = handoff.choices, background = handoff.background
        let code = !background && handoff.canReport && handoff.agent != .t3 ? handoff.code : nil
        let prompt = told(task, settled: handoff.settled, files: background || code != nil)
        let reporting: HandoffPrompt.Reporting = background
            ? .background(leaves: choices.place?.facts()?.isRepository != true ? .files : choices.opensPullRequest ? .pullRequest : .branch)
            : code.map { .tools($0) } ?? .lastMessage
        let limit = background ? nil : HandoffLink.targets(for: choices.agent).first(where: installed.contains)?.limit
        return (prompt.text(reporting).text, prompt.text(reporting, limit: limit))
    }

    /// Puts the one task where its agent can read it, and keeps it up to date
    /// with what the person writes.
    func publish(_ id: UUID) {
        guard let handoff = live[id], handoff.canReport, !handoff.background, handoff.agent != .t3, let task = store.block(id: id),
              isAgreed(task, handoff) else { return }
        var shown = HandoffTask(text: told(task, settled: handoff.settled).task)
        for file in store.attachments(for: id).prefix(20) {
            let kept = shared.files(handoff.code).appendingPathComponent(file.id.uuidString)
            if !FileManager.default.fileExists(atPath: kept.path) {
                guard let data = HandoffFolder.read(MediaStore.shared.url(for: file.filename), limit: HandoffFolder.taskLimit),
                      (try? shared.write(data, to: kept)) != nil else { continue }
            }
            shown.files.append(HandoffTask.File(id: file.id.uuidString, name: file.displayName, type: file.contentType))
        }
        guard shown != shared.task(handoff.code), let data = try? JSONEncoder().encode(shown) else { return }
        do { try shared.write(data, to: shared.taskFile(handoff.code)) } catch { fail(id, "Openlist can’t reach its shared folder") }
    }

    /// Takes away what an agent could read. Finished by the person first, a
    /// task still takes one report, for a week at most.
    private func unpublish(_ handoff: Handoff, stillReports: Bool) {
        shared.remove(shared.files(handoff.code))
        if stillReports, shared.task(handoff.code) != nil, let data = try? JSONEncoder().encode(HandoffTask(text: "", isDone: true)) {
            try? shared.write(data, to: shared.taskFile(handoff.code))
        } else {
            shared.remove(shared.taskFile(handoff.code))
        }
        if let chat = handoff.chat, let file = shared.chatFile(handoff.agent.rawValue, chat), !stillReports { shared.remove(file) }
    }

    /// What was left for handoffs that are over: a week after the task was
    /// done nothing reports on it any more.
    private func tidy() {
        let kept = Set(live.values.map(\.code.text)), old = system.now().addingTimeInterval(-7 * 86_400)
        func isOld(_ file: URL) -> Bool {
            (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate.map { $0 < old } ?? false
        }
        for file in shared.entries(shared.tasks, HandoffFolder.isTask) where !kept.contains(file.deletingPathExtension().lastPathComponent) && isOld(file) {
            shared.remove(file)
        }
        for file in shared.entries(shared.chats, HandoffFolder.isChat) where isOld(file) {
            if let code = HandoffFolder.read(file, limit: 64), !kept.contains(String(decoding: code, as: UTF8.self)) { shared.remove(file) }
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
        let stops = handoff.isRunning
        takeBack([id], quietly: true)
        workbench?.showTray(stops ? "Stopped \(handoff.agent.name). Its work so far is in T3 Code" : "Taken back from \(handoff.agent.name)", icon: "arrow.uturn.backward")
    }

    func takeBack(_ ids: [UUID], quietly: Bool) {
        for id in ids {
            starts.removeValue(forKey: id)?.cancel()
            guard var handoff = live[id] else { continue }
            // Undone before anything started: there was no handoff.
            let neverStarted = waiting.remove(id) != nil
            if handoff.isRunning { interrupt(handoff) }
            followers.removeValue(forKey: id)?.cancel()
            handoff.end(.takenBack, at: system.now())
            unpublish(handoff, stillReports: false)
            remove(id)
            if !neverStarted { past.append(handoff) }
        }
        save()
    }

    private func remove(_ id: UUID) {
        if let handoff = live[id], !handoff.agentCompletes || store.block(id: id)?.isCompleted != true {
            withdrawNews(handoff)
        }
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

    func canReply(to handoff: Handoff) -> Bool {
        handoff.background && handoff.thread != nil && !handoff.isOver && !handoff.waits && !handoff.asksPermission
            && !handoff.planExhausted
            && isEnabled(handoff.agent) && isEnabled(.t3) && !sendingReplies.contains(handoff.id)
    }

    /// The person's words to the agent: an answer, a change, or how to go on.
    @discardableResult
    func reply(_ id: UUID, _ text: String, onSent: @escaping @MainActor () -> Void = {}) -> Bool {
        let words = HandoffText.clean(text)
        guard !words.isEmpty, let handoff = live[id], handoff.background else { return false }
        return send(words, for: id, line: handoff.asksQuestion ? "Answer sent" : "Message sent", onSent: onSent)
    }

    /// A number key on a question: one of the answers it offers.
    func answer(_ id: UUID, _ number: Int) -> Bool {
        guard isOn, let handoff = live[id], handoff.asksQuestion, handoff.background, handoff.answers.indices.contains(number - 1) else { return false }
        // By its own name there, which may be longer than what fits here.
        let values = handoff.thread?.values ?? handoff.answers
        return send(values.indices.contains(number - 1) ? values[number - 1] : handoff.answers[number - 1], for: id, line: "Answer sent")
    }

    func tryAgain(_ id: UUID) {
        guard isOn, let handoff = live[id], let task = store.block(id: id) else { return }
        // It never got going, so it starts over.
        if handoff.background, handoff.thread == nil {
            guard isAgreed(task, handoff) else {
                // Someone else changed it, so it's looked through first.
                takeBack([id], quietly: true)
                return present([task], handoff.choices, reason: reason([task], handoff.choices), wantsSentence: true)
            }
            withdrawNews(handoff)
            live[id]?.carryOn("Starting", at: system.now())
            Task { await launch(id) }
        } else {
            send("Go on from where you stopped.", for: id, line: "Picking up where it stopped")
        }
    }

    /// The task has changed since the agent got it, so it's told what it says now.
    func tellChange(_ id: UUID) {
        guard let task = store.block(id: id), let handoff = live[id], handoff.background else { return }
        let shared = given(task)
        send("The task has changed. It now says:\n\n" + HandoffPrompt(title: task.text, note: task.note, subtasks: subtasks(of: task).map {
            HandoffPrompt.Subtask(title: $0.block.text, isDone: $0.block.isCompleted, depth: $0.depth)
        }).task, for: id, line: "Changes sent") { [weak self] in
            self?.live[id]?.given = shared
        }
    }

    func hasChanged(_ task: Block) -> Bool { live[task.id]?.given.map { $0 != given(task) } ?? false }

    /// Another agent takes over, in the background or its own window.
    func pass(_ id: UUID, to agent: HandoffAgent) {
        guard agents.contains(agent), live[id] != nil, let task = store.block(id: id) else { return }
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
        let files = shared.entries(shared.inbox, HandoffFolder.isSignal).prefix(2_000)
        guard isLoaded, !files.isEmpty else { return }
        for file in files {
            if let data = HandoffFolder.read(file, limit: HandoffFolder.signalLimit), let signal = try? JSONDecoder().decode(HandoffSignal.self, from: data) {
                hear(signal)
            }
            // Read or not, it's never read twice.
            shared.remove(file)
        }
        saveNow()
        if files.count == 2_000, let first = files.first, !FileManager.default.fileExists(atPath: first.path) {
            // A large backlog should drain promptly without waiting for another hook.
            Task { [weak self] in if self?.isOn == true { self?.drain() } }
        }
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
        if before.isYours && !after.isYours { withdrawNews(before) }
        if comesBack { landing.insert(id) }
        withAnimation(comesBack ? NXMotion.smooth : NXMotion.snappy) { live[id] = after }
        guard comesBack else { return }
        if byReport, after.agentCompletes, completes(id, after) { return }
        land(id)
        tell(id)
    }

    /// The person let the agent complete it: only when it says it finished, and
    /// it's still the open task it was given, word for word.
    private func completes(_ id: UUID, _ handoff: Handoff) -> Bool {
        guard let task = store.block(id: id), !task.isCompleted, task.occurrenceID == handoff.occurrenceID,
              handoff.given.map({ $0.isSameWork(as: given(task)) }) == true else { return false }
        landing.remove(id)
        workbench?.complete([id], clearsSelection: false)
        if isOn, !system.isInFront(), handoff.background, settings.notifiesHandoffs {
            system.notify(HandoffNews(id: handoff.id, agent: handoff.agent, kind: .completed))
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

    /// A click only resolves the exact assignment and task occurrence while
    /// it still needs attention, or a task the agent just completed.
    func taskForNews(_ assignment: UUID) -> Block? {
        guard isOn, settings.notifiesHandoffs,
              let job = live.values.first(where: { $0.id == assignment }) ?? past.last(where: { $0.id == assignment }),
              job.background, let task = store.block(id: job.taskID), !task.isTrashed,
              task.occurrenceID == job.occurrenceID else { return nil }
        if task.isCompleted {
            return job.agentCompletes && (job.ending == .completed || job.state == .back) ? task : nil
        }
        return item(of: task)?.id == assignment && job.isYours ? task : nil
    }

    func withdrawNews(_ job: Handoff) {
        untold.removeAll { $0 == job.taskID }
        if job.background, settings.notifiesHandoffs { system.withdraw([job.id]) }
    }

    func clearNews() {
        news?.cancel()
        news = nil
        untold = []
        let ids = (Array(live.values) + past).filter(\.background).map(\.id)
        if !ids.isEmpty { system.withdraw(ids) }
    }

    /// Questions interrupt promptly. Results arriving together get one alert,
    /// with a fixed window so a busy queue cannot keep postponing it.
    private func tell(_ id: UUID) {
        guard let job = live[id], !system.isInFront(), taskForNews(job.id) != nil else { return }
        if job.state != .back {
            let kind: HandoffNews.Kind = job.asksQuestion ? .question : job.asksPermission ? .permission : .attention
            system.notify(HandoffNews(id: job.id, agent: job.agent, kind: kind))
            return
        }
        if !untold.contains(id) { untold.append(id) }
        guard news == nil else { return }
        news = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            defer { news = nil; untold = [] }
            guard !system.isInFront(), isOn, settings.notifiesHandoffs else { return }
            let ready = untold.compactMap { self.live[$0] }.filter { $0.state == .back && self.taskForNews($0.id) != nil }
            guard let first = ready.first else { return }
            system.notify(HandoffNews(id: first.id, agent: first.agent, kind: .ready(ready.count)))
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
                    if waiting.remove(id) != nil { starts.removeValue(forKey: id)?.cancel() }
                    if handoff.isRunning { interrupt(handoff) }
                    standDown(id, handoff)
                } else {
                    if waiting.remove(id) != nil { starts.removeValue(forKey: id)?.cancel() }
                    if handoff.isRunning { interrupt(handoff) }
                    followers.removeValue(forKey: id)?.cancel()
                    unpublish(handoff, stillReports: false)
                    remove(id)
                }
                continue
            }
            // Done, or on its next time round. An agent still at work on it stops.
            if task.isCompleted || task.occurrenceID != handoff.occurrenceID {
                followers.removeValue(forKey: id)?.cancel()
                if waiting.remove(id) != nil { starts.removeValue(forKey: id)?.cancel() }
                if handoff.isRunning { interrupt(handoff) }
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

    /// Safe in Settings before opting in. No Keychain or plugin reads.
    func findInstalledApps() {
        installed = Set(HandoffLink.Target.allCases.filter { system.appFor($0.probe) != nil })
    }

    /// Open the provider itself for account sign-in, without a project,
    /// task, prompt or plugin installation URL.
    func openAccountApp(_ agent: HandoffAgent) -> Bool {
        guard isEnabled(agent), let url = HandoffLink.targets(for: agent).reversed()
            .compactMap({ system.appFor($0.probe) }).first else { return false }
        return system.open(url)
    }

    /// Which agents are here, and which have said hello through Openlist's plugin.
    func lookForAgents() {
        findInstalledApps()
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
        load()
        lookForAgents()
        // Already connected, the plugins follow this copy of the app.
        if !hellos.isEmpty || !hookHellos.isEmpty { try? plugins.write() }
        tidy()
        listen()
        drain()
        forgetErased()
        reconcile()
        for (id, handoff) in live where handoff.background {
            if handoff.thread == nil, handoff.state == .working { Task { await launch(id) } }
        }
        observeT3()
        scheduleRetry()
        Task { await refreshT3() }
    }

    /// Openlist came to the front.
    func didBecomeActive() {
        guard isOn else { return }
        lookForAgents()
        drain()
        resumeT3()
        retryAt = nil
        retry?.cancel()
        scheduleRetry()
        lookSoon()
    }

    /// Turned off: nothing shows and nothing new starts. Agents that are
    /// working carry on, and what they do is there when it's turned on again.
    func deactivate() {
        clearNews()
        // Handed off a moment ago and not started: it stays the person's.
        takeBack(live.values.filter { $0.background && $0.isWorking && $0.thread == nil }.map(\.taskID), quietly: true)
        stopFollowing()
        stopLooking()
        sheet = nil
        retry?.cancel()
        retryAt = nil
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

    /// Hooks wake the inbox themselves. Only a person asking to retry at a
    /// particular time needs a timer, shared by all tasks waiting on a plan.
    private func scheduleRetry() {
        let next = isOn ? live.values.lazy.filter(\.waits).compactMap(\.hasRoomAt).min() : nil
        guard next != retryAt else { return }
        retry?.cancel()
        retryAt = next
        guard let next else { return }
        let delay = max(0, next.timeIntervalSince(system.now()))
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, isOn, !Task.isCancelled else { return }
            retryAt = nil
            for (id, handoff) in live where handoff.waits && handoff.hasRoomAt.map({ $0 <= self.system.now() }) == true {
                live[id]?.waits = false
                tryAgain(id)
            }
            save()
        }
    }

    // MARK: Saving

    private nonisolated struct Saved: Codable, Sendable {
        var live: [Handoff]
        var past: [Handoff]
        var choices: [UUID: HandoffChoices]
        var last: HandoffChoices?
        var places: [HandoffPlace]
        var briefs: [HandoffBrief]?
        var looks: [Date: Int]?
    }

    /// Reads what's kept, the first time it's needed.
    func load() {
        guard !isLoaded else { return }
        isLoaded = true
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
        guard isLoaded else { return }
        observeT3()
        scheduleRetry()
        onChange()
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            saving = nil
            guard let fileURL else { return }
            // Agents say something every second or so: the page doesn't wait for the file.
            writer.async { [saved = kept(), weak self] in
                do { try Self.write(saved, to: fileURL) } catch { Task { @MainActor in self?.report(error) } }
            }
        }
    }

    /// At once, after anything still being written.
    func saveNow() {
        guard isLoaded else { return }
        saving?.cancel()
        saving = nil
        guard let fileURL else { return }
        let saved = kept()
        do { try writer.sync { try Self.write(saved, to: fileURL) } } catch { report(error) }
    }

    private func kept() -> Saved {
        past = Array(past.suffix(500))
        return Saved(live: order.compactMap { live[$0] } + live.filter { !order.contains($0.key) }.map(\.value), past: past, choices: choices,
                     last: lastChoices, places: recentPlaces, briefs: Array(briefs.values), looks: looks)
    }

    private nonisolated static func write(_ saved: Saved, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }

    private func report(_ error: any Error) {
        store.actionError = "What agents are doing couldn’t be saved on this Mac. \(error.localizedDescription)"
    }

    /// Whether this Mac has anything kept from before, for when the feature is off.
    private var hasFile: Bool { fileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    #if DEBUG
    /// A list's choices without handing anything off.
    func rememberForChecks(_ choices: HandoffChoices, for listID: UUID) { self.choices[listID] = choices }
    #endif

    /// Clear All Activity History takes the handoffs that are over with it.
    func clearHistory() {
        guard isLoaded || hasFile else { return }
        load()
        past = []
        saveNow()
    }

    /// Delete Everything: agents stop, and nothing of any handoff stays.
    func deleteEverything() {
        guard isLoaded || hasFile else { return }
        load()
        for handoff in live.values where handoff.isRunning { interrupt(handoff) }
        deactivate()
        for handoff in Array(live.values) + past { unpublish(handoff, stillReports: false) }
        (live, order, past, choices, lastChoices, recentPlaces, briefs, looks, landing, waiting) = ([:], [], [], [:], nil, [], [:], [:], [], [])
        saving?.cancel()
        saving = nil
        writer.sync {}
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        onChange()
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
        case disabled(HandoffAgent)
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

    var needsClick: Bool {
        switch reason {
        case .outsideWords, .disabled: true
        default: false
        }
    }
}
