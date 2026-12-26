//
//  NextNewTask.swift
//  openlist
//
//  New task in place (MacNewTask): ⌘N, Space while nothing is being
//  written, or a page's + opens a white card row where you are, under the
//  focused row in its section or at the top of the page, whose task is for
//  that place: today on Today (tonight in Tonight), the list on its page,
//  the Inbox there, the day in view on the Calendar. Its title reads tokens
//  as capture does (`CaptureParse`), each turning secondary over a dotted
//  rule; chips say what they set; Flag, Deadline, Repeat, Add a note (⌘↓)
//  and Say it instead (fn) follow them. ↵ adds and opens the next row, ⇧↵
//  adds and opens the task's details, esc closes it, keeping what's typed
//  for the next. Each page's header has the 36pt + (⌘N) and its foot a
//  quiet line saying how.
//

import AppKit
import SwiftUI

// MARK: - Model

/// Where a new-task row is open, and what its task is for.
struct NXNewTaskPlace: Equatable {
    /// The page it's open on.
    var route: AppRoute
    /// The row it opens under; nil at the top of its page (or, on the
    /// Inbox, at the end of the captures, where a new one lands).
    var after: UUID?
    /// Opened in Today's Tonight: its task is for tonight.
    var tonight = false
    /// The list a task naming none goes to.
    var listID: UUID?
    /// The day a task naming none is planned for.
    var day: Date?
    /// The label page's label, which its task gets.
    var labelID: UUID?
    /// Where the task goes in `listID`'s document.
    var spot: CaptureSpot = .end
    /// The page lists its tasks in their lists' order (Today, a list), so a
    /// task added here shows where the row was, and the next row follows it.
    var followsRows = false
}

/// The row on show. Its id stays as ↵ moves it on to the next row, so the
/// card travels down rather than fading out and in.
struct NXNewTaskRow: Equatable {
    var id = UUID()
    var place: NXNewTaskPlace
}

/// What follows adding the row's task.
enum NXNewTaskNext {
    /// ↵: another empty row, under the task just added.
    case another
    /// ⇧↵: the task's details.
    case details
}

/// What a new-task row types into: the title and note, and what its
/// buttons set besides the typed tokens. One for the window, kept between
/// rows, so esc puts the words aside for the next ⌘N.
@Observable @MainActor
final class NXNewTaskDraft: NXCaptureDraft {
    enum Field { case title, note }

    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    var captureText = "" { didSet { keepPastedAgents(from: oldValue) } }
    var captureReadsAgents: Bool { settings.handsOffTasks }
    var captureListID: UUID?
    var captureLabelID: UUID?
    var spokenTasks: [SpokenTask] = []
    var captureNote = ""
    var captureAssist = CaptureAssist()
    /// The row's own day stands in for an undated task's (`snapshot`).
    var captureForToday: Bool { false }
    /// The day the row is for, and whether it's that day's evening.
    var day: Date?
    var tonight = false
    private var period: PlanningPeriod?
    /// The Flag button's flag, besides a typed `!`.
    var flagged = false
    /// The day set on the date panel's Deadline tab.
    var deadline: Date?
    /// When the date panel planned it, over the row's own day.
    var picked: TaskWhen?
    /// Repeat's choice, unless the text says how it repeats.
    var recurrence: Recurrence?
    /// Which of the card's fields has the keyboard, for the window's keys.
    var field: Field?
    /// Asks the card to put the keyboard in the title (or the note) again.
    var focusRequest = 0
    var focusesNote = false

    init(store: Store, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    /// Nothing written or set: esc or a click away discards the row. A
    /// flag, deadline, day or repeat set before typing is kept.
    var isBlank: Bool {
        captureText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && captureNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !flagged && deadline == nil && picked == nil && recurrence == nil
    }

    /// Aims the draft at `place`, keeping what's written.
    func aim(at place: NXNewTaskPlace) {
        captureListID = place.listID ?? store.inboxList()?.id
        captureLabelID = place.labelID
        day = place.day
        tonight = place.tonight
        period = place.route.planningPeriod
    }

    /// Done with: everything written, and what the buttons set.
    func clear() {
        captureText = ""
        captureNote = ""
        captureAssist = CaptureAssist()
        flagged = false
        deadline = nil
        picked = nil
        recurrence = nil
        focusesNote = false
    }

    var writesNote: Bool { captureAssist.writesNote || !captureNote.isEmpty }

    /// Whether the text plans the task itself: a day, a time, a repeat or Someday.
    func typesWhen(_ parse: CaptureParse) -> Bool {
        parse.schedule != nil
    }

    /// What ↵ saves for `parse`: the row's day (or tonight) unless the text
    /// or the date panel says when; the flag, deadline and repeat the
    /// buttons set; the note.
    func snapshot(_ parse: CaptureParse, now: Date = .now, calendar: Calendar = .current) -> CaptureSnapshot {
        var snapshot = capturePreview(parse)
        place(&snapshot, typed: typesWhen(parse), calendar: calendar)
        if flagged { snapshot.isFlagged = true }
        if let deadline { snapshot.deadline = deadline }
        if snapshot.recurrence == nil, let recurrence {
            snapshot.recurrence = recurrence
            if snapshot.date == nil, !snapshot.isSomeday { snapshot.date = calendar.startOfDay(for: now) }
        }
        return snapshot
    }

    /// A pasted line's task: its own tokens, the row's day and label, and
    /// nothing the buttons set for the typed one.
    func lineSnapshot(_ parse: CaptureParse, calendar: Calendar = .current) -> CaptureSnapshot {
        let screenLabel = captureLabelID.flatMap { store.label(id: $0) }.map { [$0.name.lowercased()] } ?? []
        var snapshot = parse.snapshot(labels: screenLabel)
        place(&snapshot, typed: typesWhen(parse), calendar: calendar, pasted: true)
        return snapshot
    }

    private func place(_ snapshot: inout CaptureSnapshot, typed: Bool, calendar: Calendar, pasted: Bool = false) {
        guard !typed else { return }
        if !pasted, let picked {
            snapshot.date = picked.date
            snapshot.includesTime = picked.includesTime
            snapshot.isEvening = picked.isEvening
            snapshot.isSomeday = picked.isSomeday
        } else if let day {
            snapshot.date = calendar.startOfDay(for: day)
            snapshot.isEvening = tonight
        } else if period == .someday, snapshot.recurrence == nil, pasted || recurrence == nil {
            snapshot.isSomeday = true
        }
    }

    /// Whether ↵ flags it: a typed `!`, or the Flag button.
    func isFlagged(_ parse: CaptureParse) -> Bool { flagged || parse.isFlagged }

    /// The Flag button, and `!`: a typed `!` goes from the text, else the
    /// button's flag turns on or off.
    func toggleFlag() {
        let parse = captureParse()
        if parse.isFlagged {
            remove(parse.marks.filter { $0.kind == .priority }, from: parse)
            flagged = false
        } else {
            flagged.toggle()
        }
    }

    /// Repeat's choice, `nil` for Never: a repeat typed in the text goes
    /// from it, so the choice is what's saved.
    func setRepeat(_ rule: Recurrence?) {
        let parse = captureParse()
        remove(parse.marks.filter { $0.kind == .repeatRule }, from: parse)
        recurrence = rule
    }

    /// How it repeats: as the text says, else as Repeat chose.
    func repeats(_ parse: CaptureParse) -> Recurrence? {
        snapshot(parse).recurrence
    }

    /// The date panel's day or time for the task: what the text said goes
    /// from it, so the chip shows what the panel picked.
    func pick(_ when: TaskWhen) {
        let parse = captureParse()
        remove(parse.marks.filter { [.date, .time].contains($0.kind) }, from: parse)
        picked = when
    }

    /// `marks` out of the text, and the spaces they leave doubled.
    private func remove(_ marks: [CaptureParse.Mark], from parse: CaptureParse) {
        guard !marks.isEmpty else { return }
        var text = parse.text
        // A space typed after the last word, for the next, stays.
        let trailing = text.hasSuffix(" ")
        for mark in marks.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) { text.removeSubrange(mark.range) }
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        captureText = text.isEmpty ? "" : text + (trailing ? " " : "")
    }

    // MARK: Chips

    /// A chip for what the row's tokens and buttons set, in the order the
    /// artboard draws them: the day, the list, labels, the repeat, the
    /// deadline and the estimate.
    struct Chip: Identifiable, Equatable {
        enum Kind: Equatable { case day, list(UUID), label, suggestedLabel, repeatRule, deadline, estimate, agent }
        let id: String
        let kind: Kind
        let label: String
    }

    func chips(now: Date = .now) -> [Chip] {
        let parse = captureParse()
        let snapshot = snapshot(parse, now: now)
        var chips: [Chip] = []
        if typesWhen(parse) || picked != nil || period != nil {
            let when = TaskWhen(date: snapshot.date, includesTime: snapshot.includesTime, isEvening: snapshot.isEvening,
                                isSomeday: snapshot.isSomeday)
            chips.append(Chip(id: "day", kind: .day, label: when.label(now: now)))
        }
        if let listID = parse.listID, let name = parse.listName {
            chips.append(Chip(id: "list", kind: .list(listID), label: name))
        }
        if period != nil, let inherited = captureLabelID.flatMap({ store.label(id: $0) }),
           !parse.labels.contains(inherited.name.lowercased()) {
            chips.append(Chip(id: "suggested-label", kind: .suggestedLabel, label: inherited.name))
        }
        for label in parse.labels {
            chips.append(Chip(id: "label-\(label)", kind: .label, label: label))
        }
        if let agent = parse.first(.agent).flatMap({ HandoffAgent(token: $0.raw) }) {
            chips.append(Chip(id: "agent", kind: .agent, label: "Hand to \(agent.name)"))
        }
        if let recurrence = snapshot.recurrence {
            chips.append(Chip(id: "repeat", kind: .repeatRule, label: recurrence.displayText))
        }
        if let deadline {
            chips.append(Chip(id: "deadline", kind: .deadline, label: TaskDeadline.label(deadline, now: now)))
        }
        if let minutes = parse.estimateMinutes, minutes > 0 {
            chips.append(Chip(id: "estimate", kind: .estimate, label: NXFormat.minutes(minutes)))
        }
        return chips
    }
}

// MARK: - Opening, adding, closing

extension Workbench {
    /// The row, while it's open on the page on show.
    var shownNewTask: NXNewTaskRow? {
        newTaskRow.flatMap { $0.place.route == navigator.route ? $0 : nil }
    }

    /// Where a row opened now goes, and what its task is for; nil on a page
    /// with no tasks to add among (Lists, Activity, Trash, Work, Settings,
    /// a meeting's notes).
    func newTaskPlace(now: Date = .now, calendar: Calendar = .current) -> NXNewTaskPlace? {
        let route = navigator.route
        let today = calendar.startOfDay(for: now)
        let inboxID = store.inboxList()?.id
        // Under the focused row, or the last one selected.
        let anchorID = focusID.flatMap { visibleIDs.contains($0) ? $0 : nil } ?? visibleIDs.last(where: selection.contains)
        let anchor = anchorID.flatMap { store.block(id: $0) }.flatMap { $0.isTask && $0.trashID == nil ? $0 : nil }
        func listPage(_ listID: UUID) -> NXNewTaskPlace {
            guard let anchor, anchor.listID == listID else {
                return NXNewTaskPlace(route: route, listID: listID, spot: .start, followsRows: true)
            }
            return NXNewTaskPlace(route: route, after: anchor.id, listID: listID, spot: .after(anchor.id), followsRows: true)
        }
        switch route {
        case .today:
            // Under a row, in its list, after it; at the top, in the Inbox's
            // first line, which Today lists first.
            guard let anchor, let listID = anchor.listID, let list = store.list(id: listID), !list.isEffectivelyArchived else {
                return NXNewTaskPlace(route: route, listID: inboxID, day: today, spot: .start, followsRows: true)
            }
            let tonight = anchor.isEvening && anchor.dueDate.map { calendar.isDate($0, inSameDayAs: now) } == true
            return NXNewTaskPlace(route: route, after: anchor.id, tonight: tonight, listID: listID, day: today,
                                  spot: .after(anchor.id), followsRows: true)
        case let .list(id):
            guard let list = store.list(id: id), list.meeting == nil, !list.isEffectivelyArchived else { return nil }
            return listPage(id)
        case .inbox:
            if navigator.documentOwnsEditorCommands, let inboxID { return listPage(inboxID) }
            // The Inbox files oldest first: a new capture joins the end.
            return NXNewTaskPlace(route: route, listID: inboxID)
        case .thisWeek, .thisMonth, .someday:
            guard let period = route.planningPeriod else { return nil }
            let filters = upcomingFilters
            return NXNewTaskPlace(route: route, listID: filters.listID ?? inboxID,
                                  day: filters.captureDay(period: period, now: now, calendar: calendar), labelID: filters.labelID)
        case .calendar:
            // The day in view: today while the week shows it, else its first day.
            let start = calendarStart(now: now)
            let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
            let day = today >= start && today < end ? today : calendar.startOfDay(for: start)
            return NXNewTaskPlace(route: route, listID: inboxID, day: day)
        case let .label(id):
            return NXNewTaskPlace(route: route, listID: inboxID, labelID: id)
        default:
            return nil
        }
    }

    /// File ▸ New Task… (⌘N), Space, a page's + and Ask's "Add as task
    /// instead": a new-task row where you are, or, on a page with nowhere
    /// to put one, Quick capture. `text` is written into it.
    func newTask(text: String? = nil) {
        if gPressedAt != nil { endGoChord() }
        guard let place = newTaskPlace(calendar: settings.calendar) else {
            QuickCapturePanel.shared.show(text.map { QuickCaptureRequest(text: $0) })
            return
        }
        navigator.isSearchOpen = false
        closeDatePanel()
        NXDocumentEditing.end()
        if expandedTaskID != nil { expandedTaskID = nil }
        let draft = newTaskDraft
        draft.aim(at: place)
        if let text { draft.captureText = text }
        draft.focusesNote = false
        // Already open here, it moves, as itself, to where it's asked for.
        let id = shownNewTask?.id ?? UUID()
        hints.record(.row)
        newTaskRow = NXNewTaskRow(id: id, place: place)
        draft.focusRequest += 1
    }

    /// Esc, or a click away: the row closes, discarded when nothing's
    /// written, else kept for the next ⌘N.
    func closeNewTask() {
        if newTaskDraft.isBlank { newTaskDraft.clear() }
        guard newTaskRow != nil else { return }
        if datePanel?.forNewTask == true { closeDatePanel() }
        newTaskRow = nil
    }

    /// ↵ and ⇧↵: the row's task, where the row is, with Undo, then the
    /// next row or the task's details. Nothing but tokens adds nothing.
    @discardableResult
    func addNewTask(then next: NXNewTaskNext) -> Block? {
        guard let row = shownNewTask else { return nil }
        let draft = newTaskDraft
        let parse = draft.captureParse()
        guard !parse.title.isEmpty else { return nil }
        let destination = draft.captureDestinationID(parse)
        guard let block = saveNewTask(draft.snapshot(parse), into: destination, place: row.place, spot: row.place.spot)?.block
        else { return nil }
        let here = shows(block, on: row.place)
        announceAdded([block], here: here)
        let agent = parse.first(.agent).flatMap { HandoffAgent(token: $0.raw) }
        if let agent { handoffs?.handOff([block.id], to: agent) }
        draft.clear()
        switch next {
        case .another:
            // Handed off, it leaves the page, so the row stays where it is.
            let place = agent != nil ? row.place : self.place(after: block, from: row.place)
            draft.aim(at: place)
            newTaskRow = NXNewTaskRow(id: row.id, place: place)
            draft.focusRequest += 1
        case .details:
            newTaskRow = nil
            // Once the row has gone, so the details take over from it.
            DispatchQueue.main.async { [weak self] in self?.inspect(block.id) }
        }
        return block
    }

    /// Text of more than one line pasted into the row: a task a line, each
    /// read for its own tokens, added in order where the row is, as one
    /// Undo. What's typed stays. False when it's a line or less.
    @discardableResult
    func addNewTasks(pasted text: String) -> Bool {
        guard let row = shownNewTask, let lines = CaptureLines.tasks(in: text) else { return false }
        let draft = newTaskDraft
        // Each line is added as ↵ would add it: where the row is, which then
        // follows the task when the page shows it, into Tonight and out.
        var place = row.place
        var added: [Block] = [], opened: [UUID] = []
        for line in lines {
            let parse = CaptureParse(line, parsesDates: settings.parsesNaturalLanguageDates, lists: draft.captureLists,
                                     labels: store.allLabels().map(\.name))
            guard !parse.title.isEmpty else { continue }
            let destination = parse.listID ?? place.listID ?? store.inboxList()?.id
            guard let saved = saveNewTask(draft.lineSnapshot(parse), into: destination, place: place, spot: place.spot,
                                          registers: false) else { break }
            let block = saved.block
            added.append(block)
            opened += saved.opened.filter { !opened.contains($0) }
            place = self.place(after: block, from: place)
            draft.aim(at: place)
        }
        guard !added.isEmpty else { return true }
        hints.record(.paste)
        let lists = Set(added.map(\.listID))
        let name = lists.count == 1 ? store.list(id: added[0].listID)?.displayTitle ?? "Inbox" : "\(lists.count) lists"
        let label = added.count == 1 ? "Added to \(name)" : "Added \(added.count) tasks to \(name)"
        registerCreationUndo(label, taskIDs: added.map(\.id), opened: opened)
        let here = added.allSatisfy { shows($0, on: row.place) }
        snap(label, icon: "plus.circle", tone: .accent, ids: added.map(\.id), showsTray: !here)
        flash(\.fresh, added.map(\.id), for: 1200)
        for listID in lists { pulse(list: listID) }
        // The row follows the last of them on show.
        if place != row.place { newTaskRow = NXNewTaskRow(id: row.id, place: place) }
        return true
    }

    /// Where the row goes once `block` is added from `place`: under it, in
    /// its section (Tonight's when it went there, the day's when it didn't),
    /// on a page that lists its tasks in their lists' order and shows it;
    /// else where it was.
    private func place(after block: Block, from place: NXNewTaskPlace) -> NXNewTaskPlace {
        guard place.followsRows, shows(block, on: place) else { return place }
        var next = place
        next.after = block.id
        next.spot = .after(block.id)
        next.listID = block.listID
        if next.route == .today {
            next.tonight = block.isEvening && block.dueDate.map { Calendar.current.isDateInToday($0) } == true
        }
        return next
    }

    /// Say it instead (fn): the row closes, what's typed kept for ⌘N, and
    /// the voice card files what it hears where the row's task would go:
    /// its list, its day (tonight in Tonight, the Calendar's day in view)
    /// unless a day is said, and the label page's label.
    func sayNewTask() -> NXVoiceDraft.Destination? {
        guard let row = shownNewTask else { return nil }
        var place = row.place
        place.labelID = newTaskDraft.captureLabelID
        closeNewTask()
        return Self.voiceDestination(for: place, inbox: store.inboxList()?.id)
    }

    static func voiceDestination(for place: NXNewTaskPlace, inbox: UUID?) -> NXVoiceDraft.Destination {
        NXVoiceDraft.Destination(listID: place.listID ?? inbox,
                                 forToday: place.day.map { Calendar.current.isDateInToday($0) } ?? false,
                                 labelID: place.labelID, day: place.day, isEvening: place.tonight,
                                 someday: place.route == .someday)
    }

    /// The new task's date panel, anchored to the date or deadline control.
    func openNewTaskDatePanel(deadline: Bool) {
        guard shownNewTask != nil else { return }
        datePanelAnchor = nil
        datePanelSeed = nil
        datePanelHighlight = nil
        hints.record(.date)
        datePanel = NXDatePanelRequest(ids: [], anchor: deadline ? NXNewTaskCard.deadlineAnchor : NXNewTaskCard.dayAnchor,
                                       byKey: false, hangsFromRow: false, picksDeadline: deadline, forNewTask: true)
    }

    /// A day or deadline the date panel picked for the row's task.
    func applyNewTaskDate(_ when: TaskWhen, deadline: Bool) {
        let draft = newTaskDraft
        if deadline { draft.deadline = when.date.map { Calendar.current.startOfDay(for: $0) } } else { draft.pick(when) }
        draft.focusRequest += 1
    }

    /// The row's task saved in `destination`: at `spot` when that's the
    /// row's own list, else at its end, opening a folded heading there.
    /// Returns the task and the folded headings its saving opened, which
    /// its Undo folds again.
    private func saveNewTask(_ snapshot: CaptureSnapshot, into destination: UUID?, place: NXNewTaskPlace, spot: CaptureSpot,
                             registers: Bool = true) -> (block: Block, opened: [UUID])? {
        let spot = destination == place.listID ? spot : .end
        let folded = spot == .end ? destination.map(store.foldedSections(atEndOf:)) ?? [] : []
        let block: Block
        do {
            block = try store.saveCapture(snapshot, destinationID: destination, spot: spot)
        } catch {
            reportFailure("Task wasn’t added. \(error.localizedDescription) What you wrote is still there; try again.")
            return nil
        }
        onScheduleReminders?([block.id])
        let opened = folded.filter { !$0.isCollapsed }.map(\.id)
        if registers {
            let name = store.list(id: block.listID)?.displayTitle ?? "Inbox"
            registerCreationUndo("Added to \(name)", taskIDs: [block.id], opened: opened)
        }
        // The document on show lets go of the rows it drew without the task.
        if navigator.documentListID == block.listID, document?.document.listID == block.listID {
            document?.unfold(toShow: block.id)
        }
        return (block, opened)
    }

    /// The change log's line, and the tray only when the task went
    /// somewhere off the page, with Show; the row lights up as it settles.
    private func announceAdded(_ blocks: [Block], here: Bool) {
        guard let block = blocks.first else { return }
        let list = store.list(id: block.listID)
        let name = list?.displayTitle ?? "Inbox"
        snap("Added to \(name)", icon: "plus.circle", tone: .accent, ids: blocks.map(\.id),
             destination: here || list == nil ? nil : TrayDestination(label: "Show", route: route(for: list!)),
             showsTray: !here)
        flash(\.fresh, blocks.map(\.id), for: 1200)
        pulse(list: block.listID)
    }

    /// Whether the page the row is on lists `block`.
    private func shows(_ block: Block, on place: NXNewTaskPlace) -> Bool {
        switch place.route {
        case .today: (block.isDueOnOrBeforeToday || isPlanned(block)) && (!todayFlaggedOnly || block.isFlagged)
        case let .list(id): block.listID == id
        case .inbox: store.list(id: block.listID)?.isSystemInbox == true
        case let .label(id): block.labelIDs.contains(id)
        case .calendar: block.dueDate != nil
        default: false
        }
    }
}

// MARK: - The card

/// The new-task row (MacNewTask): a white card, radius 16, raised, with the
/// open ring and the 17/500 title, a note line once asked for, then chips
/// for what the tokens set, a hairline, Flag, Deadline, Repeat, Add a note,
/// Say it instead, and "↵ add, next · ⇧↵ add, open". It scales from 0.98
/// and fades in as the rows below part; with Reduce Motion it only fades.
struct NXNewTaskCard: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.colorScheme) private var scheme
    /// Where the page's rows put their ring: the leading inset, its size and
    /// the gap to the title, so the card's ring sits over theirs.
    var inset: CGFloat = 10
    var ring: CGFloat = 18
    var gap: CGFloat = 12
    /// A narrow column (the Calendar's rail): the key hints step aside.
    var compact = false
    /// Where the keyboard is: the title (an AppKit field, `NXNewTaskTitleField`)
    /// or the note.
    @State private var titleFocused = false
    @FocusState private var noteFocused: Bool
    /// Bumped to put the keyboard in the title.
    @State private var titleFocusRequest = 0
    /// How far the title has scrolled to keep the caret in view.
    @State private var scroll: CGFloat = 0
    /// The tokens read as they were last drawn, so a new one gets its wash.
    @State private var readTokens: Set<String> = []
    @State private var freshTokens: Set<String> = []
    @State private var washLevel: Double = 0
    @State private var shown = false

    /// What the page scrolls to, to keep the row in view.
    static let scrollID = "newtask"
    /// The date chip's and the Deadline button's anchors for the date panel.
    static let dayAnchor = "newtask:day"
    static let deadlineAnchor = "newtask:deadline"
    /// The title's 17/500.
    static let titleSize = NXType.title

    var body: some View {
        let workbench = env.workbench
        let draft = workbench.newTaskDraft
        let parse = draft.captureParse()
        let chips = draft.chips()
        let compact = self.compact || narrow
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: gap) {
                Circle()
                    .strokeBorder(NX.openRing, lineWidth: 1.5)
                    .frame(width: ring, height: ring)
                    .accessibilityHidden(true)
                title(parse, draft: draft)
            }
            .frame(minHeight: 30)
            if draft.writesNote {
                note(draft)
                    .padding(.leading, ring + gap)
                    .padding(.top, 2)
                    .transition(NXMotion.transition(.opacity.combined(with: .offset(y: -4)), style))
            }
            NXFlow(spacing: 6, alignment: .center, pinsLastToTrailing: !compact) {
                ForEach(chips) { chip in
                    NXNewTaskChip(chip: chip)
                        .transition(NXMotion.transition(.asymmetric(
                            insertion: .offset(x: -8).combined(with: .opacity),
                            removal: .scale(scale: 0.96).combined(with: .opacity)), style))
                }
                // The hairline between what's set and the buttons, on one line.
                if !chips.isEmpty, !compact {
                    Rectangle().fill(NX.ink(0.1)).frame(width: 1, height: 16).padding(.horizontal, 4)
                        .accessibilityHidden(true)
                }
                buttons(parse, draft: draft)
                if !compact { hints }
            }
            .padding(.leading, ring + gap)
            .padding(.top, 8)
            .animation(NXMotion.state(style), value: chips)
        }
        .padding(EdgeInsets(top: 12, leading: inset, bottom: 10, trailing: 14))
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(NX.rowRaised)
                .shadow(color: NX.edgeShadow, radius: 1, y: 1)
                .shadow(color: NX.cardShadow, radius: 16, y: 12)
        }
        .padding(.vertical, 6)
        // It scales from 0.98 and fades in; with Reduce Motion it only fades.
        .scaleEffect(shown || !style.slides ? 1 : 0.98, anchor: .top)
        .opacity(shown ? 1 : 0)
        .onAppear {
            readTokens = Self.tokens(parse)
            withAnimation(style.slides ? NXMotion.snappy : NXMotion.fade) { shown = true }
            take()
        }
        .onChange(of: draft.focusRequest) { take() }
        .onChange(of: field) { _, field in
            draft.field = field
            if field == .note { draft.focusesNote = true } else if field == .title { draft.focusesNote = false }
            // A click away from an empty row closes it, once the keyboard
            // hasn't simply moved to its other field or the date panel.
            guard field == nil, NSApp.currentEvent.map({ [.leftMouseDown, .rightMouseDown].contains($0.type) }) == true
            else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard draft.field == nil, draft.isBlank, workbench.datePanel?.forNewTask != true,
                      workbench.shownNewTask != nil, NSApp.keyWindow?.firstResponder is NSTextView == false else { return }
                workbench.closeNewTask()
            }
        }
        .onChange(of: Self.tokens(parse)) { old, new in wash(new.subtracting(old)) }
        .onDisappear { draft.field = nil }
        .id(Self.scrollID)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("New task")
    }

    /// Which of its fields has the keyboard.
    private var field: NXNewTaskDraft.Field? {
        noteFocused ? .note : titleFocused ? .title : nil
    }

    /// The keyboard back in the title, or the note when it was there.
    private func take() {
        let draft = env.workbench.newTaskDraft
        DispatchQueue.main.async {
            if draft.focusesNote && draft.writesNote { noteFocused = true } else { titleFocusRequest += 1 }
        }
    }

    // MARK: Title

    /// The field typed into, its text clear, under a copy drawing each
    /// token in the secondary ink over a dotted rule, as MacNewTask's.
    private func title(_ parse: CaptureParse, draft: NXNewTaskDraft) -> some View {
        @Bindable var draft = draft
        let font = Font.system(size: Self.titleSize, weight: .medium)
        let workbench = env.workbench
        return ZStack(alignment: .leading) {
            NXNewTaskTitleField(text: $draft.captureText, font: .systemFont(ofSize: Self.titleSize, weight: .medium),
                                focusRequest: titleFocusRequest,
                                onFocus: { titleFocused = $0 },
                                onLines: { workbench.addNewTasks(pasted: $0) },
                                actions: [("Add Task", { workbench.addNewTask(then: .another) }),
                                          ("Add Task and Open It", { workbench.addNewTask(then: .details) }),
                                          ("Close", { workbench.closeNewTask() })])
            styled(parse)
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .offset(x: -scroll)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: 24)
        .background { NXFieldScroll { scroll = $0 } }
        .clipped()
    }

    /// The typed text with its tokens drawn, or the placeholder.
    private func styled(_ parse: CaptureParse) -> some View {
        guard !parse.text.isEmpty else {
            return Text("New task").foregroundStyle(NX.textQuaternary)
                .textRenderer(NXTokenRenderer(washLevel: washLevel))
        }
        let groups = Self.groups(parse.segments)
        let text = parse.segments.enumerated().reduce(Text(verbatim: "")) { text, item in
            let (index, segment) = item
            guard let group = groups[segment.id] else {
                return Text("\(text)\(Text(verbatim: segment.text).foregroundStyle(NX.ink))")
            }
            // A space between a day and its time is the one phrase's: "fri 10am".
            let owner = segment.kind == nil ? parse.segments[index - 1] : segment
            let kind = owner.kind ?? .date
            let token = Text(verbatim: segment.text).foregroundStyle(NX.textSecondary)
                .customAttribute(NXCaptureToken(segment: group, tone: NX.openRing, wash: wash(kind, parse: parse),
                                                dotted: true, fresh: freshTokens.contains(Self.key(kind, owner.text))))
            return Text("\(text)\(token)")
        }
        return text.textRenderer(NXTokenRenderer(washLevel: washLevel))
    }

    /// Each token's rule, by segment: a day, time and repeat a space apart
    /// share one, as the artboard underlines "fri 10am" whole.
    private static func groups(_ segments: [CaptureParse.Segment]) -> [Int: Int] {
        let phrase: Set<CaptureParse.Kind> = [.date, .time, .repeatRule]
        var groups: [Int: Int] = [:]
        for (index, segment) in segments.enumerated() {
            guard let kind = segment.kind else { continue }
            if index >= 2, phrase.contains(kind), let before = segments[index - 2].kind, phrase.contains(before),
               segments[index - 1].kind == nil, segments[index - 1].text.allSatisfy(\.isWhitespace),
               let group = groups[segments[index - 2].id] {
                groups[segments[index - 1].id] = group
                groups[segment.id] = group
            } else {
                groups[segment.id] = segment.id
            }
        }
        return groups
    }

    /// A token's wash as it's read (`NXTokenWash`): a list's in its own
    /// colour, a day or time in the ink's well, the rest, the flag among
    /// them, fainter.
    private func wash(_ kind: CaptureParse.Kind, parse: CaptureParse) -> Color {
        let ink = scheme == .dark ? Color.white : Color(red: 17 / 255, green: 18 / 255, blue: 20 / 255)
        switch NXTokenWash(kind) {
        case .list:
            if let list = parse.listID.flatMap({ library.list($0) }) { return list.nxColor.opacity(0.16) }
            return ink.opacity(0.08)
        case .well: return ink.opacity(0.1)
        case .faint: return ink.opacity(0.08)
        }
    }

    /// Each token by what it is and says, which tells a new one from those
    /// already read.
    private static func tokens(_ parse: CaptureParse) -> Set<String> {
        Set(parse.segments.compactMap { segment in segment.kind.map { key($0, segment.text) } })
    }

    private static func key(_ kind: CaptureParse.Kind, _ text: String) -> String {
        "\(kind.rawValue):\(text.lowercased())"
    }

    /// New tokens take their wash at once, which then fades.
    private func wash(_ new: Set<String>) {
        guard !new.isEmpty else { return }
        freshTokens = new
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { washLevel = 1 }
        withAnimation(.easeOut(duration: 0.9).delay(0.35)) { washLevel = 0 }
    }

    // MARK: Note

    private func note(_ draft: NXNewTaskDraft) -> some View {
        @Bindable var draft = draft
        return TextField("Add a note…", text: $draft.captureNote, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: NXType.subhead))
            .foregroundStyle(NX.textSecondary)
            .lineLimit(1...6)
            .focused($noteFocused)
            .accessibilityLabel("Note")
            .accessibilityHint("Saved under the task. Command-Up Arrow goes back to the title.")
            .accessibilityIdentifier("newtask.note")
    }

    // MARK: Buttons

    @ViewBuilder
    private func buttons(_ parse: CaptureParse, draft: NXNewTaskDraft) -> some View {
        let workbench = env.workbench
        let flagged = draft.isFlagged(parse)
        let repeats = draft.repeats(parse)
        let repeatDay = draft.snapshot(parse).date ?? .now
        let inNote = noteFocused
        HStack(spacing: 0) {
            Button { draft.toggleFlag() } label: {
                Image(systemName: flagged ? "flag.fill" : "flag").font(.system(size: NXGlyph.row))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: flagged)
                    .symbolEffectsRemoved(!style.slides)
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 9, foreground: flagged ? NX.ink : NX.textTertiary))
            .help(flagged ? "Unflag  !" : "Flag  !")
            .accessibilityLabel(flagged ? "Unflag" : "Flag")
            .accessibilityHint("Or type an exclamation mark in the title.")

            if draft.deadline == nil {
                Button { workbench.openNewTaskDatePanel(deadline: true) } label: {
                    Text("Deadline")
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NXPressable(.well(9)))
                .modifier(NXDatePanelAnchorReport(anchor: Self.deadlineAnchor))
                .accessibilityHint("Opens the date panel to pick the day it's due by.")
            }

            Menu {
                Button("Never") { draft.setRepeat(nil) }.disabled(repeats == nil)
                Divider()
                ForEach(Self.repeats, id: \.title) { option in
                    Toggle(option.title, isOn: Binding(get: { Self.same(repeats, option.rule, day: repeatDay) },
                                                       set: { if $0 { draft.setRepeat(option.rule) } }))
                }
            } label: {
                Image(systemName: "repeat").font(.system(size: NXGlyph.row))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 9, foreground: repeats != nil ? NX.icon : NX.textTertiary))
            .fixedSize()
            .help("Repeat")
            .accessibilityLabel("Repeat")
            .accessibilityValue(repeats?.displayText ?? "Never")

            Button { toggleNote(draft) } label: {
                Image(systemName: "doc.plaintext").font(.system(size: NXGlyph.row))
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 9, foreground: draft.writesNote ? NX.icon : NX.textTertiary))
            .help(inNote ? "Back to the title  ⌘↑" : draft.writesNote ? "Go to the note  ⌘↓" : "Add a note  ⌘↓")
            .accessibilityLabel(inNote ? "Back to the title" : draft.writesNote ? "Go to the note" : "Add a note")
            .accessibilityHint(inNote ? "Command-Up Arrow" : "Command-Down Arrow")

            Button { if let destination = workbench.sayNewTask() { env.presentVoiceCapture(for: destination) } } label: {
                Image(systemName: "mic").font(.system(size: NXGlyph.row))
            }
            .buttonStyle(NXIconButtonStyle(size: 28, radius: 9, foreground: NX.textTertiary))
            .help("Say it instead  fn")
            .accessibilityLabel("Say it instead")
            .accessibilityHint("Listens for the task, for the same list and day. Or hold fn.")
        }
    }

    /// Whether `rule` is Repeat's `option`, its days of the month and
    /// anchor aside, as a typed "every month" is Every month. A weekly rule
    /// on only the weekday of `day`, the one it starts on, as the parse
    /// reads a typed "every week" or "weekly", is Every week.
    static func same(_ rule: Recurrence?, _ option: Recurrence, day: Date, calendar: Calendar = .current) -> Bool {
        guard let rule, rule.frequency == option.frequency, rule.interval == option.interval else { return false }
        if rule.weekdays == option.weekdays { return true }
        return option.frequency == .weekly && option.weekdays.isEmpty
            && rule.weekdays == [calendar.component(.weekday, from: day)]
    }

    /// ⌘↓, and the note button: the note line opens and takes the keyboard,
    /// or the keyboard goes back to the title.
    private func toggleNote(_ draft: NXNewTaskDraft) {
        withAnimation(NXMotion.state(style)) { draft.captureAssist.writesNote = true }
        draft.focusesNote = !noteFocused
        draft.focusRequest += 1
    }

    /// Repeat's choices, as the date panel's.
    private static let repeats: [(title: String, rule: Recurrence)] = [
        ("Every day", .daily), ("Every weekday", .weekdaysOnly), ("Every week", .weekly), ("Every month", .monthly),
        ("Every year", .yearly),
    ]

    /// "↵ add, next  ⇧↵ add, open".
    private var hints: some View {
        HStack(spacing: 6) {
            NXCap("↵", height: 20)
            Text("add, next")
            NXCap("⇧↵", height: 20).padding(.leading, 2)
            Text("add, open")
        }
        .font(.system(size: NXType.callout))
        .foregroundStyle(NX.textSecondary)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Return adds it and opens another; Shift-Return adds it and opens it")
    }
}

/// One of the row's chips: 28pt on the well, 13/500, its glyph first, the
/// list's ring in its colour, a deadline in red on its wash. The day opens
/// the date panel.
private struct NXNewTaskChip: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let chip: NXNewTaskDraft.Chip

    var body: some View {
        if chip.kind == .day || chip.kind == .deadline {
            let deadline = chip.kind == .deadline
            let anchor = deadline ? NXNewTaskCard.deadlineAnchor : NXNewTaskCard.dayAnchor
            let open = env.workbench.datePanel?.anchor == anchor
            Button { env.workbench.openNewTaskDatePanel(deadline: deadline) } label: { pill(open: open) }
                .buttonStyle(NXPressable(open ? .lift : .dim))
                .fixedSize()
                .modifier(NXDatePanelAnchorReport(anchor: anchor))
                .help(deadline ? "Change the deadline" : "Change date")
                .accessibilityLabel(spoken)
        } else if chip.kind == .suggestedLabel {
            Button {
                env.workbench.newTaskDraft.captureLabelID = nil
                env.workbench.newTaskDraft.focusRequest += 1
            } label: { pill(open: false) }
            .buttonStyle(NXPressable(.dim))
            .help(spoken)
            .accessibilityLabel(spoken)
        } else {
            pill(open: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    private func pill(open: Bool) -> some View {
        let deadline = chip.kind == .deadline
        return HStack(spacing: 6) {
            glyph
            Text(chip.label)
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: narrow ? 145 : 280)
                .contentTransition(NXMotion.number(style))
                .animation(NXMotion.state(style), value: chip.label)
            if chip.kind == .suggestedLabel {
                Image(systemName: "xmark").font(.system(size: NXGlyph.check, weight: .semibold))
            }
        }
        .font(.system(size: NXType.body, weight: .medium))
        .foregroundStyle(deadline ? NX.deadline : open ? NX.onPrimary : NX.ink)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(deadline ? NX.deadlineWash : open ? NX.ink : NX.well, in: Capsule())
        .nxDeadlineOpen(deadline && open)
        .contentShape(Capsule())
        .fixedSize()
    }

    @ViewBuilder private var glyph: some View {
        switch chip.kind {
        case .day: Image(systemName: "calendar").font(.system(size: NXGlyph.chip, weight: .medium))
        case let .list(id):
            if let list = library.list(id) { NXListIcon(list: list, size: 13) }
        case .label, .suggestedLabel: Image(systemName: "number").font(.system(size: NXGlyph.chip, weight: .medium))
        case .repeatRule: Image(systemName: "repeat").font(.system(size: NXGlyph.chip, weight: .medium))
        case .deadline: EmptyView()
        case .estimate: Image(systemName: "hourglass").font(.system(size: NXGlyph.chip, weight: .medium))
        case .agent: Image(systemName: "arrowshape.turn.up.right").font(.system(size: NXGlyph.chip, weight: .medium))
        }
    }

    private var spoken: String {
        switch chip.kind {
        case .list: "List: \(chip.label)"
        case .label: "Label: \(chip.label)"
        case .suggestedLabel: "Remove #\(chip.label) from this task"
        case .repeatRule: chip.label
        case .deadline: chip.label
        case .estimate: "Estimate: \(chip.label)"
        case .agent: chip.label
        case .day: "Date: \(chip.label)"
        }
    }
}

// MARK: - The header's + and the page's hint line

extension NX {
    /// The header's +: the ink's well at 5% with the bar icons' grey glyph
    /// (MacNewTask); in dark, white at 8% with the dark ink (MacTodayDark).
    static let newTaskWell = dynamicAlpha(light: (0x111214, 0.05), dark: (0xFFFFFF, 0.08),
                                          increasedLight: (0x111214, 0.1), increasedDark: (0xFFFFFF, 0.16))
    static let newTaskGlyph = dynamic(light: 0x4A4C52, dark: 0xF4F4F6, increasedLight: 0x2A2C31, increasedDark: 0xFFFFFF)
}

/// The page header's + (MacNewTask), the only control a page header draws:
/// a 36pt well; it dims under the pointer and presses to 0.96.
struct NXNewTaskButton: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        Button { env.workbench.newTask() } label: {
            Image(systemName: "plus")
                .font(.system(size: NXGlyph.well, weight: .medium))
                .foregroundStyle(NX.newTaskGlyph)
                .frame(width: 36, height: 36)
                .background(NX.newTaskWell, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NXPressable(.dim))
        .help("New task  ⌘N")
        .accessibilityLabel("New task")
        .accessibilityHint("Opens a new task row where you are. Command-N, or Space.")
    }
}

/// The quiet line at the foot of a page that takes new tasks: "**Space**
/// or **⌘N** opens a row where you are · **⌃Space** captures from any app ·
/// paste lines for many tasks", 13pt secondary with the keys in the ink.
/// While rows are selected it says how selecting and dropping work
/// (MacDragSelect), risen over the select bar: the one line fades out as
/// the other rises 12pt and fades in, or only fades with Reduce Motion.
struct NXNewTaskHints: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The line's room from the window's foot, which the toasts keep above.
    static let height: CGFloat = 16 + 20 + NXShellMetrics.inset
    /// How far the select hint sits over the new-task line: MacDragSelect's
    /// 84pt, clear of the select bar.
    static let selectRise: CGFloat = 84
    /// Scroll the last row clear of both the text and the fade above it.
    static let fadeHeight = height + 44
    static let selectionHeight = fadeHeight + selectRise
    static let selectHint = "⌘-click or ⇧-click to select. Drop on a list to move, on a Calendar day to plan."

    /// The reminders the line still gives.
    private var actions: [NXKeyHints.Action] {
        env.workbench.hints.pageActions(capturesAnywhere: QuickCaptureHotKey.capturesFromAnyApp(env.settings))
    }

    var body: some View {
        let selecting = NXSelectionBar.shows(env.workbench, navigator: env.navigator)
        ZStack(alignment: .bottomLeading) {
            // As much of it as the page's column has room for, from the start.
            ViewThatFits(in: .horizontal) {
                line(3)
                line(2)
                line(1)
            }
            .opacity(selecting ? 0 : 1)
            .accessibilityHidden(selecting || actions.isEmpty)
            ViewThatFits(in: .horizontal) {
                Text(Self.selectHint)
                Text("⌘-click or ⇧-click to select.")
                Text("Esc to clear")
            }
            .lineLimit(1)
            .opacity(selecting ? 1 : 0)
            .offset(y: -Self.selectRise + (selecting || !style.slides ? 0 : NXMotion.toastRise))
            .accessibilityHidden(!selecting)
        }
        .animation(NXMotion.state(style), value: selecting)
        .font(.system(size: NXType.body))
        .foregroundStyle(NX.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 20 + NXShellMetrics.inset)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func line(_ parts: Int) -> some View {
        let actions = actions
        return HStack(spacing: 22) {
            ForEach(actions.prefix(parts), id: \.self) { action in
                switch action {
                case .row: Text("\(key("Space")) or \(key("⌘N")) opens a row where you are")
                case .capture: Text("\(key("⌃Space")) captures from any app")
                case .paste: Text("paste lines for many tasks")
                default: EmptyView()
                }
            }
        }
        .animation(NXMotion.hover, value: actions)
        .lineLimit(1)
        .fixedSize()
    }

    private func key(_ text: String) -> Text {
        Text(text).fontWeight(.semibold).foregroundStyle(NX.ink)
    }
}

/// Where a page that doesn't keep its tasks in their lists' order (the
/// Inbox's captures, a label, Tasks, the Calendar's rail) draws its
/// new-task row: in one place, at the top, or the Inbox's end.
struct NXNewTaskSlot: View {
    @Environment(AppEnvironment.self) private var env
    /// Room above the card, which goes with it.
    var top: CGFloat = 0
    let card: NXNewTaskCard

    var body: some View {
        // Nothing at all while it's closed, so a stack's spacing doesn't count it.
        if env.workbench.shownNewTask.map({ !$0.place.followsRows }) == true {
            card
                .padding(.top, top)
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
        }
    }
}

extension View {
    /// The rows below the new-task row part for it, and close up after it.
    func nxPartsForNewTask(_ workbench: Workbench, style: NextStyle) -> some View {
        animation(NXMotion.state(style), value: workbench.shownNewTask?.id)
    }
}

extension View {
    /// A page that takes new tasks ends in the quiet hint line, the rows
    /// scrolled under it fading into the ground; `leading` and `trailing`
    /// are the page's margins.
    func nxNewTaskHints(leading: CGFloat, trailing: CGFloat, shows: Bool = true) -> some View {
        overlay(alignment: .bottom) {
            if shows {
                ZStack(alignment: .bottom) {
                    NXNewTaskHintsFade()
                    NXNewTaskHints()
                        .nxTaskPageWidth()
                        .padding(.leading, leading)
                        .padding(.trailing, trailing)
                }
            }
        }
    }
}

/// The ground the rows scrolled under the hint line fade into.
private struct NXNewTaskHintsFade: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style

    var body: some View {
        // Over the select bar too, while the select hint is risen above it.
        let selecting = NXSelectionBar.shows(env.workbench, navigator: env.navigator)
        let showsPage = env.workbench.hints.showsPage(capturesAnywhere: QuickCaptureHotKey.capturesFromAnyApp(env.settings))
        // The fade ends before the text even when the bar rises.
        let height = selecting ? NXNewTaskHints.selectionHeight : NXNewTaskHints.fadeHeight
        LinearGradient(stops: [.init(color: NX.ground.opacity(0), location: 0),
                               .init(color: NX.ground, location: 44 / height)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: NXNewTaskHints.selectionHeight)
            .scaleEffect(y: selecting ? 1 : NXNewTaskHints.fadeHeight / NXNewTaskHints.selectionHeight,
                         anchor: .bottom)
            .animation(NXMotion.state(style), value: selecting)
            .opacity(selecting || showsPage ? 1 : 0)
            .animation(NXMotion.hover, value: showsPage)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// How a token typed into the new-task row or Quick capture is washed: a
/// list in its own colour, a day, time or repeat in the ink's well, and the
/// rest, the flag among them, in a fainter well of the ink. Red is a
/// deadline's alone, and no typed token is one.
enum NXTokenWash: Equatable {
    case list, well, faint

    init(_ kind: CaptureParse.Kind) {
        switch kind {
        case .list: self = .list
        case .date, .time, .repeatRule, .agent: self = .well
        case .label, .priority, .estimate: self = .faint
        }
    }
}
