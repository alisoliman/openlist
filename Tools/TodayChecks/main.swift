import AppKit
import Foundation
import SwiftData

// The Mac's 2030 Today and date panel, through the app's own Workbench:
// what the type box reads, the words a row's chip and the toast say, the
// busy dots, Today's run of rows, a move and its Undo, the flag, the
// panel's keyboard highlight and Today's progress. Built with the whole app
// target, as the widget-workbench suite is (its Support.swift stands in for
// the entry point and the MCP package).

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    guard value() else { fatalError("FAIL: \(message)") }
}

let calendar = Calendar.current
func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}
func day(_ offset: Int, from date: Date) -> Date {
    calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date))!
}

// MARK: - The type box and its words, through the model

// Wednesday 23 September 2026, 10:40, the review sessions' moment.
let wednesday = at(2026, 9, 23, 10, 40)
func parse(_ text: String) -> TaskWhen? { DateParser.parseWhen(text, reference: wednesday, calendar: calendar) }
check(parse("fri 3pm") == .day(at(2026, 9, 25), hour: 15), "fri 3pm is Friday at 15:00")
check(parse("tomorrow") == .day(at(2026, 9, 24)), "tomorrow")
check(parse("3pm") == .day(at(2026, 9, 23), hour: 15), "a time alone is today's")
check(parse("tonight") == .evening(of: at(2026, 9, 23)), "tonight is this evening")
check(parse("someday") == .someday, "someday")
check(parse("next week") == .day(at(2026, 9, 28)), "next week is the coming Monday")
check(parse("") == nil && parse("groceries") == nil, "nothing, or words that aren't a date, read as nothing")
check(parse("fri 3pm")?.description(now: wednesday) == "Friday 25 September, 15:00", "the understood line, as the design writes it")
check(TaskWhen.evening(of: at(2026, 9, 23)).label(now: wednesday) == "Tonight", "a row's chip says Tonight")
check(TaskWhen.day(at(2026, 9, 25), hour: 15).label(now: wednesday) == "Fri 25 · 15:00", "and a day with its time")
check(TaskDeadline.label(at(2026, 9, 23), now: wednesday) == "Due today" && TaskDeadline.label(at(2026, 9, 25), now: wednesday) == "Due Fri",
      "a deadline's words")

// MARK: - The app

// The window's helpers ask the application which window has the keys.
_ = NSApplication.shared

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self,
                     WorkSession.self, CompletionRecord.self, SchedulePlacement.self])
let configuration = ModelConfiguration(schema: schema, url: directory.appendingPathComponent("Today.store"), cloudKitDatabase: .none)
let container = try ModelContainer(for: schema, configurations: [configuration])
let store = Store(context: container.mainContext)
store.bootstrap()
let defaults = ReviewSession.defaults
defer { defaults.removePersistentDomain(forName: ReviewSession.suiteName) }
let coordinator = CalendarCoordinator(store: store, defaults: defaults,
                                      externalCalendars: ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: []))
coordinator.bootstrap(now: .now, monitorsEnabled: false)
let workbench = Workbench(store: store, navigator: Navigator(defaults: defaults), settings: AppSettings(defaults: defaults),
                          calendar: coordinator, defaults: defaults)
let undoManager = UndoManager()
workbench.undoManager = undoManager
workbench.installCompletionUndo()

let now = Date.now
let home = store.createList(title: "Home", icon: "🏡", accent: .green, in: store.defaultSection())
var nextIndex = 0.0
func task(_ title: String, due: Date? = nil, timed: Bool = false) -> Block {
    nextIndex += 1
    let task = Block(kind: .task, text: title, listID: home.id, sortIndex: nextIndex)
    store.context.insert(task)
    if let due { store.setDueDate(due, includesTime: timed, for: task) }
    store.save()
    return task
}
func spin(_ seconds: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

// MARK: - Busy dots

let soon = [day(0, from: now), day(1, from: now), day(2, from: now)]
let busyA = task("Busy A", due: soon[1]), busyB = task("Busy B", due: soon[1])
let busyDone = task("Busy done", due: soon[1])
store.complete(busyDone, now: now)
let events = (0..<4).map { index in
    DateInterval(start: soon[2].addingTimeInterval(Double(9 + index) * 3600), duration: 3600)
}
let dots = store.busyCounts(events: events, from: now, days: 3).map(BusyDays.dots(for:))
check(dots == [0, 2, 3], "a day's dots are its open tasks and events, at most three, without done tasks")
for busy in [busyA, busyB, busyDone] { store.context.delete(busy) }
store.save()

// MARK: - Today's run, from the model

let late = task("Late", due: day(-2, from: now))
let dueToday = task("Due today", due: day(0, from: now))
let evening = task("Tonight")
store.applyWhen(.tonight(now: now), to: evening, now: now)
let planned = task("Planned")
store.selectForToday(planned)
let flagged = task("Flagged")
store.setFlagged(true, for: [flagged])
let doneHere = task("Done in place", due: day(0, from: now))
store.complete(doneHere, now: now)
let doneElsewhere = task("Done elsewhere")
store.complete(doneElsewhere, now: now)
let later = task("Later", due: day(3, from: now))
store.save()

func library() -> NextLibrary {
    let kind = BlockKind.task.rawValue
    let tasks = (try? store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.kindRaw == kind && $0.trashID == nil }))) ?? []
    return NextLibrary(lists: store.allLists(), sections: store.allSections(), labels: [], tasks: tasks)
}
func model(hidesDone: Bool = false, flaggedOnly: Bool = false) -> NXTodayModel {
    let library = library()
    return NXTodayModel.make(outline: library.taskRowsInOutlineOrder(blocks: store.blocks(inList: home.id)),
                             workbench: workbench, now: now, hidesDone: hidesDone, flaggedOnly: flaggedOnly)
}
var today = model()
check(today.lines.map(\.task.displayTitle) == ["Late", "Due today", "Planned", "Done in place", "Done elsewhere"],
      "one run in the list's order, done ones struck through where they were, what was done elsewhere after")
check(today.tonight.map(\.task.displayTitle) == ["Tonight"], "Tonight is its own quiet section")
check(!today.lines.contains { [flagged.id, later.id].contains($0.task.id) }, "a flag or a later day doesn't put a task on Today")
check(today.progress == (2, 6), "Today's progress counts what's done of everything it holds")
check(NXTodayProgress.of(library().tasks, workbench: workbench, now: now) == (2, 6), "the sidebar's ring counts the same")
check(model(hidesDone: true).lines.allSatisfy { !$0.task.isCompleted }, "Filter's Show Done Today off leaves them out")
check(today.rowIDs == (today.lines + today.tonight).map(\.id), "j and k walk the run, then Tonight")
check(today.late == [late.id], "⋯ moves the late ones to today")

// MARK: - The flag

workbench.star([dueToday.id])
check(dueToday.isFlagged, "Flag flags")
workbench.star([dueToday.id])
check(!dueToday.isFlagged, "and again unflags")
store.setPriority(.high, for: planned)
check(planned.isFlagged, "a task with a priority reads as flagged")
workbench.star([planned.id])
check(!planned.isFlagged && planned.priority == .none, "and unflagging clears the priority with it")
store.setFlagged(true, for: [planned])
check(model(flaggedOnly: true).lines.map(\.task.displayTitle) == ["Planned"], "Filter's Flagged Only")

// MARK: - A move and its Undo

let timed = task("Timed", due: calendar.date(bySettingHour: 11, minute: 30, second: 0, of: now)!, timed: true)
let tomorrow = day(1, from: now)
// Each a step of its own, as each event is in the app.
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
check(calendar.isDate(timed.dueDate!, inSameDayAs: tomorrow) && timed.includesTime
      && calendar.component(.hour, from: timed.dueDate!) == 11, "moved to a day, a timed task keeps its time")
check(workbench.tray?.text == "Moved to Tomorrow · 11:30" && workbench.tray?.dwell == NXMotion.toastDwell
      && workbench.tray?.undoable == true, "the toast says where, with Undo, for 4 seconds")
workbench.undoLast()
check(calendar.isDateInToday(timed.dueDate!) && calendar.component(.hour, from: timed.dueDate!) == 11,
      "Undo puts the day back")
// Once Undo has settled.
spin(0.05)
check(workbench.tray == nil, "and the toast goes with it")
check(workbench.restored == [timed.id], "only the row Undo brought back takes the restored tint")
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
// ⌘Z with a field's text view first, or Edit ▸ Undo: the window's manager, not undoLast.
undoManager.undo()
spin(0.05)
check(calendar.isDateInToday(timed.dueDate!) && workbench.tray == nil,
      "the toast goes with its move however Undo came, as the prototype's does")
workbench.setWhen([dueToday.id], to: .day(tomorrow, hour: 15))
check(dueToday.includesTime && calendar.component(.hour, from: dueToday.dueDate!) == 15, "a typed time sets the time")
workbench.setWhen([dueToday.id], to: .someday)
check(dueToday.isSomeday && dueToday.dueDate == nil && workbench.tray?.text == "Moved to Someday", "Someday")
workbench.setWhen([dueToday.id], to: .tonight(now: now))
check(dueToday.isEvening && workbench.tray?.text == "Moved to Tonight", "Tonight, the evening's quiet section")
workbench.setWhen([dueToday.id], to: .unscheduled)
check(dueToday.dueDate == nil && !dueToday.isSomeday && workbench.tray?.text == "Date cleared", "⌫ clears the date")
check(planned.isPlanned(on: now), "planned for today")
workbench.setWhen([planned.id], to: .tomorrow(now: now))
check(!planned.isPlanned(on: now) && !model().lines.contains { $0.task.id == planned.id },
      "moved off today, a task planned for today leaves Today")
workbench.separateUndoStep()
workbench.setDeadline([timed.id], to: now)
check(timed.deadline == calendar.startOfDay(for: now) && workbench.tray?.text == "Due today", "a deadline, the only red")
undoManager.undo()
spin(0.05)
check(timed.deadline == nil && workbench.tray == nil, "and its Undo, the toast going with it")
// Two Undos in turn: the first takes its own toast, the second, whose toast
// has gone, says what it took rather than clear another's.
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
workbench.separateUndoStep()
workbench.setDeadline([timed.id], to: now)
undoManager.undo()
undoManager.undo()
spin(0.05)
check(timed.deadline == nil && calendar.isDateInToday(timed.dueDate!) && workbench.tray?.text.hasPrefix("Undid") == true,
      "an Undo takes only the toast of the change it undoes")
// Another change's toast, up as this one's Undo comes, stays its own: this
// Undo says what it took rather than clear it.
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
workbench.showTray("Another change", icon: "calendar", undoable: true, dwell: NXMotion.toastDwell, batch: -1)
undoManager.undo()
spin(0.05)
check(calendar.isDateInToday(timed.dueDate!) && workbench.tray?.text.hasPrefix("Undid") == true,
      "an Undo leaves a toast with another change's batch for what it took to say")
// Held under the pointer as Undo takes it, the toast holds nothing after it.
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
workbench.holdTray(true, for: workbench.tray!.id)
check(workbench.trayHeld, "a toast under the pointer is held")
undoManager.undo()
spin(0.05)
check(workbench.tray == nil && !workbench.trayHeld, "and Undo, taking it, lets go of the hold")
workbench.showTray("Next", icon: "calendar", dwell: 0.1)
spin(0.4)
check(workbench.tray == nil, "so the next toast goes by itself")
workbench.holdTray(false, for: UUID())
check(!workbench.trayHeld, "and the pointer leaving with no toast up holds nothing")
// Any other toast held as its Undo comes: the "Undid" that replaces it,
// in its place under the pointer, counts down from the start.
workbench.separateUndoStep()
workbench.star([timed.id])
check(workbench.tray?.undoable == true && workbench.tray?.dwell == nil, "a flag's toast is the Undo window's")
workbench.holdTray(true, for: workbench.tray!.id)
undoManager.undo()
spin(0.05)
check(workbench.tray?.text.hasPrefix("Undid") == true && !workbench.trayHeld,
      "and its Undo, taken under the pointer, says so with no hold left over")
workbench.holdTray(true, for: workbench.tray!.id)
workbench.showTray("Next", icon: "calendar", dwell: 0.1)
check(!workbench.trayHeld, "a new message replacing a held toast isn't held")
spin(0.4)
check(workbench.tray == nil, "and goes by itself")
// A toast fading out speaks only for itself: its exit leaves the one now up held.
workbench.showTray("First", icon: "calendar", dwell: 5)
let leaving = workbench.tray!.id
workbench.dismissTray()
workbench.showTray("Second", icon: "calendar", dwell: 5)
let shown = workbench.tray!.id
workbench.holdTray(true, for: shown)
workbench.holdTray(false, for: leaving)
check(workbench.trayHeld, "a leaving toast's exit doesn't let go of the toast under the pointer")
workbench.holdTray(true, for: leaving)
workbench.holdTray(false, for: shown)
check(!workbench.trayHeld, "nor does it hold one, which the pointer leaving lets go")
workbench.dismissTray()

// MARK: - The date panel's keys

workbench.openDatePanel([later.id], anchor: NXDatePanelAnchor.row(later.id), byKey: true)
check(workbench.datePanel?.ids == [later.id] && workbench.datePanel?.byKey == true, "D opens it on the row")
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 4, "→ starts from the task's own day and moves")
workbench.moveDatePanelHighlight(by: 7)
check(workbench.datePanelHighlight == 11, "↓ moves a week")
workbench.moveDatePanelHighlight(by: 7)
check(workbench.datePanelHighlight == 13, "and stops at the last day")
workbench.moveDatePanelHighlight(by: -20)
check(workbench.datePanelHighlight == 0, "and at today")
workbench.closeDatePanel()
workbench.openDatePanel([dueToday.id], anchor: NXDatePanelAnchor.row(dueToday.id), byKey: true)
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 1, "with no day, → from today lands on tomorrow")
workbench.applyDatePanelHighlight()
check(workbench.datePanel == nil, "↩ sets the highlighted day and closes")
spin()
check(dueToday.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true, "on the next turn, the day is set")
workbench.openDatePanel([dueToday.id], anchor: NXDatePanelAnchor.row(dueToday.id), byKey: true)
workbench.pickDatePanelDay(3)
check(workbench.datePanelHighlight == 2, "3 slides the highlight to the third day")
spin(0.6)
check(workbench.datePanel == nil && calendar.isDate(dueToday.dueDate!, inSameDayAs: day(2, from: now))
      && workbench.tray?.text.hasPrefix("Moved to") == true, "then sets it, closes and says so")

workbench.openDatePanel([later.id], anchor: NXDatePanelAnchor.row(later.id), byKey: true)
workbench.toggleDatePanelDeadline()
check(workbench.datePanel?.picksDeadline == true, "the Deadline row turns the days to picking the deadline")
workbench.applyDatePanel(.day(day(4, from: now)), keepsTime: true)
spin()
check(later.deadline == day(4, from: now) && calendar.isDate(later.dueDate!, inSameDayAs: day(3, from: now)),
      "a day picked then is the deadline, and when it's planned stays")

// MARK: - Deadline mode

workbench.openDatePanel([later.id], anchor: NXDatePanelAnchor.row(later.id), byKey: true)
workbench.toggleDatePanelDeadline()
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 5, "in Deadline mode the arrows start from the deadline, not the planned day")
workbench.applyDatePanel(.someday)
spin()
check(workbench.datePanel != nil && later.deadline == day(4, from: now) && !later.isSomeday,
      "Someday is no deadline: in Deadline mode it sets nothing and the panel stays")
workbench.clearDatePanel()
spin()
check(workbench.datePanel == nil && later.deadline == nil && later.dueDate != nil,
      "⌫ in Deadline mode clears the deadline and leaves the planned day")

// MARK: - Undo of the flag and of a cleared date

// The undo manager groups a run loop pass's changes as one step, as a
// window's does a click's: each change here is a pass of its own.
let undoable = task("Undoable", due: day(0, from: now))
spin(0.05)
workbench.star([undoable.id])
spin(0.05)
check(undoable.isFlagged, "flagged")
workbench.undoLast()
check(!undoable.isFlagged, "Undo takes the flag back")
workbench.star([undoable.id])
spin(0.05)
workbench.star([undoable.id])
spin(0.05)
check(!undoable.isFlagged, "unflagged")
workbench.undoLast()
check(undoable.isFlagged, "Undo puts the flag back")
workbench.setWhen([undoable.id], to: .unscheduled)
spin(0.05)
check(undoable.dueDate == nil, "date cleared")
workbench.undoLast()
check(undoable.dueDate.map { calendar.isDateInToday($0) } == true, "Undo puts the cleared date back")

// MARK: - Nothing to change, nothing to undo

spin(0.05)
let quiet = workbench.tray?.id
let lastStep = undoManager.undoActionName
workbench.setDeadline([undoable.id], to: nil)
workbench.setWhen([undoable.id], to: .today(now: now))
workbench.star([])
check(workbench.tray?.id == quiet && undoManager.undoActionName == lastStep,
      "a deadline already cleared and a day already set push no toast and no Undo step")

// MARK: - Completed tasks

workbench.openDatePanel([doneHere.id], anchor: NXDatePanelAnchor.row(doneHere.id), byKey: true)
check(workbench.datePanel == nil, "a done task opens no date panel")
let doneDue = doneHere.dueDate
workbench.setWhen([doneHere.id], to: .tomorrow(now: now))
check(doneHere.dueDate == doneDue && workbench.tray?.id == quiet, "a done task keeps its date")
workbench.setDeadline([doneHere.id], to: now)
check(doneHere.deadline == nil && workbench.tray?.id == quiet, "and gets no deadline")

// MARK: - Today's progress on the day's clock

let tomorrowNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day(1, from: now))!
check(NXTodayProgress.of(library().tasks, workbench: workbench, now: tomorrowNoon).done == 0,
      "past midnight, what was done yesterday no longer counts as today's")

// MARK: - The composer's questions

check(NXComposerAsk.route("what's due this week?", available: true) == .ask, "a question is asked")
check(NXComposerAsk.route("Do I have anything tonight", available: true) == .ask, "an opening that asks is a question too")
check(NXComposerAsk.route("Buy milk", available: true) == .add, "a task is added")
check(NXComposerAsk.route("what's due this week?", available: false) == .add, "without Apple Intelligence, it's a task")
check(NXComposerAsk.route("   ", available: true) == .nothing, "nothing typed does nothing")
let ask = NXComposerAsk()
ask.answerer = { question, _ in
    try? await Task.sleep(for: .milliseconds(150))
    return "Answered: \(question)"
}
ask.ask("what's due?", tasks: [])
check(ask.isShown && ask.asked?.answer == nil, "it shows the wait at once")
spin(0.4)
check(ask.asked?.answer == "Answered: what's due?", "then the answer")
ask.ask("what's late?", tasks: [])
ask.dismiss()
spin(0.4)
check(!ask.isShown, "Esc, or typing on, cancels the question and its answer never lands")
ask.ask("first?", tasks: [])
ask.ask("second?", tasks: [])
spin(0.4)
check(ask.asked?.question == "second?" && ask.asked?.answer == "Answered: second?", "a new question replaces the last")
ask.answerer = { _, _ in nil }
ask.ask("unanswerable?", tasks: [])
spin(0.1)
check(ask.asked?.failed == true && ask.asked?.answer?.isEmpty == false, "no answer says so, quietly")

// Leaving Today puts its answer away, and the model's work on it.
workbench.navigator.go(to: .today)
workbench.routeDidChange()
workbench.composerAsk.answerer = { question, _ in
    try? await Task.sleep(for: .milliseconds(150))
    return "Answered: \(question)"
}
workbench.composerAsk.ask("what's due?", tasks: [])
workbench.navigator.go(to: .lists)
workbench.routeDidChange()
spin(0.4)
check(!workbench.composerAsk.isShown, "leaving Today dismisses its answer, and the answer never lands")
workbench.navigator.go(to: .today)
workbench.routeDidChange()

print("✅ \(checks) Today and date panel checks passed")
