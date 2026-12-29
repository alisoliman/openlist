//
//  Store+Tasks.swift
//  openlist
//

import Foundation
import SwiftData

/// A deleted label as it was, and where it sat among the labels of each task
/// that had it, so Undo can put it back.
struct DeletedLabel: Equatable {
    var label: LabelMergePlan.LabelState
    var positions: [UUID: Int]
    var deletedAt: Date
}

extension Store {
    // MARK: - Completion

    /// Toggles a task, rolling repeating tasks forward to their next occurrence.
    func toggleCompletion(_ block: Block, now: Date = .now) {
        guard block.isTask else { return }

        if block.isCompleted {
            reopen(block, now: now)
        } else {
            let before = captureCompletionUndo(for: block)
            complete(block, now: now)
            stageCompletionUndo(for: block, before: before, now: now)
        }
        save()
    }

    func complete(_ block: Block, now: Date) {
        recordCalendarCompletion(for: block, now: now)

        let rule = block.recurrence
        if let rule, let next = RecurrenceEngine.nextOccurrence(rule: rule, dueDate: block.dueDate, completedAt: now) {
            let completedCycleID = recurringCompletionCycle(for: block) ?? block.occurrenceID
            let previousDue = block.dueDate
            if let saved = rule.reminderBeforeSnooze { block.reminderAt = saved.date }
            block.recurrence = next.rule
            block.dueDate = next.date
            block.occurrenceID = UUID()
            // A one-off move leaves the deadline on the original schedule.
            if let deadline = block.deadline {
                let calendar = Calendar.current
                if let scheduled = rule.scheduledDate?.date ?? previousDue {
                    let days = TaskWhen.dayOffset(from: scheduled, to: next.date, calendar: calendar)
                    if let moved = calendar.date(byAdding: .day, value: days, to: deadline) {
                        block.deadline = calendar.startOfDay(for: moved)
                    }
                } else if deadline <= now {
                    // No planned day to measure from. Carry a spent deadline
                    // to the next day, leaving a future deadline alone.
                    block.deadline = calendar.startOfDay(for: next.date)
                }
            }
            shiftReminder(on: block, fromDue: previousDue, timed: block.includesTime)
            resetSubtasks(of: block, now: now, completedCycleID: completedCycleID)

            block.touch()
            return
        }

        block.isCompleted = true
        block.completedAt = now
        block.touch()

        // Ticking a parent ticks everything under it.
        if let listID = block.listID {
            for descendant in BlockTree.descendants(of: block.id, in: blocks(inList: listID)) where descendant.isTask {
                if !descendant.isCompleted {
                    recordCalendarCompletion(for: descendant, now: now)
                    descendant.isCompleted = true
                    descendant.completedAt = now
                    descendant.touch()
                }
            }
        }

        // Keep the rule until every descendant has recorded its final cycle.
        if let rule, rule.isLastOccurrence, !rule.isPaused { block.recurrence = nil }
    }

    func reopen(_ block: Block, now: Date = .now) {
        // The cycle its completion counted in, its own rule's or the repeat's
        // above it, which Activity takes back. A repeat rolling on resets its
        // subtasks with none, so they keep their cycle's count.
        // A finished series no longer has a rule. The saved occurrence
        // still identifies the count to reverse, including inherited steps.
        let unadvancedCycle = recurringCompletionCycle(for: block) ?? completionRecords(taskID: block.id)
            .first { $0.occurrenceID == block.occurrenceID && $0.wasRecurring }?.occurrenceID
        discardTaskSchedule(for: block, reason: "Reopened")
        block.occurrenceID = UUID()
        pendingReopenedCycleIDs[block.occurrenceID] = unadvancedCycle
        block.isCompleted = false
        block.completedAt = nil
        // A repeat given while it was done, which had no date to take then
        // (`setRecurrence`): open again, it repeats from today, as one set on
        // an open task does, anchored to that day.
        if let rule = block.recurrence, block.dueDate == nil {
            block.dueDate = Calendar.current.startOfDay(for: now)
            block.somedayChosen = false
            block.recurrence = rule.anchored(to: block.dueDate)
        }
        block.touch()
    }

    private func resetSubtasks(of block: Block, now: Date, completedCycleID: UUID) {
        guard let listID = block.listID else { return }
        let descendants = BlockTree.descendants(of: block.id, in: blocks(inList: listID)).filter(\.isTask)
        // Capture the whole subtree before resetting any intermediate parent.
        let cycles = Dictionary(uniqueKeysWithValues: descendants.compactMap { descendant -> (UUID, UUID)? in
            recurringCompletionCycle(for: descendant, completingAncestor: (block.id, completedCycleID)).map { (descendant.id, $0) }
        })
        for descendant in descendants {
            if !descendant.isCompleted { recordCalendarCompletion(for: descendant, now: now, recurringCycleID: cycles[descendant.id]) }
            discardTaskSchedule(for: descendant, reason: "Next occurrence", now: now)
            descendant.occurrenceID = UUID()
            descendant.isCompleted = false
            descendant.completedAt = nil
            descendant.touch()
        }
    }

    // MARK: - Scheduling

    /// Gives the task a day (or a moment), or clears it. It is no longer
    /// Someday or an evening: `setWhen` sets those.
    func setDueDate(_ date: Date?, includesTime: Bool = false, for block: Block, calendar: Calendar = .current) {
        applyWhen(TaskWhen(date: date, includesTime: includesTime), to: block, calendar: calendar)
        save()
    }

    /// One task's `setWhen`, without its save or Undo. `calendar` says where
    /// today ends: the person's own, as the app's settings keep it.
    func applyWhen(_ when: TaskWhen, to task: Block, now: Date = .now, calendar: Calendar = .current,
                   fromNowOn: Bool = false) {
        let previousDue = task.dueDate, wasTimed = task.includesTime
        if let rule = task.recurrence, let previousDue {
            var updated = rule
            if let day = when.date, !calendar.isDate(previousDue, inSameDayAs: day) {
                let moved = fromNowOn ? rule.movingSchedule(from: previousDue, to: day, calendar: calendar) : nil
                updated = moved ?? rule.keepingSchedule(of: previousDue, calendar: calendar)
            }
            // An explicit clock edit still applies to the series. Remember
            // its day without bringing back a time the user cleared.
            if !when.hasDay {
                updated.scheduledDate = nil
                updated.reminderBeforeSnooze = nil
            } else if var scheduled = updated.scheduledDate, let day = when.date {
                // A day without this hour can move the clock automatically.
                let moved = task.when.moved(to: day, calendar: calendar)
                if wasTimed != when.includesTime || moved.date != when.date {
                    scheduled.date = when.moved(to: scheduled.date, calendar: calendar).date ?? scheduled.date
                    scheduled.intended = scheduled.intended.flatMap { when.moved(to: $0, calendar: calendar).date }
                    updated.scheduledDate = scheduled
                }
            }
            if updated != rule { task.recurrence = updated }
        }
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

    /// "Next week": the coming Monday, or the one after when that's tomorrow
    /// (`TaskWhen.nextWeekDay`, which the date panel shares).
    static func nextWeekDay(from now: Date = .now, calendar: Calendar = .current) -> Date {
        TaskWhen.nextWeekDay(from: now, calendar: calendar)
    }

    func setReminder(_ date: Date?, for block: Block) {
        applyReminder(date, to: block, snoozing: false)
        save()
    }

    /// Only the first snooze needs to remember the series' own reminder.
    /// An explicit reminder edit supersedes it.
    func applyReminder(_ date: Date?, to block: Block, snoozing: Bool) {
        if let rule = block.recurrence {
            let original = rule.reminderBeforeSnooze ?? .init(date: block.reminderAt)
            let saved = snoozing && original.date != date ? original : nil
            if saved != rule.reminderBeforeSnooze { block.recurrence?.reminderBeforeSnooze = saved }
        }
        block.reminderAt = date
        block.touch()
    }

    func setRecurrence(_ rule: Recurrence?, for block: Block) {
        // A repeating task needs a date to repeat from; a done task has no
        // date to change, so it takes the rule alone, and Someday stays.
        if rule != nil, block.dueDate == nil, !block.isCompleted {
            block.dueDate = Calendar.current.startOfDay(for: .now)
            // It has a day now, so it's no longer Someday.
            block.somedayChosen = false
        }
        block.recurrence = rule?.anchored(to: block.dueDate)
        block.touch()
        save()
    }

    /// Moves a reminder with the due date (`ReminderOffset.reminder`): as far
    /// from a due time, "1 day before" at the same clock time across a
    /// daylight-saving change, and at the same clock time the same calendar
    /// days away when either due is a day without a time.
    ///
    /// A reminder is meaningful relative to its occurrence ("15 minutes
    /// before"), so rescheduling the task has to carry it along.
    func shiftReminder(on block: Block, fromDue previousDue: Date?, timed wasTimed: Bool, calendar: Calendar = .current) {
        guard let previousDue, let newDue = block.dueDate else { return }
        func moved(_ reminder: Date) -> Date {
            ReminderOffset.reminder(reminder, movedFrom: previousDue, timed: wasTimed,
                                    to: newDue, timed: block.includesTime, calendar: calendar)
        }
        if let reminder = block.reminderAt { block.reminderAt = moved(reminder) }
        if let original = block.recurrence?.reminderBeforeSnooze?.date {
            block.recurrence?.reminderBeforeSnooze?.date = moved(original)
        }
    }

    /// A fresh reader avoids exposing retained unsaved live model values to the
    /// OS. This also covers direct title/list edits, Undo, copies, and imports.
    /// The deadlines' morning notices follow the same saved state.
    func refreshAllReminders() {
        do {
            let reader = ModelContext(context.container)
            reader.autosaveEnabled = false
            let lists = Dictionary(try reader.fetch(FetchDescriptor<TaskList>()).map { ($0.id, $0) }) { first, _ in first }
            /// The list a task is in, through any merges, or nil when there's none.
            func owningList(of task: Block) -> TaskList? {
                var id = task.listID
                var visited = Set<UUID>()
                while let next = id, visited.insert(next).inserted, let list = lists[next] {
                    if list.mergedIntoID == nil { return list }
                    id = list.mergedIntoID
                }
                return nil
            }
            // Only tasks that can carry a reminder: an explicit one, or a timed due date.
            let tasks = try reader.fetch(FetchDescriptor<Block>(predicate: #Predicate {
                $0.kindRaw == "task" && ($0.reminderAt != nil || $0.includesTime)
            }))
            let intents = tasks.compactMap { task -> ReminderIntent? in
                guard let date = task.reminderAt ?? (task.includesTime ? task.dueDate : nil) else { return nil }
                let owningList = owningList(of: task)
                let reason: String? = task.isTrashed || owningList?.isEffectivelyTrashed == true ? "in Trash"
                    : task.isCompleted ? "task completed"
                    : owningList == nil ? "list unavailable"
                    : owningList?.isEffectivelyArchived == true ? "list archived" : nil
                let listName = owningList?.displayTitle ?? ""
                return ReminderIntent(id: task.id, occurrenceID: task.occurrenceID,
                    title: task.displayTitle, listName: listName,
                    date: date, inactiveReason: reason,
                    detail: ReminderWording.detail(list: listName, due: task.dueDate, includesTime: task.includesTime,
                                                   isEvening: task.isEvening, remindsAt: date),
                    category: TaskNotificationCategory.reminder(at: date))
            }
            notifications.reconcileReminders(intents)
            let deadlines = try reader.fetch(FetchDescriptor<Block>(predicate: #Predicate {
                $0.kindRaw == "task" && $0.deadline != nil && !$0.isCompleted && $0.trashID == nil
            }))
            notifications.reconcileDeadlineNotices(DeadlineNotice.subjects(deadlines) { task in
                guard let list = owningList(of: task), !list.isEffectivelyTrashed, !list.isEffectivelyArchived else { return nil }
                return list.displayTitle
            })
        } catch {
            notifications.reminderReadFailed("Saved reminders could not be read. \(error.localizedDescription)")
        }
    }

    // MARK: - Flags

    func toggleStar(_ block: Block) {
        block.isStarred.toggle()
        block.touch()
        if block.isStarred {
            log(.starred, title: block.displayTitle, block: block)
        }
        save()
    }

    /// Kept for older callers; a priority now reads as the flag (`isFlagged`).
    func setPriority(_ priority: TaskPriority, for block: Block) {
        block.priority = priority
        block.touch()
        save()
    }

    // MARK: - Labels

    /// Finds an existing label by name or creates one with a derived colour.
    @discardableResult
    func findOrCreateLabel(named rawName: String) -> TaskLabel? {
        let name = TaskLabel.normalize(rawName)
        guard !name.isEmpty else { return nil }

        if let existing = matchingLabels(named: name).first {
            return existing
        }
        let label = TaskLabel(
            name: name,
            accent: TaskLabel.suggestedAccent(for: name),
            sortIndex: (allLabels().map(\.sortIndex).max() ?? 0) + BlockTree.indexStep
        )
        context.insert(label)
        return label
    }

    func addLabel(_ label: TaskLabel, to block: Block) {
        guard !block.labelIDs.contains(label.id) else { return }
        block.labelIDs.append(label.id)
        block.touch()
        log(.labeled, title: block.displayTitle, detail: label.name, block: block)
        save()
    }

    func removeLabel(_ label: TaskLabel, from block: Block) {
        block.labelIDs.removeAll { $0 == label.id }
        block.touch()
        save()
    }

    func toggleLabel(_ label: TaskLabel, on block: Block) {
        if block.labelIDs.contains(label.id) {
            removeLabel(label, from: block)
        } else {
            addLabel(label, to: block)
        }
    }

    func toggleLabel(id: UUID, on block: Block) {
        guard let label = label(id: id) else { return }
        toggleLabel(label, on: block)
    }

    func clearLabels(on block: Block) {
        guard !block.labelIDs.isEmpty else { return }
        block.labelIDs.removeAll()
        block.touch()
        save()
    }

    func renameLabel(_ label: TaskLabel, to newName: String) throws {
        try renameLabel(id: label.id, to: newName)
    }

    /// Deletes a label and takes it off every task outside Trash. Returns what
    /// ``restoreDeletedLabel(_:)`` needs to put it back, or nil if it failed.
    @discardableResult
    func deleteLabel(_ label: TaskLabel) -> DeletedLabel? {
        do {
            let labelID = label.id
            let state = LabelMergePlan.LabelState(label)
            let all = try context.fetch(FetchDescriptor<Block>())
            try preserveTrashLabel(label, referencedBy: all)
            var positions: [UUID: Int] = [:]
            for block in all where !block.isTrashed {
                guard let position = block.labelIDs.firstIndex(of: labelID) else { continue }
                positions[block.id] = position
                block.labelIDs.removeAll { $0 == labelID }
            }
            context.delete(label)
            try persistChanges()
            labelRevision += 1
            return DeletedLabel(label: state, positions: positions, deletedAt: .now)
        } catch {
            persistenceError = "The label could not be deleted. \(error.localizedDescription)"
            return nil
        }
    }

    /// Undo of ``deleteLabel(_:)``: the label comes back as it was, where it
    /// sat among the labels of each task that had it and is still outside
    /// Trash. A label of the same name made since the deletion stands in for
    /// it rather than a second one. Returns the id those tasks carry, or nil
    /// if it failed.
    @discardableResult
    func restoreDeletedLabel(_ deleted: DeletedLabel) -> UUID? {
        do {
            let labels = try context.fetch(FetchDescriptor<TaskLabel>()).filter { !$0.isDeleted }
            let labelID: UUID
            if labels.contains(where: { $0.id == deleted.label.id }) {
                labelID = deleted.label.id
            } else if let same = labels.first(where: {
                $0.createdAt >= deleted.deletedAt && TaskLabel.namesMatch($0.name, deleted.label.name)
            }) {
                labelID = same.id
            } else {
                context.insert(deleted.label.restore())
                labelID = deleted.label.id
            }
            let ids = Array(deleted.positions.keys)
            for block in try context.fetch(FetchDescriptor<Block>(predicate: #Predicate { ids.contains($0.id) }))
            where !block.isTrashed && !block.labelIDs.contains(labelID) {
                let position = min(deleted.positions[block.id] ?? block.labelIDs.count, block.labelIDs.count)
                block.labelIDs.insert(labelID, at: position)
            }
            try persistChanges()
            labelRevision += 1
            return labelID
        } catch {
            persistenceError = "The label could not be restored. \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Moving between lists

    /// Moves a task (and its subtree) to the root of another list.
    func moveToList(_ block: Block, list destination: TaskList) {
        let previousList = list(id: block.listID)
        guard previousList?.id != destination.id || block.parentID != nil else { return }

        _ = move(block, toParent: nil, above: nil, in: destination.id)
        log(
            .moved,
            title: block.displayTitle,
            detail: "to \(destination.displayTitle)",
            block: block,
            list: destination
        )
        save()
    }

    // MARK: - Text formatting

    /// "today", "Tue" or "12 Mar", for due chips, repeat summaries and history.
    static func relativeDateText(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: .now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        default: break
        }

        // Within a week either way, the weekday name is the clearest label.
        if abs(days) < 7 {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: .now) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Unambiguous "12 Mar 2026, 6:00 PM" form used by pickers and export.
    static func absoluteDateText(_ date: Date, includesTime: Bool) -> String {
        includesTime
            ? date.formatted(date: .abbreviated, time: .shortened)
            : date.formatted(date: .abbreviated, time: .omitted)
    }
}

extension String {
    var capitalizedFirstLetter: String {
        guard let first else { return self }
        return String(first).uppercased() + dropFirst()
    }
}
