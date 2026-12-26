// Checks the UI-free logic the Mac screens and the iOS companion share:
// Today's set and orders, the Inbox and No date triage queues, the task
// query language, the atomic capture and its draft, a list page's rows, and
// the phone's compact wording. Where logic moved out of a Mac view, a copy
// of the view's old code stands beside it, so the Mac is shown to draw
// exactly what it did.

import AppKit
import Foundation
import Observation
import SwiftUI
import SwiftData

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
}

let schema = Schema([TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self,
                     SchedulePlacement.self, WorkSession.self, CompletionRecord.self])
var containers: [ModelContainer] = []
func makeStore() throws -> Store {
    let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    containers.append(container)
    let store = Store(context: container.mainContext)
    store.context.autosaveEnabled = false
    store.bootstrap()
    return store
}

func makeLibrary(_ store: Store) throws -> NextLibrary {
    NextLibrary(lists: try store.context.fetch(FetchDescriptor<TaskList>(predicate: TaskList.availablePredicate)),
                sections: store.allSections(), labels: store.allLabels(),
                tasks: try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil && $0.kindRaw == "task" })))
}

let calendar = Calendar.current
let now = calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 10, minute: 10))!
/// `days` from `now`'s day at the hour and minute.
func at(_ days: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    calendar.date(byAdding: .day, value: days, to: calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!)!
}
func titles(_ blocks: [Block]) -> [String] { blocks.map(\.text) }

// MARK: - Today

// The Mac's `NXTodayPage.model` before its rules moved to `TodayAgenda`.
func legacyToday(_ tasks: [Block], closing: [UUID: Bool], isPlanned: (Block) -> Bool, now: Date)
    -> (overdue: [Block], due: [Block], planned: [Block], starred: [Block], done: [Block], progress: (Int, Int), clear: Bool) {
    let visible = tasks.filter { !$0.isCompleted || closing[$0.id] != nil }
    func offset(_ task: Block) -> Int? { task.dueDate.map { NXFormat.dayOffset($0, now: now) } }
    let overdue = visible.filter { (offset($0) ?? 0) < 0 }
    let due = visible.filter { offset($0) == 0 }
    let planned = visible.filter { isPlanned($0) && (offset($0) ?? 1) > 0 }
    let starred = visible.filter { $0.isStarred && (offset($0) ?? 1) > 0 && !isPlanned($0) }
    let doneToday = tasks
        .filter { $0.isCompleted && $0.completedAt.map { NXFormat.dayOffset($0, now: now) == 0 } == true }
        .sorted(by: Block.byCompletionDate)
    let open = overdue.count + due.count + planned.count + starred.count
    return (overdue, due, planned, starred, doneToday, (doneToday.count, doneToday.count + open), open == 0)
}

do {
    let store = try makeStore()
    let home = store.createList(title: "Home")
    func task(_ title: String, parent: Block? = nil, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: home.id, rootBlockID: parent?.id))
        configure(block)
        return block
    }
    let tap = task("Fix the dripping bathroom tap") { $0.dueDate = at(-1, 0) }
    let retro = task("Close out Q2 retro actions") { $0.dueDate = at(-3, 0) }
    let nishiki = task("Reserve the Nishiki market tour") { $0.dueDate = at(-2, 9); $0.includesTime = true }
    let planters = task("Ask Mika to water the planters") { $0.dueDate = at(0, 0); $0.recurrence = .daily }
    let deposit = task("Pay the ryokan deposit") { $0.dueDate = at(0, 18); $0.includesTime = true }
    let scorecard = task("Update the design role scorecard") { $0.dueDate = at(0, 13); $0.includesTime = true }
    let filters = task("Order new water filters") { $0.dueDate = at(0, 16, 30); $0.includesTime = true }
    let feedback = task("Write interview feedback for Priya") { $0.selectedForDay = at(0, 0) }
    let earlier = task("Morning call") { $0.dueDate = at(0, 8); $0.includesTime = true }
    let carried = task("Planned yesterday, due Friday") { $0.selectedForDay = at(-1, 0); $0.dueDate = at(2, 0) }
    let tomorrowPlan = task("Planned for tomorrow") { $0.selectedForDay = at(1, 0) }
    let ryokan = task("Book the ryokan") { $0.isStarred = true }
    let overstory = task("Finish The Overstory") { $0.isStarred = true; $0.dueDate = at(3, 0) }
    let starPlanned = task("Starred and planned") { $0.isStarred = true; $0.selectedForDay = at(0, 0) }
    let starLate = task("Starred and late") { $0.isStarred = true; $0.dueDate = at(-1, 0) }
    let later = task("Due next week") { $0.dueDate = at(5, 0) }
    let standup = task("Standup notes") { $0.isCompleted = true; $0.completedAt = at(0, 9, 46) }
    let kasuga = task("Reply to Kasuga") { $0.isCompleted = true; $0.completedAt = at(0, 8, 28) }
    let yesterday = task("Done yesterday") { $0.isCompleted = true; $0.completedAt = at(-1, 17) }
    let closing = task("Ticked a moment ago") { $0.dueDate = at(0, 0); $0.isCompleted = true; $0.completedAt = at(0, 10, 9) }
    let subtask = task("Compare Gion vs Arashiyama", parent: ryokan) { $0.dueDate = at(0, 0) }
    store.save()
    let tasks = [tap, retro, nishiki, planters, deposit, scorecard, filters, feedback, earlier, carried, tomorrowPlan, ryokan,
                 overstory, starPlanned, starLate, later, standup, kasuga, yesterday, closing, subtask]

    let agenda = TodayAgenda(tasks: tasks, closing: [closing.id], now: now)
    check(titles(agenda.overdue) == titles([tap, retro, nishiki, starLate]),
          "Overdue is every task due on an earlier day, starred or not, in the order given")
    check(titles(agenda.due) == titles([planters, deposit, scorecard, filters, earlier, closing, subtask]),
          "Due today goes by day, so a time already past today is still due today; subtasks count too")
    check(agenda.tonight.isEmpty, "A task at 18:00 is the day's, at its time; only an evening is Tonight's, as on the Mac")
    check(titles(agenda.planned) == titles([feedback, carried, starPlanned]),
          "Planned is picked for today or an earlier day, with no due date or a later one")
    check(!agenda.planned.contains { $0.id == tomorrowPlan.id } && !agenda.due.contains { $0.id == later.id },
          "A task planned for tomorrow, or due next week, isn't Today's")
    check(titles(agenda.starred) == titles([ryokan, overstory]), "Starred leaves out planned, overdue and due tasks")
    check(titles(agenda.doneToday) == titles([closing, standup, kasuga]), "Done today is most recently done first")
    check(!agenda.doneToday.contains { $0.id == yesterday.id }, "A task done yesterday isn't done today")
    check(agenda.progress == (3, 3 + 14) && agenda.openCount == 14 && !agenda.isClear,
          "Progress counts done today out of everything Today shows, not the flagged it leaves out")
    check(titles(agenda.scheduled) == titles(agenda.overdue + agenda.due + agenda.tonight + agenda.planned),
          "In outline order the run above Starred is the groups one after another")
    check(!TodayAgenda(tasks: tasks, now: now).due.contains { $0.id == closing.id },
          "A done task out of its dwell leaves the open groups")
    check(TodayAgenda(tasks: [standup, kasuga, later], now: now).isClear, "Only done or later tasks leave Today clear")

    // The phone's order: most late first, then by time of day, a calendar
    // slot ahead of a timed due date, then the untimed in the order given.
    let slots = [feedback.id: at(0, 11, 30), overstory.id: at(0, 15), later.id: at(1, 9)]
    let phone = TodayAgenda(tasks: tasks, closing: [closing.id], now: now, order: .schedule, time: { slots[$0.id] })
    check(titles(phone.overdue) == titles([retro, nishiki, tap, starLate]), "Overdue runs most late first, ties in the order given")
    // The untimed keep the order the tasks came in: planters, carried, starPlanned, closing, subtask.
    check(titles(phone.scheduled) == titles([retro, nishiki, tap, starLate, earlier, feedback, scorecard, filters, deposit,
                                             planters, carried, starPlanned, closing, subtask]),
          "The phone's run: overdue, then 08:00, the 11:30 slot, 13:00, 16:30, 18:00, then the untimed")
    check(titles(phone.starred) == titles([overstory, ryokan]), "A starred task placed today leads the untimed starred")
    check(Set(phone.due.map(\.id)) == Set(agenda.due.map(\.id)) && Set(phone.planned.map(\.id)) == Set(agenda.planned.map(\.id))
          && phone.progress == agenda.progress,
          "The order never changes what Today holds")

    // The Mac's groups are exactly what its old code drew, across midnight too.
    for moment in [now, at(0, 0), at(0, 23, 59), at(1, 0, 1), at(-1, 12)] {
        let plannedOn = { (task: Block) in
            task.selectedForDay.map { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: moment) } ?? false
        }
        let old = legacyToday(tasks, closing: [closing.id: true], isPlanned: plannedOn, now: moment)
        let new = TodayAgenda(tasks: tasks, closing: [closing.id], now: moment)
        // Tonight is the old Due today's evening, split out.
        let oldTonight = old.due.filter(\.isEvening)
        check(titles(new.overdue) == titles(old.overdue)
              && titles(new.due) == titles(old.due.filter { task in !oldTonight.contains { $0.id == task.id } })
              && titles(new.tonight) == titles(oldTonight)
              && titles(new.planned) == titles(old.planned) && titles(new.starred) == titles(old.starred)
              && titles(new.doneToday) == titles(old.done)
              // Flagged alone, a task is no longer counted as Today's.
              && new.progress == (old.progress.0, old.progress.1 - old.starred.count)
              && new.isClear == (old.overdue + old.due + old.planned).isEmpty,
              "TodayAgenda draws the Mac's Today as NXTodayPage did, flagged tasks aside")
        let custom = TodayAgenda(tasks: tasks, now: moment, isPlanned: { $0.id == later.id })
        let customOld = legacyToday(tasks, closing: [:], isPlanned: { $0.id == later.id }, now: moment)
        check(titles(custom.planned) == titles(customOld.planned) && titles(custom.starred) == titles(customOld.starred),
              "The workbench's own planned rule decides Planned")
    }
    check(carried.isPlanned(on: now) && feedback.isPlanned(on: now) && !tomorrowPlan.isPlanned(on: now)
          && tomorrowPlan.isPlanned(on: at(1)) && !ryokan.isPlanned(on: now),
          "A task is planned from the day it was picked for")
}

// Browsing another day uses its dates and slots without moving the live clock.
do {
    let store = try makeStore()
    let list = store.createList(title: "Nearby days")
    func task(_ title: String, under parent: Block? = nil, set: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: .init(listID: list.id, rootBlockID: parent?.id))
        set(block)
        return block
    }
    let yesterdayDue = task("Due yesterday") { $0.dueDate = at(-1) }
    let todayDue = task("Due today") { $0.dueDate = at(0); $0.isStarred = true }
    let tomorrowDue = task("Due tomorrow") { $0.dueDate = at(1, 11); $0.includesTime = true }
    let dayAfterDue = task("Due the day after", under: tomorrowDue) { $0.dueDate = at(2, 9) }
    let tomorrowEvening = task("Due tomorrow evening", under: dayAfterDue) { $0.when = .evening(of: at(1)) }
    let carried = task("Planned yesterday") { $0.selectedForDay = at(-1) }
    let planned = task("Planned tomorrow, due earlier") { $0.selectedForDay = at(1); $0.dueDate = at(-1) }
    let slotted = task("Has only a slot tomorrow")
    let otherSlot = task("Has only a slot today")
    let scheduledAndDue = task("Planned and due tomorrow") { $0.selectedForDay = at(1); $0.dueDate = at(1) }
    let doneYesterday = task("Finished yesterday") { $0.isCompleted = true; $0.completedAt = at(-1, 16) }
    let doneToday = task("Finished today") { $0.isCompleted = true; $0.completedAt = at(0, 8) }
    let undated = task("Starred and undated") { $0.isStarred = true }
    let tasks = [yesterdayDue, todayDue, tomorrowDue, dayAfterDue, tomorrowEvening, carried, planned, slotted,
                 otherSlot, scheduledAndDue, doneYesterday, doneToday, undated]
    let slots = [slotted.id: at(1, 9), otherSlot.id: at(0, 10)]

    let tomorrow = TodayAgenda(tasks: tasks, on: at(1), now: now, order: .schedule, time: { slots[$0.id] })
    check(tomorrow.overdue.isEmpty && tomorrow.starred.isEmpty && tomorrow.doneToday.isEmpty,
          "Browsing tomorrow does not carry overdue, starred or completed work across from today")
    check(titles(tomorrow.due) == titles([tomorrowDue, scheduledAndDue]) && titles(tomorrow.tonight) == titles([tomorrowEvening]),
          "Tomorrow keeps exact due dates, including evening, and a task both due and planned appears once")
    check(titles(tomorrow.planned) == titles([slotted, planned]) && tomorrow.progress == (0, 5),
          "A selected-day slot or explicit plan qualifies independently of deadlines, while an old plan and another day's slot do not")
    let outline = BlockTree.taskOutline(BlockTree.flatten(store.blocks(inList: list.id), respectCollapse: false))
    let tomorrowRows = tomorrow.nestedRows(in: outline)
    check(tomorrowRows.due.map(\.id) == [tomorrowDue, tomorrowEvening, scheduledAndDue].map(\.id)
          && tomorrowRows.due.map(\.depth) == [0, 1, 0] && tomorrowRows.tonight.isEmpty,
          "An eligible child stays below its eligible ancestor without pulling along an intermediary due another day")

    let yesterday = TodayAgenda(tasks: tasks, on: at(-1), now: now)
    check(titles(yesterday.due) == titles([yesterdayDue, planned]) && titles(yesterday.planned) == titles([carried])
          && titles(yesterday.doneToday) == titles([doneYesterday]),
          "Browsing yesterday keeps its due, planned and completed tasks on that day")
    let finishedLive = ActivityCompletion(taskID: doneYesterday.id, occurrenceID: doneYesterday.occurrenceID,
                                          wasRecurring: true, date: at(-1, 16))
    let previousOccurrence = ActivityCompletion(taskID: doneYesterday.id, occurrenceID: UUID(),
                                                wasRecurring: true, date: at(-1, 9))
    let reversed = ActivityCompletion(taskID: UUID(), completionID: UUID(), wasRecurring: false, date: at(-1, 10))
    let undo = ActivityReversal(taskID: reversed.taskID, completionID: reversed.completionID, date: at(0, 9))
    let heatmap = ActivityHeatmap(completions: [finishedLive, previousOccurrence, reversed], reversals: [undo], now: now)
    let yesterdayHistory = heatmap.days.first { calendar.isDate($0.id, inSameDayAs: at(-1)) }
    check(yesterday.additionalCompletions(in: yesterdayHistory) == [previousOccurrence],
          "Earlier recurring occurrences remain visible, without duplicating live completions or restoring undone history")
    var cache = ActivityHeatmapCache()
    let shortRange = try cache.refresh(store: store, now: now, weeks: 1)
    let sameRange = try cache.refresh(store: store, now: now, weeks: 1)
    let shortRangeStart = cache.heatmap?.start
    let longerRange = try cache.refresh(store: store, now: now, weeks: 2)
    check(shortRange && !sameRange && longerRange && cache.heatmap?.start != shortRangeStart,
          "Changing the visible history range refreshes the cache on the same civil day")
    let actualToday = TodayAgenda(tasks: tasks, on: at(0, 0), now: now, order: .schedule, time: { slots[$0.id] })
    let original = TodayAgenda(tasks: tasks, now: now, order: .schedule, time: { slots[$0.id] })
    check(titles(actualToday.scheduled) == titles(original.scheduled) && titles(actualToday.starred) == titles(original.starred)
          && titles(actualToday.doneToday) == titles(original.doneToday),
          "An explicitly selected current day keeps the live Today rules")
}

// Today's display keeps each eligible parent's whole task outline together,
// without changing the tasks the agenda itself counts or acts on.
do {
    let store = try makeStore()
    let list = store.createList(title: "Today's nested tasks")
    func line(_ kind: BlockKind = .task, _ text: String, under parent: Block? = nil,
              _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: kind, text: text, to: DocumentContext(listID: list.id, rootBlockID: parent?.id))
        configure(block)
        return block
    }
    let heading = line(.heading1, "A folded heading") { $0.isCollapsed = true }
    let container = line(.bullet, "Non-task container", under: heading)
    let starred = line(.task, "Starred parent", under: container) { $0.isStarred = true; $0.isCollapsed = true }
    let notes = line(.paragraph, "Notes between parent and child", under: starred)
    let dueChild = line(.task, "Child due today", under: notes) { $0.dueDate = at(0) }
    let undated = line(.task, "Undated child", under: starred)
    let deepNotes = line(.bullet, "Deeper non-task container", under: undated)
    let deepChild = line(.task, "Undated grandchild", under: deepNotes)
    let futureChild = line(.task, "Child due next week", under: starred) { $0.dueDate = at(5) }
    let overdueGrandchild = line(.task, "Overdue grandchild", under: futureChild) { $0.dueDate = at(-2) }
    let plannedChild = line(.task, "Planned child", under: starred) { $0.selectedForDay = at(0) }
    let doneInline = line(.task, "Done today under starred", under: starred) { $0.isCompleted = true; $0.completedAt = at(0, 10) }
    let olderInline = line(.task, "Done yesterday under starred", under: starred) { $0.isCompleted = true; $0.completedAt = at(-1) }
    let otherStar = line(.task, "Another starred parent") { $0.isStarred = true }
    let otherStarChild = line(.task, "Another parent's child", under: otherStar)

    let ineligible = line(.task, "Parent due next week") { $0.dueDate = at(5) }
    let independent = line(.task, "Independently due child", under: ineligible) { $0.dueDate = at(0, 15); $0.includesTime = true }
    let independentChild = line(.task, "Independent child's subtask", under: independent)
    let early = line(.task, "Earlier due root") { $0.dueDate = at(0, 8); $0.includesTime = true }
    let earlyChild = line(.task, "Earlier root's child", under: early)
    let planned = line(.task, "Planned root") { $0.selectedForDay = at(0) }
    let plannedSubtask = line(.task, "Planned root's child", under: planned)
    let overdue = line(.task, "Overdue root") { $0.dueDate = at(-1) }
    let overdueChild = line(.task, "Overdue root's child", under: overdue)

    let doneParent = line(.task, "Done parent") { $0.isCompleted = true; $0.completedAt = at(0, 9) }
    let doneNotes = line(.paragraph, "Done parent's notes", under: doneParent)
    let doneChild = line(.task, "Done child", under: doneNotes) { $0.isCompleted = true; $0.completedAt = at(0, 10, 30) }
    let openBetween = line(.task, "Unrelated open task under done", under: doneParent)
    let doneDeep = line(.task, "Done through an open intermediary", under: openBetween) { $0.isCompleted = true; $0.completedAt = at(0, 9, 30) }
    let independentDone = line(.task, "Independent done root") { $0.isCompleted = true; $0.completedAt = at(0, 10, 45) }
    let yesterday = line(.task, "Parent done yesterday") { $0.isCompleted = true; $0.completedAt = at(-1) }
    let underYesterday = line(.task, "Child done today", under: yesterday) { $0.isCompleted = true; $0.completedAt = at(0, 8) }
    let closing = line(.task, "Still in completion dwell") { $0.selectedForDay = at(0); $0.isCompleted = true; $0.completedAt = at(0, 10, 50) }
    let closingChild = line(.task, "Completion dwell's child", under: closing)
    store.save()

    let outline = BlockTree.taskOutline(BlockTree.flatten(store.blocks(inList: list.id), respectCollapse: false))
    let agenda = TodayAgenda(tasks: outline.map(\.block), closing: [closing.id], now: now)
    let rows = agenda.nestedRows(in: outline)
    check(rows.starred.map(\.id) == [starred, dueChild, undated, deepChild, futureChild, overdueGrandchild,
                                    plannedChild, doneInline, olderInline, otherStar, otherStarChild].map(\.id),
          "A starred parent carries undated, future, overdue, due, planned and completed descendants once, in outline order")
    check(rows.starred.map(\.depth) == [0, 1, 1, 2, 1, 2, 1, 1, 1, 0, 1],
          "Non-task containers don't add task depth, deeper subtasks retain nesting, and separate roots rebase to zero")
    check(rows.starred.allSatisfy { !$0.isCollapsed } && starred.isCollapsed && heading.isCollapsed,
          "Today expands the display while leaving the list's stored folds alone")
    check(rows.overdue.map(\.id) == [overdue, overdueChild].map(\.id),
          "A descendant overdue in another group stays under its visible ancestor rather than appearing twice")
    check(rows.due.map(\.id) == [independent, independentChild, early, earlyChild].map(\.id)
          && rows.due.map(\.depth) == [0, 1, 0, 1],
          "An eligible child without an eligible ancestor becomes a root, keeping its descendants and the bucket's root order")
    check(rows.planned.map(\.id) == [planned, plannedSubtask, closing, closingChild].map(\.id),
          "Planned roots carry their children, including a root still in completion dwell")
    check(rows.doneToday.map(\.id) == [independentDone, doneParent, doneChild, doneDeep, underYesterday].map(\.id)
          && rows.doneToday.map(\.depth) == [0, 0, 1, 1, 0],
          "Done roots keep completion order and done descendants keep outline order, nesting only beneath displayed done ancestors")
    check(!rows.doneToday.contains { [doneInline.id, closing.id, openBetween.id, yesterday.id].contains($0.id) },
          "Completed today doesn't repeat inline or closing tasks or expand unrelated open and older completed descendants")
    let allRows = rows.overdue + rows.due + rows.tonight + rows.planned + rows.starred + rows.doneToday
    check(Set(allRows.map(\.id)).count == allRows.count, "Each task appears at most once across all Today display groups")
    check(agenda.openCount == 8 && agenda.progress == (7, 15)
          && agenda.due.map(\.id) == [dueChild, independent, early].map(\.id)
          && agenda.overdue.map(\.id) == [overdueGrandchild, overdue].map(\.id),
          "Display expansion doesn't change Today eligibility, counts, progress or action targets")

    let separated = agenda.nestedRows(in: outline, separateCompleted: true)
    check(!separated.starred.contains { $0.id == doneInline.id }
          && separated.doneToday.contains { $0.id == doneInline.id }
          && separated.starred.contains { $0.id == olderInline.id && $0.depth == 1 },
          "A completion on the displayed day has its own fold, while older done subtasks stay inline")
    check(separated.planned.contains { $0.id == closing.id } && !separated.doneToday.contains { $0.id == closing.id },
          "Separating the completed fold still leaves a closing task in its open group until the dwell settles")

    let withoutWorkingParent = agenda.nestedRows(in: outline, excluding: starred.id)
    check(!withoutWorkingParent.starred.contains { $0.id == starred.id }
          && withoutWorkingParent.due.contains { $0.id == dueChild.id && $0.depth == 0 }
          && withoutWorkingParent.overdue.contains { $0.id == overdueGrandchild.id && $0.depth == 0 },
          "A parent in Now leaves its qualifying subtasks in their own groups")
    let withoutWorkingChild = agenda.nestedRows(in: outline, excluding: undated.id)
    check(!withoutWorkingChild.starred.contains { $0.id == undated.id }
          && withoutWorkingChild.starred.contains { $0.id == deepChild.id && $0.depth == 1 },
          "Skipping a working subtask lifts its descendants one level in the visible branch")

    let scheduled = TodayAgenda(tasks: outline.map(\.block), closing: [closing.id], now: now, order: .schedule)
        .nestedRows(in: outline)
    check(scheduled.due.map(\.id) == [early, earlyChild, independent, independentChild].map(\.id),
          "Schedule order sorts roots by their time while each root keeps its subtree together")
    let empty = TodayAgenda(tasks: [], now: now).nestedRows(in: [])
    check(empty.overdue.isEmpty && empty.due.isEmpty && empty.tonight.isEmpty && empty.planned.isEmpty && empty.starred.isEmpty && empty.doneToday.isEmpty,
          "An empty outline produces empty nested groups")
}

// MARK: - Library and Inbox queue

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let home = store.createList(title: "Home")
    let errands = store.createList(title: "Errands")
    func task(_ title: String, in list: TaskList, parent: Block? = nil, created: Date, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id, rootBlockID: parent?.id))
        block.createdAt = created
        configure(block)
        return block
    }
    let gift = task("Gift ideas for Mika’s birthday", in: inbox, created: at(-4))
    _ = task("Ask Jun what she'd like", in: inbox, parent: gift, created: at(-4, 13))
    let books = task("Return the library books", in: inbox, created: at(-2)) { $0.isCompleted = true; $0.completedAt = at(-1) }
    let renew = task("Renew the loan", in: inbox, parent: books, created: at(-3))
    let dentist = task("Call the dentist back", in: inbox, created: at(-1))
    let photos = task("Send Jun the photos", in: inbox, created: at(0, 9))
    _ = task("Already done", in: inbox, created: at(0, 8)) { $0.isCompleted = true; $0.completedAt = at(0, 9) }
    _ = task("Filed away", in: home, created: at(-5))
    store.save()
    let library = try makeLibrary(store)
    check(titles(library.inboxQueue(kept: [], closing: [])) == titles([gift, renew, dentist, photos]),
          "The queue is open Inbox tasks, oldest first, a subtask carried by its open parent's card, one under done tasks its own")
    check(titles(library.inboxQueue(kept: [dentist.id], closing: [photos.id])) == titles([gift, renew]),
          "Kept tasks and tasks still closing leave the queue")
    check(titles(library.keptInbox(kept: [dentist.id, photos.id])) == titles([dentist, photos]),
          "Kept tasks are open Inbox tasks set aside, oldest first")
    check(library.isUnderOpenTask(library.tasks(in: inbox.id).first { $0.parentID == gift.id }!) && !library.isUnderOpenTask(renew),
          "Only an open task above one carries it")

    // Tasks in the order the lists show them, each under its own Sort.
    let later = task("Due later", in: errands, created: at(-1)) { $0.dueDate = at(3) }
    let soon = task("Due soon", in: errands, created: at(-1)) { $0.dueDate = at(1) }
    let under = task("Under the soon one", in: errands, parent: soon, created: at(-1))
    let undated = task("No date", in: errands, created: at(-1))
    store.setSorting(.dueDate, for: errands)
    let child = store.createChildList(in: home)!
    let sorted = try makeLibrary(store)
    let ordered = sorted.tasksInOutlineOrder(blocks: try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil })))
    check(titles(ordered.filter { $0.listID == errands.id }) == titles([soon, under, later, undated]),
          "A list's tasks follow its Sort, each carrying its subtasks")
    let taskRows = sorted.taskRowsInOutlineOrder(blocks: try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil })))
    check(taskRows.map(\.id) == ordered.map(\.id)
          && taskRows.filter { $0.block.listID == errands.id }.map(\.depth) == [0, 1, 0, 0],
          "The shared task outline preserves the task query's order and each task's depth under the list's Sort")
    check(sorted.lists.map(\.id).prefix(1) == [inbox.id]
          && ordered.map(\.listID).firstIndex(of: errands.id)! > ordered.map(\.listID).lastIndex(of: inbox.id)!,
          "Lists come in sidebar order, Inbox first")
    check(sorted.outline([home]).map(\.depth) == [0, 1] && sorted.outline([home]).last?.id == child.id,
          "A nested list follows its parent, one level down")
    check(sorted.destinations.allSatisfy { !$0.isSystemInbox } && sorted.inbox?.id == inbox.id, "Inbox is never a destination")
}

// MARK: - Tasks without a date

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let home = store.createList(title: "Home")
    let errands = store.createList(title: "Errands")
    func task(_ title: String, in list: TaskList, parent: Block? = nil, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id, rootBlockID: parent?.id))
        configure(block)
        return block
    }
    _ = task("Captured", in: inbox)
    let paint = task("Pick a paint colour", in: home)
    _ = task("Ask about primer", in: home, parent: paint)
    _ = task("Fix the gate", in: home) { $0.dueDate = at(2) }
    _ = task("Planned for today", in: home) { $0.selectedForDay = calendar.startOfDay(for: now) }
    store.deferTask(task("Deferred to next week", in: home), to: at(6))
    let done = task("Done already", in: home) { $0.isCompleted = true; $0.completedAt = at(-1) }
    let orphan = task("Under a done task", in: home, parent: done)
    let starred = task("Starred, no date", in: errands) { $0.isStarred = true }
    let stamps = task("Buy stamps", in: errands)
    _ = task("Learn the cello", in: errands) { $0.isSomeday = true }
    store.save()
    let library = try makeLibrary(store)
    let blocks = try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
    check(titles(library.undatedQueue(blocks: blocks, kept: [], closing: [])) == titles([paint, orphan, starred, stamps]),
          "No date deals the lists' open tasks with no day in the lists' order: not the Inbox's, dated, planned, deferred or Someday ones, nor a subtask its open parent carries")
    check(titles(library.undatedQueue(blocks: blocks, kept: [paint.id], closing: [stamps.id])) == titles([orphan, starred]),
          "Kept tasks and tasks still closing leave No date's queue")
    check(library.undatedCount(kept: [], closing: []) == 4 && library.undatedCount(kept: [paint.id], closing: [stamps.id]) == 2,
          "No date's count is its queue's, unordered")
}

// MARK: - Snoozed

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let home = store.createList(title: "Home")
    func task(_ title: String, in list: TaskList, created: Date) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        block.createdAt = created
        return block
    }
    let passport = task("Renew the passport", in: inbox, created: at(-3))
    let gift = task("Gift ideas", in: inbox, created: at(-2))
    let rug = task("Measure for the rug", in: inbox, created: at(-1))
    let fence = task("Paint the fence", in: home, created: at(-1))
    store.save()
    store.snooze(passport, until: at(5, 15))
    store.snooze(rug, until: at(2))
    store.snooze(fence, until: at(3))
    check(passport.deferredUntil == calendar.startOfDay(for: at(5)) && passport.selectedForDay == nil,
          "Snooze waits for the start of its day without planning the task for it")
    let library = try makeLibrary(store)
    check(titles(library.inboxQueue(kept: [], closing: [], now: now)) == titles([gift]),
          "Snoozed tasks leave triage's queue")
    check(titles(library.snoozedInbox(now: now)) == titles([rug, passport]), "Snoozed Inbox tasks, the soonest back first")
    check(titles(library.keptInbox(kept: [gift.id, rug.id], now: now)) == titles([gift]), "A snoozed task isn't kept for later as well")
    check(titles(library.inboxQueue(kept: [], closing: [], now: at(2, 8))) == titles([gift, rug]),
          "A snoozed task is back on its day's morning, in its place")
    check(library.undatedCount(kept: [], closing: [], now: now) == 0 && library.undatedCount(kept: [], closing: [], now: at(3)) == 1,
          "No date leaves a snoozed task alone until its day too")
    check(InboxPolicy.isSnoozed(passport, now: now) && !InboxPolicy.isSnoozed(passport, now: at(5)) && !InboxPolicy.isSnoozed(gift, now: now),
          "Snoozed means waiting for a day still ahead")
    store.clearDeferral(passport, now: now)
    let cleared = try makeLibrary(store)
    check(titles(cleared.inboxQueue(kept: [], closing: [], now: now)) == titles([passport, gift]),
          "Clearing the snooze brings the task back at once")
}

// MARK: - Filing suggestions

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let groceries = store.createList(title: "Groceries")
    let garden = store.createList(title: "Garden")
    let work = store.createList(title: "Work")
    func task(_ title: String, in list: TaskList) -> Block {
        store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
    }
    for title in ["Oat milk", "Sourdough bread", "Eggs and milk", "Berries for breakfast"] { _ = task(title, in: groceries) }
    for title in ["Prune the roses", "Water the tomatoes", "Buy tomato seeds"] { _ = task(title, in: garden) }
    for title in ["Quarterly report draft", "Email the report to Priya", "Book the team offsite"] { _ = task(title, in: work) }
    let milk = task("Buy almond milk", in: inbox)
    let repot = task("Repot the tomato plants", in: inbox)
    let beds = task("Weed the garden beds", in: inbox)
    let deck = task("Update the report deck", in: inbox)
    let bank = task("Call the bank", in: inbox)
    let tie = task("Bread and roses", in: inbox)
    let strawberry = task("Strawberries", in: inbox)
    store.save()
    let library = try makeLibrary(store)
    check(library.suggestedDestination(for: milk)?.id == groceries.id, "A word the list's tasks use suggests it")
    check(library.suggestedDestination(for: repot)?.id == garden.id, "Plurals and singulars match")
    check(library.suggestedDestination(for: beds)?.id == garden.id, "A list's own name in the title suggests it")
    check(library.suggestedDestination(for: deck)?.id == work.id, "Rarer shared words decide it")
    check(library.suggestedDestination(for: bank) == nil, "Nothing in common, nothing suggested")
    check(library.suggestedDestination(for: tie) == nil, "Two lists as likely, neither is suggested")
    check(library.suggestedDestination(for: strawberry) == nil, "One word not used elsewhere suggests nothing")
    let priya = task("Coffee with Priya", in: inbox)
    store.save()
    let withPriya = try makeLibrary(store)
    check(withPriya.suggestedDestination(for: priya) == nil, "One word in common, once, says too little")
    check(NextLibrary.filingWords(in: "Buy the Berries & tomatoes, 2 boxes") == ["buy", "berry", "tomato", "box"],
          "Filing words are folded, singular and without the little ones")

    // The ten tasks' and three lists' titles are split for the first capture alone.
    let captures = withPriya.inboxQueue(kept: [], closing: [], now: now), filing = FilingIndex()
    let suggestions = withPriya.inboxSuggestions(for: captures, now: now, reading: filing)
    check(captures.count == 8 && filing.titlesSplit == 13, "A draw splits each filed title once, however many captures it has")
    check(captures.allSatisfy { suggestions[$0.id] == withPriya.inboxSuggestion(for: $0, now: now) }, "and each gets what it would alone")
}

// The suggestions before captures shared what they count: every title was
// split, and every task read, again for each.
func legacyDestination(for task: Block, in library: NextLibrary) -> TaskList? {
    let words = Set(NextLibrary.filingWords(in: task.displayTitle))
    let candidates = library.destinations.filter { $0.id != task.listID }
    guard !words.isEmpty, candidates.count > 1 else { return nil }
    var shared: [UUID: [String: Int]] = [:]
    var named: [UUID: Int] = [:]
    var listsUsing: [String: Int] = [:]
    for list in candidates {
        var counts: [String: Int] = [:]
        for other in library.tasks(in: list.id).suffix(400) where other.id != task.id {
            for word in Set(NextLibrary.filingWords(in: other.displayTitle)) where words.contains(word) { counts[word, default: 0] += 1 }
        }
        shared[list.id] = counts
        named[list.id] = Set(NextLibrary.filingWords(in: list.displayTitle)).intersection(words).count
        for word in counts.keys { listsUsing[word, default: 0] += 1 }
    }
    let scores = candidates.map { list -> (list: TaskList, score: Double) in
        let content = (shared[list.id] ?? [:]).reduce(0.0) { sum, entry in
            sum + Double(min(3, entry.value)) / Double(max(1, listsUsing[entry.key] ?? 1))
        }
        return (list, Double(named[list.id] ?? 0) * 2 + content)
    }
    .filter { $0.score > 0 }
    .sorted { $0.score > $1.score }
    guard let best = scores.first, best.score >= 2, scores.count == 1 || best.score > scores[1].score * 1.25 else { return nil }
    return best.list
}

func legacyMostUsed(excluding listID: UUID?, in library: NextLibrary) -> TaskList? {
    let candidates = library.destinations.filter { $0.id != listID }
    guard !candidates.isEmpty else { return nil }
    var captured: [UUID: Int] = [:]
    for task in library.tasks where task.sourceData != nil {
        guard let id = task.listID, !library.inboxIDs.contains(id) else { continue }
        captured[id, default: 0] += 1
    }
    return candidates.max { a, b in
        (captured[a.id] ?? 0, library.tasks(in: a.id).count) < (captured[b.id] ?? 0, library.tasks(in: b.id).count)
    }
}

/// SplitMix64, so every run draws the same libraries.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

do {
    // Each word as titles write it, one form or the other.
    let vocabulary = [("boiler", "Boilers"), ("tomato", "tomatoes"), ("berry", "Berries"), ("box", "boxes"), ("Café", "cafes"),
                      ("report", "reports"), ("invoice", "INVOICES"), ("passport", "passports"), ("garden", "gardens"),
                      ("glass", "glasses"), ("ticket", "tickets"), ("Zürich", "zurich"), ("paint", "paints"), ("dentist", "dentists"),
                      ("printer", "printers"), ("lease", "leases"), ("poster", "posters"), ("recipe", "recipes")]
    var random = SeededRandom(state: 2026)
    func title(from words: [(String, String)]) -> String {
        let said = (0..<Int.random(in: 1...5, using: &random)).map { _ -> String in
            let word = words.randomElement(using: &random)!
            return Bool.random(using: &random) ? word.0 : word.1
        }
        return "2 - " + said.joined(separator: " the ")
    }
    var compared = 0, suggested = 0
    var different: [String] = []
    for round in 0..<24 {
        let inbox = TaskList(title: "Inbox", isSystemInbox: true)
        let lists = (0..<4).map { _ in TaskList(title: title(from: vocabulary)) }
        // One, two or all four lists use each word, for certain: a last task
        // in each has all its words. A score is then a whole number of
        // quarters, which adds up the same in whatever order.
        let homes = vocabulary.map { _ in
            Set(lists.map(\.id).shuffled(using: &random).prefix([1, 2, 4].randomElement(using: &random)!))
        }
        var tasks: [Block] = [], last: [Block] = []
        for (place, list) in lists.enumerated() {
            let words = zip(vocabulary, homes).filter { $0.1.contains(list.id) }.map { $0.0 }
            guard !words.isEmpty else { continue }
            // The first list has more than the 400 that count, and words of
            // the others' in its oldest.
            let old = round + place == 0 ? 20 : 0
            for index in 0..<(old + (old > 0 ? 400 : Int.random(in: 1...16, using: &random))) {
                tasks.append(Block(kind: .task, text: title(from: index < old ? vocabulary : words), listID: list.id))
                if Int.random(in: 0..<4, using: &random) == 0 { tasks.last?.source = .quickCapture }
            }
            last.append(Block(kind: .task, text: words.map { $0.0 }.joined(separator: ", "), listID: list.id))
        }
        let captures = (0..<12).map { _ in Block(kind: .task, text: title(from: vocabulary), listID: inbox.id) }
        let library = NextLibrary(lists: [inbox] + lists, sections: [], labels: [], tasks: tasks + last + captures)
        let filing = FilingIndex()
        // Back in the Inbox since the library was built, which still has them filed.
        let returned = tasks.shuffled(using: &random).prefix(3)
        for task in returned { task.listID = inbox.id }
        for task in captures + returned {
            let old = legacyDestination(for: task, in: library)
            compared += 1
            if old != nil { suggested += 1 }
            if library.suggestedDestination(for: task, reading: filing)?.id != old?.id { different.append(task.text) }
        }
        for list in [inbox] + lists {
            let old = legacyMostUsed(excluding: list.id, in: library)
            if library.mostUsedInboxDestination(excluding: list.id, reading: filing)?.id != old?.id { different.append("any but \(list.title)") }
        }
    }
    check(different.isEmpty, "Counting a list once suggests what counting it for each capture did, but not for \(different.prefix(3))")
    check(compared == 360 && suggested > 120 && suggested < 300, "Random captures cover both a list and none: \(suggested) of \(compared)")
}

// As the shell does, a view builds the library from its queries and puts it
// in the environment, where the views on its page read it.
extension EnvironmentValues {
    @Entry var libraryOnScreen = NextLibrary()
}

@Observable final class LibraryDrawing {
    let capture: Block
    /// Has the library built again, as opening search does.
    var rebuilds = 0
    @ObservationIgnored var libraries = 0
    @ObservationIgnored var counts = 0
    @ObservationIgnored var suggestion = ""

    init(capture: Block) { self.capture = capture }
}

struct LibraryOnScreen: View {
    @Query(filter: TaskList.availablePredicate) private var lists: [TaskList]
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" }) private var tasks: [Block]
    let drawing: LibraryDrawing

    var body: some View {
        let _ = drawing.rebuilds
        let _ = (drawing.libraries += 1)
        PageOnScreen(drawing: drawing)
            .environment(\.libraryOnScreen, NextLibrary(lists: lists, sections: [], labels: [], tasks: tasks))
    }
}

struct PageOnScreen: View {
    let drawing: LibraryDrawing

    var body: some View {
        VStack {
            SuggestionOnScreen(drawing: drawing)
            CountOnScreen(drawing: drawing)
        }
    }
}

/// Works out its capture's suggestion, as the Inbox's page does.
struct SuggestionOnScreen: View {
    @Environment(\.libraryOnScreen) private var library
    let drawing: LibraryDrawing

    var body: some View {
        let title = library.inboxSuggestions(for: [drawing.capture])[drawing.capture.id]?.listTitle ?? "None"
        let _ = (drawing.suggestion = title)
        Text(title)
    }
}

/// Reads the library and no title, as a list's ring does.
struct CountOnScreen: View {
    @Environment(\.libraryOnScreen) private var library
    let drawing: LibraryDrawing

    var body: some View {
        let _ = (drawing.counts += 1)
        Text("\(library.tasks.count)")
    }
}

do {
    let store = try makeStore()
    let home = store.createList(title: "Home")
    let work = store.createList(title: "Work")
    let filed = store.appendBlock(kind: .task, text: "Fix the sink", to: DocumentContext(listID: home.id))
    for title in ["Draft the newsletter", "Plan the offsite"] {
        store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: work.id))
    }
    let capture = store.appendBlock(kind: .task, text: "Call about the boiler", to: DocumentContext(listID: store.inboxList()!.id))
    store.save()
    _ = NSApplication.shared
    let drawing = LibraryDrawing(capture: capture)
    let host = NSHostingView(rootView: LibraryOnScreen(drawing: drawing).modelContainer(store.context.container))
    // Never ordered in: nothing shows.
    let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 200, height: 100), styleMask: .borderless,
                          backing: .buffered, defer: false)
    window.contentView = host
    func turn(_ count: Int = 1) {
        for _ in 0..<count {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.01))
        }
    }
    func drawn(_ condition: () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(30)
        while Date.now < end {
            if condition() { return true }
            turn()
        }
        return false
    }
    check(drawn { drawing.suggestion == "Work" }, "With nothing in common, the list with most tasks is suggested on screen")
    // SwiftUI learns how to compare two libraries in the background, and
    // takes each for a new one until then.
    check(drawn {
        let (libraries, counts) = (drawing.libraries, drawing.counts)
        drawing.rebuilds += 1
        turn(5)
        return drawing.libraries > libraries && drawing.counts == counts
    }, "A library built again from the same tasks is no new one: what reads no title isn't drawn")
    let counts = drawing.counts
    filed.text = "Call the boiler man"
    check(drawn { drawing.suggestion == "Home" }, "A title edited but not saved reaches a suggestion on screen")
    filed.text = "Call the plumber"
    check(drawn { drawing.suggestion == "Work" }, "and so does the next edit")
    home.title = "Boiler"
    check(drawn { drawing.suggestion == "Boiler" }, "and a list's new name")
    turn(5)
    check(drawing.counts == counts, "all without drawing what reads no title")
    store.appendBlock(kind: .task, text: "Water the plants", to: DocumentContext(listID: home.id))
    check(drawn { drawing.counts > counts }, "as one more task does")
    window.contentView = nil
}

// MARK: - Task query

do {
    let store = try makeStore()
    let kyoto = store.createList(title: "Weekend in Kyoto")
    let home = store.createList(title: "Home")
    let gtd = store.createList(title: "Getting things done")
    let travel = store.findOrCreateLabel(named: "travel")!
    let focus = store.findOrCreateLabel(named: "focus")!
    let deep = store.findOrCreateLabel(named: "Deep work")!
    func task(_ title: String, in list: TaskList, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        configure(block)
        return block
    }
    let passports = task("Renew passports", in: kyoto) { $0.dueDate = at(3, 0); $0.labelIDs = [travel.id] }
    let tour = task("Reserve the Nishiki market tour", in: kyoto) { $0.dueDate = at(-2, 0); $0.labelIDs = [travel.id] }
    let ryokan = task("Book the ryokan", in: kyoto) { $0.isStarred = true; $0.labelIDs = [travel.id]; $0.note = "Café near Gion" }
    let deposit = task("Pay deposit", in: kyoto) { $0.dueDate = at(0, 8); $0.includesTime = true; $0.labelIDs = [travel.id] }
    let passes = task("Pick up JR passes", in: kyoto) {
        $0.dueDate = at(4, 0); $0.labelIDs = [travel.id]; $0.isCompleted = true; $0.completedAt = at(0, 9)
    }
    let tap = task("Fix tap", in: home) { $0.dueDate = at(-1, 0); $0.priority = .high }
    let week = task("Plan the week", in: home) { $0.selectedForDay = at(0, 0) }
    let review = task("Write review", in: gtd) { $0.labelIDs = [focus.id] }
    store.save()
    let library = try makeLibrary(store)
    let pool = [passports, tour, ryokan, deposit, passes, tap, week, review]
    let query = TaskQuery(lists: library.lists, labels: library.labels)
    func run(_ text: String, _ q: TaskQuery = query, searchesNotes: Bool = false) -> [String] {
        titles(q.apply(text, to: pool, now: now, searchesNotes: searchesNotes))
    }

    check(query.key(for: kyoto) == "kyoto" && query.key(for: home) == "home" && query.key(for: library.inbox!) == "inbox",
          "Each list claims its last title word, and Inbox is inbox")
    check(query.key(for: gtd) == "done", "Without status words a list may claim done, as on the Mac")
    check(query.key(for: travel) == "#travel" && query.key(for: deep) == "#deep-work", "Labels are #name, spaces as dashes")
    check(query.vocab.contains { $0.word == "weekend" && $0.listID == kyoto.id }, "Longer title words name the list too")
    let parsed = query.parse("#travel overdue Kyoto nishiki")
    check(parsed.segments.map(\.kind) == [.label, nil, .date, nil, .list, nil, nil]
          && parsed.segments[4].listID == kyoto.id && parsed.segments[0].labelID == travel.id && parsed.segments[4].text == "Kyoto",
          "Segments keep the typed text and name their list or label")
    check(parsed.filter.labels == [travel.id] && parsed.filter.due == ["overdue"] && parsed.filter.lists == [kyoto.id]
          && parsed.filter.text == ["nishiki"], "The filter collects each kind of word")
    check(query.parse("#tra").ghost == "vel" && query.parse("ove").ghost == "rdue" && query.parse("overdue ").ghost.isEmpty
          && query.parse("today").ghost.isEmpty, "The ghost completes the last word, and nothing once it's whole")

    check(run("#travel") == titles([passports, tour, ryokan, deposit, passes]), "A label keeps its tasks, done ones too without status words")
    check(run("today") == titles([deposit]), "Today is by day: a time already past today is still today")
    check(run("overdue") == titles([tour, tap]), "Overdue is an earlier day")
    check(run("week") == titles([passports, deposit, passes]) && run("undated") == titles([ryokan, week, review])
          && run("tomorrow").isEmpty && run("later").isEmpty, "The other date words go by day offset")
    check(Set(run("starred")) == Set(titles([ryokan, tap])) && run("flagged") == run("starred") && run("high") == run("starred"),
          "Starred, flagged and high are the one flag, a priority included")
    check(run("planned") == titles([week]), "Planned is picked for today, by default")
    check(titles(query.apply("planned", to: pool, now: now, isPlanned: { $0.id == passports.id })) == titles([passports]),
          "The Mac's workbench decides planned")
    check(run("kyoto overdue") == titles([tour]) && run("home kyoto").count == 7 && run("#travel #focus").count == 6,
          "Lists and labels match any of theirs; kinds combine")
    check(run("starred high") == run("starred") && run("planned high").isEmpty && run("planned starred").isEmpty,
          "Flags all have to match")
    check(run("RYOKAN") == titles([ryokan]) && run("gion").isEmpty, "Free words match the title only, as the Mac's Tasks")
    check(run("gion", searchesNotes: true) == titles([ryokan]) && run("cafe", searchesNotes: true) == titles([ryokan])
          && run("CAFÉ near", searchesNotes: true) == titles([ryokan]),
          "Find also reads the note, ignoring case and accents")

    let find = TaskQuery(lists: library.lists, labels: library.labels, readsStatus: true)
    check(find.key(for: gtd) == "getting-things-done", "With status words, done is reserved")
    check(find.parse("#travel done").segments.last?.kind == .status && find.parse("done").filter.status == ["done"],
          "Done is a status word on the phone")
    check(run("#travel", find) == titles([passports, tour, ryokan, deposit]) && run("#travel done", find).count == 5,
          "Find holds open tasks until done lets the done ones in")
    check(query.parse("done").segments.first?.kind == .list, "The Mac's field never reads done as status")

    check(TaskQuery.toggle("today", in: "#travel ") == "#travel today " && TaskQuery.toggle("today", in: "#travel Today ") == "#travel "
          && TaskQuery.toggle("today", in: "") == "today " && TaskQuery.toggle("today", in: "today") == "",
          "A chip adds or removes its word, leaving room to type")
    check(TaskQuery.words(in: "#Travel  Today") == ["#travel", "today"], "Words are lower-cased and split on spaces")
}

// MARK: - Capture

@Observable @MainActor
final class PhoneDraft: NXCaptureDraft {
    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    var captureText = ""
    var captureListID: UUID?
    var captureForToday = false
    var captureLabelID: UUID?
    var spokenTasks: [SpokenTask] = []
    var captureNote = ""
    var captureAssist = CaptureAssist()

    init(store: Store, settings: AppSettings) {
        self.store = store
        self.settings = settings
        captureListID = store.inboxList()?.id
    }
}

do {
    let store = try makeStore()
    let kyoto = store.createList(title: "Weekend in Kyoto")
    let parse = CaptureParse("Buy yen for the trip fri 6pm ~15m #travel !high", reference: now)
    let snapshot = parse.snapshot()
    check(snapshot.title == "Buy yen for the trip" && snapshot.priority == .high && snapshot.estimateMinutes == 15
          && snapshot.labels == ["travel"] && snapshot.includesTime, "The snapshot carries the priority and estimate its tokens name")
    check(CaptureParse("Plain").snapshot().priority == .none && CaptureParse("Plain").snapshot().estimateMinutes == 0,
          "No tokens, no priority and the device's default estimate")
    check(CaptureParse("Long one ~2h !1").snapshot().estimateMinutes == 120 && CaptureParse("Long one ~2h !1").snapshot().priority == .low,
          "Hours become minutes")

    var saves = 0
    store.onDidSave = { saves += 1 }
    _ = try store.saveCapture(CaptureSnapshot(title: "Baseline"), destinationID: kyoto.id)
    let baseline = saves
    saves = 0
    let saved = try store.saveCapture(snapshot, destinationID: kyoto.id)
    check(saves == baseline, "Priority and estimate cost no saves of their own")
    check(saved.priority == .high && saved.schedulingEstimateMinutes == 15 && !store.context.hasChanges,
          "The capture saves its priority and estimate with it")
    let reader = ModelContext(store.context.container)
    let savedID = saved.id
    let stored = try reader.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == savedID })).first
    check(stored?.priorityRaw == TaskPriority.high.rawValue && stored?.schedulingEstimateMinutes == 15,
          "What's committed already holds the priority and estimate")
    check(store.recentActivity().filter { $0.blockID == saved.id }.map(\.kind) == [.created],
          "The capture is one creation in history")
    var huge = CaptureSnapshot(title: "Huge")
    huge.estimateMinutes = 1_000_000
    let capped = try store.saveCapture(huge, destinationID: nil)
    check(capped.schedulingEstimateMinutes == 60 * 24 * 28, "An estimate stays within the calendar's four-week limit")

    let suite = "SharedLogicChecks-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    let draft = PhoneDraft(store: store, settings: settings)
    draft.captureText = "Call mum tomorrow !2 ~45m #family"
    draft.captureListID = kyoto.id
    saves = 0
    guard case let .saved(block, opened) = draft.addCapture() else { preconditionFailure("The draft saves") }
    check(saves == baseline && block.priority == .medium && block.schedulingEstimateMinutes == 45 && block.listID == kyoto.id
          && opened.isEmpty && block.dueDate.map { NXFormat.dayOffset($0) } == 1 && store.labels(for: block).map(\.name) == ["family"],
          "A draft saves its task, date, label, priority and estimate in one capture")
    draft.captureText = "#travel ~15m"
    let before = store.blocks(inList: kyoto.id).count
    guard case .untitled = draft.addCapture() else { preconditionFailure("Tokens alone save nothing") }
    check(store.blocks(inList: kyoto.id).count == before && draft.captureText == "#travel ~15m",
          "Tokens alone save nothing and keep the draft")
    let archived = store.createList(title: "Old trip")
    store.setArchived(true, for: archived)
    draft.captureText = "Pack"
    draft.captureListID = archived.id
    guard case let .failed(notice) = draft.addCapture() else { preconditionFailure("An archived list takes no capture") }
    check(notice.failed && notice.text.hasPrefix("Task wasn’t added.") && draft.captureText == "Pack",
          "A capture that can't be added says why and keeps the draft")
    draft.captureListID = nil
    draft.captureForToday = true
    let label = store.findOrCreateLabel(named: "errands")!
    draft.captureLabelID = label.id
    draft.captureText = "Buy stamps"
    guard case let .saved(today, _) = draft.addCapture() else { preconditionFailure("The draft saves to Inbox") }
    check(today.listID == store.inboxList()?.id && today.dueDate == calendar.startOfDay(for: .now) && today.labelIDs == [label.id],
          "No list is Inbox; a draft for today is due today, and a label screen's label joins")
    let ids = [store.inboxList()!.id, kyoto.id]
    draft.captureListID = archived.id
    draft.cycleCaptureDestination(by: -1, among: ids)
    check(draft.captureListID == kyoto.id, "From a list no longer offered, Shift-Tab starts at the last")
    draft.cycleCaptureDestination(by: 1, among: ids)
    check(draft.captureListID == ids[0], "Tab wraps round to Inbox")
}

// MARK: - Capture extras

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let groceries = store.createList(title: "Groceries")
    let japan = store.createList(title: "Japan trip")
    _ = store.findOrCreateLabel(named: "travel")
    _ = store.findOrCreateLabel(named: "errands")
    _ = store.findOrCreateLabel(named: "deep work")
    store.save()
    let suite = "SharedLogicChecks-extras-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let draft = PhoneDraft(store: store, settings: AppSettings(defaults: defaults))

    // An @ token files the task where it says, and a pick takes its place.
    draft.captureText = "Oat milk @Groceries"
    check(draft.captureDestinationID(draft.captureParse()) == groceries.id, "An @ token decides where Return files")
    guard case let .saved(oats, _) = draft.addCapture() else { preconditionFailure("The draft saves") }
    check(oats.listID == groceries.id && oats.text == "Oat milk", "The task goes to the token's list, without the token")
    draft.captureText = "Book flights @Japan trip"
    draft.chooseCaptureDestination(groceries.id)
    check(draft.captureText == "Book flights" && draft.captureListID == groceries.id, "Picking a list takes the token out of the text")
    draft.captureText = "Book flights @Japan trip"
    draft.cycleCaptureDestination(by: 1, among: [inbox.id, groceries.id, japan.id])
    check(draft.captureText == "Book flights" && draft.captureListID == inbox.id, "Tab steps on from the token's list")

    // Suggestions for what's being typed, and taking one.
    draft.captureText = "Buy oats @gro"
    guard let lists = draft.captureCompletion() else { preconditionFailure("A list is suggested") }
    check(lists.kind == .list && lists.options.map(\.name) == ["Groceries"] && lists.options[0].listID == groceries.id,
          "@ suggests the lists whose names start so")
    draft.complete(with: lists.options[0], in: lists)
    check(draft.captureText == "Buy oats @Groceries " && draft.captureCompletion() == nil, "Taking one spells it out, ready for the next word")
    draft.captureText = "Book @trip"
    check(draft.captureCompletion()?.options.map(\.name) == ["Japan trip"], "A later word of a name matches too")
    draft.captureText = "Book @Japan "
    check(draft.captureCompletion()?.options.map(\.name) == ["Japan trip"], "A name's space can be typed")
    draft.captureText = "Pack #tr"
    check(draft.captureCompletion()?.options.map(\.name) == ["travel"] && draft.captureCompletion()?.kind == .label,
          "# suggests labels")
    draft.captureText = "Pack #"
    check(draft.captureCompletion()?.options.map(\.name) == ["travel", "errands"], "A bare # lists the labels that can be typed")
    draft.captureText = "Pack #travel"
    check(draft.captureCompletion() == nil, "A label typed in full suggests nothing, so Return adds the task")
    draft.captureText = "Pack #tr"
    draft.dismissCompletion()
    check(draft.captureCompletion() == nil, "Escape puts the suggestions away")
    draft.captureText = "Pack #tra"
    check(draft.captureCompletion() != nil, "Typing brings them back")
    draft.captureText = "Email bob@gro"
    check(draft.captureCompletion() == nil, "An address suggests nothing")
    let three = CaptureCompletion.typing("@", lists: [(UUID(), "A"), (UUID(), "B"), (UUID(), "C")], labels: [])!
    draft.captureAssist.completionIndex = 0
    draft.moveCompletion(by: 5, in: three)
    check(draft.captureAssist.completionIndex == 2 && draft.highlightedOption(in: three)?.name == "C", "↓ stops at the last")

    // Keep as text, and the note.
    draft.captureText = "Buy sun cream"
    check(draft.captureParse().schedule != nil, "Sun reads as Sunday")
    draft.keepAsText("sun")
    check(draft.captureParse().schedule == nil && draft.captureParse().title == "Buy sun cream", "Kept as text, it stays in the title")
    draft.captureNote = "SPF 50, the one in the blue tube  \n"
    guard case let .saved(cream, _) = draft.addCapture() else { preconditionFailure("The draft saves") }
    check(cream.text == "Buy sun cream" && cream.dueDate == nil && cream.note == "SPF 50, the one in the blue tube",
          "The task keeps its words, and its note")
    draft.clearCaptureText()
    check(draft.captureText.isEmpty && draft.captureNote.isEmpty && draft.captureAssist == CaptureAssist(),
          "Clearing the draft lets the note and kept words go")
    draft.captureNote = "Just a note"
    check(draft.hasCaptureDraft, "A note alone is a draft to keep")
    draft.captureNote = ""

    // A pasted list waits as rows; a single line is words.
    draft.captureText = "half typed"
    check(draft.takePasted("- [ ] Milk\n- [x] Bread\n2. Eggs tomorrow @Groceries\n\n* Call mum #family\n☐ Stamps"),
          "Lines become rows")
    check(draft.spokenTasks.map(\.snapshot.title) == ["Milk", "Eggs", "Call mum", "Stamps"] && draft.captureText == "half typed",
          "Bullets, numbers and boxes go, done items are left out, and the typed text stays")
    check(draft.spokenTasks[1].listID == groceries.id && draft.spokenTasks[1].snapshot.date != nil
          && draft.spokenTasks[2].snapshot.labels == ["family"], "Each line is read for its own tokens")
    check(!draft.takePasted("Just the one line") && draft.spokenTasks.count == 4, "A single line pastes as words")
    check(CaptureLines.tasks(in: "one\n\n  \n") == nil && CaptureLines.tasks(in: "1) one\r\n2) two") == ["one", "two"],
          "Blank lines don't count, and any line ending splits")
    guard case let .savedSeveral(rows, _, failure) = draft.addCapture() else { preconditionFailure("Rows save together") }
    check(failure == nil && rows.map(\.text) == ["Milk", "Eggs", "Call mum", "Stamps"]
          && rows.map(\.listID) == [inbox.id, groceries.id, inbox.id, inbox.id] && draft.captureText == "half typed",
          "Return adds the rows, each where it says, and leaves the typed text")

    // While rows wait, the list picked is lit and taken, not the typed text's token.
    draft.captureText = "Typed @Japan trip"
    draft.captureListID = inbox.id
    check(draft.litCaptureDestinationID == japan.id, "With no rows, the token's list is lit")
    _ = draft.takePasted("Plates\nCups")
    check(draft.litCaptureDestinationID == inbox.id, "With rows, the list they go to is lit")
    draft.chooseCaptureDestination(groceries.id)
    check(draft.captureText == "Typed @Japan trip" && draft.captureListID == groceries.id,
          "Picking a list for the rows leaves the typed text's token alone")
    guard case let .savedSeveral(dishes, _, _) = draft.addCapture() else { preconditionFailure("Rows save together") }
    check(dishes.allSatisfy { $0.listID == groceries.id }, "The rows go where the lit list says")
}

// MARK: - List page rows

// The Mac's `OutlineEditor.visibleRows` and `NextListScreen.completedGroups`
// before their projections moved to `BlockTree`.
func legacyTaskOutline(_ rows: [BlockRow]) -> [BlockRow] {
    var result: [BlockRow] = []
    var path: [(depth: Int, taskDepth: Int)] = []
    for var row in rows {
        while let last = path.last, last.depth >= row.depth { path.removeLast() }
        guard row.block.isTask else { continue }
        let taskDepth = path.last.map { $0.taskDepth + 1 } ?? 0
        path.append((row.depth, taskDepth))
        row.depth = taskDepth
        result.append(row)
    }
    return result
}

func legacyVisibleRows(_ live: [Block], sorting: ListSorting, tasksOnly: Bool, reveal: ContentReveal?, kept keptVisible: Set<UUID>) -> [BlockRow] {
    func projectedRows(expanding: Set<UUID>) -> [BlockRow] {
        BlockTree.sortingTaskRuns(in: BlockTree.flatten(live, expanding: expanding.union(reveal?.ancestorIDs ?? [])), by: sorting)
    }
    let kept = (reveal?.visiblePath ?? []).union(keptVisible)
    let unfolding = Set(live.lazy.filter { !OutlinePolicy.folds($0.kind) && $0.isCollapsed }.map(\.id))
    if tasksOnly {
        let rows = legacyTaskOutline(projectedRows(expanding: unfolding))
        return BlockTree.hidingCompletedTasks(in: rows, revealing: kept
            .union(BlockTree.completedTasksHoldingOpenTasks(in: live, atTaskLevel: true)))
    }
    let rows = projectedRows(expanding: unfolding)
    let unfolded = reveal?.blockID.map { Set(BlockTree.enclosingSections(of: $0, in: rows)) } ?? []
    return BlockTree.hidingCompletedTasks(in: BlockTree.hidingCollapsedSections(in: rows, revealing: unfolded),
                                          revealing: kept.union(BlockTree.completedTasksHoldingOpenTasks(in: live)))
}

func legacyCompleted(_ tasks: [Block], closing: [UUID: Bool], inDocument: Set<UUID>, tasksOnly: Bool, block: (UUID) -> Block?) -> [Block] {
    let byID = tasksOnly ? Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) : [:]
    return tasks.filter {
        $0.isCompleted && closing[$0.id] == nil && !inDocument.contains($0.id)
            && ($0.parentID == nil || tasksOnly && !BlockTree.hasTaskAncestor($0) { byID[$0] ?? block($0) })
    }
        .sorted(by: Block.byCompletionDate)
}

do {
    let store = try makeStore()
    let list = store.createList(title: "Weekend in Kyoto")
    func line(_ kind: BlockKind, _ text: String, under parent: Block? = nil, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: kind, text: text, to: DocumentContext(listID: list.id, rootBlockID: parent?.id))
        configure(block)
        return block
    }
    let heading = line(.heading1, "Before we go")
    let passports = line(.task, "Renew passports") { $0.dueDate = at(3) }
    let ryokan = line(.task, "Book the ryokan") { $0.isCollapsed = true }
    let gion = line(.task, "Compare Gion vs Arashiyama", under: ryokan) { $0.isCompleted = true; $0.completedAt = at(0, 9) }
    let kasuga = line(.task, "Email Kasuga", under: ryokan)
    let notes = line(.paragraph, "Some notes")
    let packing = line(.bullet, "Packing")
    let adapters = line(.task, "Pack adapters", under: packing)
    let old = line(.task, "Old packing list") { $0.isCompleted = true; $0.completedAt = at(-1) }
    let parent = line(.task, "Done parent") { $0.isCompleted = true; $0.completedAt = at(0, 8) }
    let open = line(.task, "Still open", under: parent)
    let deposit = line(.task, "Pay the ryokan deposit") { $0.dueDate = at(0, 18); $0.includesTime = true }
    let laterHeading = line(.heading2, "Later") { $0.isCollapsed = true }
    let after = line(.task, "After the folded heading") { $0.dueDate = at(1) }
    store.save()
    let live = store.blocks(inList: list.id)

    let tasksRows = BlockTree.visibleRows(of: live, sorting: .manual, tasksOnly: true)
    check(tasksRows.map(\.id) == [passports, ryokan, adapters, parent, open, deposit, after].map(\.id),
          "Tasks shows only tasks: a folded task hides its subtasks, a heading folds nothing, a done top-level task leaves unless it holds an open one")
    check(tasksRows.map(\.depth) == [0, 0, 0, 0, 1, 0, 0], "Each task is as deep as the tasks above it")
    check(tasksRows[1].isCollapsed && tasksRows[1].hasChildren, "A folded task says so, for its chevron")
    let documentRows = BlockTree.visibleRows(of: live, sorting: .manual, tasksOnly: false)
    check(documentRows.map(\.id) == [heading, passports, ryokan, notes, packing, adapters, parent, open, deposit, laterHeading].map(\.id),
          "The document shows every kind, hides a folded heading's section and the settled done tasks")
    check(BlockTree.visibleRows(of: live, sorting: .manual, tasksOnly: false, revealing: after.id).last?.id == after.id,
          "A revealed line shows through the heading folding it")

    // Local folds never write the synced one.
    let folded = BlockTree.visibleRows(of: live, sorting: .manual, tasksOnly: true, expanding: [ryokan.id], collapsing: [parent.id, packing.id])
    check(folded.map(\.id) == [passports, ryokan, gion, kasuga, adapters, parent, deposit, after].map(\.id),
          "A viewer's own folds open a folded task and fold an open one; a list item never folds")
    check(folded.first { $0.id == parent.id }?.isCollapsed == true && !parent.isCollapsed && ryokan.isCollapsed && !store.context.hasChanges,
          "Folding on the viewer leaves the stored folds alone")
    check(folded.first { $0.id == gion.id }?.depth == 1, "A done subtask stays struck where it was ticked")

    let page = BlockTree.listPage(live, sorting: list.sorting)
    check(page.rows == tasksRows && page.completed.map(\.id) == [old.id] && page.openCount == 7,
          "The phone's page: Tasks rows, the done fold without what the rows still draw, and seven open")
    let closingPage = BlockTree.listPage(live, sorting: list.sorting, closing: [old.id])
    check(closingPage.rows.contains { $0.id == old.id } && closingPage.completed.isEmpty && closingPage.openCount == 8,
          "A task still closing stays where it was and counts as open")
    let documentPage = BlockTree.listPage(live, sorting: list.sorting, tasksOnly: false)
    check(documentPage.rows == documentRows && documentPage.completed.map(\.id) == [old.id], "The document page too")
    check(BlockTree.taskOutline(BlockTree.flatten(live, respectCollapse: false)).map(\.depth)
          == [0, 0, 1, 1, 0, 0, 0, 1, 0, 0], "taskOutline re-depths the tasks under the tasks above")

    // The Mac's projection is exactly the old one, in every presentation.
    let reveals: [ContentReveal?] = [
        nil,
        ContentReveal(destination: .block(gion.id), listID: list.id, taskID: gion.id, ancestorIDs: [ryokan.id], field: .text, query: ""),
        ContentReveal(destination: .block(after.id), listID: list.id, taskID: after.id, ancestorIDs: [], field: .text, query: ""),
    ]
    for tasksOnly in [true, false] {
        for sorting in [ListSorting.manual, .dueDate, .alphabetical] {
            for reveal in reveals {
                for kept in [[], [old.id]] as [Set<UUID>] {
                    let new = BlockTree.visibleRows(of: live, sorting: sorting, tasksOnly: tasksOnly,
                                                    expanding: reveal?.ancestorIDs ?? [],
                                                    keeping: (reveal?.visiblePath ?? []).union(kept), revealing: reveal?.blockID)
                    check(new == legacyVisibleRows(live, sorting: sorting, tasksOnly: tasksOnly, reveal: reveal, kept: kept),
                          "BlockTree.visibleRows draws what OutlineEditor did")
                }
            }
            let tasks = live.filter(\.isTask)
            for drawn in [[], [parent.id, old.id]] as [Set<UUID>] {
                let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let new = BlockTree.completedFold(of: tasks, drawn: drawn, closing: [old.id], tasksOnly: tasksOnly) {
                    byID[$0] ?? store.block(id: $0)
                }
                let legacy = legacyCompleted(tasks, closing: [old.id: true], inDocument: drawn, tasksOnly: tasksOnly) { store.block(id: $0) }
                check(new.map(\.id) == legacy.map(\.id), "The done fold lists what the Mac's Completed group did")
            }
        }
    }
}

// MARK: - List icons

do {
    check(ListIcon.symbols.count == 10 && Set(ListIcon.symbols).count == 10 && ListIcon.symbols.allSatisfy(ListIcon.isSymbolName),
          "Icon & Colour offers ten different symbols, each one drawn as itself")
    check(!ListIcon.isSymbolName(ListIcon.ring), "and the ring, which an emoji stands for, as it isn't drawn")
    check(Set(ListIcon.symbols.map(ListIcon.title(for:))).count == 10
          && ListIcon.title(for: "chevron.left.forwardslash.chevron.right") == "Code" && ListIcon.title(for: "note.text") == "Note",
          "Each symbol has a title in words, not its symbol name")
    check(ListIcon.title(for: ListIcon.ring) == "Ring" && ListIcon.title(for: "🗻") == "Ring" && ListIcon.title(for: "") == "Ring"
          && ListIcon.title(for: "star.fill") == "Star",
          "Anything drawn as the ring is the Ring; another symbol goes by its first word")
}

// MARK: - Compact wording

do {
    var tokyo = Calendar(identifier: .gregorian)
    tokyo.locale = Locale(identifier: "en_US")
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    func day(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, year: Int = 2026) -> Date {
        tokyo.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    let wednesday = day(9, 23, 10, 10)
    func due(_ date: Date?, timed: Bool = false, done: Bool = false) -> CompactText.Due? {
        CompactText.due(date, includesTime: timed, isCompleted: done, now: wednesday, calendar: tokyo)
    }
    check(due(day(9, 20)) == .init(text: "3d late", tone: .late, dayOffset: -3), "An earlier day is Nd late")
    check(due(day(9, 22, 23, 59), timed: true)?.text == "1d late", "Late goes by day")
    check(due(day(9, 23, 8), timed: true) == .init(text: "08:00", tone: .today, dayOffset: 0),
          "A time already past today is today's time, not late")
    check(due(day(9, 23, 18), timed: true)?.text == "18:00" && due(day(9, 23))?.text == "Today", "Today is its time, or Today")
    check(due(day(9, 24)) == .init(text: "Tomorrow", tone: .upcoming, dayOffset: 1) && due(day(9, 24, 0, 30), timed: true)?.text == "Tomorrow",
          "Tomorrow, in the calendar's own time zone")
    check([25, 26, 27, 29].map { due(day(9, $0))!.text } == ["Fri", "Sat", "Sun", "Tue"], "Within the week, a bare weekday")
    check(due(day(9, 30))?.text == "Wed 30 Sep" && due(day(10, 2))?.text == "Fri 2 Oct", "Past the week, weekday, day and month")
    check(due(day(1, 2, year: 2027))?.text == "Sat 2 Jan 2027", "Another year's day names the year")
    check(due(nil) == nil && due(day(9, 20), done: true) == nil, "Undated or done, no due text")
    check(CompactText.day(day(9, 22), now: wednesday, calendar: tokyo) == "Yesterday"
          && CompactText.day(day(9, 1), now: wednesday, calendar: tokyo) == "Tue 1 Sep", "Days behind read as days too")
    check(CompactText.captureWhen(day(9, 25, 18), includesTime: true, now: wednesday, calendar: tokyo) == "Fri 25, 18:00"
          && CompactText.captureWhen(day(9, 23), includesTime: false, now: wednesday, calendar: tokyo) == "Today"
          && CompactText.captureWhen(day(9, 24, 9), includesTime: true, now: wednesday, calendar: tokyo) == "Tomorrow, 09:00"
          && CompactText.captureWhen(day(10, 2, 7, 5), includesTime: true, now: wednesday, calendar: tokyo) == "Fri 2 Oct, 07:05",
          "The capture chip names the day, with its date, then the time")
    check(CompactText.estimate(15) == "15 min" && CompactText.estimate(90) == "90 min", "Estimates in minutes")
    func ago(_ seconds: TimeInterval) -> Date { wednesday.addingTimeInterval(-seconds) }
    let ages: [String] = ([2 * 3600, 5 * 3600, 26 * 3600, 4 * 86_400] as [TimeInterval]).map { CompactText.age(of: ago($0), now: wednesday) }
    check(ages == ["2h", "5h", "1d", "4d"], "Inbox ages are whole hours and days")
    check(CompactText.age(of: ago(180), now: wednesday) == "now" && CompactText.age(of: ago(17 * 60), now: wednesday) == "15m"
          && CompactText.age(of: wednesday.addingTimeInterval(60), now: wednesday) == "now", "Under an hour, fives of minutes")
    check(CompactText.ageChange(of: ago(17 * 60), after: wednesday) == wednesday.addingTimeInterval(3 * 60),
          "The age next changes on the next five minutes")
    let spans: [TimeInterval] = [4 * 86_400, 5 * 3600, 2 * 3600, 3600, 30 * 3600, 2 * 86_400, 12 * 60, 90, 30]
    let words: [String] = spans.map { CompactText.ago(ago($0), now: wednesday) }
    check(words == ["4 days ago", "5 hours ago", "2 hours ago", "1 hour ago", "yesterday", "2 days ago", "12 minutes ago",
                    "1 minute ago", "just now"], "Ago in words, in the same hours and days as the age")
    check(CompactText.captured(ago(4 * 86_400), now: wednesday) == "Captured 4 days ago", "The triage card's line")
    check(CompactText.added(ago(4 * 86_400), now: wednesday) == "added 4 days ago"
          && CompactText.added(ago(30 * 3600), now: wednesday) == "added yesterday", "No date's card line, after the list")
    var london = tokyo
    london.locale = Locale(identifier: "en_GB")
    check(CompactText.day(day(10, 2), now: wednesday, calendar: london) == "Fri 2 \(london.shortMonthSymbols[9])"
          && CompactText.weekday(day(9, 26), calendar: london) == london.shortWeekdaySymbols[6],
          "Day and month names come from the calendar's locale")
}

// A fresh library and a library upgrading from the old default share the
// new palette. A chosen accent and appearance survive subsequent launches.
do {
    let suite = "SharedLogicChecks-appearance-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let fresh = AppSettings(defaults: defaults)
    check(fresh.appearance == .system && fresh.accent == .lavender, "The default follows the system's appearance, with lavender")
    for previous in ["neutral", "honey"] {
        defaults.removeObject(forKey: "settings.usesLavenderPalette")
        defaults.set(previous, forKey: "settings.accent")
        check(AppSettings(defaults: defaults).accent == .lavender, "The previous \(previous) default moves to lavender")
    }
    for choice in [NextAccent.violet, .neutral] {
        fresh.accent = choice
        check(AppSettings(defaults: defaults).accent == choice, "A \(choice.rawValue) choice is kept on relaunch")
    }
    defaults.removeObject(forKey: "settings.usesLavenderPalette")
    fresh.accent = .blue
    fresh.appearance = .light
    let restored = AppSettings(defaults: defaults)
    check(restored.accent == .blue && restored.appearance == .light,
          "An upgrade preserves a selected hue and explicit appearance")
    // The Mac's Settings no longer offers Reduce motion: what an older build
    // saved gives way to the system's.
    defaults.set(true, forKey: "settings.reducesMotion")
    check(!AppSettings(defaults: defaults).reducesMotion, "An older build's Reduce motion gives way to the system's")
    check((["YES", "yes", "1", "true", "TRUE", true] as [Any]).allSatisfy { AppSettings.launchReducesMotion($0) }
          && !([nil, "NO", "0", "", false] as [Any?]).contains { AppSettings.launchReducesMotion($0) },
          "Only a launch argument that says yes turns Reduce motion on")
    restored.appearance = .system
    check(AppSettings(defaults: defaults).appearance == .system, "System remains an available appearance")
}

// MARK: - Planning: when, deadline, flag, source

do {
    // The model's accessors.
    let store = try makeStore()
    let home = store.createList(title: "Home")
    let task = store.appendBlock(kind: .task, text: "Water the plants", to: DocumentContext(listID: home.id))
    task.priority = .medium
    check(task.isFlagged, "A priority from an older version reads as the flag")
    task.isFlagged = false
    check(!task.isFlagged && task.priority == .none && !task.isStarred, "Clearing the flag clears the priority too")
    task.isFlagged = true
    check(task.isStarred && task.priority == .none, "Raising the flag stars the task")
    task.dueDate = at(1, 9); task.includesTime = true
    task.isSomeday = true
    check(task.isSomeday && task.dueDate == nil && !task.includesTime && task.when == .someday, "Someday clears the day and its time")
    task.dueDate = at(2, 0)
    check(!task.isSomeday, "A day set by a version that doesn't know Someday wins")
    task.when = .unscheduled
    task.isEvening = true
    check(task.isEvening && task.dueDate.map { calendar.isDateInToday($0) } == true, "An evening with no day is this evening")
    task.when = .day(at(3), calendar: calendar)
    check(!task.isEvening && !task.isSomeday && task.dueDate == calendar.startOfDay(for: at(3)), "A day set through when clears the evening")
    task.source = .shareSheet(title: "Bakery", url: URL(string: "https://example.com/n"))
    check(TaskSource.decode(task.sourceData) == task.source && task.source?.kind == .shareSheet && task.source?.label == "Share sheet · Bakery",
          "The source round-trips")
    let future = Data(#"{"kind":"calendarInvite","title":"Kickoff"}"#.utf8)
    check(TaskSource.decode(future)?.kind == nil && TaskSource.decode(future)?.title == "Kickoff" && TaskSource.decode(future)?.label == "calendarInvite · Kickoff",
          "A source kind from a newer version still reads")
    check(TaskSource.agent("Claude").agentName == "Claude" && TaskSource.agent("Claude").label == "Claude"
          && TaskSource.browser(title: "Flights", url: nil, appName: "Safari").label == "Safari · Flights", "Agent and browser labels")
}

do {
    // setWhen, setDeadline and setFlagged, each one Undo step.
    let store = try makeStore()
    let home = store.createList(title: "Home")
    func task(_ title: String, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: home.id))
        configure(block)
        return block
    }
    let undo = UndoManager()
    undo.groupsByEvent = false
    func step(_ body: () -> Void) { undo.beginUndoGrouping(); body(); undo.endUndoGrouping() }

    let bakery = task("Call the bakery") { $0.dueDate = at(1, 9, 30); $0.includesTime = true; $0.reminderAt = at(1, 9) }
    store.save()
    step { store.setWhen(.someday, for: [bakery], now: now, undoManager: undo) }
    check(bakery.isSomeday && bakery.dueDate == nil && bakery.reminderAt == nil && undo.undoActionName == "Change Date",
          "Someday takes the day and its reminder, as one named step")
    undo.undo()
    check(bakery.dueDate == at(1, 9, 30) && bakery.includesTime && bakery.reminderAt == at(1, 9) && !bakery.isSomeday,
          "Undo puts back the day, time and reminder")
    undo.redo()
    check(bakery.isSomeday && bakery.reminderAt == nil, "Redo makes it Someday again")
    undo.undo()

    step { store.setWhen(.day(at(4), calendar: calendar), for: [bakery], keepsTime: true, now: now, undoManager: undo) }
    check(bakery.dueDate == at(4, 9, 30) && bakery.includesTime && bakery.reminderAt == at(4, 9),
          "A day tapped keeps the task's time, and the reminder moves with it")
    step { store.setWhen(.tonight(now: now), for: [bakery], now: now, undoManager: undo) }
    check(bakery.isEvening && bakery.dueDate == calendar.startOfDay(for: now) && !bakery.includesTime, "Tonight is this evening")
    step { store.setWhen(.unscheduled, for: [bakery], now: now, undoManager: undo) }
    check(bakery.dueDate == nil && !bakery.isEvening && !bakery.isSomeday && bakery.when == .unscheduled, "Clearing leaves no day")
    undo.undo(); undo.undo()
    check(bakery.dueDate == at(4, 9, 30) && bakery.includesTime && !bakery.isEvening, "Each change undoes on its own")

    let planned = task("Planned for today") { $0.selectedForDay = calendar.startOfDay(for: now) }
    store.save()
    step { store.setWhen(.day(at(2), calendar: calendar), for: [planned], now: now, undoManager: undo) }
    check(planned.selectedForDay == nil && !TodayTasks.isOnToday(planned, today: calendar.startOfDay(for: now), now: now, calendar: calendar),
          "Moving a task to a later day takes it off today")
    undo.undo()
    check(planned.selectedForDay == calendar.startOfDay(for: now) && planned.dueDate == nil, "Undo puts it back on today")
    step { store.setWhen(.today(now: now), for: [planned], now: now, undoManager: undo) }
    check(planned.selectedForDay != nil, "Planning it for today keeps its selection")

    let report = task("Send the report")
    store.save()
    step { store.setDeadline(at(5, 15), for: [report], undoManager: undo) }
    check(report.deadline == calendar.startOfDay(for: at(5)) && report.dueDate == nil, "A deadline is a day, apart from when")
    undo.undo()
    check(report.deadline == nil, "Undo clears the deadline")

    let flagged = task("Prioritised") { $0.priority = .high }
    store.save()
    step { store.setFlagged(false, for: [flagged], undoManager: undo) }
    check(!flagged.isFlagged && flagged.priority == .none && undo.undoActionName == "Unflag", "Unflagging clears the old priority")
    undo.undo()
    check(flagged.priority == .high && flagged.isFlagged, "Undo puts the priority back")
    check(store.setFlagged(true, for: [flagged], undoManager: undo).isEmpty, "Flagging a flagged task changes nothing")

    let evening = task("Old evening") { $0.when = .tonight(now: now) }
    store.save()
    store.setDueDate(at(2), for: evening)
    check(!evening.isEvening && !evening.somedayChosen, "A day set the older way is no longer an evening")

    let captured = task("From the Share sheet")
    store.save()
    let edited = captured.updatedAt
    store.setSource(.shareSheet(title: "Page", url: URL(string: "https://example.com")), for: captured)
    check(captured.source?.url?.host() == "example.com" && captured.updatedAt == edited && !store.context.hasChanges,
          "A source is saved without counting as an edit")
}

do {
    // A deadline that's come holds its task on Today, whenever it's planned
    // for: Mac, iPhone, iPad and the widgets alike (the Pad, PhoneToday and
    // Main artboards' "Due today" rows).
    let store = try makeStore()
    let home = store.createList(title: "Home")
    func task(_ title: String, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: home.id))
        configure(block)
        return block
    }
    let movedOn = task("Reserve the market tour") { $0.dueDate = at(1, 0); $0.deadline = at(0, 0) }
    let missed = task("File the tax return") { $0.deadline = at(-2, 0) }
    let tonightDue = task("Pack for Vienna") { $0.when = .tonight(now: now); $0.deadline = at(0, 0) }
    let somedayDue = task("Renew the passport") { $0.isSomeday = true; $0.deadline = at(0, 0) }
    let ahead = task("Book the flights") { $0.dueDate = at(1, 0); $0.deadline = at(1, 0) }
    let doneDue = task("Pay the deposit") { $0.dueDate = at(2, 0); $0.deadline = at(0, 0); $0.isCompleted = true; $0.completedAt = at(0, 9) }
    store.save()
    let start = calendar.startOfDay(for: now)

    let sections = store.todayTasks(now: now)
    check(titles(sections.main) == titles([movedOn, missed, somedayDue]),
          "Today keeps a task whose deadline is today or past, moved to a later day, undated or Someday")
    check(titles(sections.tonight) == titles([tonightDue]), "A deadline today doesn't take a task out of Tonight")
    check(!sections.main.contains { $0.id == ahead.id }, "A deadline still to come leaves the task on its own day")
    check(TodayTasks.belongsOnToday(doneDue, today: start, now: now, calendar: calendar)
          && !TodayTasks.isOnToday(doneDue, today: start, now: now, calendar: calendar),
          "One done today was one of today's, though no longer open on it")
    check(TodayTasks.isOnToday(movedOn, today: start, now: now, calendar: calendar), "The MCP's today filter keeps it too")
    let nextWeek = task("Send the visa forms") { $0.dueDate = at(6, 0); $0.deadline = at(1, 0) }
    let later = calendar.date(byAdding: .day, value: 2, to: now) ?? now
    check(TodayTasks(tasks: [nextWeek], now: now).main.isEmpty && TodayTasks(tasks: [nextWeek], now: later).main.map(\.id) == [nextWeek.id],
          "Once its deadline has come, a task planned for later joins Today")

    // All done's "Tomorrow has 4 tasks." (PhoneAllDone): what tomorrow's
    // Today holds, Tonight's and a deadline coming due included, a task
    // already Today's too, and nothing done or Someday.
    let tomorrowEvening = task("Charge the camera") { $0.dueDate = at(1, 0); $0.isEvening = true }
    let someday = task("Learn the tea ceremony") { $0.isSomeday = true }
    let all = [movedOn, missed, tonightDue, somedayDue, ahead, doneDue, nextWeek, tomorrowEvening, someday]
    check(TodayTasks.tomorrowCount(in: all, now: now, calendar: calendar)
          == TodayTasks(tasks: all, now: at(1, 0), calendar: calendar).openCount
          && TodayTasks.tomorrowCount(in: [ahead, tomorrowEvening, nextWeek, someday, doneDue], now: now, calendar: calendar) == 3,
          "Tomorrow counts what its Today will hold: the flights, the camera and the visa forms' deadline")
    let finished = [doneDue].compactMap(\.completedAt)
    check(TodayTasks.finishedJustNow(finished, now: at(0, 9, 0)) && !TodayTasks.finishedJustNow(finished, now: at(0, 10))
          && !TodayTasks.finishedJustNow([], now: now)
          && TodayTasks.finishedJustNow(finished + [at(0, 10)], now: at(0, 10, 0)),
          "All done's ring fills only as the last task finishes, a repeat's gone to its next day too, not on a day opened done")

    let agenda = TodayAgenda(tasks: [movedOn, missed, tonightDue, somedayDue, ahead, doneDue], now: now)
    check(titles(agenda.planned) == titles([movedOn, missed, somedayDue]) && titles(agenda.tonight) == titles([tonightDue]),
          "The phone's and widgets' agenda holds them too")
    check(titles(agenda.scheduled) == titles([tonightDue, movedOn, missed, somedayDue]) && agenda.starred.isEmpty,
          "They're among the day's scheduled tasks the widgets list")
    check(TodayAgenda(tasks: [movedOn], on: at(1), now: now).due.map(\.id) == [movedOn.id]
          && TodayAgenda(tasks: [missed], on: at(1), now: now).planned.isEmpty,
          "Another day's agenda keeps to its own day")
}

do {
    // Today's sections, leftovers, Someday and busy days.
    let store = try makeStore()
    let home = store.createList(title: "Home")
    func task(_ title: String, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: home.id))
        configure(block)
        return block
    }
    let late = task("Reply to Robin") { $0.dueDate = at(-1, 0) }
    let lateTimed = task("Pair the motion sensor") { $0.dueDate = at(-2, 18); $0.includesTime = true }
    let today = task("Ship the release notes") { $0.dueDate = at(0, 0) }
    let tonight = task("Read a chapter") { $0.when = .tonight(now: now) }
    let lateEvening = task("Yesterday evening") { $0.when = .evening(of: at(-1)) }
    let selected = task("Picked for today") { $0.selectedForDay = at(0, 0) }
    let pickedYesterday = task("Left over but picked today") { $0.dueDate = at(-1, 0); $0.selectedForDay = at(0, 0) }
    let someday = task("Learn the cello") { $0.isSomeday = true }
    let somedaySelected = task("Someday but selected") { $0.isSomeday = true; $0.selectedForDay = at(0, 0) }
    let tomorrow = task("Tomorrow's") { $0.dueDate = at(1, 0) }
    let next = task("In three days") { $0.dueDate = at(3, 0) }
    let done = task("Done this morning") { $0.dueDate = at(0, 0); $0.isCompleted = true; $0.completedAt = at(0, 9) }
    store.save()

    let sections = store.todayTasks(now: now)
    check(titles(sections.main) == titles([late, lateTimed, today, lateEvening, selected, pickedYesterday]),
          "Today's main section: when-dates today or earlier and today's selection, in the lists' order")
    check(titles(sections.tonight) == titles([tonight]) && titles(sections.doneToday) == titles([done]) && sections.openCount == 7,
          "This evening's task is Tonight's; done today is apart")
    check(!sections.main.contains { $0.id == someday.id || $0.id == somedaySelected.id || $0.id == tomorrow.id }, "Someday and later days stay off Today")
    let agenda = TodayAgenda(tasks: [today, tonight, somedaySelected], now: now)
    check(titles(agenda.tonight) == titles([tonight]) && titles(agenda.due) == titles([today]) && agenda.planned.isEmpty,
          "The older agenda puts an evening in Tonight and leaves Someday out")

    check(titles(store.leftoverTasks(now: now)) == titles([late, lateTimed, lateEvening]),
          "Left from yesterday: open tasks on earlier days, not already picked for today")
    let unplanned = task("No day yet")
    let placed = task("On the calendar")
    store.setPlacement(for: placed, start: at(1, 9), end: at(1, 10))
    check(titles(store.somedayTasks()) == titles([someday, somedaySelected, unplanned]),
          "Someday includes undated tasks and leaves out day picks and calendar placements")
    let words = TaskQuery(lists: [home], labels: [])
    let pool = [late, someday, tomorrow, somedaySelected, unplanned, selected, placed]
    let slot = PlannedBlock(id: "placed", taskID: placed.id, occurrenceID: placed.occurrenceID, start: at(1, 9),
                            end: at(1, 10), isPinned: true, conflicts: [])
    check(titles(words.apply("someday", to: pool, now: now, slots: [slot])) == titles(store.somedayTasks())
          && titles(words.apply("undated", to: pool, now: now, slots: [slot])) == titles([someday, somedaySelected, unplanned, selected, placed]),
          "Find matches Someday while undated still finds picked and placed tasks without a date")

    let undo = UndoManager()
    undo.groupsByEvent = false
    undo.beginUndoGrouping()
    let moved = store.moveLeftoversToToday(now: now, undoManager: undo)
    undo.endUndoGrouping()
    check(moved == 3 && store.leftoverTasks(now: now).isEmpty, "Move all to today moves every leftover")
    check(late.dueDate == calendar.startOfDay(for: now) && lateTimed.dueDate == at(0, 18) && lateTimed.includesTime
          && lateEvening.isEvening && lateEvening.dueDate == calendar.startOfDay(for: now),
          "Each keeps its time, and an evening becomes tonight")
    undo.undo()
    check(late.dueDate == at(-1, 0) && lateTimed.dueDate == at(-2, 18) && store.leftoverTasks(now: now).count == 3,
          "Undo puts the leftovers back as one step")

    let meeting = DateInterval(start: at(1, 10), duration: 3600)
    let allDay = DateInterval(start: calendar.startOfDay(for: at(3)), duration: 86_400)
    let counts = store.busyCounts(events: [meeting, allDay], from: now)
    check(counts.count == 14 && counts[0] == 2 && counts[1] == 2 && counts[2] == 0 && counts[3] == 2,
          "Busy days count open tasks on each day and the events on it: \(counts)")
    check(BusyDays.dots(for: 0) == 0 && BusyDays.dots(for: 2) == 2 && BusyDays.dots(for: 9) == 3, "One to three dots")

    // An evening leftover with a time moves to tonight at that time.
    let lateTonight = task("Call the plumber") { $0.when = TaskWhen(date: at(-1, 20, 30), includesTime: true, isEvening: true) }
    store.save()
    check(store.leftoverTasks(now: now).contains { $0.id == lateTonight.id } && store.moveLeftoversToToday(now: now) == 4,
          "a timed evening is a leftover too")
    check(lateTonight.isEvening && lateTonight.includesTime && lateTonight.dueDate == at(0, 20, 30),
          "it moves to tonight keeping its time and its evening")
    let overnight = DateInterval(start: at(4, 23), end: at(5, 1))
    check(BusyDays.counts(tasks: [], events: [overnight], from: now, days: 7)[4...5] == [1, 1], "An event over midnight counts on both days")
    _ = next
}

do {
    // The menu bar's and the Dock's rings read only the tasks whose dates can
    // put them on Today. For every kind of task, that counts what the whole
    // library does, on either side of midnight and in calendars a day apart.
    let store = try makeStore()
    let home = store.createList(title: "Home")
    let nested = store.createChildList(in: home)!
    let past = store.createList(title: "Past")
    let underPast = store.createChildList(in: past)!
    store.setArchived(true, for: past)
    let binned = store.createList(title: "Binned")
    let underBinned = store.createChildList(in: binned)!
    binned.trashID = UUID()
    let notes = store.createList(title: "Planning notes")
    notes.inboxWaitingSince = now
    let lists: [UUID?] = [store.inboxList()!.id, home.id, nested.id, past.id, underPast.id, binned.id, underBinned.id, notes.id,
                          nil, UUID()]

    // The clocks go forward this Sunday, in Beirut at midnight itself.
    let sunday = ISO8601DateFormatter().date(from: "2026-03-29T09:30:00Z")!
    let zones: [(id: Calendar.Identifier, zone: String)] = [(.gregorian, "Asia/Beirut"), (.gregorian, "Europe/Paris"),
                                                           (.buddhist, "Pacific/Kiritimati"), (.islamicUmmAlQura, "Pacific/Pago_Pago")]
    let calendars = zones.map { id, zone in
        var calendar = Calendar(identifier: id)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// SplitMix64, so every run makes the same library.
    struct SeededRandom: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
    var random = SeededRandom(state: 2026)
    func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &random) < percent }
    /// No date, or one in the days around: often a calendar's midnight, or a
    /// second to either side of it.
    func date(_ percent: Int) -> Date? {
        guard chance(percent) else { return nil }
        let day = sunday.addingTimeInterval(Double(Int.random(in: -3...3, using: &random)) * 86_400)
        let midnight = calendars.randomElement(using: &random)!.startOfDay(for: day)
        let offsets = [0, 0, -1, 1, Int.random(in: 0..<86_400, using: &random)]
        return midnight.addingTimeInterval(Double(offsets.randomElement(using: &random)!))
    }
    func change(_ block: Block) {
        block.kind = chance(90) ? .task : .paragraph
        block.listID = lists.randomElement(using: &random)!
        block.trashID = chance(8) ? UUID() : nil
        block.dueDate = date(35)
        block.includesTime = chance(30)
        block.deadline = date(15)
        block.selectedForDay = date(15)
        block.deferredUntil = date(10)
        block.somedayChosen = chance(15)
        block.eveningChosen = chance(15)
        block.isStarred = chance(15)
        block.recurrence = chance(15) ? .daily : nil
        block.isCompleted = chance(35)
        block.completedAt = block.isCompleted ? date(95) : nil
    }
    var blocks: [Block] = []
    for index in 0..<400 {
        let block = Block(kind: .task, text: "Task \(index)", sortIndex: Double(index))
        change(block)
        if chance(40) { block.parentID = blocks.randomElement(using: &random)?.id }
        store.context.insert(block)
        blocks.append(block)
    }

    var totals: Set<Int> = []
    func countsAgree() -> Bool {
        let whole = store.tasksInOutlineOrder()
        return calendars.allSatisfy { calendar in
            [-1, 0, 1].allSatisfy { offset in
                let day = calendar.dateInterval(of: .day, for: sunday.addingTimeInterval(Double(offset) * 86_400))!
                let today = TodayTasks(tasks: whole, now: day.start, calendar: calendar)
                totals.insert(today.doneToday.count + today.openCount)
                // The same in the day's first second and its last, so nothing has to count it again before midnight.
                return [day.start, day.end.addingTimeInterval(-1)].allSatisfy {
                    store.todayProgress(now: $0, calendar: calendar) == (today.doneToday.count, today.doneToday.count + today.openCount)
                }
            }
        }
    }
    check(countsAgree() && totals.count > 3 && totals.min()! > 10,
          "The rings' quick count is the whole library's, whatever the tasks, the day and the calendar")
    store.save()
    for _ in 0..<80 { change(blocks.randomElement(using: &random)!) }
    for _ in 0..<10 { store.context.delete(blocks.removeLast()) }
    check(store.context.hasChanges && countsAgree(), "It goes by changes still to be saved, as the whole library's does")
    store.save()
    check(!store.context.hasChanges && countsAgree(), "and by them once they are")
}

do {
    // Repeats: paused, and moving one occurrence.
    let store = try makeStore()
    let home = store.createList(title: "Home")
    let monday = calendar.nextDate(after: now, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
    let thursday = calendar.date(byAdding: .day, value: 3, to: monday)!
    let plants = store.appendBlock(kind: .task, text: "Water the plants", to: DocumentContext(listID: home.id))
    plants.dueDate = monday
    plants.recurrence = Recurrence(frequency: .weekly, interval: 1, weekdays: [2])
    store.save()
    let undo = UndoManager()
    undo.groupsByEvent = false
    undo.beginUndoGrouping()
    check(store.moveOccurrence(plants, to: thursday, fromNowOn: false, now: now, undoManager: undo), "Just this time moves it")
    undo.endUndoGrouping()
    check(plants.dueDate == thursday && plants.recurrence?.weekdays == [2], "Just this time keeps the rule on Mondays")
    store.complete(plants, now: thursday.addingTimeInterval(3600))
    check(plants.dueDate == calendar.date(byAdding: .day, value: 7, to: monday) && !plants.isCompleted, "The next one is back on Monday")
    let following = calendar.date(byAdding: .day, value: 7, to: monday)!
    undo.beginUndoGrouping()
    store.moveOccurrence(plants, to: calendar.date(byAdding: .day, value: 3, to: following)!, fromNowOn: true, now: now, undoManager: undo)
    undo.endUndoGrouping()
    check(plants.recurrence?.weekdays == [5], "From now on it repeats on Thursdays")
    undo.undo()
    check(plants.recurrence?.weekdays == [2] && plants.dueDate == following, "Undo puts the rule and the day back")

    // Giving a Someday task a repeat gives it a day, so it's no longer Someday.
    let cello = store.appendBlock(kind: .task, text: "Practise the cello", to: DocumentContext(listID: home.id))
    cello.isSomeday = true
    store.save()
    store.setRecurrence(.daily, for: cello)
    check(cello.dueDate != nil && !cello.somedayChosen && !cello.isSomeday, "a repeat on a Someday task dates it and clears Someday")
    store.setDueDate(nil, for: cello)
    check(!cello.isSomeday, "clearing that date later doesn't bring Someday back")

    undo.beginUndoGrouping()
    check(store.setRepeatPaused(true, for: plants, undoManager: undo), "A repeat pauses")
    undo.endUndoGrouping()
    store.toggleCompletion(plants, now: following.addingTimeInterval(3600))
    check(plants.isCompleted && plants.recurrence?.isPaused == true, "Completing a paused repeat makes no next occurrence and keeps the rule")
}

do {
    // PhoneCapture's inline tokens: `mon 9am` a day and time, `@Ho` completing
    // a list, `#label`, `!` the flag; "someday" and "tonight".
    let store = try makeStore()
    let home = store.createList(title: "Home")
    let office = store.createList(title: "Home office")
    let travel = store.createList(title: "Travel")
    let lists = [(id: home.id, name: "Home"), (id: office.id, name: "Home office"), (id: travel.id, name: "Travel")]
    let saturday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 13, minute: 42))!
    let typed = "Call bakery about cakes mon 9am @Ho"
    let parse = CaptureParse(typed, reference: saturday, lists: lists)
    check(parse.title == "Call bakery about cakes @Ho" && parse.listID == nil, "a half-typed list stays in the text")
    check(parse.schedule?.when == TaskWhen(date: calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: 9))!, includesTime: true),
          "mon 9am is Monday at 09:00")
    let completion = CaptureParse.listCompletion(in: typed, lists: lists)
    check(completion?.query == "Ho" && completion?.matches == [home.id, office.id] && completion.map { String(typed[$0.range]) } == "@Ho",
          "@Ho offers Home and Home office")
    check(CaptureParse.listCompletion(in: "Plan @off", lists: lists)?.matches == [office.id], "a word inside a list's name matches")
    check(CaptureParse.listCompletion(in: "Email a@b", lists: lists) == nil && CaptureParse.listCompletion(in: "Plan @xyz", lists: lists) == nil,
          "no completion inside a word or for no list")
    let middle = "Pack @Tr bags"
    check(CaptureParse.listCompletion(in: middle, cursor: middle.range(of: " bags")!.lowerBound, lists: lists)?.matches == [travel.id],
          "completion works at the cursor too")
    let completed = CaptureParse("Call bakery about cakes mon 9am @Home #party !", reference: saturday, lists: lists)
    check(completed.listID == home.id && completed.labels == ["party"] && completed.isFlagged && completed.title == "Call bakery about cakes",
          "a whole list, a label and the flag come out of the title")
    check(!CaptureParse("Wow! Great", lists: lists).isFlagged && CaptureParse("Ship it !high", lists: lists).isFlagged,
          "a ! in a word isn't the flag; a priority token is")
    let snapshot = completed.snapshot()
    check(snapshot.isFlagged && snapshot.date != nil && snapshot.includesTime, "the snapshot carries the flag and the day")
    let task = try store.saveCapture(snapshot, destinationID: completed.listID)
    check(task.isFlagged && task.isStarred && task.priority == .none && task.listID == home.id, "saving a flagged capture flags the task, not a priority")

    // MacNewTask's `#home`: a `#word` is a label when one goes by that name,
    // else the list of that name; `@` stays a list; without the labels
    // given, every `#word` is a label, as before.
    let hashed = CaptureParse("Call the plumber fri 10am #home", reference: saturday, lists: lists, labels: ["party"])
    check(hashed.listID == home.id && hashed.listName == "Home" && hashed.labels.isEmpty && hashed.title == "Call the plumber",
          "#home names the Home list when no label is called home")
    check(hashed.first(.list)?.raw == "#home", "its token is the list's")
    let labelled = CaptureParse("File the deeds #home", reference: saturday, lists: lists, labels: ["Home"])
    check(labelled.listID == nil && labelled.labels == ["home"], "a label called home keeps #home a label")
    check(CaptureParse("Pack #travel @Home", lists: lists, labels: []).listID == home.id
          && CaptureParse("Pack #travel @Home", lists: lists, labels: []).labels == ["travel"],
          "an @ list comes first, and the # word stays a label beside it")
    check(CaptureParse("Desk #home-office", lists: lists, labels: []).listID == office.id, "a list's spaces can be typed as -")
    check(CaptureParse("Tidy #garage", lists: lists, labels: []).labels == ["garage"], "a # word naming no list is a new label")
    check(CaptureParse("Call #home", lists: lists).listID == nil, "without the labels given, # is always a label")
    let cafe = UUID(), sideProjects = UUID(), inboxID = UUID()
    let more = lists + [(id: cafe, name: "Café"), (id: sideProjects, name: "Side projects"), (id: inboxID, name: "Inbox")]
    check(CaptureParse("Book a table #CAFE", lists: more, labels: []).listID == cafe, "case and accents fold: #CAFE names Café")
    check(CaptureParse("Ship it #side-projects", lists: more, labels: []).listID == sideProjects
          && CaptureParse("Ship it #side_projects", lists: more, labels: []).listID == sideProjects,
          "a list of several words, its spaces typed as - or _")
    check(CaptureParse("Sort the receipts #inbox", lists: more, labels: []).listID == inboxID, "#inbox names the Inbox")
    check(CaptureParse("Sort the receipts #inbox", lists: more, labels: ["Inbox"]).listID == nil, "unless a label is called inbox")
    let both = CaptureParse("File the deeds #home #party", lists: more, labels: ["party"])
    check(both.listID == home.id && both.labels == ["party"] && both.title == "File the deeds", "a label and a list in one title")
    check(CaptureParse("Pack #home #travel", lists: more, labels: []).listID == home.id
          && CaptureParse("Pack #home #travel", lists: more, labels: []).labels == ["travel"], "only the first # list is the list")

    // Where a capture goes in its list: the end, the start, or after a line.
    let spots = store.createList(title: "Spots")
    let one = try store.saveCapture(CaptureSnapshot(title: "One"), destinationID: spots.id)
    let two = try store.saveCapture(CaptureSnapshot(title: "Two"), destinationID: spots.id)
    let zero = try store.saveCapture(CaptureSnapshot(title: "Zero"), destinationID: spots.id, spot: .start)
    let between = try store.saveCapture(CaptureSnapshot(title: "Between"), destinationID: spots.id, spot: .after(one.id))
    check(store.children(of: nil, listID: spots.id).map(\.id) == [zero.id, one.id, between.id, two.id],
          "a capture goes at the end, the start, or straight after a line")
    let stray = try store.saveCapture(CaptureSnapshot(title: "Stray"), destinationID: spots.id, spot: .after(task.id))
    check(store.children(of: nil, listID: spots.id).last?.id == stray.id, "after a line in another list, it goes at the end")
    let child = store.insertChild(kind: .task, text: "Under one", of: one, at: .last)
    let afterTree = try store.saveCapture(CaptureSnapshot(title: "After one's steps"), destinationID: spots.id, spot: .after(one.id))
    check(afterTree.parentID == nil && child.parentID == one.id
          && store.children(of: nil, listID: spots.id).map(\.id).prefix(3) == [zero.id, one.id, afterTree.id],
          "after a line with steps, at its level, past its steps")
    let empty = store.createList(title: "Empty")
    let only = try store.saveCapture(CaptureSnapshot(title: "Only"), destinationID: empty.id, spot: .start)
    check(store.children(of: nil, listID: empty.id).map(\.id) == [only.id], "the start of an empty list is its first line")

    let someday = CaptureParse("Learn the cello someday", reference: saturday).snapshot(dueToday: true)
    check(someday.isSomeday && someday.date == nil, "someday stays off today even where captures are due today")
    let cello = try store.saveCapture(someday, destinationID: home.id)
    check(cello.isSomeday && cello.dueDate == nil && cello.text == "Learn the cello", "a Someday capture is saved as Someday")
    let tonight = try store.saveCapture(CaptureParse("Read a chapter tonight", reference: saturday).snapshot(), destinationID: home.id)
    check(tonight.isEvening && tonight.dueDate == calendar.startOfDay(for: saturday), "a capture for tonight is this evening")
    var sourced = CaptureParse("Book this flight").snapshot()
    sourced.source = .browser(title: "Kite Air", url: URL(string: "https://example.com/flight"), appName: "Safari")
    sourced.deadline = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15))
    let flight = try store.saveCapture(sourced, destinationID: travel.id)
    check(flight.source?.label == "Safari · Kite Air" && flight.deadline == calendar.date(from: DateComponents(year: 2026, month: 12, day: 11)),
          "a capture keeps its source and its deadline as a day")
    check(store.applyCapture(CaptureParse("someday !").snapshot(), to: flight) && flight.isSomeday && flight.isFlagged,
          "an edit line can make a task Someday and flag it")
    check(!store.applyCapture(CaptureParse("someday !").snapshot(), to: flight), "the same line again changes nothing")
}

do {
    // A share queued by an older version, with its link only as the note.
    let old = Data(#"[{"id":"20300000-0000-0000-0000-00000000000A","text":"Read","note":"https://example.com/a","sharedAt":700000000}]"#.utf8)
    let decoded = try JSONDecoder().decode([SharedCapture].self, from: old)
    check(decoded.first?.url == nil && decoded.first?.pageTitle == nil && decoded.first?.note == "https://example.com/a",
          "a share queued before sources decodes")
    let container = FileManager.default.temporaryDirectory.appendingPathComponent("SharedCaptures-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: container) }
    try SharedCaptures.append([SharedCapture(text: "Read the guide", url: URL(string: "https://example.com/guide"), pageTitle: "Guide")],
                              container: container)
    let taken = SharedCaptures.pending(container: container)
    check(taken.first?.url?.absoluteString == "https://example.com/guide" && taken.first?.pageTitle == "Guide", "a share carries its page")
    // Read, it stays queued until filed; filed, it's taken out, and the
    // file with it once empty, a share added meanwhile kept.
    let later = SharedCapture(text: "Shared meanwhile")
    try SharedCaptures.append([later], container: container)
    try SharedCaptures.remove(Set(taken.map(\.id)), container: container)
    check(SharedCaptures.pending(container: container).map(\.id) == [later.id], "filing takes out only what was filed")
    try SharedCaptures.remove([later.id], container: container)
    check(SharedCaptures.pending(container: container).isEmpty
          && !FileManager.default.fileExists(atPath: SharedCaptures.url(in: container)!.path), "the queue's file goes once empty")
}

do {
    // The Inbox is ink in both appearances, wherever its colour is drawn.
    check(ListAccent.inboxHex(dark: false) == 0x111214 && ListAccent.inboxHex(dark: true) == 0xF4F4F6,
          "the Inbox's ink pair")
    check(ListAccent.resolved(ListAccent.inboxHex, dark: true) == 0xF4F4F6 && ListAccent.resolved(ListAccent.blue.hex, dark: true) == ListAccent.blue.hex,
          "only the Inbox's colour changes with the appearance")
    func srgb(_ color: Color, dark: Bool) -> UInt32? {
        var result: UInt32?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            guard let resolved = NSColor(color).usingColorSpace(.sRGB) else { return }
            func byte(_ value: CGFloat) -> UInt32 { UInt32((value * 255).rounded()) }
            result = byte(resolved.redComponent) << 16 | byte(resolved.greenComponent) << 8 | byte(resolved.blueComponent)
        }
        return result
    }
    check(srgb(ListAccent.inboxColor, dark: false) == 0x111214 && srgb(ListAccent.inboxColor, dark: true) == 0xF4F4F6,
          "the Inbox colour follows the appearance it's drawn in")
    check(WidgetSnapshot.defaultAccentHex == 0x111214, "the widgets' default accent is ink, not lavender")
}

// MARK: - The Inbox's suggestions and source lines

do {
    let store = try makeStore()
    let inbox = store.inboxList()!
    let home = store.createList(title: "Home")
    let work = store.createList(title: "Work")
    func add(_ title: String, to list: TaskList, created: Date = now) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        block.createdAt = created
        return block
    }
    // Home's tasks share a capture's words; Work holds the most captures.
    _ = add("Fix the boiler pressure", to: home)
    _ = add("Book the boiler service", to: home)
    for title in ["Draft the newsletter", "Send the newsletter", "Plan the offsite"] {
        add(title, to: work).source = .quickCapture
    }
    let boiler = add("Call about the boiler", to: inbox)
    let monday = add("Call the bakery Monday", to: inbox)
    let noted = add("Pick a present", to: inbox)
    noted.note = "Before Friday"
    let dated = add("Return the books on friday", to: inbox)
    dated.when = .tomorrow(now: now, calendar: calendar)
    store.save()
    let library = try makeLibrary(store)

    let suggestion = library.inboxSuggestion(for: boiler, now: now, calendar: calendar)
    check(suggestion?.listID == home.id && suggestion?.when == nil && suggestion?.label(now: now, calendar: calendar) == "Home",
          "a capture's words suggest their list, with no day when it says none")
    check(library.inboxSuggestion(for: monday, now: now, calendar: calendar)?.listID == work.id,
          "with no list its words point to, the list captures are filed into most")
    let mondayWhen = library.inboxSuggestion(for: monday, now: now, calendar: calendar)?.when
    check(mondayWhen?.date.map { calendar.component(.weekday, from: $0) } == 2 && mondayWhen?.dayOffset(now: now, calendar: calendar) == 5,
          "a day said in the title is the suggestion's day (Wednesday 23 → Monday 28)")
    check(library.inboxSuggestion(for: monday, now: now, calendar: calendar)?.label(now: now, calendar: calendar) == "Work · Mon 28",
          "the suggestion reads as the toast says it: list · day")
    check(library.inboxSuggestion(for: noted, now: now, calendar: calendar)?.when?.dayOffset(now: now, calendar: calendar) == 2,
          "a day said in the note counts when the title says none")
    check(library.inboxSuggestion(for: dated, now: now, calendar: calendar)?.when?.dayOffset(now: now, calendar: calendar) == 1,
          "the capture's own day wins over one its words say")
    check(library.mostUsedInboxDestination(excluding: work.id)?.id == home.id,
          "the most used list skips the list it's in")

    // Where a capture came from, and when.
    check(InboxCaptureText.age(now.addingTimeInterval(-20), now: now, calendar: calendar) == "Just now"
          && InboxCaptureText.age(now.addingTimeInterval(-12 * 60), now: now, calendar: calendar) == "12 min ago"
          && InboxCaptureText.age(now.addingTimeInterval(-2 * 3600), now: now, calendar: calendar) == "2 h ago",
          "a capture from today reads its age in minutes or hours")
    check(InboxCaptureText.age(at(-1), now: now, calendar: calendar) == "Yesterday", "yesterday's capture reads Yesterday")
    check(InboxCaptureText.age(at(-2), now: now, calendar: calendar).count <= 4, "a capture from this week reads its weekday")
    boiler.createdAt = now.addingTimeInterval(-2 * 3600)
    boiler.source = .shareSheet()
    check(InboxCaptureText.sourceLine(for: boiler, now: now, calendar: calendar) == "Share sheet · 2 h ago",
          "a shared capture: Share sheet · 2 h ago")
    boiler.source = .browser(title: "Kite Air", url: nil, appName: "Safari")
    check(InboxCaptureText.sourceLine(for: boiler, now: now, calendar: calendar) == "Safari · 2 h ago",
          "a page attached from the browser names the browser")
    boiler.source = .agent("Openlist task assistant")
    check(InboxCaptureText.sourceLine(for: boiler, now: now, calendar: calendar) == "2 h ago"
          && boiler.inlineSource == nil && boiler.source?.agentName == "Openlist task assistant",
          "Inbox and task chips omit agent names while preserving attribution for History")
    boiler.sourceData = nil
    check(InboxCaptureText.sourceLine(for: boiler, now: now, calendar: calendar) == "2 h ago", "with no source, just its age")
}

// MARK: - Upcoming

do {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Locale(identifier: "en_US")
    cal.timeZone = TimeZone(identifier: "Europe/Paris")!
    cal.firstWeekday = 2
    func date(_ day: Int, _ hour: Int = 0, month: Int = 3, year: Int = 2024) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    let now = date(29, 12)
    let aprilSunday = date(7, month: 4)
    check(UpcomingTasks.dayTitle(aprilSunday, today: date(31), calendar: cal) == "Sunday"
          && UpcomingTasks.dayTitle(aprilSunday, today: date(30), calendar: cal) == "Sunday, Apr 7"
          && UpcomingTasks.dayTitle(date(24), today: now, calendar: cal) == "Sunday, Mar 24",
          "The next Sunday can be seven days away across daylight saving. Later and past Sundays include their date")
    let december = date(29, month: 12)
    check(UpcomingTasks.dayTitle(date(5, month: 1, year: 2025), today: december, calendar: cal) == "Sunday"
          && UpcomingTasks.dayTitle(date(12, month: 1, year: 2025), today: december, calendar: cal) == "Sunday, Jan 12, 2025"
          && UpcomingTasks.dayTitle(december, today: date(1, month: 1, year: 2025), calendar: cal) == "Sunday, Dec 29, 2024",
          "Relative headings cross New Year, while more distant and past dates include a different year")
    let span = PlanningPeriod.week.interval(now: now, offset: 0, calendar: cal)!
    check(span.start == date(25) && span.end == date(1, month: 4) && span.duration == 167 * 3600,
          "Monday through Sunday includes the short daylight saving day")
    var sunday = cal
    sunday.firstWeekday = 1
    check(PlanningPeriod.week.interval(now: now, offset: 0, calendar: sunday)?.start == date(24),
          "Upcoming follows the first weekday in settings")
    check(PlanningPeriod.month.interval(now: date(15, month: 2), offset: 0, calendar: cal)?.end == date(1),
          "Leap day belongs to February")
    let store = try makeStore()
    let work = store.createList(title: "Studio")
    let home = store.createList(title: "Home")
    let archived = store.createList(title: "Past")
    archived.isArchived = true
    let label = store.findOrCreateLabel(named: "review")!
    func task(_ title: String, list: TaskList = work, _ configure: (Block) -> Void = { _ in }) -> Block {
        let block = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        configure(block)
        return block
    }
    let earlier = task("Collect ticket") { $0.dueDate = date(22) }
    let late = task("File return") { $0.dueDate = date(30); $0.deadline = date(23) }
    let split = task("Cut trailer") {
        $0.isFlagged = true; $0.dueDate = date(29); $0.deadline = date(31); $0.labelIDs = [label.id]
    }
    let deadline = task("Ticket sale", list: home) { $0.deadline = date(31, 23); $0.isFlagged = true }
    let picked = task("Tell the team") { $0.selectedForDay = date(29) }
    let placed = task("Meet Sam")
    let later = task("The garden", list: home) { $0.isSomeday = true }
    let passport = task("Renew passport") { $0.isSomeday = true; $0.deadline = date(30) }
    let next = task("April") { $0.dueDate = date(1, month: 4) }
    let done = task("Finished") { $0.isCompleted = true; $0.dueDate = date(27) }
    let undated = task("No plans")
    _ = task("Old project", list: archived) { $0.dueDate = date(29) }
    _ = task("Deleted") { $0.dueDate = date(29); $0.trashID = UUID() }
    store.save()
    let library = try makeLibrary(store)
    let tasks = library.tasksInOutlineOrder(blocks: library.tasks)
    func slot(_ task: Block, _ start: Date, stale: Bool = false) -> PlannedBlock {
        PlannedBlock(id: UUID().uuidString, taskID: task.id, occurrenceID: stale ? UUID() : task.occurrenceID,
                     start: start, end: start.addingTimeInterval(3600), isPinned: true, conflicts: [])
    }
    let slots = [slot(split, date(30, 15)), slot(split, date(29, 14)), slot(placed, date(29, 9)),
                 slot(undated, date(29, 8), stale: true)]
    func plan(_ period: PlanningPeriod, _ filters: UpcomingFilters = UpcomingFilters(), closing: Set<UUID> = []) -> UpcomingTasks {
        UpcomingTasks(period: period, filters: filters, library: library, tasks: tasks, slots: slots,
                      closing: closing, now: now, calendar: cal)
    }
    let week = plan(.week)
    check(week.sections.map(\.title) == ["Carried over", "Today", "Tomorrow", "Sunday"],
          "Upcoming uses concise section headings for the next few days")
    check(week.slices[4].spoken == "Today, Friday, March 29" && week.slices[5].spoken == "Tomorrow, Saturday, March 30"
          && week.slices[6].spoken == "Sunday, March 31",
          "Date buttons retain explicit weekdays and dates for VoiceOver and hover")
    check(week.rangeTitle.hasPrefix("March 25") && week.rangeTitle.hasSuffix("31")
          && week.rangeTitle.components(separatedBy: "March").count == 2,
          "A week in one month uses the configured month order and names its month once")
    let newYear = UpcomingTasks(period: .week, filters: UpcomingFilters(offset: 1), library: library, tasks: [],
                                slots: [], closing: [], now: december, calendar: cal)
    check(newYear.rangeTitle.contains("2024") && newYear.rangeTitle.contains("2025")
          && newYear.slices.last?.spoken == "Sunday, January 5, 2025",
          "A week spanning New Year names both years and gives its last Sunday a complete spoken date")
    check(week.ids == [earlier, late, placed, split, picked, passport, deadline].map(\.id),
          "Each open task appears once, with older tasks first, then timed work, then the day's other tasks")
    check(week.timing[placed.id]?.time == date(29, 9) && week.timing[split.id]?.time == date(29, 14)
          && week.timing[split.id]?.coversPlannedDay == true && week.timing[earlier.id] == nil,
          "The first real slot supplies the time and only a heading naming the planned day replaces its date")
    check(plan(.week, UpcomingFilters(deadlines: true)).timing[split.id]?.coversPlannedDay == false,
          "A deadline grouping keeps a different planned date visible")
    let overnight = UpcomingTasks(period: .week, filters: UpcomingFilters(), library: library, tasks: [placed],
                                  slots: [slot(placed, span.start.addingTimeInterval(-1800))], closing: [], now: now, calendar: cal)
    check(overnight.timing[placed.id]?.day == span.start && overnight.timing[placed.id]?.time == nil,
          "A slot arriving from Sunday night is in Monday's list without an invented midnight start")
    check(plan(.week, UpcomingFilters(offset: .max)).filters.offset == 0
          && plan(.month, UpcomingFilters(offset: -1)).filters.offset == 0,
          "Invalid saved periods return to the current week or month")
    check(week.due == 4 && week.carried == 2 && week.slices.map(\.count) == [0, 0, 0, 0, 3, 1, 1],
          "A missed deadline wins over a later plan, and the date filter excludes the earlier section")
    check(week.slices.count(where: \.isCurrent) == 1 && week.slices[4].id == date(29),
          "A single date marks today")
    check(week.slices.suffix(3).map(\.label) == ["Today", "Tomorrow", "Sunday"],
          "Date filters and group headings use the same words")
    let dueOnly = plan(.week, UpcomingFilters(deadlines: true, slice: date(30)))
    check(dueOnly.slices[4].count == 0 && dueOnly.slices[6].count == 2,
          "Selecting a date keeps the other dates’ filtered counts")
    let emptyDay = plan(.week, UpcomingFilters(slice: date(26)))
    check(emptyDay.count == 0 && emptyDay.selected?.id == date(26) && emptyDay.slices.map(\.count) == week.slices.map(\.count),
          "An empty date is selectable and leaves the counts intact")
    check(plan(.week, closing: [done.id]).count == week.count + 1, "Checking off a row allows its closing animation")
    check(plan(.week, UpcomingFilters(offset: 1)).ids == [next.id], "The next period starts at midnight and does not repeat old work")
    check(plan(.week, UpcomingFilters(deadlines: true, slice: date(31))).ids == [split.id, deadline.id],
          "Filtering for deadlines places each task on its deadline")
    let month = plan(.month)
    check(month.slices.first?.interval.start == date(1) && month.slices.first?.interval.end == date(4)
          && month.slices.last?.interval.end == span.end && month.slices.map(\.count).reduce(0, +) == month.count,
          "Month ranges follow week boundaries and clip the incomplete weeks")
    let september = plan(.month, UpcomingFilters(offset: 6))
    check(september.slices.count == 6 && september.slices.first?.label == "Sunday, September 1"
          && september.slices.last?.label == "Monday, September 30" && month.slices.last?.label == "This week",
          "Single-day edge weeks name their day, and the current week has a short label")
    check(plan(.month, UpcomingFilters(slice: date(25))).count == 5, "Picking a week narrows the month")
    check(plan(.someday).ids == [passport.id, undated.id, deadline.id, later.id]
          && plan(.someday, UpcomingFilters(deadlines: true)).ids == [passport.id, deadline.id],
          "Someday groups unscheduled tasks by list. Deadlines alone don't schedule work, picks and slots do")
    check(plan(.someday, UpcomingFilters(listID: work.id)).ids == [passport.id, undated.id]
          && !undated.isSomeday, "Someday includes a plain undated task without changing its filing choice")
    func placedLater(_ period: PlanningPeriod, _ placement: PlannedBlock) -> UpcomingTasks {
        UpcomingTasks(period: period, filters: UpcomingFilters(), library: library, tasks: [later],
                      slots: [placement], closing: [], now: now, calendar: cal)
    }
    var placement = slot(later, date(30, 13))
    check(placedLater(.someday, placement).ids.isEmpty && placedLater(.week, placement).ids == [later.id],
          "A calendar placement schedules even a task previously set aside")
    placement.completionID = UUID()
    check(placedLater(.someday, placement).ids == [later.id], "A completed slot is history")
    var filters = UpcomingFilters(listID: work.id, labelID: label.id, flagged: true, deadlines: true, slice: date(25))
    check(plan(.month, filters).ids == [split.id], "List, label, flag, deadline and week filters intersect")
    check(filters.captureDay(period: .month, now: now, calendar: cal) == date(29), "A new task in the current week defaults to today")
    filters.browse(1)
    check(filters.slice == nil && filters.flagged && filters.captureDay(period: .week, now: now, calendar: cal) == span.end,
          "Browsing clears only the date selection and new work belongs to the visible period")
    filters.clear()
    check(!filters.isFiltering && filters.offset == 1 && filters.captureDay(period: .someday, now: now, calendar: cal) == nil,
          "Clearing filters preserves the visible period and Someday has no default day")
    check(!UpcomingFilters(listID: archived.id, labelID: UUID()).valid(in: library).isFiltering,
          "Archived lists and deleted labels cannot leave a hidden filter")
    check(!store.context.hasChanges, "Looking ahead never changes the library")
}

print("Passed \(checks) shared logic checks")
