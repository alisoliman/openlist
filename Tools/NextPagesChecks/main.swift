import AppKit
import Foundation
import SwiftData
@testable import OpenlistWorkbench

// The Mac's Inbox, ⌘K and Quick capture, through the app's own
// Workbench: filing a capture as suggested or into another list, snoozing
// and trashing it, File all, each one Undo step that Undo and Redo play
// back exactly, and a filing that's refused leaving no step and no toast;
// ⌘K's sections, an empty match, Move to list… and Ask Openlist; and the page Quick
// capture attaches, takes off and keeps as the source of what it adds.

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    guard value() else { fatalError("FAIL: \(message)") }
}

_ = NSApplication.shared

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self,
                     WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Pages.store"), cloudKitDatabase: .none)
let container = try ModelContainer(for: schema, configurations: [configuration])
let store = Store(context: container.mainContext)
store.bootstrap()
let defaults = ReviewSession.defaults
defer { defaults.removePersistentDomain(forName: ReviewSession.suiteName) }
let coordinator = CalendarCoordinator(store: store, defaults: defaults,
                                      externalCalendars: ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: []))
coordinator.bootstrap(now: .now, monitorsEnabled: false)
let navigator = Navigator(defaults: defaults)
let workbench = Workbench(store: store, navigator: navigator, settings: AppSettings(defaults: defaults),
                          calendar: coordinator, defaults: defaults)
let undoManager = UndoManager()
workbench.undoManager = undoManager
workbench.installCompletionUndo()

func waitUntil(_ finished: () -> Bool, line: Int = #line) {
    let deadline = ContinuousClock.now + .seconds(5)
    while !finished() {
        guard ContinuousClock.now < deadline else { fatalError("Timed out at line \(line)") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
}

let inbox = store.inboxList()!
let home = store.createList(title: "Home", icon: "🏡", accent: .green, in: store.defaultSection())
let work = store.createList(title: "Work", icon: "💼", accent: .blue, in: store.defaultSection())
var index = 0.0
@discardableResult
func task(_ title: String, in list: TaskList) -> Block {
    index += 1
    let block = Block(kind: .task, text: title, listID: list.id, sortIndex: index)
    store.context.insert(block)
    store.save()
    return block
}
// Home's tasks share the boiler capture's words; Work has the most tasks.
task("Fix the boiler pressure", in: home)
task("Book the boiler service", in: home)
for title in ["Draft the newsletter", "Plan the offsite", "Send the agenda"] { task(title, in: work) }
let boiler = task("Call about the boiler", in: inbox)
let bakery = task("Call the bakery Monday", in: inbox)
let gift = task("Pick a present", in: inbox)
func library() -> NextLibrary {
    NextLibrary(lists: (try? store.context.fetch(FetchDescriptor<TaskList>(predicate: TaskList.availablePredicate))) ?? [],
                sections: store.allSections(), labels: store.allLabels(),
                tasks: (try? store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil && $0.kindRaw == "task" }))) ?? [])
}
workbench.go(.inbox)

// Even with no card focused, the first capture's suggestion has a digit.
workbench.visibleIDs = [boiler.id, bakery.id, gift.id]
workbench.focusID = nil
workbench.selection = [boiler.id, gift.id]
check(workbench.numberedDestinations(for: boiler, library: library()).map(\.id) == [home.id, work.id],
      "a selection numbers every destination including the suggestion")
workbench.fileNumberedCapture(1, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(boiler.listID == home.id && gift.listID == home.id && bakery.listID == inbox.id,
      "the card's number applies to every selected capture")
undoManager.undo()
check(boiler.listID == inbox.id && gift.listID == inbox.id, "one Undo returns the whole selection")
workbench.selection = [boiler.id, bakery.id]
workbench.fileAsSuggested(boiler.id, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(boiler.listID == home.id && bakery.listID == work.id && bakery.when.hasDay && gift.listID == inbox.id,
      "Return files just the selected captures, each with its own suggestion")
undoManager.undo()
check(boiler.listID == inbox.id && bakery.listID == inbox.id && !bakery.when.hasDay,
      "one Undo returns both captures and restores their dates")
workbench.selection = []
workbench.focusID = boiler.id
check(workbench.numberedDestinations(for: boiler, library: library()).map(\.id) == [work.id],
      "on one capture the suggestion is Return's, never a digit's")
check(workbench.canFileAsSuggested(boiler.id, library: library()), "a capture with a suggestion can be filed by Return")
workbench.selection = [gift.id]
check(workbench.canFileAsSuggested(boiler.id, library: library())
      == (library().inboxSuggestion(for: gift) != nil),
      "with a selection, Return files by the selection's suggestions, not the open card's")
workbench.selection = []
let onlyInbox = NextLibrary(lists: [inbox], sections: [], labels: [], tasks: [boiler])
check(onlyInbox.inboxSuggestion(for: boiler) == nil && workbench.numberedDestinations(for: boiler, library: onlyInbox).isEmpty,
      "without destinations there is no suggestion or numbered action")

// MARK: - Filing as suggested, its Undo and Redo

let suggestion = library().inboxSuggestion(for: boiler)
check(suggestion?.listID == home.id && suggestion?.when == nil, "the boiler capture is suggested Home, with no day")
workbench.fileCaptureAsSuggested(boiler.id, library: library())
check(workbench.inboxLeaving[boiler.id] == .file, "the capture leaves its row toward its list first")
waitUntil { workbench.inboxWork.isEmpty }
check(boiler.listID == home.id && workbench.inboxLeaving.isEmpty, "then it's filed into Home")
check(workbench.tray?.text == "Filed to Home" && undoManager.canUndo, "the toast says where, with Undo")
undoManager.undo()
check(boiler.listID == inbox.id && workbench.inboxReturning == [boiler.id], "Undo puts it back in the Inbox, to be selected as it returns")
undoManager.redo()
check(boiler.listID == home.id, "Redo files it again")
undoManager.undo()
check(boiler.listID == inbox.id, "and Undo once more brings it back")

// Filed into another list, for the day its title says.
let monday = library().inboxSuggestion(for: bakery)?.when
check(monday?.hasDay == true, "the bakery capture's title says its day")
workbench.fileCapture(bakery.id, into: work.id, when: monday, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(bakery.listID == work.id && bakery.when == monday, "filed into Work for the day it says")
check(workbench.tray?.text.hasPrefix("Filed to Work · ") == true, "the toast names the list and the day")
undoManager.undo()
check(bakery.listID == inbox.id && bakery.dueDate == nil, "Undo takes back the list and the day together, exactly")
undoManager.redo()
check(bakery.listID == work.id && bakery.when == monday, "Redo puts both back")
undoManager.undo()

// MARK: - A filing that's refused

let stepsBefore = undoManager.undoActionName
let trayBefore = workbench.tray?.id
workbench.fileCapture(gift.id, into: work.id, when: nil, library: library())
// The list goes before the capture gets there, within the exit's moment.
work.isArchived = true
store.save()
waitUntil { workbench.inboxWork.isEmpty }
check(gift.listID == inbox.id && workbench.inboxLeaving.isEmpty, "a refused filing leaves the capture in the Inbox, back in its row")
check(undoManager.undoActionName == stepsBefore && workbench.tray?.id != trayBefore && workbench.tray?.text.hasPrefix("Filed") != true,
      "and adds no Undo step and no Filed toast: the toast says why instead")
work.isArchived = false
store.save()

// MARK: - Snooze and Trash

workbench.inboxReturning = []
workbench.snoozeCapture(gift.id, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(gift.deferredUntil != nil && workbench.tray?.text == "Snoozed until tomorrow", "S snoozes until tomorrow, and says so")
check(workbench.inboxReturning.isEmpty, "snoozing chooses nothing to select back yet")
undoManager.undo()
check(gift.deferredUntil == nil && workbench.inboxReturning == [gift.id], "its Undo brings it back, to be selected")
workbench.inboxReturning = []
undoManager.redo()
check(gift.deferredUntil != nil && workbench.inboxReturning.isEmpty, "Redo snoozes it again")
undoManager.undo()
check(gift.deferredUntil == nil && workbench.inboxReturning == [gift.id], "and Undo after Redo selects it back again")
workbench.inboxReturning = []
// Two snoozes, undone in turn, each select their own capture back.
workbench.snoozeCapture(gift.id, library: library())
waitUntil { workbench.inboxWork.isEmpty }
workbench.snoozeCapture(bakery.id, library: library())
waitUntil { workbench.inboxWork.isEmpty }
undoManager.undo()
check(bakery.deferredUntil == nil && gift.deferredUntil != nil && workbench.inboxReturning == [bakery.id], "the latest snooze's Undo selects its capture")
undoManager.undo()
check(gift.deferredUntil == nil && workbench.inboxReturning == [gift.id], "and the one before's, its own")
workbench.inboxReturning = []
workbench.trashCapture(gift.id, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(gift.trashID != nil && workbench.tray?.text == "Moved to Trash" && workbench.inboxReturning.isEmpty, "⌫ moves it to Trash, and says so")
undoManager.undo()
check(gift.trashID == nil && gift.listID == inbox.id && workbench.inboxReturning == [gift.id],
      "Undo restores it to the Inbox, to be selected")
workbench.inboxReturning = []
undoManager.redo()
check(gift.trashID != nil, "Redo moves it to Trash again")
undoManager.undo()
check(gift.trashID == nil && workbench.inboxReturning == [gift.id], "and Undo after Redo selects it back again")
workbench.inboxReturning = []

// A filing whose capture changed since: its Undo can't take the move back,
// and leaves the day it was filed for rather than clear it.
workbench.fileCapture(bakery.id, into: work.id, when: monday, library: library())
waitUntil { workbench.inboxWork.isEmpty }
_ = try store.moveSelection([bakery.id], to: home.id)
undoManager.undo()
check(bakery.listID == home.id && bakery.when == monday && workbench.inboxReturning.isEmpty,
      "an Undo whose move can't be taken back keeps the capture's day and selects nothing")
_ = try store.moveSelection([bakery.id], to: inbox.id)
store.setWhen(.unscheduled, for: [bakery])

// With no undo manager, filing still files; only its Undo depends on one.
workbench.undoManager = nil
workbench.fileCapture(bakery.id, into: work.id, when: nil, library: library())
waitUntil { workbench.inboxWork.isEmpty }
check(bakery.listID == work.id && workbench.tray?.text == "Filed to Work", "with no undo manager, filing still files and says so")
workbench.undoManager = undoManager
_ = try store.moveSelection([bakery.id], to: inbox.id)

// MARK: - File all as suggested

let before = Dictionary(uniqueKeysWithValues: [boiler, bakery, gift].map { ($0.id, $0.listID) })
workbench.selection = [boiler.id, gift.id]
workbench.focusID = bakery.id
workbench.fileAllCapturesAsSuggested(library: library())
check(workbench.isFilingAllCaptures && workbench.selection.isEmpty, "File all is under way, with no selection for keys to act on")
check(workbench.focusID == nil && workbench.targetIDs.isEmpty, "nor a focused capture for ⌘K's task commands to act on")
check(NextKeyHandler.inboxActsOnCaptures(key: 51, chars: "") && NextKeyHandler.inboxActsOnCaptures(key: 1, chars: "s")
      && NextKeyHandler.inboxActsOnCaptures(key: 2, chars: "d") && NextKeyHandler.inboxActsOnCaptures(key: 18, chars: "1"),
      "while it runs, ⌫, S, D and the list keys wait")
check(!NextKeyHandler.inboxActsOnCaptures(key: 5, chars: "g") && !NextKeyHandler.inboxActsOnCaptures(key: 45, chars: "n")
      && !NextKeyHandler.inboxActsOnCaptures(key: 44, chars: "/") && !NextKeyHandler.inboxActsOnCaptures(key: 53, chars: "\u{1B}"),
      "and G, N, / and Esc still work")
waitUntil { workbench.inboxWork.isEmpty }
check(!workbench.isFilingAllCaptures && workbench.inboxLeaving.isEmpty, "and done")
check(library().inboxQueue(workbench).isEmpty, "every capture with a suggestion was filed")
check(workbench.tray?.text == "Filed 3 as suggested", "the toast counts them")
undoManager.undo()
check([boiler, bakery, gift].allSatisfy { before[$0.id] == $0.listID }, "one Undo brings them all back")
undoManager.redo()
check([boiler, bakery, gift].allSatisfy { $0.listID != inbox.id }, "one Redo files them all again")
undoManager.undo()

// A list archived while File all is on its way: only what could move moves,
// and the step and toast count only those.
check(library().inboxSuggestion(for: bakery)?.listID == work.id && library().inboxSuggestion(for: gift)?.listID == work.id,
      "the bakery and the present are suggested Work, the list with most tasks")
workbench.fileAllCapturesAsSuggested(library: library())
work.isArchived = true
store.save()
waitUntil { workbench.inboxWork.isEmpty }
check(boiler.listID == home.id && bakery.listID == inbox.id && gift.listID == inbox.id && !workbench.isFilingAllCaptures,
      "File all files what it can and leaves the rest in the Inbox")
check(workbench.tray?.text == "Filed 1, skipped 2", "and counts what it filed and what it skipped")
undoManager.undo()
check(boiler.listID == inbox.id, "Undo brings back the one it filed")
work.isArchived = false
store.save()

// A second edit during the cascade must survive both filing and Undo.
workbench.fileAllCapturesAsSuggested(library: library())
_ = try store.moveSelection([bakery.id], to: home.id)
gift.isCompleted = true
store.save()
waitUntil { workbench.inboxWork.isEmpty }
check(boiler.listID == home.id && bakery.listID == home.id && !bakery.when.hasDay && gift.listID == inbox.id
      && workbench.tray?.text == "Filed 1, skipped 2", "filing rechecks completed and independently moved captures")
undoManager.undo()
check(boiler.listID == inbox.id && bakery.listID == home.id && gift.isCompleted && workbench.inboxReturning == [boiler.id],
      "Undo returns only the successful root")
gift.isCompleted = false
_ = try store.moveSelection([bakery.id], to: inbox.id)

// Cancelled with the library, File all leaves everything where it was.
workbench.fileAllCapturesAsSuggested(library: library())
workbench.cancelInboxWork()
// Let the cancelled cascade run past its last scheduled move.
RunLoop.main.run(until: Date().addingTimeInterval(1.5))
check([boiler, bakery, gift].allSatisfy { $0.listID == inbox.id } && !workbench.isFilingAllCaptures && workbench.inboxLeaving.isEmpty,
      "stopping the Inbox's work stops File all before it files anything")

// MARK: - ⌘K's sections

func hit(_ title: String, _ symbol: String) -> SearchHit {
    SearchHit(id: .block(UUID()), title: title, context: "Home", snippet: "", symbol: symbol, field: .text)
}
let lists = [(id: home.id, title: "Home"), (id: work.id, title: "Work"), (id: inbox.id, title: "Inbox")]
/// `count` open tasks selected: their dates and plan on offer unless said otherwise.
func selected(_ count: Int, schedules: Bool = true, plans: Bool = true) -> NXCommandState {
    var state = NXCommandState(targets: (0..<count).map { _ in Block(kind: .task, text: "Task", listID: home.id) })
    state.canSchedule = schedules
    state.canPlan = plans
    return state
}
let found = NXCommandPanel.sections(hits: [hit("Pair the motion sensor", "checkmark.circle"), hit("Look into a motion light", "circle"),
                                           hit("motion sensor batteries", "text.alignleft")],
                                    query: "mot", picksList: false, state: selected(1), lists: lists, currentListIDs: [home.id])
check(found.map(\.title) == ["Tasks", "Notes", "With the selected task"]
      && found[2].items == [.action(.changeDate), .action(.planToday), .action(.moveToList)],
      "results come as Tasks then Notes, then what can be done with the selected task, as MacCommand's")
check(found.first?.items.first.map { if case let .task(hit) = $0 { hit.title == "Look into a motion light" } else { false } } == true,
      "open tasks come before done ones")
// Upcoming resumes the previous view. Typing an explicit period resets
// the range and filters, even with a similarly named selected task.
let exactPlaces: [(route: AppRoute, name: String, currentPeriod: Bool)] = [
    (.trash, "Trash", false), (.today, "Today", false),
    (.thisWeek, "Upcoming", false), (.thisWeek, "This week", true),
    (.thisMonth, "This month", true), (.someday, "Someday", false),
]
for count in [1, 3] {
    for (route, name, currentPeriod) in exactPlaces {
        for hits in [[], [hit(name, "circle")]] {
            let items = NXCommandPanel.sections(hits: hits, query: name.lowercased(), picksList: false, state: selected(count),
                                                lists: lists, currentListIDs: []).flatMap(\.items)
            check(NXCommandPanel.highlighted(in: items, choice: nil) == .go(route, name, currentPeriod: currentPeriod),
                  "Exact match for \(name) wins with \(count) selected and \(hits.count) matching tasks")
        }
    }
}
check(NXCommandPanel.highlighted(in: [.moveTo(home.id, "Home"), .moveTo(work.id, "Work")], choice: nil) == .moveTo(home.id, "Home"),
      "in Move to list… the first list is Return's")
let homeList = SearchHit(id: .block(UUID()), title: "Home", context: "", snippet: "", symbol: "square.2.layers.3d", field: .text)
let byListName = NXCommandPanel.sections(hits: [hit("Home inventory", "circle"), homeList], query: "home", picksList: false,
                                         state: selected(0), lists: lists, currentListIDs: [])
check(NXCommandPanel.highlighted(in: byListName.flatMap(\.items), choice: nil) == .list(homeList),
      "a list typed by its whole name is where Return goes, before its tasks")
let trash = NXCommandItem.action(.trash)
check(NXCommandPanel.highlighted(in: [trash], choice: nil) == nil
      && NXCommandPanel.highlighted(in: [.action(.done), trash], choice: trash.id) == trash
      && NXCommandPanel.highlighted(in: [.action(.done)], choice: trash.id) == nil,
      "a task action needs an explicit choice, which follows its row or disappears")
// Scoped words constrain task hits, even if a literal hit says the same word.
let flaggedTasks = (1...14).map { task("Item \($0)", in: $0 <= 7 ? home : work) }
for block in flaggedTasks { block.isFlagged = true }
let finished = task("Finished", in: work)
finished.isCompleted = true
let late = task("Late", in: home)
late.deadline = Calendar.current.date(byAdding: .day, value: -1, to: .now)
let searchLibrary = library()
let slotted = flaggedTasks[0]
let placement = PlannedBlock(id: "placed", taskID: slotted.id, occurrenceID: slotted.occurrenceID, start: .now,
                             end: Date.now.addingTimeInterval(1800), isPinned: true, conflicts: [])
let somedaySearch = NXTaskSearch("someday", library: searchLibrary, slots: [placement])
let somedayIDs = Set(somedaySearch.hits([], library: searchLibrary).map(\.id))
check(somedayIDs.contains(.block(late.id)) && !somedayIDs.contains(.block(slotted.id)) && !somedayIDs.contains(.block(finished.id)),
      "Someday in the palette includes deadline-only tasks and excludes scheduled or done ones")
let somedayAnswers = NXAsk.askable(searchLibrary, slots: [placement]).filter(\.inSomeday).map(\.title)
check(somedayAnswers.contains(late.displayTitle) && !somedayAnswers.contains(slotted.displayTitle),
      "Ask Openlist reads the same schedule for Someday")
let flagged = NXTaskSearch("flagged", library: searchLibrary)
let matches = flagged.hits([hit("Not flagged", "circle")], library: searchLibrary)
let preview = NXCommandPanel.sections(hits: matches, query: "flagged", picksList: false, state: selected(0), lists: lists, currentListIDs: [])
check(preview.first?.items.count == 7 && preview.first?.items.last == .showAll("flagged", flaggedTasks.count),
      "the six-row preview counts every matching task once, past the old twelve-hit limit")
check(NXTaskSearch("high", library: searchLibrary).hits([hit("High school forms", "circle")], library: searchLibrary)
          .contains { $0.title == "High school forms" },
      "an old flag word the app no longer shows still finds a task by its title")
let groups = flagged.groups(tasks: searchLibrary.tasks, library: searchLibrary, now: .now)
check(groups.count == 2 && Set(groups.flatMap(\.rows).map(\.id)) == Set(flaggedTasks.map(\.id)),
      "Show all contains every matching task by list")
let doneHits = NXTaskSearch("done", library: searchLibrary).hits((1...6).map { hit("Done \($0)", "circle") }, library: searchLibrary)
check(doneHits.map(\.id) == [.block(finished.id)], "six literal open hits cannot displace the one done task")
check(NXTaskSearch("overdue", library: searchLibrary).hits([hit("Overdue", "checkmark.circle")], library: searchLibrary)
        .map(\.id) == [.block(late.id)], "an earlier deadline without a plan is overdue, a completed literal match isn't")
check(NXCommandPanel.spoken(.task(NXTaskSearch("overdue", library: searchLibrary).hits([], library: searchLibrary)[0]))
        .contains(TaskDeadline.label(late.deadline!)), "a scoped task speaks its deadline")
let route = AppRoute.query("flagged home: call")
navigator.go(to: route)
check(Navigator(defaults: defaults).launchRoute == route, "a query restores with its punctuation")
navigator.goBack()
check(navigator.route == .inbox, "Back from all matches returns to the previous page")

let moving = NXCommandPanel.sections(hits: [hit("Move the sofa", "circle")], query: "move", picksList: false, state: selected(1),
                                     lists: lists, currentListIDs: [])
check(moving.last?.items == [.action(.moveToList), .action(.trash), .action(.changeDate), .action(.planToday)],
      "with a task found too, the selected task's commands the words name come first")
let filing = NXCommandPanel.sections(hits: [], query: "", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                                     meetingFiling: [(home.id, "Home"), (work.id, "Work")])
check(filing.first?.title == "File Meeting" && filing[0].items == [.fileMeeting(nil, "Keep as a List"), .fileMeeting(home.id, "Home"),
                                                                         .fileMeeting(work.id, "Work")],
      "a meeting waiting in the Inbox files from ⌘K, as a list of its own or into a list")
check(NXCommandPanel.sections(hits: [], query: "wor", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                              meetingFiling: [(home.id, "Home"), (work.id, "Work")]).first?.items == [.fileMeeting(work.id, "Work")],
      "and typed words narrow it to the lists they name")
check(["e", "in", "me eti"].allSatisfy { query in
        !NXCommandPanel.sections(hits: [], query: query, picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                                 meetingFiling: [(home.id, "Home"), (work.id, "Work")]).contains { $0.title == "File Meeting" } }
      && NXCommandPanel.sections(hits: [], query: "fi", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                                 meetingFiling: [(home.id, "Home"), (work.id, "Work")]).first?.items.count == 3,
      "only the start of a word does: a letter or two inside one finds no place to file")
let nothing = NXCommandPanel.sections(hits: [], query: "zzz", picksList: false, state: selected(1), lists: lists, currentListIDs: [])
check(nothing.isEmpty, "a search that finds nothing offers nothing, so the panel says Nothing matches")
let empty = NXCommandPanel.sections(hits: [], query: "", picksList: false, state: selected(1), lists: lists, currentListIDs: [])
check(empty.map(\.title) == ["With the selected task", "Go to", "Commands"]
      && empty[0].items == [.done, .flag, .today, .tomorrow, .someday, .changeDate, .deadline, .planToday, .moveToList].map { .action($0) },
      "with nothing typed: what can be done with the selected task, then the places, then the commands")
check(empty[1].items.map(\.id) == ["go:today", "go:inbox", "go:week", "go:calendar", "go:lists", "go:activity", "go:trash", "go:Settings"]
      && [AppRoute.today, .calendar, .inbox, .lists, .thisWeek].map(NXPlaces.key) == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5"]
      && NXPlaces.key(.activity).isEmpty && NXPlaces.key(.trash).isEmpty && NXPlaces.key(.settings) == "⌘,",
      "the places in the sidebar's order, with the keys that follow it")
check(NXGoHint.stops.map { $0.title } == ["Today", "Inbox", "Upcoming", "Calendar", "Lists", "Activity"]
      && AppRoute.route(goKey: "u") == .thisWeek, "G shows all the real destinations in sidebar order")
check(!NXPlaces.symbol(.thisWeek).hasPrefix(NXPlaces.symbol(.calendar))
      && NSImage(systemSymbolName: NXPlaces.symbol(.thisWeek), accessibilityDescription: nil) != nil,
      "Upcoming has a visible symbol distinct from calendar variants in the sidebar and command palette")
for period in [PlanningPeriod.week, .month] {
    let result = NXCommandPanel.sections(hits: [], query: period.title, picksList: false, state: selected(0),
                                         lists: lists, currentListIDs: [])
    check(result.first?.items.first == .go(.upcoming(period), period.title, currentPeriod: true),
          "A typed period opens the current dates directly, even after browsing ahead")
}
var canUndo = selected(0)
canUndo.canUndo = true
func commands(_ text: String, _ state: NXCommandState) -> [NXCommandItem] {
    NXCommandPanel.sections(hits: [], query: text, picksList: false, state: state, lists: lists, currentListIDs: [],
                            sidebarSections: store.allSections()).flatMap(\.items)
}
check(commands("undo", canUndo) == [.command(.undo)] && commands("undo", selected(0)).isEmpty
      && !NXCommandItem.command(.undo).allowsDefault, "only an available Undo is offered, and requires a choice")
check(commands("new task", canUndo).first == .command(.newTask) && !empty[2].items.contains(.command(.newTask)),
      "New task is found by typing")
check(!commands("rename section", canUndo).isEmpty && commands("delete section", canUndo).isEmpty,
      "the default section can be renamed but never deleted")
let unselected = NXCommandPanel.sections(hits: [], query: "", picksList: false, state: selected(0), lists: lists, currentListIDs: [])
check(unselected.map(\.title) == ["Go to", "Commands"], "with nothing selected there's nothing to do with it")
let named = NXCommandPanel.sections(hits: [], query: "date", picksList: false, state: selected(2), lists: lists, currentListIDs: [])
check(named.map(\.title) == ["With the 2 selected tasks"] && named[0].items == [.action(.changeDate), .action(.clearDate)],
      "typed words find the commands they name")
let doneOnly = NXCommandPanel.sections(hits: [], query: "", picksList: false, state: selected(1, schedules: false, plans: false),
                                       lists: lists, currentListIDs: [])
check(doneOnly.first?.items == [.action(.done), .action(.flag), .action(.moveToList)],
      "a done task alone is offered no date and no plan")
check(NXCommandPanel.sections(hits: [], query: "date", picksList: false, state: selected(1, schedules: false),
                              lists: lists, currentListIDs: []).isEmpty, "and words that name its date find nothing to do")
let grouping = NXCommandPanel.sections(hits: [], query: "group", picksList: false, state: selected(0), lists: lists, currentListIDs: [])
check(grouping.map(\.title) == ["Commands"] && grouping[0].items == [.command(.groupTodayByList)], "\"group\" finds Group Today by list")
check(NXCommandPanel.sections(hits: [], query: "filter", picksList: false, state: selected(0), lists: lists, currentListIDs: [])
        .flatMap(\.items).contains(.command(.showOnlyFlagged))
      && NXCommandPanel.sections(hits: [], query: "schedule", picksList: false, state: selected(0), lists: lists, currentListIDs: [])
        .flatMap(\.items).contains(.command(.schedule)),
      "\"filter\" finds Show only flagged, \"schedule\" the schedule")
let places = NXCommandPanel.sections(hits: [], query: "some", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                                     labels: [(AppRoute.label(UUID()), "#errands")])
check(places.first?.items == [.go(.someday, "Someday")], "typed words find the pages ⌘K doesn't list, Someday among them")
check(NXCommandPanel.sections(hits: [], query: "errand", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                              labels: [(AppRoute.label(home.id), "#errands")]).first?.items == [.go(.label(home.id), "#errands")],
      "and a label's page")
var ticked = NXCommandState()
ticked.groupsTodayByList = true
check(NXCommandPanel.spoken(.command(.groupTodayByList), state: ticked) == "Group Today by list, on"
      && NXCommandPanel.spoken(.command(.showOnlyFlagged), state: ticked) == "Show only flagged, off"
      && NXCommandPanel.spoken(.go(.today, "Today")) == "Go to Today, ⌘1",
      "VoiceOver hears a toggle's state and a place's key")
var doneTargets = NXCommandState()
doneTargets.reopens = true
var onInbox = NXCommandState()
onInbox.onInbox = true
check(NXCommandAction.done.key(NXCommandState()) == "E" && NXCommandAction.done.key(doneTargets) == "⌘D"
      && NXCommandAction.openDetails.key(NXCommandState()) == "↩" && NXCommandAction.openDetails.key(onInbox) == "⌘↩",
      "⌘K names only keys that do it there: Reopen isn't E, and the Inbox's Return files")

// MARK: - Ask Openlist, in ⌘K (in place of the composer)

check(NXAsk.offer("what's due this week?", available: true) == .first, "a question is offered first")
check(NXAsk.offer("Do I have anything tonight", available: true) == .first, "an opening that asks is a question too")
check(NXAsk.offer("Buy milk", available: true) == .last, "anything else typed can be asked too, last")
check(NXAsk.offer("what's due this week?", available: false) == nil, "without Apple Intelligence, nothing is offered")
check(NXAsk.offer("   ", available: true) == nil, "nor with nothing typed")
let question = NXCommandPanel.sections(hits: [hit("What's due at the bank", "circle")], query: "what's due this week?",
                                       picksList: false, state: selected(1), lists: lists, currentListIDs: [], asks: true)
check(question.first?.title == "Openlist" && question.first?.items == [.ask("what's due this week?")],
      "⌘K offers Ask Openlist first for a question, above what it found")
let words = NXCommandPanel.sections(hits: [hit("Buy milk", "circle")], query: "milk", picksList: false, state: selected(1),
                                    lists: lists, currentListIDs: [], asks: true)
check(words.first?.title == "Tasks" && words.last?.items == [.ask("milk")], "and last for other words, after the task commands")
check(!NXCommandPanel.sections(hits: [], query: "what's due?", picksList: false, state: selected(0), lists: lists, currentListIDs: [],
                               asks: false).contains { $0.title == "Openlist" }, "without Apple Intelligence ⌘K doesn't offer it")
check(!NXCommandPanel.sections(hits: [], query: "", picksList: false, state: selected(0), lists: lists, currentListIDs: [], asks: true)
        .contains { $0.title == "Openlist" }, "nor with nothing typed")
check(NXCommandPanel.spoken(.ask("what's due?")) == "Ask Openlist: what's due?", "VoiceOver hears what it asks")

let ask = workbench.ask
ask.answerer = { question, _ in
    try? await Task.sleep(for: .milliseconds(150))
    return "Answered: \(question)"
}
ask.ask("what's due?", tasks: [])
check(ask.isShown && ask.asked?.answer == nil, "the panel shows the wait at once")
waitUntil { ask.asked?.answer != nil }
check(ask.asked?.answer == "Answered: what's due?", "then the answer")
ask.ask("what's late?", tasks: [])
ask.dismiss()
// Give a cancelled answer time to arrive.
RunLoop.main.run(until: Date().addingTimeInterval(0.4))
check(!ask.isShown, "Esc, typing on or closing ⌘K cancels the question, and its answer never lands")
ask.ask("first?", tasks: [])
ask.ask("second?", tasks: [])
waitUntil { ask.asked?.answer != nil }
check(ask.asked?.question == "second?" && ask.asked?.answer == "Answered: second?", "a new question replaces the last")
ask.answerer = { _, _ in nil }
ask.ask("unanswerable?", tasks: [])
waitUntil { ask.asked?.failed == true }
check(ask.asked?.answer?.isEmpty == false, "no answer says so, quietly")
ask.dismiss()
let askable = NXAsk.askable(library())
check(askable.contains { $0.title == boiler.displayTitle && $0.list == "Inbox" }, "the model reads a copy of the open tasks and their lists")

let moveTo = NXCommandPanel.sections(hits: [], query: "", picksList: true, state: selected(1), lists: lists, currentListIDs: [home.id])
check(moveTo.first?.items == [.moveTo(work.id, "Work"), .moveTo(inbox.id, "Inbox")], "Move to list… leaves out the list it's in")
let movedToWork = NXCommandPanel.sections(hits: [], query: "wo", picksList: true, state: selected(1), lists: lists, currentListIDs: [home.id])
check(movedToWork.first?.items == [.moveTo(work.id, "Work")], "and narrows to what's typed")
check(NXCommandPanel.sections(hits: [], query: "xyz", picksList: true, state: selected(1), lists: lists, currentListIDs: []).isEmpty,
      "a name no list has lists none")

// MARK: - Quick capture's page

let draft = QuickCaptureDraft(store: store, settings: AppSettings(defaults: defaults), request: QuickCaptureRequest())
check(draft.captureSource == .quickCapture, "a plain quick capture's source is quick capture")
draft.attachBrowserPage(title: "Kite Air", url: URL(string: "https://www.example.com"), appName: "Safari")
check(draft.captureSource?.kind == .browser && draft.captureSource?.appName == "Safari", "an attached page is what it adds keeps")
draft.toggleFrontPage()
check(draft.captureSource == .quickCapture, "⌥ takes the page off")
draft.attachBrowserPage(title: "Kite Air", url: URL(string: "https://www.example.com"), appName: "Safari")
let other = NSWorkspace.shared.runningApplications.first { $0.processIdentifier != NSRunningApplication.current.processIdentifier }
draft.opens(over: other)
check(draft.captureSource == .quickCapture, "opened over another app, the last browser's page gives way")
draft.attachBrowserPage(title: "Kite Air", url: URL(string: "https://www.example.com"), appName: "Safari")
draft.captureText = "Book this flight"
if case let .saved(block, _) = draft.addCapture() {
    check(block.source?.kind == .browser && block.source?.title == "Kite Air", "the task added keeps the page as its source")
} else {
    check(false, "the task is added")
}
draft.attachBrowserPage(title: "Vienna hotels", url: URL(string: "https://example.com/vienna"), appName: "Safari")
check(draft.takePasted("Pack the adapter\nPrint the tickets"), "pasting lines makes a task a line")
if case let .savedSeveral(blocks, _, _) = draft.addCapture() {
    check(blocks.count == 2 && blocks.allSatisfy { $0.source?.title == "Vienna hotels" }, "each pasted line keeps the page as its source")
} else {
    check(false, "the pasted lines are added")
}
// A page the Share sheet gave stays, whatever app the card opens over.
let shared = QuickCaptureDraft(store: store, settings: AppSettings(defaults: defaults),
                               request: QuickCaptureRequest(text: "Read this", note: "https://example.com/article"))
check(shared.captureSource?.kind == .shareSheet, "words shared keep the Share sheet as their source")
shared.opens(over: other)
check(shared.captureSource?.kind == .shareSheet, "and keep it over another app")

// A widget can ask for triage even when the Inbox is saved as a document.
// Reveal a line, then leave through the window's normal route change.
navigator.inboxListID = inbox.id
navigator.setListViewMode(.document, for: inbox.id)
workbench.go(.inbox)
navigator.showInboxTriage()
check(navigator.listViewMode(for: inbox.id) == .tasks, "The widget opens Inbox triage for this visit")
let line = Block(kind: .heading1, text: "Errands", listID: inbox.id)
navigator.reveal(try ContentReveal.resolve(.block(line.id), blocks: [line], lists: [inbox]))
check(navigator.route == .inbox && navigator.listViewMode(for: inbox.id) == .document,
      "A line reveal opens the document during triage")
workbench.go(.today)
let revisited = Navigator(defaults: defaults)
revisited.inboxListID = inbox.id
check(navigator.listViewMode(for: inbox.id) == .document && revisited.listViewMode(for: inbox.id) == .document,
      "Leaving the reveal preserves the saved Inbox presentation through relaunch")

print("✅ \(checks) Inbox, ⌘K and Quick capture checks passed")
