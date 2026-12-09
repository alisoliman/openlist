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

// MARK: - The type box

// Wednesday 23 September 2026, 10:40, the review sessions' moment.
let wednesday = at(2026, 9, 23, 10, 40)
func parse(_ text: String) -> NXWhen? { NXWhenParser.parse(text, now: wednesday, calendar: calendar) }
check(parse("fri 3pm") == .day(at(2026, 9, 25), time: at(2026, 9, 25, 15)), "fri 3pm is Friday at 15:00")
check(parse("Friday at 9am") == .day(at(2026, 9, 25), time: at(2026, 9, 25, 9)), "a weekday at a time")
check(parse("tomorrow") == .day(at(2026, 9, 24), time: nil), "tomorrow")
check(parse("tom") == .day(at(2026, 9, 24), time: nil), "tomorrow, begun")
check(parse("today") == .day(at(2026, 9, 23), time: nil), "today")
check(parse("3pm") == .day(at(2026, 9, 23), time: at(2026, 9, 23, 15)), "a time alone is today's")
check(parse("9:30") == .day(at(2026, 9, 23), time: at(2026, 9, 23, 9, 30)), "a 24-hour time")
check(parse("tonight") == .tonight(at(2026, 9, 23)), "tonight")
check(parse("evening") == .tonight(at(2026, 9, 23)), "the evening is tonight")
check(parse("someday") == .someday, "someday")
check(parse("next week") == .day(at(2026, 9, 28), time: nil), "next week is the coming Monday")
check(parse("wed") == .day(at(2026, 9, 30), time: nil), "today's weekday is a week on")
check(parse("thu") == .day(at(2026, 9, 24), time: nil), "the coming weekday")
check(parse("next fri") == .day(at(2026, 10, 2), time: nil), "next with a weekday is the one after the coming one")
check(parse("23 oct") == .day(at(2026, 10, 23), time: nil), "the capture parser's dates")
check(parse("") == nil && parse("   ") == nil, "nothing typed reads as nothing")
check(parse("groceries") == nil, "words that aren't a date read as nothing")

// MARK: - The words

check(NXWhenText.preview(.day(at(2026, 9, 25), time: at(2026, 9, 25, 15)), now: wednesday) == "Friday 25 September, 15:00",
      "the understood line, as the design writes it")
check(NXWhenText.preview(.day(at(2026, 9, 24), time: nil), now: wednesday) == "Tomorrow", "tomorrow understood")
check(NXWhenText.preview(.tonight(at(2026, 9, 23)), now: wednesday) == "Tonight", "tonight understood")
check(NXWhenText.preview(.someday, now: wednesday) == "Someday", "someday understood")
check(NXWhenText.preview(.day(at(2027, 1, 4), time: nil), now: wednesday) == "Monday 4 January 2027",
      "another year's day says its year")
check(NXWhenText.dayWord(at(2026, 9, 23), now: wednesday) == "Today", "today's word")
check(NXWhenText.dayWord(at(2026, 9, 22), now: wednesday) == "Yesterday", "yesterday's word")
check(NXWhenText.dayWord(at(2026, 9, 25), now: wednesday) == "Fri 25", "a day this fortnight")
check(NXWhenText.dayWord(at(2026, 11, 3), now: wednesday) == "3 Nov", "a day further off")
check(NXWhenText.chip(for: .day(at(2026, 9, 25), time: at(2026, 9, 25, 15)), keepingTimeOf: nil, now: wednesday)
      == "Fri 25 · 15:00", "the toast's words for a day and a time")
check(NXWhenText.chip(for: .none, keepingTimeOf: nil, now: wednesday) == "No date", "no date")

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
busyDone.isCompleted = true
let meetings = (0..<4).map { index in
    FixedBusyTime(id: "m\(index)", title: "Meeting", start: soon[2].addingTimeInterval(Double(9 + index) * 3600),
                  end: soon[2].addingTimeInterval(Double(10 + index) * 3600))
} + [FixedBusyTime(id: "hold", title: "Away", start: soon[0], end: soon[0].addingTimeInterval(86_400))]
let dots = NXBusyDays.counts(for: soon, tasks: [busyA, busyB, busyDone], meetings: meetings)
check(dots == [0, 2, 3], "a day's dots are its open tasks and meetings, at most three, without all-day holds or done tasks")
for busy in [busyA, busyB, busyDone] { store.context.delete(busy) }
store.save()

// MARK: - Today's run

let late = task("Late", due: day(-2, from: now))
let dueToday = task("Due today", due: day(0, from: now))
let evening = task("Tonight", due: calendar.date(bySettingHour: 19, minute: 0, second: 0, of: now)!, timed: true)
let planned = task("Planned")
store.selectForToday(planned)
let flagged = task("Flagged")
store.toggleStar(flagged)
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
check(today.lines.map(\.task.displayTitle) == ["Late", "Due today", "Done in place", "Planned", "Flagged", "Done elsewhere"],
      "one run: late, due, planned and flagged in their list's order, done ones struck through where they were, and what was done elsewhere after")
check(today.tonight.map(\.task.displayTitle) == ["Tonight"], "Tonight is its own quiet section")
check(!today.lines.contains { $0.task.id == later.id }, "a later day isn't Today's")
check(today.progress == (2, 7), "Today's progress counts what's done of everything it holds")
check(NXTodayProgress.of(library().tasks, workbench: workbench, now: now) == (2, 7), "the sidebar's ring counts the same")
check(model(hidesDone: true).lines.allSatisfy { !$0.task.isCompleted }, "Filter's Show Done Today off leaves them out")
check(model(flaggedOnly: true).lines.map(\.task.displayTitle) == ["Flagged"], "Filter's Flagged Only")
check(today.rowIDs == (today.lines + today.tonight).map(\.id), "j and k walk the run, then Tonight")

// MARK: - The flag

check(flagged.nxIsFlagged && !dueToday.nxIsFlagged, "the star is the flag")
workbench.star([dueToday.id])
check(dueToday.nxIsFlagged, "Flag flags")
workbench.star([dueToday.id])
check(!dueToday.nxIsFlagged, "and again unflags")
store.setPriority(.high, for: planned)
check(planned.nxIsFlagged, "a task with a priority reads as flagged")

// MARK: - A move and its Undo

let timed = task("Timed", due: calendar.date(bySettingHour: 11, minute: 30, second: 0, of: now)!, timed: true)
let tomorrow = day(1, from: now)
workbench.setWhen([timed.id], to: .day(tomorrow, time: nil))
check(calendar.isDate(timed.dueDate!, inSameDayAs: tomorrow) && timed.includesTime
      && calendar.component(.hour, from: timed.dueDate!) == 11, "moved to a day, a timed task keeps its time")
check(workbench.tray?.text == "Moved to Tomorrow · 11:30" && workbench.tray?.dwell == NXMotion.toastDwell
      && workbench.tray?.undoable == true, "the toast says where, with Undo, for 4 seconds")
workbench.undoLast()
check(calendar.isDateInToday(timed.dueDate!) && calendar.component(.hour, from: timed.dueDate!) == 11,
      "Undo puts the day back")
check(workbench.tray == nil, "and the toast goes with it")
workbench.setWhen([dueToday.id], to: .day(tomorrow, time: calendar.date(bySettingHour: 15, minute: 0, second: 0, of: tomorrow)))
check(dueToday.includesTime && calendar.component(.hour, from: dueToday.dueDate!) == 15, "a typed time sets the time")
workbench.setWhen([dueToday.id], to: .someday)
check(dueToday.dueDate == nil && workbench.tray?.text == "Moved to Someday", "Someday clears the day, until the model has it")
workbench.setWhen([dueToday.id], to: .none)
check(dueToday.dueDate == nil && workbench.tray?.text == "Date cleared", "⌫ clears the date")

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

print("✅ \(checks) Today and date panel checks passed")
