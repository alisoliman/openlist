import Foundation
import SwiftData

private final class UndoProbe { var value = 1 }

extension CalendarPersistenceChecks {
    static func runCompletionChecks(store: Store, list: TaskList, day: Date, storeURL: URL) {
        store.calendarDeviceID = "completion-check"
        func slot(_ task: Block, _ start: Date, _ minutes: Double) -> PlannedBlock {
            PlannedBlock(id: UUID().uuidString, taskID: task.id, occurrenceID: task.occurrenceID,
                         start: start, end: start.addingTimeInterval(minutes * 60),
                         isPinned: false, placementID: nil)
        }
        let nine = day.addingTimeInterval(9 * 3_600)
        let completedAt = nine.addingTimeInterval(3_600)
        let untracked = store.appendBlock(kind: .task, text: "Untracked calendar snapshot", to: .init(listID: list.id))
        let planned = [slot(untracked, nine, 25), slot(untracked, nine.addingTimeInterval(7_200), 15)]
        store.calendarPlannedBlocks = planned
        store.toggleCompletion(untracked, now: completedAt)
        let untrackedRecord = store.completionRecords(taskID: untracked.id).first!
        let savedIntervals = planned.map { CompletionCalendarInterval(start: $0.start, end: $0.end) }
        check(untrackedRecord.plannedIntervals == savedIntervals, "Completion durably snapshots every displayed split slot before replanning")
        check(store.workSessions(taskID: untracked.id).isEmpty, "Completing an unstarted planned task invents no recorded work")
        let untrackedBlocks = store.completedCalendarBlocks().filter { $0.completionID == untrackedRecord.id }
        check(untrackedBlocks.map { CompletionCalendarInterval(start: $0.start, end: $0.end) } == savedIntervals && untrackedBlocks.allSatisfy { $0.isCompleted && !$0.isTimeTracked && $0.keepsSlot }, "Untracked completed blocks retain planned times with explicit untracked metadata")
        untracked.text = "Renamed after completion"
        store.save()
        let renamedBlocks = store.completedCalendarBlocks().filter { $0.completionID == untrackedRecord.id }
        check(renamedBlocks.count == savedIntervals.count && renamedBlocks.allSatisfy { $0.titleSnapshot == "Untracked calendar snapshot" },
              "Renaming a task never renames its completed occurrence")
        store.toggleCompletion(untracked, now: completedAt)
        store.toggleCompletion(untracked, now: completedAt.addingTimeInterval(60))
        let secondRecord = store.completionRecords(taskID: untracked.id).first!
        let marker = store.completedCalendarBlocks().first { $0.completionID == secondRecord.id }!
        check(secondRecord.plannedIntervals.isEmpty && marker.start == secondRecord.completedAt && marker.start == marker.end && !marker.isTimeTracked && !marker.keepsSlot, "Stale previous-occurrence plan never leaks into a newly completed occurrence")
        let secondUndo = store.completionUndo!
        check(store.undoCompletion(secondUndo.id) && store.completionRecords(taskID: untracked.id).count == 1 && !untracked.isCompleted, "Undo removes only the new completion while normal prior history remains")

        let tracked = store.appendBlock(kind: .task, text: "Tracked calendar snapshot", to: .init(listID: list.id))
        store.calendarPlannedBlocks = [slot(tracked, nine.addingTimeInterval(10_800), 45)]
        let originalTrackedPlan = store.calendarPlannedBlocks.map { CompletionCalendarInterval(start: $0.start, end: $0.end) }
        let first = store.startWorkSession(for: tracked, deviceID: "completion-check", now: nine)!
        store.calendarPlannedBlocks = [slot(tracked, nine, 60)]
        store.pauseWorkSession(first, reason: "Break", now: nine.addingTimeInterval(600))
        store.correctSession(first, minutes: 15)
        let second = store.startWorkSession(for: tracked, deviceID: "completion-check", now: nine.addingTimeInterval(2_400))!
        store.toggleCompletion(tracked, now: completedAt)
        let trackedRecord = store.completionRecords(taskID: tracked.id).first!
        var actual = store.completedCalendarBlocks().filter { $0.completionID == trackedRecord.id }
        check(actual.count == 2 && actual.allSatisfy { $0.isTimeTracked && !$0.keepsSlot } && actual.map(\.durationMinutes) == [15, 20], "Tracked completions show actual sessions with corrected durations, not their planned estimate")
        check(second.endedAt == completedAt && trackedRecord.plannedIntervals.count == 1, "Completion closes active work and separately retains its original planning snapshot")
        check(first.plannedIntervals == originalTrackedPlan && trackedRecord.plannedIntervals == originalTrackedPlan, "Early Start and active overruns cannot replace the original pre-start planned interval")
        store.correctSession(first, minutes: 12)
        actual = store.completedCalendarBlocks().filter { $0.completionID == trackedRecord.id }
        check(actual.first?.end == nine.addingTimeInterval(720) && actual.last?.end == completedAt, "Later time corrections update actual completed calendar intervals")
        check(trackedRecord.plannedIntervals == originalTrackedPlan, "Correcting recorded time never changes original planned-slot history")
        tracked.text = "Changed live title"
        store.deleteBlock(tracked)
        store.save()
        let survivingBlocks = store.completedCalendarBlocks().filter { $0.completionID == trackedRecord.id }
        check(survivingBlocks.count == actual.count && survivingBlocks.allSatisfy { $0.titleSnapshot == "Tracked calendar snapshot" && $0.isTimeTracked },
              "Deleting or renaming the task preserves immutable completed titles and actual work")

        let inSlot = store.appendBlock(kind: .task, text: "Worked inside its slot", to: .init(listID: list.id))
        store.calendarPlannedBlocks = [slot(inSlot, nine, 30), slot(inSlot, nine.addingTimeInterval(7_200), 30)]
        let inside = store.startWorkSession(for: inSlot, deviceID: "completion-check", now: nine.addingTimeInterval(300))!
        store.pauseWorkSession(inside, reason: "Break", now: nine.addingTimeInterval(900))
        let overrun = store.startWorkSession(for: inSlot, deviceID: "completion-check", now: nine.addingTimeInterval(1_200))!
        let elsewhere = nine.addingTimeInterval(3_600)
        store.pauseWorkSession(overrun, reason: "Break", now: nine.addingTimeInterval(2_100))
        let away = store.startWorkSession(for: inSlot, deviceID: "completion-check", now: elsewhere)!
        store.toggleCompletion(inSlot, now: elsewhere.addingTimeInterval(600))
        let inSlotRecord = store.completionRecords(taskID: inSlot.id).first!
        let settled = store.completedCalendarBlocks().filter { $0.completionID == inSlotRecord.id }
        check(away.endedAt == elsewhere.addingTimeInterval(600) && settled.allSatisfy(\.isTimeTracked)
                && settled.map { CompletionCalendarInterval(start: $0.start, end: $0.end) }
                == [CompletionCalendarInterval(start: nine, end: nine.addingTimeInterval(2_100)),
                    CompletionCalendarInterval(start: elsewhere, end: elsewhere.addingTimeInterval(600))]
                && settled.map(\.keepsSlot) == [true, false],
              "Work done in a planned slot settles at the slot, stretched past its end, while work elsewhere and an unworked slot keep to what happened")
        store.calendarPlannedBlocks = []

        let legacyTask = store.appendBlock(kind: .task, text: "Legacy completion marker", to: .init(listID: list.id))
        let legacy = CompletionRecord(task: legacyTask, completedAt: completedAt)
        legacy.plannedIntervalsData = Data("not json".utf8)
        store.context.insert(legacy)
        store.save()
        let legacyBlock = store.completedCalendarBlocks().first { $0.completionID == legacy.id }!
        check(legacyBlock.start == completedAt && legacyBlock.end == completedAt && !legacyBlock.isTimeTracked, "Legacy or unreadable snapshots show a completion marker without inventing estimated work")

        let parent = store.appendBlock(kind: .task, text: "Undo recurring parent", to: .init(listID: list.id))
        parent.dueDate = day
        parent.deadline = Calendar.current.date(byAdding: .day, value: 1, to: day)
        parent.recurrence = .weekly
        parent.reminderAt = nine
        let child = store.insertChild(text: "Undo unfinished child", of: parent)
        let doneChild = store.insertChild(text: "Undo previously done child", of: parent)
        store.toggleCompletion(doneChild, now: completedAt)
        let previousChildRecords = Set(store.completionRecords(taskID: doneChild.id).map(\.id))
        let parentBefore = CompletionTaskState(parent)
        let childOccurrence = child.occurrenceID
        let doneChildOccurrence = doneChild.occurrenceID
        store.selectForToday(parent, now: day)
        store.selectForToday(child, now: day)
        let pinned = store.setPlacement(for: parent, start: nine, end: completedAt, isPinned: true)!
        let pinnedID = pinned.id
        store.calendarPlannedBlocks = [slot(parent, nine, 60), slot(child, completedAt, 25)]
        let work = store.startWorkSession(for: parent, deviceID: "completion-check", now: nine)!
        let manager = UndoManager()
        manager.groupsByEvent = false
        var notifications = 0
        store.onCompletionUndoAvailable = { action in
            notifications += 1
            store.registerCompletionUndo(action, with: manager)
        }
        manager.beginUndoGrouping()
        store.toggleCompletion(parent, now: completedAt)
        manager.endUndoGrouping()
        let action = store.completionUndo!
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        check(notifications == 1, "A parent completion publishes one saved Undo action")
        check(parent.deferredUntil == nil && child.deferredUntil == nil && parent.selectedForDay == nil && child.selectedForDay == nil,
              "Future repeats and their undated subtasks leave the old plan without a snooze")
        let nextDeadline = Calendar.current.date(byAdding: .day, value: 8, to: day)!
        check(parent.deadline == nextDeadline, "The repeat's deadline stays one calendar day after the plan")
        check(work.endedAt == completedAt && store.workSessions(taskID: parent.id).allSatisfy { $0.endedAt != nil }, "Completion pauses work before an Undo can restore task state")
        let changedDue = tomorrow.addingTimeInterval(5 * 86_400)
        parent.text = "Keep this later title edit"
        parent.note = "Keep this later note edit"
        store.setDueDate(changedDue, for: parent)
        manager.undo()
        check(parent.occurrenceID == parentBefore.occurrenceID && !parent.isCompleted
              && parent.recurrence?.frequency == .weekly && parent.recurrence?.completedOccurrences == 0,
              "Undo restores the recurring occurrence and count after a later move")
        check(parent.deadline == tomorrow, "Undo puts back the deadline of the completed occurrence")
        check(parent.dueDate == changedDue && parent.text == "Keep this later title edit" && parent.note == "Keep this later note edit", "Completion Undo preserves later due-date, title and note edits")
        check(parent.selectedForDay == day && parent.deferredUntil == nil && store.placements(taskID: parent.id).contains { $0.id == pinnedID && $0.isPinned }, "Undo restores selection and the exact original pinned placement")
        check(child.occurrenceID == childOccurrence && !child.isCompleted && doneChild.occurrenceID == doneChildOccurrence && doneChild.isCompleted, "Undo restores both unfinished and previously completed descendant states")
        check(store.completionRecords(taskID: parent.id).isEmpty && store.completionRecords(taskID: child.id).isEmpty && Set(store.completionRecords(taskID: doneChild.id).map(\.id)) == previousChildRecords, "Undo removes only completion records created by that parent action")
        check(work.durationMinutes() == 60 && work.endedAt == completedAt, "Undo preserves actual recorded work and never restarts tracking")
        manager.redo()
        check(parent.occurrenceID != parentBefore.occurrenceID && store.completionRecords(taskID: parent.id).count == 1 && store.placements(taskID: parent.id).isEmpty, "Native Redo restores the same completion snapshots and removes restored placements")
        check(parent.deadline == nextDeadline, "Redo restores the next deadline")
        parent.deadline = day
        check(work.durationMinutes() == 60 && store.workSessions(taskID: parent.id).count == 1, "Redo also preserves recorded work without creating a session")
        let probe = UndoProbe()
        manager.beginUndoGrouping()
        manager.registerUndo(withTarget: probe) { $0.value = 0 }
        manager.setActionName("Later unrelated edit")
        manager.endUndoGrouping()
        check(store.undoCompletion(action.id), "Snackbar Undo remains targeted even after another editable action")
        check(parent.deadline == day, "Undo leaves a later deadline edit alone")
        manager.undo()
        check(probe.value == 0 && !manager.canUndo, "Snackbar consumes only its own native Undo entry and does not swallow unrelated Undo")
        store.onCompletionUndoAvailable = nil
        store.selectForToday(parent, now: day)
        check(parent.selectedForDay == day, "A future repeat can still be picked for Today")

        store.toggleCompletion(parent, now: completedAt)
        let oldAction = store.completionUndo!
        store.toggleCompletion(parent, now: completedAt.addingTimeInterval(60))
        let latestOccurrence = parent.occurrenceID
        check(!store.undoCompletion(oldAction.id) && parent.occurrenceID == latestOccurrence && store.completionRecords(taskID: parent.id).count == 2, "Undo rejects stale recurring actions after a later occurrence was completed")
        let deletedAction = store.completionUndo!
        store.deleteBlock(parent)
        store.save()
        check(!store.undoCompletion(deletedAction.id) && store.block(id: parent.id) == nil, "Completion Undo never resurrects a deleted task")
        let repeatTask = store.appendBlock(kind: .task, text: "Recurring reminder", to: .init(listID: list.id))
        let calendar = Calendar.current
        func later(_ days: Int, _ hour: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: days, to: day)!)!
        }
        repeatTask.when = TaskWhen(date: later(0, 10), includesTime: true)
        repeatTask.deadline = day
        repeatTask.recurrence = .daily
        repeatTask.reminderAt = later(0, 9)
        store.setDueDate(later(1, 10), includesTime: true, for: repeatTask)
        store.applyReminder(later(1, 11), to: repeatTask, snoozing: true)
        store.applyReminder(later(1, 12), to: repeatTask, snoozing: true)
        store.toggleCompletion(repeatTask, now: later(1, 12))
        check(repeatTask.deadline == later(2) && repeatTask.dueDate == later(2, 10),
              "A moved occurrence's deadline follows the original schedule")
        check(repeatTask.reminderAt == later(2, 9) && repeatTask.recurrence?.reminderBeforeSnooze == nil,
              "Two snoozes expire with the occurrence and restore the series' one-hour warning")
        store.setReminder(nil, for: repeatTask)
        store.applyReminder(later(2, 11), to: repeatTask, snoozing: true)
        store.toggleCompletion(repeatTask, now: later(2, 12))
        check(repeatTask.reminderAt == nil && repeatTask.dueDate == later(3, 10),
              "Snoozing an automatic alert doesn't give later repeats a separate reminder")
        store.setDueDate(nil, for: repeatTask)
        store.toggleCompletion(repeatTask, now: later(4, 12))
        check(repeatTask.deadline == later(5), "An undated repeat leaves its spent deadline behind")

        var zone = Calendar(identifier: .gregorian)
        zone.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let spring = zone.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 2, minute: 30))!
        let gap = zone.date(byAdding: .day, value: 1, to: spring)!
        repeatTask.when = TaskWhen(date: spring, includesTime: true)
        repeatTask.recurrence = .daily
        store.applyWhen(repeatTask.when.moved(to: gap, calendar: zone), to: repeatTask, now: spring, calendar: zone)
        check(repeatTask.recurrence?.scheduledDate?.date == spring, "A skipped hour only changes the moved occurrence")

        let pair = store.appendBlock(kind: .task, text: "Two visits", to: .init(listID: list.id))
        pair.dueDate = day
        pair.recurrence = Recurrence(frequency: .weekly, occurrenceLimit: 2)
        store.toggleCompletion(pair, now: completedAt)
        let firstVisit = store.completionUndo!
        store.setDueDate(later(1), for: pair)
        check(store.undoCompletion(firstVisit.id) && pair.dueDate == later(1) && pair.recurrence?.completedOccurrences == 0,
              "Undo keeps a later move and takes back the first of two ticks")
        store.toggleCompletion(pair, now: later(1, 12))
        check(!pair.isCompleted && pair.recurrence?.completedOccurrences == 1 && pair.dueDate == later(7),
              "The first tick still leaves exactly one visit on the original weekday")

        let secondVisit = store.completionUndo!
        store.setRecurrence(pair.recurrence?.replacingCadence(with: .daily), for: pair)
        check(store.undoCompletion(secondVisit.id) && pair.recurrence?.frequency == .daily
              && pair.recurrence?.completedOccurrences == 0, "Changing the interval keeps Undo from spending a visit")

        repeatTask.when = TaskWhen(date: later(6, 10), includesTime: true)
        store.setReminder(later(6, 9), for: repeatTask)
        store.applyReminder(later(6, 11), to: repeatTask, snoozing: true)
        store.toggleCompletion(repeatTask, now: later(6, 11))
        let snoozedTick = store.completionUndo!
        store.setReminder(nil, for: repeatTask)
        check(store.undoCompletion(snoozedTick.id) && repeatTask.reminderAt == nil,
              "Undo respects a reminder cleared after the tick")
        store.toggleCompletion(repeatTask, now: later(6, 11))
        check(repeatTask.reminderAt == nil, "The next visit does not resurrect the cleared reminder")

        let failureTask = store.appendBlock(kind: .task, text: "Undo save failure", to: .init(listID: list.id))
        store.setPlacement(for: failureTask, start: nine, end: completedAt, isPinned: true)
        store.toggleCompletion(failureTask, now: completedAt)
        let failureAction = store.completionUndo!
        do {
            let readonly = try ModelContainer(for: AppPersistence.schema, configurations: [ModelConfiguration(schema: AppPersistence.schema, url: storeURL, allowsSave: false, cloudKitDatabase: .none)])
            let failing = Store(context: readonly.mainContext)
            failing.completionUndoChanges[failureAction.id] = store.completionUndoChanges[failureAction.id]
            let task = failing.block(id: failureTask.id)!
            task.note = "Unrelated unsaved note"
            check(!failing.undoCompletion(failureAction.id) && failing.persistenceError != nil, "A real read-only save failure never acknowledges completion Undo")
            check(task.isCompleted && task.note == "Unrelated unsaved note" && failing.completionRecords(taskID: task.id).count == 1 && failing.placements(taskID: task.id).isEmpty, "Failed completion Undo restores only its own task, placement and history changes")
        } catch {
            check(false, "Read-only Undo failure fixture opens: \(error)")
        }
    }

    static func runCompletionReopenChecks(store: Store) {
        let untracked = store.completionRecords().first { $0.title == "Untracked calendar snapshot" }!
        let blocks = store.completedCalendarBlocks().filter { $0.completionID == untracked.id }
        check(untracked.plannedIntervals.count == 2 && blocks.map(\.durationMinutes) == [25, 15] && blocks.allSatisfy { !$0.isTimeTracked }, "Split untracked completion slots survive a separate-process disk reopening")
        let tracked = store.completionRecords().first { $0.title == "Tracked calendar snapshot" }!
        let actual = store.completedCalendarBlocks().filter { $0.completionID == tracked.id }
        check(actual.map(\.durationMinutes) == [12, 20] && actual.allSatisfy(\.isTimeTracked), "Deleted-task actual completion intervals and corrections survive disk reopening")
        check(tracked.plannedIntervals.first?.start == Calendar.current.startOfDay(for: tracked.completedAt).addingTimeInterval(12 * 3_600) && tracked.plannedIntervals.first?.end.timeIntervalSince(tracked.plannedIntervals.first!.start) == 45 * 60, "Original pre-start plan survives completion and separate-process reopening")
    }
}
