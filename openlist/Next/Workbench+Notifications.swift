//
//  Workbench+Notifications.swift
//  openlist
//
//  A task notification's buttons on the Mac (MacNotify): Done completes the
//  task as a widget's tick does, the Later menu's snoozes move its reminder,
//  and Pick a day… opens the date panel on it. Each lands as the window's
//  own actions do, with the toast and one Undo.
//

import Foundation

extension Workbench {
    /// Done or a snooze from a task's notification, on the task it was
    /// about: Done completes it at once, as a widget's tick does; a snooze
    /// moves its reminder. False when there's nothing to do here: a click,
    /// Pick a day…, or a task done, gone or moved on to its next occurrence
    /// since, which the window opens instead.
    @discardableResult
    func act(on response: TaskNotificationResponse, now: Date = .now) -> Bool {
        guard case let .action(action) = response.kind, action != .pickDay,
              let task = store.block(id: response.taskID), Self.isSchedulable(task), !task.isTrashed,
              response.occurrenceID.map({ $0 == task.occurrenceID }) ?? true else { return false }
        if let snooze = action.snooze {
            snoozeReminder(task.id, snooze, remindedAt: response.remindedAt ?? now, now: now)
        } else {
            complete([task.id], settleNow: true, at: now, clearsSelection: false)
        }
        return true
    }

    /// Moves `id`'s reminder by `snooze`, and its day when that changes
    /// (`Store.applySnooze`); the toast says when it reminds you, with Undo.
    func snoozeReminder(_ id: UUID, _ snooze: ReminderSnooze, remindedAt: Date, now: Date = .now) {
        guard let task = store.block(id: id), Self.isSchedulable(task) else { return }
        let calendar = Calendar.current
        let date = snooze.date(remindedAt: remindedAt, now: now, calendar: calendar)
        let words = NXFormat.reminds(at: date, atDueTime: false, now: now)
        edit([task], label: "\(describe([task])) → r" + words.dropFirst(), icon: "bell", tone: .accent, trayText: words,
             dwell: NXMotion.toastDwell) { task in
            store.applySnooze(task, remindAt: date, now: now, calendar: calendar)
        }
    }
}
