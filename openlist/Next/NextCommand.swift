//
//  NextCommand.swift
//  openlist
//
//  Search and commands (MacCommand, ⌘K), the one palette: a centred panel
//  over the dimmed, blurred window with the search field and esc; Tasks,
//  with a ring to finish each and the matched words in bold; Notes; what
//  can be done with the selected task (Change date D, Plan for today P,
//  Move to list… L and the rest); the places to go; the app's commands;
//  and Ask Openlist for what's typed, whose answer shows here. With nothing
//  typed it lists the task's actions, the places and the commands. ↑↓ move
//  the highlight, which slides; ↵ runs it; esc closes.
//

import SwiftData
import SwiftUI

enum NXCommandItem: Identifiable, Equatable {
    case task(SearchHit)
    case showAll(String, Int)
    case note(SearchHit)
    case list(SearchHit)
    case action(NXCommandAction)
    /// Move to list…'s choices.
    case moveTo(UUID, String)
    /// The meeting on show, waiting in the Inbox, filed into a list, or
    /// kept as a list of its own (nil).
    case fileMeeting(UUID?, String)
    /// A place: a page of the sidebar's, Settings, or a label's.
    case go(AppRoute, String, currentPeriod: Bool = false)
    /// A command of the app's own, such as Record meeting.
    case command(NXAppCommand)
    case section(UUID, String, delete: Bool)
    /// What's typed, asked of Openlist on this Mac (`NXAsk`).
    case ask(String)

    /// Only a deliberate choice can change a task or file a meeting.
    var allowsDefault: Bool {
        switch self {
        case .action, .moveTo, .fileMeeting, .command(.undo), .section(_, _, true): false
        default: true
        }
    }

    var id: String {
        switch self {
        case let .task(hit), let .note(hit), let .list(hit): "hit:\(hit.id)"
        case let .showAll(query, _): "all:\(query)"
        case let .action(action): "action:\(action.rawValue)"
        case let .moveTo(id, _): "move:\(id)"
        case let .fileMeeting(id, _): "file:\(id?.uuidString ?? "list")"
        case let .go(route, title, _): "go:\(route.savedValue ?? title)"
        case let .section(id, _, delete): "section:\(id):\(delete)"
        case let .command(command): "command:\(command.rawValue)"
        case .ask: "ask"
        }
    }
}

/// What the shared commands' words and enabled states read: the tasks they
/// act on and the window's state, once per menu update or palette draw.
@MainActor
struct NXCommandState {
    var targets: [Block] = []
    var canSchedule = false
    var canPlan = false
    /// Every target is done (or finishing): Done reads Reopen.
    var reopens = false
    /// Every target is flagged: Flag reads Unflag.
    var unflags = false
    /// The one target can start work, so Focus.
    var canFocus = false
    var onInbox = false
    /// The one target's details are already open: Return and ⌘↩ do the
    /// card's other things, so Open Details names no key.
    var inspectsTarget = false
    var groupsTodayByList = false
    var todayFlaggedOnly = false
    var showsDoneToday = true
    var showsSchedule = false
    var showsCompleted = false
    var recordsMeeting = false
    var showsShortcuts = false
    var canUndo = false
    /// The agent the targets can be handed to. Nil when none can go, and while the feature is off.
    var handsTo: String?
    enum DirectHandoff { case start, resume }
    var directHandoff: DirectHandoff?

    init(targets: [Block] = []) { self.targets = targets }

    init(env: AppEnvironment, targets: [Block]) {
        let workbench = env.workbench
        self.targets = targets
        canSchedule = workbench.canSchedule(targets)
        canPlan = workbench.canPlan(targets)
        reopens = !targets.isEmpty && targets.allSatisfy(workbench.isDoneOrClosing)
        unflags = !targets.isEmpty && targets.allSatisfy(\.isFlagged)
        canFocus = targets.count == 1 && env.calendar.validWorkTask(WorkTaskReference(targets[0])) != nil
        onInbox = env.navigator.route == .inbox
        inspectsTarget = targets.count == 1 && workbench.inspectedTaskID == targets[0].id
        groupsTodayByList = workbench.groupsTodayByList
        todayFlaggedOnly = workbench.todayFlaggedOnly
        showsDoneToday = !workbench.todayHidesDone
        showsSchedule = workbench.showsTodaySchedule
        showsCompleted = env.settings.showsCompletedTasks
        recordsMeeting = workbench.meeting.isActive
        showsShortcuts = env.isShowingShortcuts
        canUndo = workbench.undoLabel != nil
        let handoffs = env.handoffs
        if targets.count == 1, let task = targets.first, env.prefersDraft(task) {
            directHandoff = handoffs.hasDraft(task.id) ? .resume : .start
        }
        if handoffs.isOn, !handoffs.agents.isEmpty, targets.contains(where: { handoffs.refusal($0) == nil }) {
            handsTo = handoffs.agent(for: targets.first).name
        }
    }
}

/// What can be done with the selected task, in ⌘K and the Task menu alike:
/// its words (Title Case in the menu bar, sentence case in ⌘K), its single
/// key on the page, its menu key and when it can run, defined once.
enum NXCommandAction: String, CaseIterable {
    case done, flag, today, tonight, tomorrow, someday, changeDate, clearDate, deadline
    case planToday, findSlot, startFocus, handOff, handOffHow, moveToList, openDetails, openInWindow, trash
    case snooze, snoozeWeek

    /// The ones ⌘K lists with nothing typed, in its order; the rest wait
    /// to be typed.
    static let listed: [NXCommandAction] = [.done, .flag, .today, .tomorrow, .someday, .changeDate, .deadline,
                                            .planToday, .startFocus, .handOff, .moveToList]

    /// The ones listed under what a search finds, as MacCommand draws them.
    static let withResults: [NXCommandAction] = [.changeDate, .planToday, .moveToList]

    func menuTitle(_ state: NXCommandState) -> String {
        switch self {
        case .done: state.reopens ? "Reopen" : "Mark as Done"
        case .flag: state.unflags ? "Unflag" : "Flag"
        case .today: "Today"
        case .tonight: "Tonight"
        case .tomorrow: "Tomorrow"
        case .someday: "Someday"
        case .changeDate: "Change Date…"
        case .clearDate: "Clear Date"
        case .deadline: "Deadline…"
        case .planToday: "Plan for Today"
        case .findSlot: "Find a Slot"
        case .startFocus: "Start Focus"
        case .handOff: state.directHandoff.map { $0 == .resume ? "Open Handoff" : "Hand Off…" } ?? "Hand to \(state.handsTo ?? "an Agent")"
        case .handOffHow: state.directHandoff == nil ? "Hand Off…" : "Work in a Project…"
        case .moveToList: "Move to List…"
        case .openDetails: "Open Details"
        case .openInWindow: "Open in New Window"
        case .trash: "Move to Trash"
        case .snooze: "Snooze Until Tomorrow"
        case .snoozeWeek: "Snooze Until Next Week"
        }
    }

    /// Its name in ⌘K and ⌘/: the menu's words in sentence case.
    func title(_ state: NXCommandState = NXCommandState()) -> String {
        switch self {
        case .done: state.reopens ? "Reopen" : "Mark as done"
        case .changeDate: "Change date…"
        case .clearDate: "Clear date"
        case .planToday: "Plan for today"
        case .findSlot: "Find a slot"
        case .handOff: state.directHandoff.map { $0 == .resume ? "Open handoff" : "Hand off…" } ?? "Hand to \(state.handsTo ?? "an agent")"
        case .handOffHow: state.directHandoff == nil ? "Hand off, and say how…" : "Work in a project…"
        case .moveToList: "Move to list…"
        case .openDetails: "Open details"
        case .openInWindow: "Open in new window"
        case .snooze: "Snooze until tomorrow"
        case .snoozeWeek: "Snooze until next week"
        default: menuTitle(state)
        }
    }

    /// What it does, where its name doesn't say it all.
    var help: String? {
        switch self {
        case .planToday: "Adds it to today and keeps its date"
        case .deadline: "The day it must be done by"
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .done: "checkmark.circle"
        case .flag: "flag"
        case .today: "star"
        case .tonight: "moon.stars"
        case .tomorrow: "sunrise"
        case .someday: "moon"
        case .changeDate: "calendar"
        case .clearDate: "calendar.badge.minus"
        case .deadline: "calendar.badge.exclamationmark"
        case .planToday: "clock"
        case .findSlot: "sparkles"
        case .startFocus: "play"
        case .handOff, .handOffHow: "arrowshape.turn.up.right"
        case .moveToList: "folder"
        case .openDetails: "sidebar.right"
        case .openInWindow: "macwindow"
        case .trash: "trash"
        case .snooze, .snoozeWeek: "moon.zzz"
        }
    }

    /// The key that does it on the page, as ⌘K shows it, or the menu's: E
    /// only completes, so Reopen names ⌘D; on the Inbox Return files, so
    /// Open Details names ⌘↩, and none once the details are open.
    func key(_ state: NXCommandState) -> String {
        switch self {
        case .done: state.reopens ? menuShortcut?.display ?? "" : "E"
        case .flag: "F"
        case .today: "T"
        case .tomorrow: "M"
        case .changeDate: "D"
        case .planToday: "P"
        case .handOff: "H"
        case .handOffHow: "⇧H"
        case .moveToList: "L"
        case .openDetails: state.inspectsTarget ? "" : state.onInbox ? menuShortcut?.display ?? "" : "↩"
        case .openInWindow: "⇧⌘↩"
        case .trash: "⌫"
        case .snooze: "S"
        case .snoozeWeek: "⇧S"
        default: menuShortcut?.display ?? ""
        }
    }

    /// The menu bar's key equivalent. The single keys stay off the menu, as
    /// a menu key would fire while typing; these carry ⌘ for the same reason.
    var menuShortcut: KeyboardShortcut? {
        switch self {
        case .done: KeyboardShortcut("d", modifiers: .command)
        case .today: KeyboardShortcut("t", modifiers: [.command, .shift])
        case .tomorrow: KeyboardShortcut("m", modifiers: [.command, .shift])
        case .changeDate: KeyboardShortcut("d", modifiers: [.command, .shift])
        case .clearDate: KeyboardShortcut("d", modifiers: [.command, .option, .shift])
        case .openDetails: KeyboardShortcut(.return, modifiers: .command)
        case .openInWindow: KeyboardShortcut(.return, modifiers: [.command, .shift])
        default: nil
        }
    }

    /// Whether it can run on the state's targets: a date only while one can
    /// have one, Plan only on open tasks, one task's own only on one.
    func isEnabled(_ state: NXCommandState) -> Bool {
        guard !state.targets.isEmpty else { return false }
        switch self {
        case .today, .tonight, .tomorrow, .someday, .changeDate, .clearDate, .deadline: return state.canSchedule
        case .planToday, .findSlot: return state.canPlan
        case .startFocus: return state.canFocus
        case .handOff: return state.directHandoff != nil || state.handsTo != nil
        case .handOffHow: return state.handsTo != nil
        case .openDetails, .openInWindow: return state.targets.count == 1
        case .snooze, .snoozeWeek: return state.onInbox
        case .done, .flag, .moveToList, .trash: return true
        }
    }

    var isDestructive: Bool { self == .trash }
}

/// The app's own commands, in ⌘K and the menu bar alike, defined once as
/// the task's actions are.
enum NXAppCommand: String, CaseIterable {
    case groupTodayByList, showOnlyFlagged, showDoneToday, schedule, showCompleted
    case newList, recordMeeting, changes, shortcuts, newTask, undo

    func menuTitle(_ state: NXCommandState) -> String {
        switch self {
        case .groupTodayByList: "Group Today by List"
        case .showOnlyFlagged: "Show Only Flagged"
        case .showDoneToday: "Show Done Today"
        case .schedule: state.showsSchedule ? "Hide Schedule" : "Show Schedule"
        case .showCompleted: "Show Completed Tasks"
        case .newTask: "New Task…"
        case .undo: "Undo Last Change"
        case .newList: "New List"
        case .recordMeeting: state.recordsMeeting ? "Stop Recording Meeting" : "Record Meeting"
        case .changes: "Changes"
        case .shortcuts: state.showsShortcuts ? "Hide Keyboard Shortcuts" : "Show Keyboard Shortcuts"
        }
    }

    /// Its name in ⌘K and ⌘/: the menu's words in sentence case.
    func title(_ state: NXCommandState = NXCommandState()) -> String {
        switch self {
        case .groupTodayByList: "Group Today by list"
        case .showOnlyFlagged: "Show only flagged"
        case .showDoneToday: "Show done today"
        case .schedule: state.showsSchedule ? "Hide schedule" : "Show schedule"
        case .showCompleted: "Show completed tasks"
        case .newTask: "New task…"
        case .undo: "Undo last change"
        case .newList: "New list"
        case .recordMeeting: state.recordsMeeting ? "Stop recording meeting" : "Record meeting"
        case .changes: "Changes"
        case .shortcuts: "Keyboard shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .groupTodayByList: "square.stack"
        case .showOnlyFlagged: "flag"
        case .showDoneToday: "checkmark.circle"
        case .schedule: "sidebar.right"
        case .showCompleted: "checklist.checked"
        case .newTask: "plus.circle"
        case .undo: "arrow.uturn.backward"
        case .newList: "plus"
        case .recordMeeting: "waveform"
        case .changes: "clock.arrow.circlepath"
        case .shortcuts: "keyboard"
        }
    }

    var menuShortcut: KeyboardShortcut? {
        switch self {
        case .schedule: KeyboardShortcut("s", modifiers: [.option, .command])
        case .newTask: KeyboardShortcut("n", modifiers: .command)
        case .undo: KeyboardShortcut("z", modifiers: .command)
        case .newList: KeyboardShortcut("n", modifiers: [.command, .shift])
        case .shortcuts: KeyboardShortcut("/", modifiers: .command)
        default: nil
        }
    }

    var key: String { menuShortcut?.display ?? "" }

    /// A toggle's state, for its tick; nil for a command.
    func isOn(_ state: NXCommandState) -> Bool? {
        switch self {
        case .groupTodayByList: state.groupsTodayByList
        case .showOnlyFlagged: state.todayFlaggedOnly
        case .showDoneToday: state.showsDoneToday
        case .showCompleted: state.showsCompleted
        default: nil
        }
    }

    /// More words it's found by than its title: Changes by "history".
    var searchWords: [String] {
        switch self {
        case .groupTodayByList: ["group", "view"]
        case .showOnlyFlagged: ["filter", "view"]
        case .showDoneToday: ["completed", "view"]
        case .schedule: ["calendar", "view"]
        case .showCompleted: ["done", "view"]
        case .recordMeeting: ["notes"]
        case .changes: ["history", "edits"]
        case .shortcuts: ["keys", "help"]
        default: []
        }
    }

    /// Runs it, as its menu item does: Today's toggles go to Today to show
    /// what they changed, as Show Schedule does.
    @MainActor
    func run(env: AppEnvironment) {
        let workbench = env.workbench
        if [.groupTodayByList, .showOnlyFlagged, .showDoneToday, .schedule].contains(self), env.navigator.route != .today {
            workbench.go(.today)
        }
        switch self {
        case .groupTodayByList: workbench.groupsTodayByList.toggle()
        case .showOnlyFlagged: workbench.todayFlaggedOnly.toggle()
        case .showDoneToday: workbench.todayHidesDone.toggle()
        case .schedule: workbench.showsTodaySchedule.toggle()
        case .showCompleted: env.settings.showsCompletedTasks.toggle()
        case .newTask: env.presentTaskCapture()
        case .undo: workbench.undoLast()
        case .newList: workbench.createList()
        case .recordMeeting: if workbench.meeting.isActive { workbench.meeting.stop() } else { workbench.meeting.start() }
        case .changes: workbench.showsChanges = true
        case .shortcuts: env.showShortcuts()
        }
    }
}

extension KeyboardShortcut {
    /// "⇧⌘N", as a menu writes it.
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case .return: text += "↩"
        case .space: text += "Space"
        default: text += String(key.character).uppercased()
        }
        return text
    }
}

/// The places ⌘K goes to, in the sidebar's order, then Settings.
enum NXPlaces {
    static let listed: [AppRoute] = [.today, .inbox, .thisWeek, .calendar, .lists, .activity, .trash, .settings]
    /// Additional periods and completed tasks are found by typing.
    static let typed: [AppRoute] = [.thisMonth, .someday, .done]

    static func title(_ route: AppRoute) -> String {
        switch route {
        case .today: "Today"
        case .calendar: "Calendar"
        case .inbox: "Inbox"
        case .lists: "Lists"
        case .activity: "Activity"
        case .handoffs: "Agents"
        case .trash: "Trash"
        case .settings: "Settings"
        case .thisWeek: "Upcoming"
        case .thisMonth: "This month"
        case .someday: "Someday"
        case .done: "Done"
        case .list, .label, .query: ""
        }
    }

    static func symbol(_ route: AppRoute) -> String {
        switch route {
        case .today: "circle.dashed"
        case .calendar: "calendar"
        case .inbox: "tray"
        case .lists: "square.2.layers.3d"
        case .activity: "square.grid.2x2"
        case .handoffs: "person.2"
        case .trash: "trash"
        case .settings: "gearshape"
        case .thisWeek: "arrow.forward.circle"
        case .thisMonth: "calendar"
        case .someday: "moon"
        case .done: "checkmark"
        case .list: "square.2.layers.3d"
        case .label: "tag"
        case .query: "magnifyingglass"
        }
    }

    /// Its key: ⌘1–⌘5, Settings' ⌘,.
    static func key(_ route: AppRoute) -> String {
        route == .settings ? "⌘," : route.commandKey
    }
}

struct NXCommandSection: Identifiable {
    let title: String
    let items: [NXCommandItem]
    var id: String { title }
}

/// The palette and its full page share the same task scope. A list name
/// alone can also be a literal match. A date, flag, label or status is a filter.
struct NXTaskSearch {
    let text: String
    let query: TaskQuery
    let filter: TaskQuery.Filter
    let title: String
    let slots: [PlannedBlock]

    init(_ text: String, library: NextLibrary, slots: [PlannedBlock] = []) {
        self.slots = slots
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        query = TaskQuery(lists: library.lists, labels: library.labels, readsStatus: true)
        let parsed = query.parse(self.text)
        filter = parsed.filter
        let words = parsed.segments.compactMap { segment -> String? in
            if let id = segment.listID { return library.list(id)?.displayTitle }
            if let id = segment.labelID, let label = library.label(id) { return "#\(label.name)" }
            return segment.text.allSatisfy(\.isWhitespace) ? nil : segment.text
        }
        let name = words.joined(separator: filter.lists.isEmpty ? " " : " · ")
        title = name.prefix(1).uppercased() + name.dropFirst()
    }

    var allowsLiteral: Bool {
        filter.due.isEmpty && filter.flags.isEmpty && filter.labels.isEmpty && filter.status.isEmpty
    }

    /// The flag words kept only for old queries; "flagged" is the app's.
    static let oldFlagWords: Set<String> = ["high", "starred"]

    private var saysOnlyOldFlagWords: Bool {
        filter.due.isEmpty && filter.labels.isEmpty && filter.status.isEmpty && !filter.flags.isEmpty
            && filter.flags.allSatisfy { Self.oldFlagWords.contains($0.lowercased()) }
    }

    /// Whether what's typed also finds tasks by their words, in ⌘K's preview
    /// and on its Show all page alike: with no filter word, or only old ones.
    var findsWords: Bool { allowsLiteral || saysOnlyOldFlagWords }

    func scoped(_ tasks: [Block], now: Date) -> [Block] {
        guard !allowsLiteral || !filter.lists.isEmpty else { return [] }
        // Find includes completed tasks with "done". Here it asks for only those tasks.
        let pool = filter.status.isEmpty ? tasks : tasks.filter(\.isCompleted)
        return query.apply(text, to: pool, now: now, slots: slots)
    }

    func hits(_ literal: [SearchHit], library: NextLibrary) -> [SearchHit] {
        guard !text.isEmpty else { return [] }
        // A filter word drops literal task matches, except the old flag words
        // the app no longer shows ("high", "starred"): typed now, they're more
        // likely words of a title, so "high" still finds "High school forms".
        let kept = findsWords ? literal
            : literal.filter { $0.symbol != "circle" && $0.symbol != "checkmark.circle" }
        return kept + scoped(library.tasks, now: .now).map { task in
            SearchHit(id: .block(task.id), title: task.displayTitle, context: library.list(task.listID)?.displayTitle ?? "", snippet: "",
                      symbol: task.isCompleted ? "checkmark.circle" : "circle", field: .text,
                      dueDate: task.dueDate, deadline: task.isCompleted ? nil : task.deadline)
        }
    }

    func groups(tasks: [Block], library: NextLibrary, now: Date) -> [NXGroup] {
        let ids = Set(scoped(tasks, now: now).map(\.id))
        let lists = library.lists + (findsWords ? library.archived : [])
        let pool = tasks + (findsWords ? library.archived.flatMap { library.tasks(in: $0.id) } : [])
        let rows = pool.filter { task in
            ids.contains(task.id) || (findsWords && (SearchProjection.matches(task.text, text) || SearchProjection.matches(task.note, text)))
        }
        let byList = Dictionary(grouping: rows, by: \.listID)
        let groups = lists.compactMap { list -> NXGroup? in
            guard let matches = byList[list.id] else { return nil }
            return NXGroup(id: "query-\(list.id)", title: list.displayTitle, glyph: list, rows: matches)
        }
        return groups.isEmpty ? [NXGroup(id: "query", rows: [], showHead: false, emptyText: "No matching tasks.")] : groups
    }
}

@MainActor
enum NXCommandPanel {
    /// The panel's sections for what's typed: in Move to list…, the lists;
    /// otherwise the matching tasks (open first), notes and lists, what can
    /// be done with the selected task, the places and the commands.
    static func sections(env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) -> [NXCommandSection] {
        let workbench = env.workbench
        let selected = selectedTasks(env)
        let state = NXCommandState(env: env, targets: selected)
        // A meeting's notes waiting in the Inbox, on show: where they can be filed.
        var filing: [(id: UUID, title: String)]?
        if case let .list(id) = env.navigator.route, let meeting = env.store.list(id: id), meeting.waitsInInbox,
           meeting.meeting != nil {
            filing = library.lists.filter { !$0.isSystemInbox && $0.id != id && !$0.waitsInInbox }.map { ($0.id, $0.displayTitle) }
        }
        let labels = library.labels.map { (route: AppRoute.label($0.id), title: "#\($0.name)") }
        let search = NXTaskSearch(workbench.searchQuery, library: library, slots: env.calendar.visibleBlocks)
        let hits = search.hits(NXSearch.hits(overlays.search, workbench: workbench), library: library)
        return sections(hits: hits,
                        query: workbench.searchQuery, picksList: workbench.commandPicksList, state: state,
                        lists: library.lists.map { ($0.id, $0.displayTitle) }, currentListIDs: Set(selected.compactMap(\.listID)),
                        labels: labels, sidebarSections: library.sections, meetingFiling: filing,
                        asks: AskOpenlist.isAvailable(), showsHandoffs: env.showsAgents)
    }

    /// The sections for `hits` found for `query`, with `state`'s tasks
    /// selected on the page beneath, or in Move to list… the `lists` that
    /// aren't the one the selected task is already in. Where Openlist
    /// `asks`, what's typed can be asked: first when it reads as a question,
    /// last otherwise.
    static func sections(hits: [SearchHit], query: String, picksList: Bool, state: NXCommandState,
                         lists: [(id: UUID, title: String)], currentListIDs: Set<UUID>,
                         labels: [(route: AppRoute, title: String)] = [],
                         sidebarSections: [SidebarSection] = [], meetingFiling: [(id: UUID, title: String)]? = nil,
                         asks: Bool = false, showsHandoffs: Bool = false) -> [NXCommandSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if picksList {
            let choices = lists.filter { !currentListIDs.contains($0.id) || currentListIDs.count > 1 }
                .filter { needle.isEmpty || $0.title.localizedStandardContains(needle) }
            return choices.isEmpty ? [] : [NXCommandSection(title: "Move to", items: choices.map { .moveTo($0.id, $0.title) })]
        }
        func named(_ words: [String]) -> Bool { words.contains { $0.localizedStandardContains(needle) } }
        var sections: [NXCommandSection] = []
        // A task the words found and search found too is listed once.
        var seen = Set<SearchHit.ID>()
        let unique = hits.filter { seen.insert($0.id).inserted }
        let tasks = unique.filter { $0.symbol == "circle" } + unique.filter { $0.symbol == "checkmark.circle" }
        let listHits = unique.filter { $0.symbol == "square.2.layers.3d" }
        let notes = unique.filter { !["circle", "checkmark.circle", "square.2.layers.3d"].contains($0.symbol) }
        if !tasks.isEmpty {
            var rows = tasks.prefix(6).map(NXCommandItem.task)
            if tasks.count > rows.count { rows.append(.showAll(needle, tasks.count)) }
            sections.append(NXCommandSection(title: "Tasks", items: rows))
        }
        if !notes.isEmpty { sections.append(NXCommandSection(title: "Notes", items: notes.prefix(4).map { .note($0) })) }
        if !listHits.isEmpty { sections.append(NXCommandSection(title: "Lists", items: listHits.prefix(3).map { .list($0) })) }
        // File Meeting, for the meeting on show that waits in the Inbox: all
        // its places with nothing typed or for the start of "file" or
        // "meeting", else the lists a word of whose name starts as typed. Two
        // letters at least, so a letter or two inside a word floods nothing.
        if let meetingFiling {
            let places: [NXCommandItem] = [.fileMeeting(nil, "Keep as a List")] + meetingFiling.map { .fileMeeting($0.id, $0.title) }
            let words = needle.lowercased()
            let asked = needle.isEmpty || words.count >= 2 && ["file", "meeting", "file meeting"].contains { $0.hasPrefix(words) }
            let shown = asked ? places : words.count < 2 ? [] : places.filter { place in
                guard case let .fileMeeting(_, title) = place else { return false }
                let name = title.lowercased()
                return name.hasPrefix(words) || name.split(separator: " ").contains { $0.hasPrefix(words) }
            }
            if !shown.isEmpty { sections.append(NXCommandSection(title: "File Meeting", items: shown)) }
        }
        // What can be done with the selected task: with nothing typed, the
        // listed ones; under what's found, the artboard's three after any
        // the words name; with nothing found, only what the words name, so
        // a search that finds nothing says so rather than offer an
        // unrelated command.
        let offered = NXCommandAction.allCases.filter { $0.isEnabled(state) }
        let actions: [NXCommandAction] = if needle.isEmpty {
            NXCommandAction.listed.filter(offered.contains)
        } else {
            offered.filter { named([$0.title(state), $0.menuTitle(state)]) }
                + (unique.isEmpty ? [] : NXCommandAction.withResults.filter { offered.contains($0) && !named([$0.title(state)]) })
        }
        if !actions.isEmpty {
            let count = state.targets.count
            sections.append(NXCommandSection(title: count == 1 ? "With the selected task" : "With the \(count) selected tasks",
                                             items: actions.map { .action($0) }))
        }
        let destinations = NXPlaces.listed + (showsHandoffs ? [AppRoute.handoffs] : [])
        let places = (destinations + (needle.isEmpty ? [] : NXPlaces.typed)).map { ($0, NXPlaces.title($0)) }
            + (needle.isEmpty ? [] : labels.map { ($0.route, $0.title) })
        let go = places.compactMap { route, title -> NXCommandItem? in
            if needle.isEmpty || named([title, "Go to \(title)"]) {
                return .go(route, title, currentPeriod: route == .thisMonth)
            }
            if route == .handoffs && named(["Hand off", "Handoffs", "ChatGPT", "Codex", "Dots", "Claude Code", "T3 Code"]) {
                return .go(route, title, currentPeriod: false)
            }
            if route == .thisWeek && named(["This week", "Go to this week"]) {
                return .go(route, PlanningPeriod.week.title, currentPeriod: true)
            }
            return nil
        }
        if !go.isEmpty { sections.append(NXCommandSection(title: "Go to", items: go)) }
        var commands = NXAppCommand.allCases.filter { command in
            if needle.isEmpty { return command != .newTask && command != .undo }
            if command == .undo && !state.canUndo { return false }
            return named([command.title(state), command.menuTitle(state)] + command.searchWords)
        }.map(NXCommandItem.command)
        if !needle.isEmpty {
            for section in sidebarSections {
                let name = NXFormat.quoted(section.displayTitle)
                let rename = "Rename section \(name)…"
                let delete = "Delete section \(name)"
                if named([rename]) { commands.append(.section(section.id, rename, delete: false)) }
                if !section.isDefault && named([delete]) { commands.append(.section(section.id, delete, delete: true)) }
            }
        }
        if !commands.isEmpty { sections.append(NXCommandSection(title: "Commands", items: commands)) }
        if let offer = NXAsk.offer(needle, available: asks) {
            let ask = NXCommandSection(title: "Openlist", items: [.ask(needle)])
            if offer == .first { sections.insert(ask, at: 0) } else { sections.append(ask) }
        }
        // Lift the whole section, keeping its heading and a single copy of each row.
        if !needle.isEmpty {
            func matches(_ name: String) -> Bool {
                name.localizedCaseInsensitiveCompare(needle) == .orderedSame
                    || (name.hasSuffix("…") && String(name.dropLast()).localizedCaseInsensitiveCompare(needle) == .orderedSame)
            }
            func exact(_ item: NXCommandItem) -> Bool {
                switch item {
                case let .go(_, title, _), let .section(_, title, _): matches(title)
                // A list typed by its whole name is where Return goes, before its tasks.
                case let .list(hit): matches(hit.title)
                case let .command(command): matches(command.title(state)) || matches(command.menuTitle(state))
                default: false
                }
            }
            if let index = sections.firstIndex(where: { section in section.items.contains { exact($0) } }) {
                let section = sections.remove(at: index)
                let ordered = section.items.filter { exact($0) } + section.items.filter { !exact($0) }
                sections.insert(NXCommandSection(title: section.title, items: ordered), at: 0)
            }
        }
        return sections
    }

    static func highlighted(in items: [NXCommandItem], choice: String?) -> NXCommandItem? {
        if let choice { return items.first { $0.id == choice } }
        // In Move to list… the lists are what was asked for: the first is it.
        let picksList = items.allSatisfy { if case .moveTo = $0 { true } else { false } }
        guard let first = items.first, first.allowsDefault || picksList else { return nil }
        return first
    }

    static func items(env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) -> [NXCommandItem] {
        sections(env: env, library: library, overlays: overlays).flatMap(\.items)
    }

    /// The tasks the page beneath has selected, or focused, or open.
    static func selectedTasks(_ env: AppEnvironment) -> [Block] {
        // Captures being filed by File all aren't there to act on.
        if env.navigator.route == .inbox, env.workbench.isFilingAllCaptures { return [] }
        return env.workbench.targetIDs.compactMap { env.store.block(id: $0) }.filter { $0.isTask && $0.trashID == nil }
    }

    static func run(_ item: NXCommandItem, env: AppEnvironment, library: NextLibrary, overlays: NXOverlayState) {
        let workbench = env.workbench
        // A Return pressed while results were coming is answered by this
        // choice: it mustn't run the first row as well when they arrive.
        overlays.pendingSearchOpen = nil
        switch item {
        case let .task(hit), let .note(hit), let .list(hit):
            NXSearch.open(hit, env: env, library: library, overlays: overlays)
        case let .action(action):
            let ids = selectedTasks(env).map(\.id)
            guard !ids.isEmpty else { return }
            if action == .moveToList {
                workbench.commandPicksList = true
                workbench.searchQuery = ""
                workbench.searchChoice = nil
                return
            }
            if [.openDetails, .openInWindow, .trash].contains(action) { overlays.willNavigate() }
            env.navigator.isSearchOpen = false
            // Once the panel has gone, so a date panel grows from the row and
            // focus lands where the action leaves it.
            DispatchQueue.main.async { perform(action, on: ids, env: env) }
        case let .moveTo(listID, _):
            let ids = selectedTasks(env).map(\.id)
            env.navigator.isSearchOpen = false
            workbench.move(ids, to: listID)
        case let .fileMeeting(parentID, _):
            env.navigator.isSearchOpen = false
            guard case let .list(id) = env.navigator.route, let meeting = env.store.list(id: id) else { return }
            workbench.fileMeeting(meeting, under: parentID.flatMap { env.store.list(id: $0) })
        case let .showAll(text, _):
            overlays.willNavigate()
            env.navigator.isSearchOpen = false
            workbench.go(.query(text))
        case let .go(route, _, current):
            overlays.willNavigate()
            if current, let period = route.planningPeriod {
                workbench.openUpcoming(period)
            } else {
                workbench.goToPlace(route)
            }
        case let .section(id, _, delete):
            guard let section = env.store.allSections().first(where: { $0.id == id }) else { return }
            overlays.willNavigate()
            env.navigator.isSearchOpen = false
            if delete {
                if !section.isDefault { workbench.deleteSection(section) }
            } else {
                DispatchQueue.main.async { workbench.renameSectionInSidebar(id) }
            }
        case let .command(command):
            env.navigator.isSearchOpen = false
            // Undo waits for the field to stop editing, so it takes back the
            // last change to the library, not the words typed into ⌘K.
            if command == .newTask || command == .undo {
                overlays.willNavigate()
                DispatchQueue.main.async { command.run(env: env) }
            } else {
                command.run(env: env)
            }
        case let .ask(question):
            // The answer takes the results' place, under the field.
            workbench.ask.ask(question, tasks: NXAsk.askable(library, slots: env.calendar.visibleBlocks))
        }
    }

    /// Runs a task's action on `ids`, as its key or menu item does.
    static func perform(_ action: NXCommandAction, on ids: [UUID], env: AppEnvironment) {
        let workbench = env.workbench
        guard let first = ids.first else { return }
        // A date panel hangs from the focused row; on the Inbox, under the open capture's card.
        let anchor = NXDatePanelAnchor.row(workbench.focusID.flatMap { ids.contains($0) ? $0 : nil } ?? first)
        let hangsFromRow = env.navigator.route != .inbox
        switch action {
        case .done: workbench.toggleCompletion(ids)
        case .flag: workbench.star(ids)
        case .today: workbench.schedule(ids, offset: 0)
        case .tonight: workbench.scheduleTonight(ids)
        case .tomorrow: workbench.schedule(ids, offset: 1)
        case .someday: if !workbench.setWhen(ids, to: .someday).isEmpty { workbench.selection = [] }
        case .changeDate: workbench.openDatePanel(ids, anchor: anchor, byKey: true, hangsFromRow: hangsFromRow)
        case .clearDate: workbench.schedule(ids, offset: nil)
        case .deadline: workbench.openDatePanel(ids, anchor: anchor, byKey: true, hangsFromRow: hangsFromRow, deadline: true)
        case .planToday: workbench.plan(ids)
        case .findSlot: workbench.fit(ids)
        case .startFocus: workbench.openFocus(on: first)
        case .handOff: env.handOffSelection(ids)
        case .handOffHow: env.handOffSelection(ids, choosing: true)
        case .moveToList: break
        case .openDetails: workbench.inspect(first)
        case .openInWindow: workbench.openInWindow(first)
        case .trash: workbench.trash(ids)
        case .snooze: workbench.snooze(ids, until: Workbench.snoozeDays()[0].day)
        case .snoozeWeek: workbench.snooze(ids, until: Workbench.snoozeDays()[2].day)
        }
    }

    /// What VoiceOver hears for the highlighted row.
    static func spoken(_ item: NXCommandItem, state: NXCommandState = NXCommandState()) -> String {
        switch item {
        case let .task(hit), let .note(hit), let .list(hit): NXSearch.spoken(hit)
        case let .showAll(_, count): "Show all \(count) tasks"
        case let .action(action): action.key(state).isEmpty ? action.title(state) : "\(action.title(state)), \(action.key(state))"
        case let .moveTo(_, title): "Move to \(title)"
        case let .fileMeeting(id, title): id == nil ? title : "File in \(title)"
        case let .go(route, title, current): current || NXPlaces.key(route).isEmpty ? "Go to \(title)" : "Go to \(title), \(NXPlaces.key(route))"
        case let .section(_, title, _): title
        case let .command(command):
            switch command.isOn(state) {
            case true?: "\(command.title(state)), on"
            case false?: "\(command.title(state)), off"
            case nil: command.key.isEmpty ? command.title(state) : "\(command.title(state)), \(command.key)"
            }
        case let .ask(question): "Ask Openlist: \(question)"
        }
    }
}

// MARK: - Layer

/// The panel over the whole window, which it dims; the window under it blurs.
struct NXCommandLayer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let overlays: NXOverlayState

    var body: some View {
        let navigator = env.navigator
        ZStack(alignment: .top) {
            if navigator.isSearchOpen {
                NX.commandScrim
                    .contentShape(Rectangle())
                    .onTapGesture { navigator.isSearchOpen = false }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                NXCommandCard(overlays: overlays)
                    .padding(.top, 120)
                    .padding(.horizontal, 20)
                    .transition(NXMotion.transition(.scale(scale: 0.98, anchor: .top).combined(with: .opacity), style))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(navigator.isSearchOpen)
        .animation(style.slides ? .smooth(duration: 0.18) : NXMotion.fade, value: navigator.isSearchOpen)
    }
}

extension NX {
    /// Over the window under ⌘K: the ground at 55%, black at 50% in dark mode.
    static let commandScrim = dynamicAlpha(light: (0xEEECE9, 0.55), dark: (0x000000, 0.5),
                                           increasedLight: (0xEEECE9, 0.75), increasedDark: (0x000000, 0.7))
    /// The panel's drop, `0 30px 80px rgba(30,30,60,.22)`.
    static let commandShadow = dynamicAlpha(light: (0x1E1E3C, 0.22), dark: (0x000000, 0.6))
}

// MARK: - Card

private struct NXCommandCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let overlays: NXOverlayState
    @Namespace private var well
    @State private var hoveredID: String?
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var workbench = env.workbench
        let session = overlays.search
        let options = NXSearch.options(workbench)
        let sections = NXCommandPanel.sections(env: env, library: library, overlays: overlays)
        let state = NXCommandState(env: env, targets: NXCommandPanel.selectedTasks(env))
        let items = sections.flatMap(\.items)
        let highlighted = NXCommandPanel.highlighted(in: items, choice: workbench.searchChoice)?.id
        let needle = options.needle
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: workbench.commandPicksList ? "folder" : "magnifyingglass")
                    .font(.system(size: NXGlyph.well, weight: .medium))
                    .foregroundStyle(NX.icon)
                    .frame(width: 20)
                TextField(workbench.commandPicksList ? "Move to list…" : "Search or run a command",
                          text: $workbench.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.field))
                    .foregroundStyle(NX.ink)
                    .focused($focused)
                    .onChange(of: workbench.searchQuery) { _, typed in
                        // Typing on moves on from the question: its answer, or the wait, goes.
                        if let asked = workbench.ask.asked, typed.trimmingCharacters(in: .whitespacesAndNewlines) != asked.question {
                            workbench.ask.dismiss()
                        }
                    }
                    .accessibilityLabel(workbench.commandPicksList ? "Move to list" : "Search")
                if !workbench.searchQuery.isEmpty {
                    Button {
                        overlays.pendingSearchOpen = nil
                        workbench.searchQuery = ""
                        focused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: NXGlyph.chip))
                    }
                    .buttonStyle(NXIconButtonStyle(size: 28))
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                    .accessibilityIdentifier("command.clear")
                }
                Button {
                    overlays.pendingSearchOpen = nil
                    env.navigator.isSearchOpen = false
                } label: {
                    NXCap("esc", height: 20)
                        .frame(height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(NXPressable(.dim))
                .help("Close (Esc)")
                .accessibilityLabel("Close")
                .accessibilityIdentifier("command.close")
            }
            .frame(height: 56)
            .padding(.horizontal, 16)
            if let asked = workbench.ask.asked {
                Rectangle().fill(NX.border).frame(height: 1)
                NXAnswerCard(asked: asked, addInstead: {
                    // Into a new-task row where you are, to add with ↵.
                    let question = asked.question
                    env.navigator.isSearchOpen = false
                    DispatchQueue.main.async { workbench.newTask(text: question) }
                }, dismiss: { workbench.ask.dismiss() })
                    .padding(.top, 6)
                    .transition(NXMotion.transition(.opacity.combined(with: .offset(y: 6)), style))
            } else if !sections.isEmpty || !options.needle.isEmpty {
                Rectangle().fill(NX.border).frame(height: 1).padding(.horizontal, 0)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { offset, section in
                            Text(section.title)
                                .font(.system(size: NXType.callout, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.top, offset == 0 ? 6 : 10)
                                .padding(.bottom, 6)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.items) { item in
                                NXCommandRow(item: item, needle: needle, on: item.id == highlighted, state: state)
                                    .background {
                                        if item.id == highlighted {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(NX.ink(0.1))
                                                .selectionIndicator("well", in: well)
                                        } else if item.id == hoveredID {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(NX.ink(0.05))
                                        }
                                    }
                                    .id(item.id)
                                    .onHover { inside in
                                        // Results can move under a stationary pointer while typing.
                                        if inside { hoveredID = item.id }
                                        else if hoveredID == item.id { hoveredID = nil }
                                    }
                                    .onTapGesture { NXCommandPanel.run(item, env: env, library: library, overlays: overlays) }
                                    .accessibilityAction { NXCommandPanel.run(item, env: env, library: library, overlays: overlays) }
                                    .transition(.opacity)
                            }
                        }
                        if sections.isEmpty {
                            Text(footer(session: session, typed: options))
                                .font(.system(size: NXType.body))
                                .foregroundStyle(NX.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    // Track the arrows, but never fly the well across a new set of results.
                    .animation(style.slides ? NXMotion.hover : NXMotion.fade, value: highlighted)
                    .transaction(value: items.map(\.id)) { $0.disablesAnimations = true }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 480)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(NXCommandScroll(id: highlighted))
            }
        }
        .padding(8)
        .frame(width: 640)
        .background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.panel)
                shape.strokeBorder(NX.panelRim, lineWidth: 1)
            }
            .shadow(color: NX.commandShadow, radius: 40, y: 30)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search and commands")
        .accessibilityAddTraits(.isModal)
        .background { NXSearchCorpus(session: session) }
        .onChange(of: options, initial: true) { _, updated in
            overlays.searchUnavailable = nil
            session.update(options: updated)
        }
        .onChange(of: highlighted) { _, id in
            guard let id, let item = items.first(where: { $0.id == id }) else { return }
            AccessibilityNotification.Announcement(NXCommandPanel.spoken(item, state: state)).post()
        }
        // Return pressed before the answer opens its first result once it
        // arrives, unless the query changed in between.
        .onChange(of: NXSearch.isAnswering(session, workbench: workbench)) { _, answering in
            guard !answering, let pending = overlays.pendingSearchOpen else { return }
            overlays.pendingSearchOpen = nil
            guard pending == NXSearch.options(workbench), workbench.searchChoice == nil, env.navigator.isSearchOpen else { return }
            let items = NXCommandPanel.items(env: env, library: library, overlays: overlays)
            if let item = NXCommandPanel.highlighted(in: items, choice: nil) {
                NXCommandPanel.run(item, env: env, library: library, overlays: overlays)
            }
        }
        .animation(NXMotion.state(style), value: workbench.ask.asked)
        .onDisappear {
            session.cancel()
            overlays.pendingSearchOpen = nil
            workbench.commandPicksList = false
            workbench.ask.dismiss()
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onChange(of: workbench.commandPicksList) { _, _ in focused = true }
    }

    private func footer(session: SearchSession, typed: SearchOptions) -> String {
        if let unavailable = overlays.searchUnavailable { return unavailable }
        if env.workbench.commandPicksList { return "No list called “\(typed.needle)”" }
        if session.isSlow || NXSearch.isAnswering(session, workbench: env.workbench) { return "Searching…" }
        return "Nothing matches “\(typed.needle)”"
    }
}

/// Keeps the highlighted row in view as the arrows move it.
private struct NXCommandScroll: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: id) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }
}

/// A row: a task's ring, a note's page, a list's ring or a command's
/// symbol; the words with what matched in bold; where it is and when, or
/// the command's key; ↵ on the highlighted row.
private struct NXCommandRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let item: NXCommandItem
    let needle: String
    let on: Bool
    let state: NXCommandState

    var body: some View {
        HStack(spacing: 12) {
            leading.frame(width: 18, height: 18)
            title
                .font(.system(size: NXType.row))
                .foregroundStyle(isDone ? NX.textSecondary : isDestructive ? NX.deadline : NX.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if case let .task(hit) = item, let day = hit.deadline {
                Text(TaskDeadline.label(day))
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.deadline)
                    .monospacedDigit()
                    .fixedSize()
            }
            if let meta {
                Text(meta)
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 200, alignment: .trailing)
            }
            // A toggle that's on wears a tick; a row with a key, its cap.
            if case let .command(command) = item, command.isOn(state) == true {
                Image(systemName: "checkmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                    .foregroundStyle(NX.ink)
            }
            if let key, !key.isEmpty {
                NXCap(key, height: 20)
            } else if on {
                NXCap("↵", height: 20).transition(.opacity)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NXCommandPanel.spoken(item, state: state))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        // The ring the row hides from VoiceOver, as an action of its own.
        .accessibilityActions {
            if case .task = item, let block {
                Button(block.isCompleted || env.workbench.closing[block.id] != nil ? "Reopen" : "Mark as done") {
                    env.workbench.toggle(block.id)
                }
            }
        }
    }

    private var key: String? {
        switch item {
        case let .action(action): action.key(state)
        case let .go(route, _, current): current ? "" : NXPlaces.key(route)
        case let .command(command): command.key
        default: nil
        }
    }

    private var isDestructive: Bool {
        if case .section(_, _, true) = item { return true }
        if case let .action(action) = item { return action.isDestructive }
        return false
    }

    private var isDone: Bool {
        if case let .task(hit) = item { return hit.symbol == "checkmark.circle" }
        return false
    }

    private var block: Block? {
        switch item {
        case let .task(hit), let .note(hit):
            if case let .block(id) = hit.id { return env.store.block(id: id) }
            return nil
        default: return nil
        }
    }

    @ViewBuilder private var leading: some View {
        switch item {
        case .task:
            if let block {
                NXCheckbox(filled: block.isCompleted || env.workbench.closing[block.id] != nil,
                           closing: env.workbench.closing[block.id], title: block.displayTitle, size: 18, agent: env.handoffs.item(of: block), draft: env.handoffs.draft(of: block)) {
                    if env.handoffs.isAway(block.id) { env.workbench.inspect(block.id) } else { env.workbench.toggle(block.id) }
                }
            } else {
                Circle().strokeBorder(NX.openRing, lineWidth: 1.5)
            }
        case .showAll:
            Image(systemName: "magnifyingglass").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case .note:
            Image(systemName: "doc.text").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case let .list(hit):
            if case let .list(id) = hit.id, let list = library.list(id) { NXListIcon(list: list) }
            else { Image(systemName: "square.2.layers.3d").font(.system(size: NXGlyph.row)).foregroundStyle(NX.icon) }
        case let .moveTo(id, _):
            if let list = library.list(id) { NXListIcon(list: list) }
        case let .fileMeeting(id, _):
            if let id, let list = library.list(id) { NXListIcon(list: list) }
            else { Image(systemName: "folder").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon) }
        case let .action(action):
            Image(systemName: action.symbol).font(.system(size: NXGlyph.bar))
                .foregroundStyle(action.isDestructive ? NX.deadline : NX.icon)
        case let .go(route, _, _):
            Image(systemName: NXPlaces.symbol(route)).font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case let .section(_, _, delete):
            Image(systemName: delete ? "folder.badge.minus" : "pencil").font(.system(size: NXGlyph.bar))
                .foregroundStyle(delete ? NX.deadline : NX.icon)
        case let .command(command):
            Image(systemName: command.symbol).font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        case .ask:
            Image(systemName: "sparkle").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
        }
    }

    private var title: Text {
        switch item {
        case let .task(hit), let .note(hit), let .list(hit): Text(Self.bolded(hit.title, needle: needle))
        case let .showAll(_, count): Text("Show all \(count)")
        case let .action(action): Text(Self.bolded(action.title(state), needle: needle))
        case let .go(_, name, _): Text(Self.bolded(name, needle: needle))
        case let .moveTo(_, name): Text(Self.bolded(name, needle: env.workbench.searchQuery))
        case let .fileMeeting(id, name): Text(Self.bolded(id == nil ? name : "File in \(name)", needle: needle))
        case let .section(_, title, _): Text(Self.bolded(title, needle: needle))
        case let .command(command): Text(Self.bolded(command.title(state), needle: needle))
        case let .ask(question): Text("Ask Openlist  \(Text("“\(question)”").foregroundStyle(NX.textSecondary))")
        }
    }

    /// "Home · Today 18:00" for a task, its list for a note.
    private var meta: String? {
        switch item {
        case .task:
            guard let block else { return nil }
            let list = library.list(block.listID)?.displayTitle
            let when = block.when
            let day = when.hasDay || when.isSomeday ? when.label() : nil
            let parts = [list, day].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .note:
            return block.flatMap { library.list($0.listID)?.displayTitle }
        case let .list(hit):
            return hit.context.isEmpty ? nil : hit.context
        default:
            return nil
        }
    }

    /// The words with what was typed in bold, folded as the search folds it.
    static func bolded(_ text: String, needle: String) -> AttributedString {
        var value = AttributedString(text)
        let needle = needle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty,
           let range = value.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
            value[range].font = .system(size: NXType.row, weight: .bold)
        }
        return value
    }
}
