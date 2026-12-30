import AppKit
import Foundation
import SwiftData
@testable import OpenlistWorkbench

// The Mac's Today and date panel, through the app's own Workbench:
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

let tonightSelection = TaskDateSelection(when: .tonight(now: wednesday, calendar: calendar), deadline: nil, calendar: calendar)
check(tonightSelection.initialTime(now: wednesday, calendar: calendar) == at(2026, 9, 23, 18),
      "adding a time to Tonight starts at the evening hour")
check(tonightSelection.timed(at(2026, 9, 23, 20, 15), calendar: calendar).isEvening
      && !tonightSelection.timed(at(2026, 9, 23, 14), calendar: calendar).isEvening
      && !tonightSelection.timed(at(2026, 9, 24, 20, 15), calendar: calendar).isEvening,
      "editing an evening time keeps Tonight until the chosen day or time leaves that evening")
let deadlineOnly = TaskDateSelection(when: .unscheduled, deadline: at(2027, 1, 21), calendar: calendar)
check(deadlineOnly.referenceDay(deadline: false) == at(2027, 1, 21) && deadlineOnly.day == nil
      && !deadlineOnly.canClear(deadline: false), "a deadline gives context without selecting a planned day")
check(!deadlineOnly.timed(at(2027, 1, 21, 21), calendar: calendar).isEvening,
      "a late hour alone never moves a task into Tonight")
check(deadlineOnly.initialTime(now: at(2026, 9, 23, 23, 30), calendar: calendar) == at(2026, 9, 23, 23, 59),
      "late at night the suggested time stays ahead on the same day")

// MARK: - The app

// The window's helpers ask the application which window has the keys.
_ = NSApplication.shared

// The details card changes the title weight. A glyph that fits after the
// regular title can need its own line on the open row at the same width.
let notedTitle = "Reserve the Nishiki market tour"
let regularWidth = NXStrikeText.lineWidth(notedTitle)
let openWidth = NXStrikeText.lineWidth(notedTitle, emphasized: true)
let glyphLimit = regularWidth + 7 + NXNoteGlyph.box
check(openWidth > regularWidth, "open and regular titles use distinct measurements")
check(!NXNoteGlyph.placement(afterTitle: notedTitle, width: glyphLimit, emphasized: false).wraps,
      "a note fits at the edge of a regular row")
check(NXNoteGlyph.placement(afterTitle: notedTitle, width: glyphLimit, emphasized: true).wraps,
      "a note wraps clear of the open row's heavier title")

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

let hints = workbench.hints
check(hints.pageActions(capturesAnywhere: true) == [.row, .capture] && hints.shows(.date),
      "a new Mac shows only the row and capture shortcuts in the footer and keeps the date hint in details")
hints.record(.capture)
check(!hints.shows(.capture) && hints.shows(.row), "a reminder retires independently of the others")
hints.record(.row)
let reloaded = NXKeyHints(defaults: defaults)
check(!reloaded.showsPage(capturesAnywhere: true) && reloaded.shows(.complete), "learned actions persist locally")
reloaded.revealed = .main
check(reloaded.showsPage(capturesAnywhere: true) && !reloaded.shows(.row, in: .task(UUID())), "a hold reveals only its own window")
check(reloaded.pageActions(capturesAnywhere: false) == [.row], "⌃Space isn't offered while it captures nowhere")
reloaded.revealed = nil
check(!reloaded.showsPage(capturesAnywhere: true), "releasing Command leaves learned actions hidden")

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
check(today.lines.map(\.task.displayTitle) == ["Late", "Due today", "Planned"],
      "late, due, then planned")
check(today.fold.map(\.task.displayTitle) == ["Done in place", "Done elsewhere"],
      "what's done today goes into the Done today fold at the end, in the lists' order (MacTodayDark)")
check(model(hidesDone: true).fold.isEmpty, "View ▸ Show Done Today off leaves the fold out")
check(today.tonight.map(\.task.displayTitle) == ["Tonight"], "Tonight is its own quiet section")
check(!today.lines.contains { [flagged.id, later.id].contains($0.task.id) }, "a flag or a later day doesn't put a task on Today")
check(today.progress == (2, 6), "Today's progress counts what's done of everything it holds")
check(NXTodayProgress.of(library().tasks, workbench: workbench, now: now) == (2, 6), "the sidebar's ring counts the same")
check(today.doneToday.map(\.task.displayTitle) == ["Done in place", "Done elsewhere"]
      && model(hidesDone: true).doneToday.count == today.progress.done
      && model(flaggedOnly: true).doneToday.count == today.progress.done,
      "All done's Done today holds everything done today, whatever Show Done Today or the flagged filter leave out")
check(today.drawnIDs(foldOpen: false, allDone: false) == today.runIDs, "j and k walk the run, then Tonight")
check(today.drawnIDs(foldOpen: true, allDone: false) == (today.lines + today.tonight + today.fold).map(\.id),
      "and the Done today fold while it's open, so its rows can be selected, ranged over and acted on")
check(today.drawnIDs(foldOpen: false, allDone: true).isEmpty
      && today.drawnIDs(foldOpen: true, allDone: true) == today.doneToday.map(\.id),
      "all done, only the fold's rows, once it's open")
// Grouped by list, the rows are walked as they're drawn: list by list, in
// the groups' order (the sidebar's), whatever order the run had them in.
let lateLine = today.lines.first { $0.id == late.id }!
let otherLines = today.lines.filter { $0.id != late.id }
let groups = [NXTodayListGroup(list: nil, lines: otherLines), NXTodayListGroup(list: home, lines: [lateLine])]
let drawnGrouped: [UUID] = (otherLines + [lateLine] + today.tonight).map(\.id)
check(today.drawnIDs(groups: groups, foldOpen: false, allDone: false) == drawnGrouped && drawnGrouped != today.runIDs,
      "grouped by list, ⇧-click ranges over the rows as drawn, list by list, then Tonight, not in the run's order")
check(today.drawnIDs(groups: groups, foldOpen: true, allDone: false) == drawnGrouped + today.fold.map(\.id),
      "and the open fold after them")
check(today.late == [late.id], "Task ▸ Move Late Tasks to Today moves the late ones")

check(NXRowChips.due(late, now: now)?.label == late.when.label(now: now), "a past plan names its day")
late.deadline = now
let chips = NXRowChips.chips(for: late, options: NXRowOptions(), library: library(), workbench: workbench)
check(NXRowChips.capped(chips, to: 1).first?.id == "deadline", "a deadline survives a narrow row")
workbench.openDatePanel([late.id], anchor: NXDatePanelAnchor.deadline(late.id), hangsFromRow: false, deadline: true)
check(workbench.datePanel?.picksDeadline == true, "the deadline chip edits Deadline")
workbench.closeDatePanel()
late.deadline = nil

dueToday.deadline = now
let matchingDay = NXRowChips.chips(for: dueToday, options: NXRowOptions(), library: library(), workbench: workbench)
check(matchingDay.contains { $0.id == "deadline" } && !matchingDay.contains { $0.id == "due" },
      "Due today says today once, with the deadline still actionable")
dueToday.deadline = day(1, from: now)
check(NXRowChips.due(dueToday, now: now)?.label == "Today", "A plan before its deadline stays visible")
dueToday.deadline = nil
evening.deadline = now
check(NXRowChips.due(evening, now: now)?.label == "Tonight", "Evening is more specific than the deadline")
let section = UpcomingTasks.Timing(day: calendar.startOfDay(for: now), time: nil, coversPlannedDay: true)
let eveningChips = NXRowChips.chips(for: evening, options: NXRowOptions(timing: [evening.id: section]),
                                    library: library(), workbench: workbench)
check(eveningChips.contains { $0.label == "Evening" }, "An Upcoming heading already gives the day but not the evening")
evening.deadline = nil

// MARK: - The flag

store.setPriority(.high, for: planned)
check(planned.isFlagged, "a task with a priority reads as flagged")
workbench.star([planned.id])
check(!planned.isFlagged && planned.priority == .none, "and unflagging clears the priority with it")
store.setFlagged(true, for: [planned])
check(model(flaggedOnly: true).lines.map(\.task.displayTitle) == ["Planned"], "Filter's Flagged Only")

// MARK: - A move and its Undo

let timed = task("Timed", due: calendar.date(bySettingHour: 11, minute: 30, second: 0, of: now)!, timed: true)
check(model().runIDs == [late.id, timed.id, dueToday.id, planned.id, evening.id], "a time precedes untimed tasks")
workbench.groupsTodayByList = true
check(model().runIDs == [late.id, dueToday.id, planned.id, timed.id, evening.id], "grouping restores outline order")
workbench.groupsTodayByList = false
let outlineRows = library().taskRowsInOutlineOrder(blocks: store.blocks(inList: home.id))
let withNext = NXTodayModel.make(outline: outlineRows, workbench: workbench, now: now, hidesDone: false, flaggedOnly: false,
                                 next: timed.id)
check(!withNext.runIDs.contains(timed.id) && withNext.progress == model().progress,
      "Up next stays out of the run but still counts")
check(withNext.drawnIDs(foldOpen: false, allDone: false) == [timed.id] + withNext.runIDs,
      "J/K, X and ⌘A reach Up next first, once")
let afterNext = NXTodayModel.make(outline: outlineRows, workbench: workbench, now: now, hidesDone: false, flaggedOnly: false,
                                  next: late.id, leaving: timed.id)
check(afterNext.runIDs.contains(timed.id), "a task Up next showed before returns to the run unless it's finishing")
workbench.complete([timed.id])
check(workbench.tray?.batch != nil && workbench.tray?.batch == workbench.latestBatch
      && workbench.canUndoFromTray(workbench.tray!.id), "a completion's Undo belongs to its own logged change")
check(!NXTodayModel.make(outline: outlineRows, workbench: workbench, now: now, hidesDone: false, flaggedOnly: false,
                         next: late.id, leaving: timed.id).runIDs.contains(timed.id),
      "finishing Up next doesn't flash it into the run through its dwell")
workbench.cancelClosing([timed.id])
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
workbench.separateUndoStep()
workbench.plan([dueToday.id])
check(!dueToday.belongsInSomeday() && model().lines.contains { $0.task.id == dueToday.id },
      "Plan for Today brings an explicit Someday task into Today")
undoManager.undo()
spin(0.05)
check(dueToday.isSomeday && dueToday.selectedForDay == nil, "Undo returns the task to Someday")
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
let outgoingTray = workbench.tray!.id
workbench.showTray("Another change", icon: "calendar", undoable: true, dwell: NXMotion.toastDwell, batch: -1)
let replacementTray = workbench.tray!.id
workbench.undoFromTray(outgoingTray)
workbench.undoFromTray(replacementTray)
check(workbench.tray?.id == replacementTray && calendar.isDate(timed.dueDate!, inSameDayAs: tomorrow),
      "neither an outgoing Undo nor a tray for a different batch takes the current edit back")
undoManager.undo()
spin(0.05)
check(calendar.isDateInToday(timed.dueDate!) && workbench.tray?.text.hasPrefix("Undid") == true,
      "an Undo leaves a toast with another change's batch for what it took to say")
// Held under the pointer as Undo takes it, the toast holds nothing after it.
workbench.separateUndoStep()
workbench.setWhen([timed.id], to: .day(tomorrow), keepsTime: true)
workbench.holdTray(true, for: workbench.tray!.id)
check(workbench.trayHeld, "a toast under the pointer is held")
check(workbench.trayCountdown == nil, "the ring stops while the tray is held")
workbench.undoFromTray(workbench.tray!.id)
spin(0.05)
check(workbench.tray == nil && !workbench.trayHeld, "and Undo, taking it, lets go of the hold")
workbench.showTray("Next", icon: "calendar", dwell: 0.1)
check(eventually(workbench.tray == nil), "so the next toast goes by itself")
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
check(eventually(workbench.tray == nil), "and goes by itself")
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
check(workbench.trayCountdown?.remaining(at: .now) ?? 0 > 0.9, "leaving gives Undo a fresh window")
workbench.dismissTray()
check(workbench.trayCountdown == nil, "the countdown ends with its tray")

// MARK: - The date panel's keys

workbench.openDatePanel([later.id], anchor: NXDatePanelAnchor.row(later.id), byKey: true)
check(workbench.datePanel?.ids == [later.id] && workbench.datePanel?.byKey == true, "D opens it on the row")
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 4, "→ starts from the task's own day and moves")
workbench.moveDatePanelHighlight(by: 7)
check(workbench.datePanelHighlight == 11, "↓ moves a week")
workbench.moveDatePanelHighlight(by: 7)
check(workbench.datePanelHighlight == 18, "the cursor moves beyond two weeks")
workbench.moveDatePanelHighlight(by: -20)
check(workbench.datePanelHighlight == -2, "and back past today")
workbench.closeDatePanel()
workbench.openDatePanel([dueToday.id], anchor: NXDatePanelAnchor.row(dueToday.id), byKey: true)
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 1, "with no day, → from today lands on tomorrow")
workbench.applyDatePanelHighlight()
check(workbench.datePanel == nil, "↩ sets the highlighted day and closes")
check(eventually(dueToday.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true), "on the next turn, the day is set")
workbench.openDatePanel([dueToday.id], anchor: NXDatePanelAnchor.row(dueToday.id), byKey: true)
workbench.pickDatePanelDay(3)
check(workbench.datePanelHighlight == 2, "3 slides the highlight to the third day")
check(eventually(workbench.datePanel == nil && dueToday.dueDate.map { calendar.isDate($0, inSameDayAs: day(2, from: now)) } == true
      && workbench.tray?.text.hasPrefix("Moved to") == true), "then sets it, closes and says so")

workbench.openDatePanel([later.id], anchor: NXDatePanelAnchor.row(later.id), byKey: true)
workbench.toggleDatePanelDeadline()
check(workbench.datePanel?.picksDeadline == true, "the Deadline tab targets the deadline")
workbench.applyDatePanel(.day(day(4, from: now)), keepsTime: true)
check(eventually(later.deadline == day(4, from: now)) && later.dueDate.map { calendar.isDate($0, inSameDayAs: day(3, from: now)) } == true,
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
check(eventually(workbench.datePanel == nil && later.deadline == nil) && later.dueDate != nil,
      "⌫ in Deadline mode clears the deadline and leaves the planned day")

// MARK: - Browsing, explicit times, and menu targets

let clockDay = day(75, from: now)
let morningTask = task("Morning appointment", due: TaskWhen.day(clockDay, hour: 9, minute: 5).date, timed: true)
let lateTask = task("Evening appointment", due: TaskWhen.day(clockDay, hour: 19, minute: 40).date, timed: true)
let clockIDs = [morningTask.id, lateTask.id]
let priorRows = workbench.visibleIDs
workbench.visibleIDs = clockIDs
workbench.selection = Set(clockIDs)
check(workbench.menuTargets(for: lateTask.id) == clockIDs, "right click uses the selected rows in visible order")
check(workbench.menuTargets(for: later.id) == [later.id], "a secondary click outside the selection is local to that row")
workbench.visibleIDs = [lateTask.id]
check(workbench.menuTargets(for: lateTask.id) == [lateTask.id], "a hidden selection is never a menu target")
workbench.selection = []
workbench.visibleIDs = priorRows

morningTask.deadline = day(110, from: now)
workbench.openSelectBarDatePanel(clockIDs)
workbench.editDatePanelSchedule(.repeatRule)
check(workbench.datePanel?.schedule == nil, "a group never edits just the first task's repeat rule")
let mixedSelection = workbench.datePanelCurrent(workbench.datePanel!)
check(mixedSelection.when == nil && mixedSelection.day == clockDay && mixedSelection.mixedDeadlines
      && mixedSelection.deadline == nil && mixedSelection.canClear(deadline: true), "mixed times and deadlines never copy the first task")
workbench.moveDatePanelHighlight(by: 1)
check(workbench.datePanelHighlight == 76, "navigation starts on the actual date even months away")
workbench.browseDatePanel(day(110, from: now))
check(workbench.datePanelHighlight == nil && morningTask.when.day() == clockDay, "browsing never changes a task")
workbench.editDatePanelTime(at(2027, 10, 4, 17, 15))
check(workbench.datePanel?.month == day(110, from: now), "opening the clock keeps the month in view")
workbench.editDatePanelTime(nil)
check(workbench.datePanel?.month == day(110, from: now), "cancelling the clock keeps the month in view")
workbench.editDatePanelTime(at(2027, 10, 4, 17, 15))
workbench.pickDatePanelDate(at(2027, 12, 31))
check(workbench.datePanel?.timeDraft == at(2027, 12, 31, 17, 15) && workbench.datePanel?.month == nil
      && morningTask.when.day() == clockDay, "choosing a day in the clock editor only moves its draft")
workbench.toggleDatePanelDeadline()
check(workbench.datePanel?.timeDraft == nil && workbench.datePanel?.month == nil,
      "the clock draft and browsed month cannot carry into Deadline")
for text in ["tonight", "someday", "3pm", "fri 3pm"] {
    check(NXDatePhrase(text, request: workbench.datePanel!, now: now, calendar: calendar) == nil,
          "a deadline cannot silently discard part of a typed value")
}
workbench.applyDatePanel(.day(now, hour: 14))
check(workbench.datePanel != nil && morningTask.deadline == day(110, from: now), "a time is not a deadline")
workbench.closeDatePanel()
let movedDay = day(90, from: now)
workbench.openSelectBarDatePanel(clockIDs)
workbench.pickDatePanelDate(movedDay)
spin()
check(morningTask.when == .day(movedDay, hour: 9, minute: 5) && lateTask.when == .day(movedDay, hour: 19, minute: 40),
      "each timed task keeps its own minutes after a calendar move")
workbench.undoLast()
spin(0.05)
check(morningTask.when.day() == clockDay && lateTask.when.day() == clockDay, "one Undo reverses a whole selection")
workbench.openDatePanel([morningTask.id], anchor: NXDatePanelAnchor.row(morningTask.id))
workbench.editDatePanelTime(at(2027, 10, 4, 17, 15))
workbench.pickDatePanelDate(movedDay)
workbench.applyDatePanelHighlight()
spin()
check(morningTask.when == .day(movedDay, hour: 17, minute: 15) && morningTask.deadline == day(110, from: now),
      "Set commits the day and time without changing the deadline")
workbench.undoLast()
spin(0.05)
check(morningTask.when == .day(clockDay, hour: 9, minute: 5), "clock edits use one Undo step")
workbench.openDatePanel([morningTask.id], anchor: NXDatePanelAnchor.row(morningTask.id))
workbench.pickDatePanelDay(2)
workbench.closeDatePanel()
workbench.openDatePanel([morningTask.id], anchor: NXDatePanelAnchor.row(morningTask.id))
spin(0.3)
check(workbench.datePanel != nil && morningTask.when.day() == clockDay, "a cancelled digit cannot apply on a reopened picker")
func panelKey(_ code: UInt16, _ characters: String) -> Bool {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                isARepeat: false, keyCode: code)!
    return NextKeyHandler.handleDatePanel(event, workbench: workbench, editing: false)
}
workbench.browseDatePanel(movedDay)
workbench.editDatePanelSchedule(.reminder)
check(!panelKey(18, "1") && workbench.datePanelHighlight == nil, "a reminder owns its keys while the task calendar is hidden")
check(panelKey(53, "\u{1B}") && workbench.datePanel?.schedule == nil && workbench.datePanel?.month == movedDay,
      "Escape from Reminder returns to the month being browsed")
workbench.pickDatePanelDay(2)
workbench.editDatePanelSchedule(.repeatRule)
spin(0.3)
check(workbench.datePanel?.schedule == .repeatRule && morningTask.when.day() == clockDay,
      "a pending digit can't apply through the repeat editor")
workbench.closeDatePanel()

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

// MARK: - The day a row is drawn for

// Rows and the ring are given the day, not the time, so what they say must
// hold from its first second to its last.
func holds<Words: Hashable>(on date: Date, _ words: (Date) -> Words) -> Bool {
    Set([day(0, from: date), day(0, from: date).addingTimeInterval(10.7 * 3600), day(1, from: date).addingTimeInterval(-1)].map(words)).count == 1
}
for offset in [-400, -7, -6, -1, 0, 1, 2, 6, 7, 13, 14, 400] {
    let planned = day(offset, from: wednesday)
    let whens = [TaskWhen.day(planned), .day(planned, hour: 10, minute: 30), .evening(of: planned)]
    check(whens.allSatisfy { when in holds(on: wednesday) { when.label(now: $0) } }
          && holds(on: wednesday) { TaskDeadline.label(planned, now: $0) }
          && holds(on: wednesday) { NXFormat.dayOffset(planned, now: $0) }, "a day \(offset) from today is named the same all day")
}
let snoozed = task("Snoozed", due: calendar.date(bySettingHour: 11, minute: 30, second: 0, of: now)!, timed: true)
snoozed.deadline = day(2, from: now)
snoozed.deferredUntil = day(1, from: now)
snoozed.selectedForDay = now
let openRows = [snoozed, late, evening, planned, later]
check(holds(on: now) { now in
    openRows.map { NXRowChips.chips(for: $0, options: NXRowOptions(now: now), library: library(), workbench: workbench).map(\.label) }
}, "an open task's chips, its deadline, snooze and plan among them, hold all day")
check(holds(on: now) { now in openRows.map { $0.isPlanned(on: now) } }, "and so does being planned for today")
check(holds(on: now) { "\(NXTodayProgress.of(library().tasks, workbench: workbench, now: $0))" }, "and the ring's count")
store.context.delete(snoozed)
store.save()

// The day moves as soon as macOS says it may have, whichever way it went.
var clock = at(2026, 9, 23, 23, 59)
let currentDay = NXCurrentDay { clock }
func tell(_ word: Notification.Name, at moment: Date) {
    clock = moment
    let center = word == NSWorkspace.didWakeNotification ? NSWorkspace.shared.notificationCenter : .default
    center.post(name: word, object: nil)
    spin(0.05)
}
for (word, moment) in [(Notification.Name.NSCalendarDayChanged, at(2026, 9, 24, 8)), (.NSSystemClockDidChange, at(2026, 9, 22, 12)),
                       (.NSSystemTimeZoneDidChange, at(2026, 9, 23, 1)), (NSApplication.didBecomeActiveNotification, at(2026, 9, 26, 7)),
                       (NSWorkspace.didWakeNotification, at(2026, 9, 27, 14))] {
    tell(word, at: moment)
    check(calendar.isDate(currentDay.date, inSameDayAs: moment), "\(word.rawValue) brings rows the new day")
}
// The same day, the rows stay as they are and the pages' clocks start again.
var restarts = 0
for (word, moment) in [(NSWorkspace.didWakeNotification, at(2026, 9, 27, 16, 5)), (.NSSystemClockDidChange, at(2026, 9, 27, 15, 5))] {
    let day = currentDay.date
    withObservationTracking { _ = currentDay.minute } onChange: { MainActor.assumeIsolated { restarts += 1 } }
    tell(word, at: moment.addingTimeInterval(25))
    check(currentDay.date == day && currentDay.date(for: clock) == day, "\(word.rawValue) leaves rows be within a day")
    check(currentDay.minute == moment, "and the pages' clocks count from the minute it is")
}
check(restarts == 2, "a Mac woken the same day and a clock set back an hour start the pages' clocks again")
// New York and Panama start their days together in winter, but not in July.
do {
    let ours = NSTimeZone.default
    defer { NSTimeZone.default = ours }
    NSTimeZone.default = TimeZone(identifier: "America/New_York")!
    tell(.NSSystemTimeZoneDidChange, at: at(2027, 1, 13, 12))
    let newYork = currentDay.date
    NSTimeZone.default = TimeZone(identifier: "America/Panama")!
    tell(.NSSystemTimeZoneDidChange, at: clock.addingTimeInterval(60))
    check(currentDay.date != newYork, "another time zone draws the rows again, though the day starts at the same moment")
}

// MARK: - New task in place (MacNewTask)

let inbox = store.inboxList()!
func roots(_ list: TaskList) -> [UUID] { store.children(of: nil, listID: list.id).map(\.id) }
workbench.navigator.go(to: .today)
workbench.routeDidChange()
workbench.drawnLibrary = library()
today = model()
workbench.visibleIDs = today.runIDs
let draft = workbench.newTaskDraft
let friday = calendar.nextDate(after: day(0, from: now), matching: DateComponents(weekday: 6), matchingPolicy: .nextTime)!

// At the top, with no row focused: the Inbox's first line, which Today lists first, for today.
workbench.focusID = nil
workbench.newTask()
check(workbench.shownNewTask?.place.after == nil && workbench.shownNewTask?.place.spot == .start
      && workbench.shownNewTask?.place.listID == inbox.id, "with no row focused, ⌘N opens the row at the top of Today")
let firstRow = workbench.shownNewTask!.id
draft.captureText = "Take the bins out"
let bins = workbench.addNewTask(then: .another)!
check(bins.displayTitle == "Take the bins out" && roots(inbox).first == bins.id, "↵ adds it as the Inbox's first line")
check(calendar.isDate(bins.dueDate!, inSameDayAs: now) && !bins.includesTime, "for today, as Today's rows are")
check(workbench.shownNewTask?.id == firstRow && workbench.shownNewTask?.place.after == bins.id && draft.isBlank,
      "and the same row moves on, empty, under the task just added")
check(undoManager.canUndo && workbench.log.first?.label == "Added to Inbox", "with its Undo and its line in Changes")
check(workbench.tray == nil, "on show where it was added, the toast stays down")
draft.captureText = "Call the plumber about the boiler fri 10am"
check(draft.chips(now: now).map(\.kind) == [.day], "the typed day and time make one chip")
let boiler = workbench.addNewTask(then: .another)!
check(roots(inbox).prefix(2) == [bins.id, boiler.id] && boiler.displayTitle == "Call the plumber about the boiler",
      "the next goes under it")
check(boiler.includesTime && calendar.isDate(boiler.dueDate!, inSameDayAs: friday)
      && calendar.component(.hour, from: boiler.dueDate!) == 10, "for the day and time it names")
check(workbench.shownNewTask?.place.after == bins.id && workbench.tray?.destination?.label == "Show",
      "off Today, the row stays where it was, and the toast offers Show")
draft.captureText = "@Home tidy the shed"
let shed = workbench.addNewTask(then: .another)!
check(shed.listID == home.id && roots(home).last == shed.id, "a list typed takes it there, at that list's end")
draft.captureText = "   "
check(workbench.addNewTask(then: .another) == nil, "nothing typed adds nothing")
draft.captureText = "fri 3pm"
check(workbench.addNewTask(then: .another) == nil && draft.captureText == "fri 3pm", "nor do tokens alone, which stay")
draft.clear()

// Under a focused row: its list, straight after it, for today.
let rows = model()
workbench.visibleIDs = rows.runIDs
let onToday = rows.lines.first { !$0.task.isCompleted && $0.task.listID == home.id && $0.depth == 0 }!.task
workbench.focusID = onToday.id
workbench.newTask()
var place = workbench.shownNewTask!.place
check(place.after == onToday.id && place.listID == home.id && place.spot == .after(onToday.id) && !place.tonight,
      "Space or ⌘N opens it under the focused row, in its list")
draft.captureText = "Water the plants"
let plants = workbench.addNewTask(then: .another)!
check(roots(home).firstIndex(of: plants.id) == roots(home).firstIndex(of: onToday.id)! + 1, "the task goes right after that row")
check(calendar.isDate(plants.dueDate!, inSameDayAs: now) && plants.listID == home.id, "for today")

// In Tonight: for tonight; ⇧↵ adds it and opens its details.
workbench.focusID = evening.id
workbench.newTask()
check(workbench.shownNewTask!.place.tonight, "under a row in Tonight, the task is for tonight")
draft.captureText = "Read a chapter"
let chapter = workbench.addNewTask(then: .details)!
check(chapter.isEvening && calendar.isDate(chapter.dueDate!, inSameDayAs: now), "it's tonight's")
check(workbench.shownNewTask == nil, "⇧↵ closes the row")
spin(0.1)
check(workbench.navigator.openTaskID == chapter.id, "and opens the task's details")
undoManager.undo()
check(store.block(id: chapter.id) == nil, "Undo takes the task back, as if never added")
workbench.navigator.closeTask()

// Esc: an empty row goes; what's written is kept for the next ⌘N.
workbench.focusID = nil
workbench.newTask()
workbench.closeNewTask()
check(workbench.shownNewTask == nil && draft.isBlank, "Esc closes an empty row")
workbench.newTask()
draft.captureText = "Half a thought"
workbench.closeNewTask()
check(workbench.shownNewTask == nil && draft.captureText == "Half a thought", "and keeps what's written")
workbench.newTask()
check(draft.captureText == "Half a thought", "for the next ⌘N")
workbench.todayShowsDone = true
workbench.navigator.go(to: .lists)
workbench.routeDidChange()
check(workbench.newTaskRow == nil && draft.captureText == "Half a thought", "leaving the page closes the row, keeping it too")
check(!workbench.todayShowsDone, "and folds Done today again, as a page's own fold would be")
check(workbench.newTaskPlace() == nil, "Lists has no row to open: ⌘N there opens Quick capture")
workbench.go(.thisWeek)
let chosenDay = calendar.dateInterval(of: .weekOfYear, for: now)!.start
let tripLabel = store.findOrCreateLabel(named: "trip")!
workbench.upcomingFilters = UpcomingFilters(listID: home.id, labelID: tripLabel.id, flagged: true, slice: chosenDay)
let chosenPlace = workbench.newTaskPlace(now: now, calendar: calendar)
check(chosenPlace?.day == chosenDay && chosenPlace?.listID == home.id, "Upcoming adds to the day and list shown")
draft.aim(at: chosenPlace!)
draft.captureText = "Check passports"
check(draft.chips(now: now).map(\.kind) == [.day, .suggestedLabel]
      && draft.snapshot(draft.captureParse()).labels == ["trip"], "Upcoming suggests the selected day and label")
draft.captureText += " #trip"
check(draft.chips(now: now).map(\.kind) == [.day, .label]
      && draft.snapshot(draft.captureParse()).labels == ["trip"], "Typing the selected label uses one chip")
draft.captureText = "Check passports"
draft.captureLabelID = nil
check(draft.snapshot(draft.captureParse()).labels.isEmpty && workbench.upcomingFilters.labelID == tripLabel.id,
      "Removing a suggested label doesn't change the filter")
let tripVoice = workbench.voiceDestination()
check(tripVoice.labelID == tripLabel.id && tripVoice.listID == home.id, "Voice starts with the same list and label")
workbench.showsUpcomingFilters = true
workbench.showsUpcomingOutline = true
workbench.go(.thisMonth)
check(workbench.showsUpcomingFilters && !workbench.showsUpcomingOutline,
      "Switching periods retains the tools and closes the previous date outline")
check(workbench.upcomingFilters.slice == nil && workbench.upcomingFilters.flagged && workbench.upcomingFilters.listID == home.id,
      "The month keeps the task filters and releases the day")
workbench.upcomingFilters.browse(1)
workbench.go(.inbox)
check(!workbench.showsUpcomingFilters, "Leaving Upcoming folds the tools without dropping filters")
workbench.goToPlace(.thisWeek)
check(workbench.navigator.route == .thisMonth && workbench.upcomingFilters.offset == 1 && workbench.upcomingFilters.flagged,
      "Returning to Upcoming keeps the month and filters")
workbench.openUpcoming(.week)
check(workbench.navigator.route == .thisWeek && workbench.upcomingFilters == UpcomingFilters(),
      "The shortcut from Today shows the whole current week")
workbench.go(.someday)
check(workbench.voiceDestination().someday, "Voice defaults to Someday from the Someday view")
workbench.newTask()
draft.captureText = "Build the bookcase"
check(draft.snapshot(draft.captureParse()).isSomeday, "⌘N in Someday starts with Someday")
draft.captureText = "Build the bookcase tomorrow"
let bookcase = draft.snapshot(draft.captureParse())
check(!bookcase.isSomeday && bookcase.date != nil, "Typing a date overrides Someday")
workbench.closeNewTask()
workbench.navigator.go(to: .today)
workbench.routeDidChange()
workbench.drawnLibrary = library()
workbench.visibleIDs = model().runIDs
draft.clear()

// Flag (!), Deadline, the day the panel picks, Repeat and the note.
workbench.newTask()
draft.captureText = "Pay the rent !"
check(draft.isFlagged(draft.captureParse()), "a typed ! flags it")
draft.toggleFlag()
check(draft.captureText == "Pay the rent" && !draft.isFlagged(draft.captureParse()), "Flag takes a typed ! back out")
draft.toggleFlag()
check(draft.flagged, "and flags it again itself")
workbench.openNewTaskDatePanel(deadline: true)
check(workbench.datePanel?.forNewTask == true && workbench.datePanel?.picksDeadline == true && workbench.datePanel?.ids == [],
      "Deadline opens the date panel in deadline mode, for the task still to be added")
workbench.applyDatePanel(.day(friday))
check(workbench.datePanel == nil && draft.deadline == friday, "a day picked there is its deadline")
workbench.openNewTaskDatePanel(deadline: false)
let monday = calendar.nextDate(after: day(0, from: now), matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
workbench.applyDatePanel(.day(monday))
draft.recurrence = .weekly
draft.captureNote = "Standing order, check it went"
check(draft.chips(now: now).map(\.kind) == [.day, .repeatRule, .deadline], "chips for the day, the repeat and the deadline")
let rent = workbench.addNewTask(then: .another)!
check(rent.isFlagged && rent.deadline == friday && calendar.isDate(rent.dueDate!, inSameDayAs: monday)
      && rent.recurrence?.frequency == .weekly && rent.note == "Standing order, check it went",
      "↵ saves the flag, deadline, day, repeat and note the row set")
check(!draft.flagged && draft.deadline == nil && draft.picked == nil && draft.recurrence == nil && draft.captureNote.isEmpty,
      "and the next row starts clean")
workbench.openNewTaskDatePanel(deadline: true)
workbench.clearDatePanel()
check(draft.deadline == nil && workbench.datePanel == nil, "⌫ in the panel clears the row's deadline")

// #word: a label when there's one by that name, else the list of that name.
_ = store.findOrCreateLabel(named: "errands")
draft.captureText = "Pick up the dry cleaning #home #errands"
let read = draft.captureParse()
check(read.listID == home.id && read.labels == ["errands"], "#home names the Home list, #errands the label")
check(draft.chips(now: now).map(\.kind) == [.list(home.id), .label], "chips for the list and the label")
let cleaning = workbench.addNewTask(then: .another)!
check(cleaning.listID == home.id && cleaning.labelIDs.count == 1 && cleaning.displayTitle == "Pick up the dry cleaning",
      "and saves it in Home with the label")
_ = store.findOrCreateLabel(named: "home")
draft.captureText = "Fix the gate #home"
check(draft.captureParse().listID == nil && draft.captureParse().labels == ["home"], "once a label is called home, #home is that label")
draft.captureText = "Fix the gate @Home"
check(draft.captureParse().listID == home.id, "and @Home stays the list")
draft.clear()

// Lines pasted: a task a line, in order, where the row is, as one Undo.
workbench.focusID = onToday.id
workbench.newTask()
check(workbench.addNewTasks(pasted: "- Milk\n- Eggs\n- Bread"), "lines pasted are taken")
let pasted = roots(home).filter { id in ["Milk", "Eggs", "Bread"].contains(store.block(id: id)?.displayTitle ?? "") }
let anchorIndex = roots(home).firstIndex(of: onToday.id)!
check(pasted.map { store.block(id: $0)!.displayTitle } == ["Milk", "Eggs", "Bread"]
      && roots(home)[(anchorIndex + 1)...(anchorIndex + 3)].elementsEqual(pasted), "one task a line, in order, under the row")
check(pasted.allSatisfy { calendar.isDate(store.block(id: $0)!.dueDate!, inSameDayAs: now) }, "each for today")
check(workbench.shownNewTask?.place.after == pasted.last, "the row follows the last of them")
check(!workbench.addNewTasks(pasted: "Just one line"), "a single line pastes as words")
undoManager.undo()
check(pasted.allSatisfy { store.block(id: $0) == nil }, "one Undo takes them all back")
workbench.closeNewTask()

// Repeat overrides or clears a repeat typed in the title.
workbench.newTask()
draft.captureText = "Pay the rent every month"
check(draft.snapshot(draft.captureParse()).recurrence?.frequency == .monthly, "a typed repeat is how it repeats")
draft.setRepeat(.weekly)
check(draft.captureText == "Pay the rent" && draft.snapshot(draft.captureParse()).recurrence?.frequency == .weekly
      && draft.chips(now: now).contains { $0.kind == .repeatRule && $0.label == "Every week" },
      "Repeat's choice takes the typed one's place, and its words leave the title")
draft.captureText = "Pay the rent every month"
draft.setRepeat(nil)
check(draft.captureText == "Pay the rent" && draft.snapshot(draft.captureParse()).recurrence == nil, "Never clears a typed repeat")
let never = workbench.addNewTask(then: .another)!
check(never.recurrence == nil, "and the task doesn't repeat")
workbench.closeNewTask()

// The date panel opened for the row shows what the row's task is set to.
workbench.newTask()
draft.captureText = "Book the dentist"
workbench.openNewTaskDatePanel(deadline: false)
check(workbench.datePanelCurrent(workbench.datePanel!).when?.date.map { calendar.isDate($0, inSameDayAs: now) } == true,
      "the panel's day is the row's own, today on Today")
workbench.applyDatePanel(.day(monday))
workbench.openNewTaskDatePanel(deadline: true)
workbench.applyDatePanel(.day(friday))
workbench.openNewTaskDatePanel(deadline: false)
let current = workbench.datePanelCurrent(workbench.datePanel!)
check(current.when?.date == monday && current.deadline == friday, "then the day and deadline picked for it")
workbench.closeDatePanel()
draft.clear()

// A flag, deadline, day or repeat set before typing keeps the row's draft.
draft.toggleFlag()
check(!draft.isBlank, "a flag set is something written")
workbench.closeNewTask()
check(draft.flagged, "Esc keeps it for the next ⌘N")
draft.clear()

// ↵ from a daytime row with "tonight": the next row is Tonight's.
workbench.drawnLibrary = library()
workbench.visibleIDs = model().runIDs
workbench.focusID = onToday.id
workbench.newTask()
draft.captureText = "Read a chapter tonight"
let tonightTask = workbench.addNewTask(then: .another)!
check(tonightTask.isEvening && workbench.shownNewTask?.place.tonight == true && workbench.shownNewTask?.place.after == tonightTask.id,
      "a task that went to Tonight takes the next row there")
draft.captureText = "Brush the cat"
let cat = workbench.addNewTask(then: .another)!
check(cat.isEvening && calendar.isDate(cat.dueDate!, inSameDayAs: now), "so the next task is tonight's too")
workbench.closeNewTask()

// With Show Only Flagged on, an unflagged task isn't on show: the toast says
// where it went, and the row stays; a flagged one is.
workbench.todayFlaggedOnly = true
workbench.focusID = nil
workbench.newTask()
let topRow = workbench.shownNewTask!.place
draft.captureText = "Unflagged errand"
_ = workbench.addNewTask(then: .another)!
check(workbench.shownNewTask?.place.after == topRow.after && workbench.tray?.destination?.label == "Show",
      "an unflagged task off the flagged view gets the toast with Show, and the row stays")
draft.captureText = "Flagged errand !"
let flaggedErrand = workbench.addNewTask(then: .another)!
check(flaggedErrand.isFlagged && workbench.shownNewTask?.place.after == flaggedErrand.id, "a flagged one is on show, and the row follows it")
workbench.todayFlaggedOnly = false
workbench.closeNewTask()

// What comes into the title, typed, pasted, dropped or ⌥↩, is read before
// it's made, by the title's own field editor.
check(NXNewTaskTitleEdit.reading("milk") == .accept, "words are typed as they are")
check(NXNewTaskTitleEdit.reading("\n") == .flatten(" "), "⌥↩ alone is a space")
check(NXNewTaskTitleEdit.reading("eggs\n") == .flatten("eggs "), "a line copied with its break is that line")
check(NXNewTaskTitleEdit.reading("Milk\nEggs") == .lines("Milk\nEggs"), "two lines are a task each")
let titleEditor = NXNewTaskTitleEditor(frame: .zero)
titleEditor.isFieldEditor = true
titleEditor.allowsUndo = true
var linesIn: [String] = []
titleEditor.onLines = { linesIn.append($0) }
let titleUndo = titleEditor.typingUndo
func pasteboard(_ text: String) -> NSPasteboard {
    let board = NSPasteboard(name: NSPasteboard.Name("openlist.today-checks.\(UUID().uuidString)"))
    board.clearContents()
    board.setString(text, forType: .string)
    return board
}
titleEditor.string = "Buy milk"
titleEditor.setSelectedRange(NSRange(location: 3, length: 0))
titleEditor.insertNewlineIgnoringFieldEditor(nil)
spin(0.1)
check(titleEditor.string == "Buy  milk" && titleEditor.selectedRange() == NSRange(location: 4, length: 0) && linesIn.isEmpty,
      "⌥↩ mid-title is a space, the caret after it: the title doesn't split")
titleEditor.string = "Buy "
titleEditor.setSelectedRange(NSRange(location: 4, length: 0))
titleEditor.readSelection(from: pasteboard("eggs\n"), type: .string)
spin(0.1)
check(titleEditor.string == "Buy eggs " && linesIn.isEmpty, "a single line pasted with its break joins the title")
titleUndo.removeAllActions()
titleEditor.string = "Milk"
titleEditor.setSelectedRange(NSRange(location: 0, length: 4))
titleEditor.readSelection(from: pasteboard("Milk\nEggs"), type: .string)
spin(0.1)
check(titleEditor.string == "Milk" && linesIn == ["Milk\nEggs"], "two lines pasted over a selection are lines, and the title stays")
// A drop reads its dragged text through the same pasteboard read.
titleEditor.string = "Shop "
titleEditor.setSelectedRange(NSRange(location: 5, length: 0))
titleEditor.readSelection(from: pasteboard("Bread\nButter"), type: .string)
spin(0.1)
check(titleEditor.string == "Shop " && linesIn.last == "Bread\nButter", "so do lines dropped in")
check(titleEditor.undoManager === titleUndo && !titleUndo.canUndo,
      "and the field keeps no Undo step for lines it didn't take")
titleEditor.insertText("x", replacementRange: titleEditor.selectedRange())
spin(0.1)
check(titleUndo.canUndo && titleUndo !== undoManager, "where words it takes have theirs, on the title's own Undo")
workbench.focusID = onToday.id
workbench.newTask()
draft.captureText = "Buy "
titleEditor.onLines = { workbench.addNewTasks(pasted: $0) }
titleEditor.readSelection(from: pasteboard("Milk\nEggs"), type: .string)
spin(0.1)
check(draft.captureText == "Buy " && roots(home).contains { store.block(id: $0)?.displayTitle == "Milk" }
      && roots(home).contains { store.block(id: $0)?.displayTitle == "Eggs" }, "they add a task each where the row is")
undoManager.undo()
check(!roots(home).contains { store.block(id: $0)?.displayTitle == "Milk" }, "and one Undo takes them back")
draft.clear()

// The title's own Undo: what's typed is undone in it, then ⌘Z reaches the
// app's Undo, and ⇧⌘Z comes back last in, first out.
let undoWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 80), styleMask: [.titled], backing: .buffered,
                          defer: true)
final class SharedUndoDelegate: NSObject, NSWindowDelegate {
    let manager = UndoManager()
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { manager }
}
let sharedUndoDelegate = SharedUndoDelegate()
undoWindow.delegate = sharedUndoDelegate
let ownTitle = NXNewTaskTitleEditor(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
ownTitle.isFieldEditor = true
ownTitle.allowsUndo = true
undoWindow.contentView?.addSubview(ownTitle)
var sharedSteps: [String] = []
sharedUndoDelegate.manager.registerUndo(withTarget: sharedUndoDelegate) { _ in sharedSteps.append("undid paste") }
sharedUndoDelegate.manager.setActionName("Paste")
spin(0.05)
ownTitle.insertText("Call Sam", replacementRange: NSRange(location: 0, length: 0))
spin(0.05)
check(ownTitle.typingUndo.canUndo && sharedUndoDelegate.manager.canUndo, "typing is on the title's Undo, the paste on the app's")
ownTitle.undo(nil)
check(ownTitle.string.isEmpty && sharedSteps.isEmpty, "⌘Z takes the typing back first")
ownTitle.undo(nil)
check(sharedSteps == ["undid paste"] && !ownTitle.typingUndo.canRedo, "then the app's step, and the typing's Redo goes")
ownTitle.insertText("New words", replacementRange: NSRange(location: 0, length: 0))
spin(0.05)
check(!ownTitle.validateMenuItem(NSMenuItem(title: "Redo", action: #selector(NXNewTaskTitleEditor.redo(_:)), keyEquivalent: "")),
      "once something is typed, ⇧⌘Z has nothing older to bring back")
ownTitle.forgetTyping()
check(!ownTitle.typingUndo.canUndo, "words changed from outside the title leave it no history to replay")

// Say it instead: the voice card files what it hears for the row's day and evening.
workbench.focusID = nil
workbench.newTask()
var spoken = Workbench.voiceDestination(for: workbench.shownNewTask!.place, inbox: inbox.id)
check(spoken.listID == inbox.id && spoken.forToday && spoken.day.map { calendar.isDate($0, inSameDayAs: now) } == true && !spoken.isEvening,
      "a Today row's voice files for today")
let tonightPlace = NXNewTaskPlace(route: .today, tonight: true, listID: home.id, day: day(0, from: now))
spoken = Workbench.voiceDestination(for: tonightPlace, inbox: inbox.id)
let heardTonight = store.saveSpokenTasks([SpokenTask(snapshot: CaptureSnapshot(title: "Read the paper"))], destinationID: spoken.listID,
                                         undatedDay: spoken.undatedDay(now: now), undatedEvening: spoken.isEvening)
check(heardTonight.saved.first.map { $0.isEvening && calendar.isDate($0.dueDate!, inSameDayAs: now) } == true,
      "a Tonight row's voice files for tonight")
let fridayPlace = NXNewTaskPlace(route: .calendar, listID: inbox.id, day: friday)
spoken = Workbench.voiceDestination(for: fridayPlace, inbox: inbox.id)
let heardFriday = store.saveSpokenTasks([SpokenTask(snapshot: CaptureSnapshot(title: "Water the ferns")),
                                         SpokenTask(snapshot: CaptureSnapshot(title: "Call the bank", date: monday))],
                                        destinationID: spoken.listID, undatedDay: spoken.undatedDay(now: now))
check(heardFriday.saved.first?.dueDate == friday && heardFriday.saved.last?.dueDate == monday,
      "the Calendar's day in view for what's said with no day; a day said wins")
var somedaySnapshot = CaptureSnapshot(title: "Read a book")
somedaySnapshot.isSomeday = true
let heardSomeday = store.saveSpokenTasks([SpokenTask(snapshot: somedaySnapshot)], destinationID: inbox.id,
                                         undatedDay: day(0, from: now), undatedEvening: true)
check(heardSomeday.saved.first.map { $0.dueDate == nil && $0.isSomeday && !$0.isEvening } == true,
      "a task said for someday stays someday, whatever the row's day")
let heardFromSomeday = store.saveSpokenTasks([SpokenTask(snapshot: CaptureSnapshot(title: "Plan a trip")),
                                              SpokenTask(snapshot: CaptureSnapshot(title: "Visit friends", date: friday))],
                                             destinationID: home.id, someday: true, labels: ["trip"])
check(heardFromSomeday.saved.first.map { $0.isSomeday && $0.labelIDs == [tripLabel.id] } == true &&
      heardFromSomeday.saved.last.map { !$0.isSomeday && $0.dueDate == friday } == true,
      "Voice respects the selected label and Someday unless a date is said")
for block in heardTonight.saved + heardFriday.saved + heardSomeday.saved + heardFromSomeday.saved { store.context.delete(block) }
store.save()
workbench.closeNewTask()

// Lines pasted from a daytime row follow what's on show: into Tonight with
// a task for tonight, and not after a task that went off the page.
workbench.closeNewTask()
workbench.drawnLibrary = library()
workbench.visibleIDs = model().runIDs
workbench.focusID = onToday.id
workbench.newTask()
check(workbench.addNewTasks(pasted: "Buy oat milk\nRead the paper tonight"), "two lines, the second for tonight")
let paper = roots(home).compactMap { store.block(id: $0) }.first { $0.displayTitle == "Read the paper" }!
check(paper.isEvening && workbench.shownNewTask?.place.after == paper.id && workbench.shownNewTask?.place.tonight == true
      && draft.tonight, "the row follows into Tonight, its draft with it")
undoManager.undo()
workbench.closeNewTask()
workbench.focusID = onToday.id
workbench.newTask()
let anchored = workbench.shownNewTask!.place
check(workbench.addNewTasks(pasted: "Water the ferns\nService the bike tomorrow"), "a line for tomorrow too")
let ferns = roots(home).compactMap { store.block(id: $0) }.first { $0.displayTitle == "Water the ferns" }!
check(workbench.shownNewTask?.place.after == ferns.id && workbench.shownNewTask?.place.after != anchored.after,
      "the row follows the last task on show, not the one off the page")
undoManager.undo()
workbench.todayFlaggedOnly = true
workbench.closeNewTask()
workbench.focusID = nil
workbench.newTask()
let flaggedTop = workbench.shownNewTask!.place
check(workbench.addNewTasks(pasted: "Unflagged one\nUnflagged two"), "unflagged lines with only the flagged shown")
check(workbench.shownNewTask?.place == flaggedTop, "leave the row where it was")
undoManager.undo()
workbench.todayFlaggedOnly = false
workbench.closeNewTask()

// Repeat's ticks: a typed "every week" is Every week.
let wednesdayRule = Recurrence(frequency: .weekly, interval: 1, weekdays: [calendar.component(.weekday, from: now)])
check(wednesdayRule.matchesQuickPick(.weekly, day: now) && !wednesdayRule.matchesQuickPick(.weekdaysOnly, day: now),
      "a weekly rule on the day it starts ticks Every week")
check(!Recurrence(frequency: .weekly, weekdays: [2, 4]).matchesQuickPick(.weekly, day: now),
      "one on other days doesn't")
workbench.newTask()
draft.captureText = "Bins out every week"
let weeklyDraft = draft.snapshot(draft.captureParse())
check(weeklyDraft.recurrence?.matchesQuickPick(.weekly, day: weeklyDraft.date ?? now) == true, "as typed")
workbench.openNewTaskDatePanel(deadline: false)
let pickedStart = day(2, from: now)
workbench.pickDatePanelDate(pickedStart)
let pickedBins = draft.snapshot(draft.captureParse())
check(pickedBins.date == pickedStart && pickedBins.recurrence?.weekdays == [calendar.component(.weekday, from: pickedStart)],
      "a day picked over every week becomes its first day and its weekday")
draft.captureText = "Bins out every Monday 10am"
workbench.openNewTaskDatePanel(deadline: false)
workbench.pickDatePanelDate(friday)
let weeklyBins = draft.snapshot(draft.captureParse())
check(weeklyBins.date == TaskWhen.day(friday, hour: 10).date && weeklyBins.includesTime && weeklyBins.recurrence?.weekdays == [2],
      "a Friday picked over every Monday 10am keeps the time and the named weekday")
draft.captureText += " tomorrow"
check(draft.snapshot(draft.captureParse()).date == day(1, from: now), "a newly typed day overrides the pick")
draft.clear()
draft.captureText = "Water plants every morning"
workbench.openNewTaskDatePanel(deadline: false)
workbench.pickDatePanelDate(friday)
let morningDraft = draft.snapshot(draft.captureParse())
check(morningDraft.title == "Water plants" && morningDraft.recurrence == .daily && morningDraft.date == TaskWhen.day(friday, hour: 9).date,
      "Picking a first day keeps the daily morning repeat")
draft.clear()

// Undo after a paste folds again the headings it opened.
let folded = store.createList(title: "Folded")
let heading = store.appendBlock(kind: .heading1, text: "Someday", to: DocumentContext(listID: folded.id))
_ = store.appendBlock(kind: .task, text: "Under it", to: DocumentContext(listID: folded.id))
store.setCollapsed(true, for: heading)
store.save()
check(workbench.addNewTasks(pasted: "Tidy @Folded\nSweep @Folded"), "lines naming another list go there")
check(!heading.isCollapsed, "opening the heading folded at its end")
undoManager.undo()
check(heading.isCollapsed, "and Undo folds it again")
workbench.closeNewTask()

// #word: an archived list is no list to name.
let garage = store.createList(title: "Garage")
store.setArchived(true, for: garage)
draft.captureText = "Clear the shelves #garage"
check(draft.captureParse().listID == nil && draft.captureParse().labels == ["garage"], "#garage, archived, is a label")
draft.clear()

// Every page's row: a list's top, the Inbox's end, the Calendar's day, a label's label.
workbench.navigator.go(to: .list(home.id))
workbench.routeDidChange()
workbench.newTask()
place = workbench.shownNewTask!.place
check(place.spot == .start && place.listID == home.id && place.day == nil && place.followsRows, "a list's opens at its top")
draft.captureText = "First thing"
let first = workbench.addNewTask(then: .another)!
check(roots(home).first == first.id && first.dueDate == nil, "and adds the list's first line, undated")
workbench.navigator.go(to: .inbox)
workbench.routeDidChange()
workbench.newTask()
place = workbench.shownNewTask!.place
check(place.listID == inbox.id && place.spot == .end && !place.followsRows, "the Inbox's at the end, where a new capture lands")
workbench.navigator.go(to: .calendar)
workbench.routeDidChange()
workbench.newTask()
place = workbench.shownNewTask!.place
check(place.listID == inbox.id && place.day.map { calendar.isDate($0, inSameDayAs: now) } == true, "the Calendar's, for the day in view")
workbench.calendarAnchor = day(14, from: now)
workbench.newTask()
check(workbench.shownNewTask!.place.day.map { calendar.isDate($0, inSameDayAs: workbench.calendarStart(now: now)) } == true,
      "in another week, the selected day")
let calendarSelection = CalendarWeek.days(count: 7, from: now, calendar: workbench.settings.calendar)
    .first { !calendar.isDate($0, inSameDayAs: now) }!
workbench.openCalendarDay(calendarSelection, now: now)
check(workbench.calendarDays == 1 && workbench.calendarShows(calendarSelection, now: now) && !workbench.calendarShows(now, now: now),
      "Day follows one selected date even in the current week")
workbench.stepCalendar(by: 1, now: now)
check(workbench.calendarShows(day(1, from: calendarSelection), now: now), "Day advances by a single date")
workbench.stepCalendar(by: -1, now: now)
for display in [CalendarDisplay.day, .agenda, .week] {
    workbench.calendarDisplay = display
    check(workbench.newTaskPlace(now: now, calendar: calendar)?.day == calendarSelection,
          "Switching Calendar views preserves the capture date")
}
workbench.stepCalendar(by: 1, now: now)
check(workbench.calendarStart(now: now) == day(7, from: calendarSelection), "Week keeps the same weekday when stepping")
workbench.stepCalendar(by: -1, now: now)
check(workbench.calendarStart(now: now) == calendarSelection, "Stepping back into the current week keeps the selection")
workbench.selectCalendarDate(now, now: now)
check(workbench.calendarAnchor == nil && !workbench.showsEarlierCalendarDays, "Today resumes following the current date")
let lateSlot = day(2, from: now).addingTimeInterval(21 * 3600)
workbench.showCalendarTime(lateSlot)
check(workbench.calendarDisplay == .day && workbench.calendarRequestedTime == lateSlot
      && workbench.calendarShows(lateSlot, now: now), "Show in Calendar opens the specified slot, including late in the day")
workbench.selectCalendarDate(now, now: now)
check(workbench.calendarRequestedTime == nil, "Browsing a date clears a previous request to show a specific time")
workbench.calendarDisplay = .week
let errands = store.allLabels().first { $0.name == "errands" }!
workbench.navigator.go(to: .label(errands.id))
workbench.routeDidChange()
workbench.newTask()
draft.captureText = "Post the parcel"
let parcel = workbench.addNewTask(then: .another)!
check(parcel.labelIDs == [errands.id] && parcel.listID == inbox.id, "a label's gives the task that label, in the Inbox")
workbench.closeNewTask()

workbench.navigator.go(to: .today)
workbench.routeDidChange()
workbench.drawnLibrary = library()
check(Set(workbench.todayToPlan(now: now)) == Set(model().toPlan), "Task ▸ Fit Today into Calendar takes Today's tasks with no time")
check(workbench.todayLate(now: now) == model().late, "and Move Late Tasks to Today its late ones")

print("✅ \(checks) Today and date panel checks passed")
