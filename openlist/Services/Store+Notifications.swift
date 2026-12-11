//
//  Store+Notifications.swift
//  openlist
//
//  A reminder snoozed from its notification (MacNotify, PhoneNotify): the
//  reminder moves, and the plan with it when its day changes. Both apps'
//  notification handlers call this inside their own undoable edit.
//

import Foundation

extension Store {
    /// Moves `task`'s reminder to `remindAt`, as a notification's snooze
    /// does, without saving: the caller's edit saves it as one Undo step.
    /// When the reminder lands on a later day than the task is planned for,
    /// the plan moves to that day too, keeping its time and evening (a
    /// repeating task's just this time, as `moveOccurrence` keeps the
    /// series), so a task never reminds after its own day. A timed task's
    /// reminder that falls at its time stays its due time's.
    func applySnooze(_ task: Block, remindAt: Date, now: Date = .now, calendar: Calendar = .current) {
        guard task.isTask, !task.isCompleted else { return }
        let day = calendar.startOfDay(for: remindAt)
        if let due = task.dueDate, calendar.startOfDay(for: due) < day {
            if let rule = task.recurrence { task.recurrence = rule.keepingSchedule(of: due, calendar: calendar) }
            let moved = task.when.moved(to: day, calendar: calendar)
            applyWhen(TaskWhen(date: moved.date, includesTime: moved.includesTime, isEvening: task.isEvening),
                      to: task, now: now, calendar: calendar)
        }
        let atDueTime = task.includesTime ? task.dueDate : nil
        task.reminderAt = atDueTime.map { abs($0.timeIntervalSince(remindAt)) < 1 } == true ? nil : remindAt
        task.touch()
    }
}
