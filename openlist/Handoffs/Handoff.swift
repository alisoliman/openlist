//
//  Handoff.swift
//  openlist
//
//  One task given to a coding agent, until it's completed or taken back.
//  Kept in a file on this Mac (`HandoffCenter`), never in the library or
//  iCloud: the feature is in beta, and a record type can't be taken out of
//  iCloud again.
//

import Foundation

/// A coding agent a task can be handed to.
nonisolated enum HandoffAgent: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, codex, t3

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .t3: "T3 Code"
        }
    }

    /// The agent an `@` token in a new task names.
    init?(token: String) {
        self.init(rawValue: String(token.drop { $0 == "@" }).lowercased())
    }
}

nonisolated struct Handoff: Codable, Identifiable, Equatable, Sendable {
    /// Where it is, for the code. People see a circle and one line, never these names.
    enum State: String, Codable, Sendable {
        /// The prompt is in the agent's app, and nothing has been heard since.
        case opened
        /// In the middle of a turn.
        case working
        /// It asked to be allowed something, or has a question.
        case needsYou
        /// It stopped normally. The result is ready to check.
        case back
        /// It stopped without finishing.
        case stopped
    }

    enum Ending: String, Codable, Sendable { case completed, takenBack }

    struct Update: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var at: Date
        var text: String
    }

    /// A task the agent suggests. It joins the list only when the person adds it.
    struct FollowUp: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var title: String
        /// The task it became, so it's added once.
        var taskID: UUID?
    }

    /// The task's words when they were last given to the agent, to tell when they've changed since.
    struct Given: Codable, Equatable, Sendable {
        var title: String
        var note: String
        /// Each starts with a mark for whether it's done.
        var subtasks: [String]
        /// The task a subtask is part of, whose title its agent is told too.
        var parent: String?

        /// The same work, whichever of its steps have been ticked off.
        func isSameWork(as other: Given) -> Bool {
            title == other.title && note == other.note && subtasks.map { $0.dropFirst(2) } == other.subtasks.map { $0.dropFirst(2) }
        }
    }

    static let keptUpdates = 200
    /// Silence isn't failure: after this long the line only says so.
    static let quietAfter: TimeInterval = 60 * 60

    var id = UUID()
    var taskID: UUID
    /// Which time round, for a repeating task.
    var occurrenceID: UUID
    var agent: HandoffAgent
    /// Openlist started the agent itself, rather than opening its window.
    var background: Bool
    var handedOffAt: Date
    var code: HandoffCode
    /// How this one was handed off. The list's choices may have moved on since.
    var choices: HandoffChoices
    var opensPullRequest: Bool { background && choices.opensPullRequest }
    /// Openlist completes the task when the agent says it finished.
    var agentCompletes: Bool { choices.agentCompletes }
    var folderName: String? { choices.place?.name }
    /// It can say how it's going: connected, or heard from since.
    var canReport = true
    /// What the agent was told, while the handoff lasts.
    var prompt = ""
    var given: Given?
    /// What was settled beforehand: the person's answers and the plan they saw.
    var settled: HandoffPrompt.Settled?

    var state = State.opened
    var stateAt: Date
    var ending: Ending?
    var endedAt: Date?

    var updates: [Update] = []
    /// A row's few words when it's the person's turn: what it wants, or why it stopped.
    var need: String?
    /// More about why it stopped, in the agent's words.
    var detail: String?
    /// The command it asks to run, with passwords and keys covered.
    var command: String?
    /// The answers it offers to its own question, its own pick first.
    var answers: [String] = []
    /// When its plan has room again, if anyone said so.
    var hasRoomAt: Date?
    /// The person lets it wait until then, so it's with the agent.
    var waits = false
    var summary: String?
    /// The agent's closing words stand in for a summary it never sent.
    var summaryIsLastMessage = false
    var links: [URL] = []
    var followUps: [FollowUp] = []

    /// Its chat: the agent's own name for it, and the app it's in.
    var chat: String?
    var chatApp: String?
    /// A T3 Code thread: its link, and the request it waits on.
    var thread: Thread?

    struct Thread: Codable, Equatable, Sendable {
        var id: String
        var link: String?
        var runID: String?
        /// The question it waits on, that question's own name for its answer,
        /// and what each answer on show is called there.
        var requestID: String?
        var questionID: String?
        var values: [String]?
        /// The last item read, to go on from.
        var position: Int?
        /// The last turn whose end has been heard, so each is heard once.
        var endedRunID: String?
        var branch: String?
    }

    // For the rules below.
    private(set) var newest = Date.distantPast
    private var askedPermission = false
    private var summaryAt = Date.distantPast
    /// A report nothing has followed yet, whose outcome the turn's end doesn't change.
    private var reported = false
    private var reportedSincePrompt = false

    init(taskID: UUID, occurrenceID: UUID, agent: HandoffAgent, background: Bool, at now: Date, code: HandoffCode = .make(), choices: HandoffChoices? = nil) {
        self.choices = choices ?? HandoffChoices(agent: agent, background: background)
        self.taskID = taskID
        self.occurrenceID = occurrenceID
        self.agent = agent
        self.background = background
        // Nobody has to send the prompt of one Openlist starts.
        state = background ? .working : .opened
        handedOffAt = now
        stateAt = now
        self.code = code
    }

    // MARK: Reading

    /// When its newest summary came.
    var summarizedAt: Date? { summary == nil ? nil : summaryAt }

    var isOver: Bool { ending != nil }

    /// It's the person's turn: the task is on their page again, with a black circle.
    var isYours: Bool { !isOver && !waits && [.needsYou, .back, .stopped].contains(state) }

    /// An agent is on it now, so its arc goes round.
    var isWorking: Bool { !isOver && state == .working }

    /// Its turn in T3 Code isn't over: it's at work there, or waits for an answer or a permission.
    var isRunning: Bool {
        guard background, !isOver, let thread else { return false }
        return state == .working || state == .needsYou && (thread.runID == nil || thread.runID != thread.endedRunID)
    }

    /// It asks to be allowed something, which takes a deliberate click.
    var asksPermission: Bool { state == .needsYou && askedPermission }
    var planExhausted: Bool { state == .stopped && (hasRoomAt != nil || need == "Its plan is used up") }
    var asksQuestion: Bool { state == .needsYou && !askedPermission }

    /// One line, wherever the task is: what it's doing, or what it needs.
    func line(at now: Date) -> String {
        if waits { return hasRoomAt.map { "Waits until \(HandoffWords.until($0, now: now))" } ?? "Waits for its plan" }
        switch state {
        case .opened: return canReport ? "Press Return in \(agent.name)" : "Opened in \(agent.name)"
        case .working:
            if now.timeIntervalSince(newest) > Self.quietAfter, newest > .distantPast {
                return "No word since \(HandoffWords.time(newest, now: now))"
            }
            return updates.last?.text ?? (thread == nil ? "Starts in a moment" : "Getting started")
        case .needsYou, .stopped: return need ?? "Needs you"
        case .back: return "Ready to check"
        }
    }

    // MARK: What the person does

    mutating func end(_ how: Ending, at now: Date) {
        guard ending == nil else { return }
        ending = how
        endedAt = now
        // Only its result is kept once it's over.
        updates = []
        prompt = ""
        given = nil
        settled = nil
    }

    /// Its completion was undone: it's where it was.
    mutating func reopen() {
        guard ending == .completed else { return }
        ending = nil
        endedAt = nil
    }

    /// Until its plan has room again it waits with the agent, not with the person.
    mutating func wait(at now: Date) {
        guard !isOver, state == .stopped else { return }
        waits = true
        stateAt = now
    }

    /// The person answered, allowed it, or asked for more.
    mutating func carryOn(_ line: String, at now: Date) {
        guard !isOver else { return }
        turn(at: now)
        add(line, at: now)
    }

    /// A new turn: what the last one needed is behind it. Its result stays until there's a newer one.
    private mutating func turn(at time: Date) {
        newest = max(newest, time)
        go(.working, at: time)
        (reported, reportedSincePrompt) = (false, false)
        thread?.requestID = nil
        thread?.questionID = nil
        thread?.values = nil
    }

    private mutating func go(_ next: State, at time: Date) {
        if state != next || waits { stateAt = time }
        state = next
        waits = false
        if next == .working || next == .back { (need, detail, command, answers, askedPermission, hasRoomAt) = (nil, nil, nil, [], false, nil) }
    }

    private mutating func add(_ text: String, at time: Date) {
        // The same step again isn't news.
        guard updates.last?.text != text else { return }
        updates.append(Update(at: time, text: text))
        updates.sort { $0.at < $1.at }
        if updates.count > Self.keptUpdates { updates.removeFirst(updates.count - Self.keptUpdates) }
    }

    // MARK: What the agent says

    /// The latest signal wins, by when it happened. A late one joins the
    /// updates, or brings a summary, and changes nothing else.
    mutating func apply(_ signal: HandoffSignal) {
        let time = signal.at
        canReport = true
        if signal.kind == .prompt {
            // Sent in two chats: the newest is followed.
            guard !isOver, time >= newest else { return }
            chat = signal.chat ?? chat
            chatApp = signal.app ?? chatApp
            turn(at: time)
            return
        }
        if let from = signal.chat, let chat, from != chat { return }
        if isOver {
            // Finished by the person first: its summary still lands on the task.
            guard ending == .completed else { return }
            if signal.kind == .report { keep(signal, isLast: false) }
            else if signal.kind == .ended, summary == nil { keep(signal, isLast: true) }
            return
        }
        if signal.kind == .update, let text = signal.text { add(text, at: time) }
        guard time >= newest else {
            if signal.kind == .report { keep(signal, isLast: false) }
            return
        }
        newest = time
        switch signal.kind {
        case .prompt: break
        case .update:
            go(.working, at: time)
            reported = false
        case .carriesOn: if asksPermission { go(.working, at: time) }
        case .asks:
            go(.needsYou, at: time)
            (need, command, answers, askedPermission) = (signal.text, signal.command, [], true)
        case .ended:
            // A report has already said how it went.
            if !reported {
                if signal.isStillWorking == true {
                    go(.working, at: time)
                    add("Waiting for its helpers", at: time)
                    return
                }
                go(.back, at: time)
            }
            if !reportedSincePrompt { keep(signal, isLast: true) }
        case .failed:
            go(.stopped, at: time)
            (need, detail, command, answers, askedPermission) = (signal.text, signal.detail, nil, [], false)
            hasRoomAt = signal.resumesAt
        case .interrupted: stop("You stopped it", at: time)
        case .closed:
            // A question can still be answered in a closed chat. A permission can't be given.
            if state == .working || asksPermission { stop("The chat was closed", at: time) }
        case .report:
            (reported, reportedSincePrompt) = (true, true)
            keep(signal, isLast: false)
            switch signal.outcome {
            case .finished, nil: go(.back, at: time)
            case .question:
                go(.needsYou, at: time)
                (need, command, answers, askedPermission) = (HandoffWords.question(signal.text ?? ""), nil, signal.answers ?? [], false)
            case .cannotFinish:
                go(.stopped, at: time)
                (need, detail, command, answers, askedPermission) = ("Couldn’t finish", nil, nil, [], false)
            }
        }
    }

    private mutating func stop(_ why: String, at time: Date) {
        go(.stopped, at: time)
        (need, detail, command, answers, askedPermission, hasRoomAt) = (why, nil, nil, [], false, nil)
    }

    private mutating func keep(_ signal: HandoffSignal, isLast: Bool) {
        guard signal.at >= summaryAt, let text = signal.text, !text.isEmpty else { return }
        (summary, summaryIsLastMessage, summaryAt) = (HandoffText.summary(text), isLast, signal.at)
        let found = (signal.links ?? []).compactMap(HandoffText.link)
        if !found.isEmpty { links = found.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        let titles = (signal.followUps ?? []).map { HandoffText.oneLine($0) }.filter { !$0.isEmpty }.prefix(HandoffText.followUps)
        if !titles.isEmpty {
            // One added already keeps its task.
            let known = followUps
            followUps = titles.map { title in known.first { $0.title == title } ?? FollowUp(title: title) }
        }
    }
}

/// Words for times and questions, the same wherever they show.
nonisolated enum HandoffWords {
    /// The question itself, from a message that may explain it first.
    static func question(_ text: String) -> String {
        let clean = HandoffText.oneLine(text, 400)
        guard let mark = clean.lastIndex(of: "?") else { return clean.count <= 60 ? clean : "Has a question" }
        let before = clean[..<mark]
        let start = before.lastIndex { ".!?:".contains($0) }.map { clean.index(after: $0) } ?? clean.startIndex
        let question = clean[start...mark].trimmingCharacters(in: .whitespaces)
        return question.count <= 60 ? question : "Has a question"
    }

    static func time(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: now) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.wide).hour().minute())
    }

    /// "15:45", "tomorrow", "Monday" or "4 January".
    static func until(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 1 { return "tomorrow" }
        return date.formatted(days < 7 ? .dateTime.weekday(.wide) : .dateTime.day().month(.wide))
    }
}

extension AppSettings {
    /// The agent that suggests tasks to hand off. Kept as text, because the
    /// iPhone app reads these settings and has no agents.
    var suggestingAgent: HandoffAgent {
        get { HandoffAgent(rawValue: suggestingAgentRaw) ?? .claude }
        set { suggestingAgentRaw = newValue.rawValue }
    }
}
