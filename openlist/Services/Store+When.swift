//
//  Store+When.swift
//  openlist
//

import Foundation
import SwiftData

/// Planning: when a task is planned (a day, a time, Tonight,
/// Someday or nothing), its deadline, its one flag and where it came from;
/// Today's sections, the morning's leftovers, Someday, and how busy the next
/// two weeks are. Each change is one save and, given an undo manager, one
/// Undo step that puts back exactly the fields it changed (`TaskFields`).
extension Store {
    // MARK: - When

    /// Plans `tasks` for `when`: a day (with a time, or keeping each timed
    /// task's time when `keepsTime`), Tonight, Someday, or no date. A reminder
    /// moves with the day and goes with it. Moving a task off today (to a
    /// later day, Someday or no date) also takes back its selection for
    /// today, so it leaves Today. Completed tasks and non-tasks are skipped.
    /// Returns the tasks it changed.
    @discardableResult
    func setWhen(_ when: TaskWhen, for tasks: [Block], keepsTime: Bool = false, now: Date = .now,
                 calendar: Calendar = .current, undoManager: UndoManager? = nil,
                 actionName: String = "Change Date") -> [Block] {
        let tasks = tasks.filter { $0.isTask && !$0.isCompleted }
        return changeFields(of: tasks, undoManager: undoManager, actionName: actionName) { task in
            let target = keepsTime && when.hasDay && !when.includesTime && !when.isEvening
                ? task.when.moved(to: when.date!, calendar: calendar) : when
            applyWhen(target, to: task, now: now, calendar: calendar)
        }
    }

    /// One task's `setWhen`, without its save or Undo. `calendar` says where
    /// today ends: the person's own, as the app's settings keep it.
    func applyWhen(_ when: TaskWhen, to task: Block, now: Date = .now, calendar: Calendar = .current) {
        let previousDue = task.dueDate, wasTimed = task.includesTime
        task.when = when
        if when.hasDay {
            shiftReminder(on: task, fromDue: previousDue, timed: wasTimed, calendar: calendar)
        } else {
            task.reminderAt = nil
        }
        let today = calendar.startOfDay(for: now)
        let staysToday = when.day(calendar: calendar).map { $0 <= today } ?? false
        if !when.hasDay {
            // No day at all (none, or Someday): no pick for a day either.
            task.selectedForDay = nil
        } else if !staysToday, let selected = task.selectedForDay, calendar.startOfDay(for: selected) <= today {
            task.selectedForDay = nil
        }
        task.touch()
    }

    // MARK: - Deadline

    /// Gives `tasks` a deadline on `day` (kept as the day's start), or clears it.
    @discardableResult
    func setDeadline(_ day: Date?, for tasks: [Block], calendar: Calendar = .current, undoManager: UndoManager? = nil,
                     actionName: String = "Change Deadline") -> [Block] {
        let deadline = day.map { calendar.startOfDay(for: $0) }
        // A done task's dates don't change, as `setWhen` keeps it.
        return changeFields(of: tasks.filter { $0.isTask && !$0.isCompleted }, undoManager: undoManager,
                            actionName: actionName) { task in
            guard task.deadline != deadline else { return }
            task.deadline = deadline
            task.touch()
        }
    }

    // MARK: - Flag

    /// Flags `tasks`, or clears the flag (and any old priority with it).
    @discardableResult
    func setFlagged(_ flagged: Bool, for tasks: [Block], undoManager: UndoManager? = nil,
                    actionName: String? = nil) -> [Block] {
        changeFields(of: tasks.filter(\.isTask), undoManager: undoManager,
                     actionName: actionName ?? (flagged ? "Flag" : "Unflag")) { task in
            guard task.isFlagged != flagged else { return }
            task.isFlagged = flagged
            task.touch()
        }
    }

    // MARK: - Source

    /// Records where a task came from. Provenance, not an edit: no Undo step,
    /// and the task's `updatedAt` stays as it was.
    func setSource(_ source: TaskSource?, for task: Block) {
        guard task.sourceData != source?.jsonData else { return }
        task.source = source
        save()
    }

    // MARK: - Repeats

    /// Pauses a repeating task, or resumes it. A paused repeat makes no next
    /// occurrence when the task is completed.
    @discardableResult
    func setRepeatPaused(_ paused: Bool, for task: Block, undoManager: UndoManager? = nil) -> Bool {
        guard var rule = task.recurrence, rule.isPaused != paused else { return false }
        rule.isPaused = paused
        return !changeFields(of: [task], undoManager: undoManager, actionName: paused ? "Pause Repeat" : "Resume Repeat") { task in
            task.recurrence = rule
            task.touch()
        }.isEmpty
    }

    /// Moves a repeating task's current occurrence to `day`, keeping its
    /// time, as PhoneRepeatMove asks: just this time (the series stays on its
    /// days, `Recurrence.keepingSchedule`), or from now on (the rule moves to
    /// the new day, `Recurrence.movingSchedule`). A task that doesn't repeat
    /// just moves.
    @discardableResult
    func moveOccurrence(_ task: Block, to day: Date, fromNowOn: Bool, now: Date = .now, calendar: Calendar = .current,
                        undoManager: UndoManager? = nil) -> Bool {
        moveOccurrence(task, to: task.when.moved(to: day, calendar: calendar), fromNowOn: fromNowOn, now: now,
                       calendar: calendar, undoManager: undoManager)
    }

    /// `moveOccurrence(_:to:fromNowOn:)` to `target` as it is: a time of its
    /// own, or the evening, rather than the task's clock on the new day.
    @discardableResult
    func moveOccurrence(_ task: Block, to target: TaskWhen, fromNowOn: Bool, now: Date = .now,
                        calendar: Calendar = .current, undoManager: UndoManager? = nil) -> Bool {
        guard task.isTask, !task.isCompleted, target.hasDay else { return false }
        let changed = changeFields(of: [task], undoManager: undoManager,
                                   actionName: fromNowOn ? "Change Repeat" : "Move Occurrence") { task in
            if let rule = task.recurrence, let original = task.dueDate, let targetDay = target.date {
                task.recurrence = fromNowOn
                    ? rule.movingSchedule(from: original, to: targetDay, calendar: calendar) ?? rule
                    : rule.keepingSchedule(of: original, calendar: calendar)
            }
            applyWhen(target, to: task, now: now, calendar: calendar)
        }
        return !changed.isEmpty
    }

    // MARK: - Queries

    /// Open and done tasks in active lists, in the lists' outline order, as
    /// Today and the lists show them.
    func tasksInOutlineOrder() -> [Block] {
        let blocks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))) ?? []
        let library = NextLibrary(lists: (try? context.fetch(FetchDescriptor<TaskList>())) ?? [],
                                  sections: allSections(), labels: [], tasks: blocks.filter(\.isTask))
        return library.tasksInOutlineOrder(blocks: blocks)
    }

    /// Today: the main section, Tonight, and what was done today (`TodayTasks`).
    func todayTasks(now: Date = .now, calendar: Calendar = .current) -> TodayTasks {
        TodayTasks(tasks: tasksInOutlineOrder(), now: now, calendar: calendar)
    }

    /// What's done today of everything Today holds, the same as counting
    /// `todayTasks`. The menu bar and Dock rings ask after every save, so it
    /// reads only the tasks whose dates can put them on Today, not every line
    /// of every list.
    func todayProgress(now: Date = .now, calendar: Calendar = .current) -> (done: Int, total: Int) {
        // Two days either way hold today in any calendar, even one the
        // clocks make longer. `TodayTasks` decides what's on it.
        let from = now.addingTimeInterval(-2 * 86_400), until = now.addingTimeInterval(2 * 86_400)
        let past = Date.distantPast, never = Date.distantFuture
        let tasks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate {
            $0.trashID == nil && $0.kindRaw == "task"
                && ($0.isCompleted ? ($0.completedAt ?? past) > from
                    : ($0.dueDate ?? never) < until || ($0.deadline ?? never) < until || ($0.selectedForDay ?? never) < until)
        }))) ?? []
        let active = listHierarchy().activeIDs
        let today = TodayTasks(tasks: tasks.filter { $0.listID.map(active.contains) == true }, now: now, calendar: calendar)
        return (today.doneToday.count, today.doneToday.count + today.openCount)
    }

    /// The morning prompt's tasks left from earlier days (`TodayTasks.leftovers`).
    func leftoverTasks(now: Date = .now, calendar: Calendar = .current) -> [Block] {
        TodayTasks.leftovers(in: tasksInOutlineOrder(), now: now, calendar: calendar)
    }

    /// "Move all to today": every leftover to today, each keeping its time,
    /// an evening one to tonight (with its time too), as one Undo step;
    /// none of `excluding` (ticked off, on their way out). Returns how many
    /// moved.
    @discardableResult
    func moveLeftoversToToday(now: Date = .now, calendar: Calendar = .current, excluding: Set<UUID> = [],
                              undoManager: UndoManager? = nil) -> Int {
        let today = calendar.startOfDay(for: now)
        let leftovers = leftoverTasks(now: now, calendar: calendar).filter { !excluding.contains($0.id) }
        return changeFields(of: leftovers, undoManager: undoManager, actionName: "Move to Today") { task in
            let moved = task.when.moved(to: today, calendar: calendar)
            applyWhen(TaskWhen(date: moved.date, includesTime: moved.includesTime, isEvening: task.isEvening), to: task,
                      now: now, calendar: calendar)
        }.count
    }

    /// Open Someday tasks in the lists' outline order.
    func somedayTasks() -> [Block] {
        let scheduled = Set(placements().lazy.filter { $0.end > $0.start }.map(\.occurrenceID))
        return TodayTasks.someday(in: tasksInOutlineOrder(), scheduled: scheduled)
    }

    /// How busy each of the next `days` days is, today first: open tasks
    /// planned for it plus `events` on it (`BusyDays`).
    func busyCounts(events: [DateInterval] = [], from now: Date = .now, days: Int = 14,
                    calendar: Calendar = .current) -> [Int] {
        let tasks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate {
            $0.trashID == nil && $0.kindRaw == "task" && !$0.isCompleted && $0.dueDate != nil
        }))) ?? []
        let active = listHierarchy().activeIDs
        return BusyDays.counts(tasks: tasks.filter { $0.listID.map(active.contains) == true },
                               events: events, from: now, days: days, calendar: calendar)
    }

    // MARK: - Undo

    /// Runs `change` on each task as one save, and registers one Undo step
    /// on `undoManager` that puts back only the fields it changed, with Redo.
    /// Returns the tasks whose fields changed.
    @discardableResult
    func changeFields(of tasks: [Block], undoManager: UndoManager?, actionName: String,
                      _ change: (Block) -> Void) -> [Block] {
        guard !tasks.isEmpty else { return [] }
        let before = tasks.map(TaskFields.init)
        batch { for task in tasks { change(task) } }
        let after = tasks.map(TaskFields.init)
        let changedIDs = Set(zip(before, after).filter { !$0.0.matches($0.1) }.map(\.0.id))
        guard !changedIDs.isEmpty else { return [] }
        if let undoManager {
            registerFieldsUndo(restoring: before.filter { changedIDs.contains($0.id) },
                               over: after.filter { changedIDs.contains($0.id) },
                               actionName: actionName, undoManager: undoManager)
        }
        return tasks.filter { changedIDs.contains($0.id) }
    }

    private func registerFieldsUndo(restoring fields: [TaskFields], over replaced: [TaskFields], actionName: String,
                                    undoManager: UndoManager) {
        undoManager.registerUndo(withTarget: self) { [weak undoManager] store in
            guard let undoManager else { return }
            store.batch {
                for field in fields {
                    guard let task = store.block(id: field.id) else { continue }
                    field.apply(to: task, replacing: replaced.first { $0.id == field.id })
                }
            }
            store.registerFieldsUndo(restoring: replaced, over: fields, actionName: actionName, undoManager: undoManager)
        }
        undoManager.setActionName(actionName)
    }
}

extension TaskFields {
    /// Whether every field a design action can change is the same.
    func matches(_ other: TaskFields) -> Bool {
        id == other.id && dueDate == other.dueDate && includesTime == other.includesTime
            && reminderAt == other.reminderAt && isStarred == other.isStarred && priorityRaw == other.priorityRaw
            && deadline == other.deadline && somedayChosen == other.somedayChosen && eveningChosen == other.eveningChosen
            && recurrenceData == other.recurrenceData && labelIDs == other.labelIDs
            && selectedForDay == other.selectedForDay && deferredUntil == other.deferredUntil && estimate == other.estimate
    }
}
