//
//  Store+Notifications.swift
//  openlist
//
//  A reminder snoozed from its notification (MacNotify, PhoneNotify): the
//  reminder moves, and the plan with it when its day changes. Both apps'
//  notification handlers call this inside their own undoable edit.
//

import Foundation
import SwiftData
import UserNotifications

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

#if DEBUG
extension Store {
    /// Review sessions' `OpenlistReviewNotify`: the request the app would
    /// post for the task titled `spec`'s reminder, or with "deadline:"
    /// before the title its deadline's morning notice, set to go off a few
    /// seconds from now, so the system's own notification and its buttons
    /// can be seen and tried on a simulator.
    func reviewNotification(_ spec: String, now: Date = .now, calendar: Calendar = .current) -> UNNotificationRequest? {
        let isDeadline = spec.hasPrefix("deadline:")
        let title = isDeadline ? String(spec.dropFirst("deadline:".count)) : spec
        let kind = BlockKind.task.rawValue
        let tasks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.kindRaw == kind && $0.text == title }))) ?? []
        guard let task = tasks.first(where: { $0.trashID == nil && !$0.isCompleted }) else { return nil }
        let listName = list(id: task.listID)?.displayTitle ?? ""
        let soon = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        if isDeadline {
            guard let subject = DeadlineNotice.subjects([task], listName: { _ in listName }).first else { return nil }
            let notice = DeadlineNotice(id: task.id, occurrenceID: task.occurrenceID,
                                        title: DeadlineNotice.title(subject, on: now, calendar: calendar),
                                        detail: DeadlineNotice.detail(subject, on: now, calendar: calendar), date: now)
            return UNNotificationRequest(identifier: notice.identifier, content: NotificationService.request(for: notice).content,
                                         trigger: soon)
        }
        let date = task.reminderAt ?? (task.includesTime ? task.dueDate : nil) ?? now
        let intent = ReminderIntent(id: task.id, occurrenceID: task.occurrenceID, title: task.displayTitle, listName: listName,
                                    date: date, inactiveReason: nil,
                                    detail: ReminderWording.detail(list: listName, due: task.dueDate, includesTime: task.includesTime,
                                                                   isEvening: task.isEvening, remindsAt: date, calendar: calendar),
                                    category: TaskNotificationCategory.reminder(at: date, calendar: calendar))
        return UNNotificationRequest(identifier: intent.id.uuidString,
                                     content: SystemReminderNotificationClient.request(for: intent).content, trigger: soon)
    }
}
#endif
