//
//  NextTaskHistory.swift
//  openlist
//
//  The details card's History (MacTask): a task's saved history and the
//  agent changes waiting for review, as short lines with a time beside
//  each, "Moved to tomorrow by Claude · 2 min", "Deadline set to Mon 7 ·
//  Tue", "Created from Linear · Tue". UI-free, so the checks read it.
//

import Foundation

/// One line of a task's History.
struct NXHistoryLine: Identifiable, Equatable {
    let id: String
    let text: String
    let at: Date
    /// More, shown under the pointer.
    var detail: String?
}

enum NXTaskHistory {
    /// How many lines the fold shows before "Show all".
    static let recent = 3

    /// A task's History, newest first: what an agent changed and hasn't
    /// been reviewed yet, by name ("Moved to tomorrow by Claude"), then
    /// its saved history, and last how it came to be ("Created from
    /// Linear"), from its creation's record or, for a task older than its
    /// history, its own creation date. A saved change the agent's line
    /// already says isn't said twice. `handoffs` are lines from outside the
    /// library, which say who the task was handed to.
    static func lines(source: TaskSource?, createdAt: Date, events: [ActivityEvent], agentChange: AgentChange?,
                      handoffs: [NXHistoryLine] = [],
                      listTitle: (UUID?) -> String? = { _ in nil }, now: Date = .now,
                      calendar: Calendar = .current) -> [NXHistoryLine] {
        var lines = handoffs
        if let change = agentChange, let text = text(for: change, listTitle: listTitle, now: now, calendar: calendar) {
            lines.append(NXHistoryLine(id: "agent-\(change.id)", text: text, at: change.at))
        }
        var created: NXHistoryLine?
        for event in events.sorted(by: { $0.timestamp > $1.timestamp }) {
            if let change = agentChange, covers(change, event) { continue }
            if event.kind == .created {
                // Added by an agent, its line says how it came.
                guard agentChange?.kind != .added else { continue }
                created = created ?? NXHistoryLine(id: "event-\(event.id)", text: creation(source, listTitle: event.listTitle),
                                                   at: event.timestamp)
                continue
            }
            guard let text = text(for: event, now: now, calendar: calendar) else { continue }
            lines.append(NXHistoryLine(id: "event-\(event.id)", text: text, at: event.timestamp))
        }
        if agentChange?.kind != .added {
            lines.append(created ?? NXHistoryLine(id: "created", text: creation(source, listTitle: ""), at: createdAt))
        }
        return lines.sorted { $0.at > $1.at }
    }

    /// Whether the agent's line says what `event` saved: a change it made
    /// moments before its latest, of a kind it names.
    private static func covers(_ change: AgentChange, _ event: ActivityEvent) -> Bool {
        guard abs(event.timestamp.timeIntervalSince(change.at)) < 3 else { return false }
        switch change.kind {
        case .added: return true
        case .moved: return [.scheduled, .unscheduled, .moved].contains(event.kind)
        case .edited: return [.renamed, .scheduled, .unscheduled, .labeled, .starred, .noteAdded].contains(event.kind)
        case .completed: return [.completed, .reopened].contains(event.kind)
        case .trashed: return [.deleted].contains(event.kind)
        }
    }

    /// How the task came to be: where it was captured from, or the list.
    static func creation(_ source: TaskSource?, listTitle: String) -> String {
        guard let source, let kind = source.kind else {
            return listTitle.isEmpty ? "Created" : "Created in \(listTitle)"
        }
        switch kind {
        case .agent: return "Added by \(source.appName ?? "an agent")"
        case .voice: return "Captured by voice"
        case .quickCapture: return "Captured with Quick capture"
        case .shareSheet: return "Captured from the share sheet"
        case .browser: return "Captured from \(source.appName ?? "the browser")"
        case .meeting: return "Created from a meeting"
        case .linear, .slack, .mail: return "Created from \(kind.title)"
        }
    }

    /// A saved change in a few words, or nil for one History doesn't show.
    static func text(for event: ActivityEvent, now: Date = .now, calendar: Calendar = .current) -> String? {
        let change = event.change
        switch event.kind {
        case .created: return creation(nil, listTitle: event.listTitle)
        case .renamed: return change?.after.map { "Renamed to \(NXFormat.quoted($0.title))" } ?? "Renamed"
        case .completed: return "Completed"
        case .reopened: return "Reopened"
        case .completionUndone: return "Completion undone"
        case .scheduled, .unscheduled:
            guard let before = change?.before, let after = change?.after else {
                return event.kind == .unscheduled ? "Date cleared" : "Date changed"
            }
            return dates(before: before, after: after, at: event.timestamp, now: now, calendar: calendar)
        case .moved:
            let title = change?.after?.listTitle ?? event.listTitle
            return title.isEmpty ? "Moved to another list" : "Moved to \(title)"
        case .deleted: return "Moved to Trash"
        case .restored: return "Restored"
        case .labeled: return "Labels changed"
        case .starred: return "Flagged"
        case .noteAdded: return "Note added"
        case .listCreated, .listDeleted: return nil
        }
    }

    /// What a change to when a task is planned, or its deadline, did:
    /// "Moved to tomorrow", "Scheduled for Fri 11", "Moved to Someday",
    /// "Date cleared", "Deadline set to Mon 7", "Deadline cleared".
    private static func dates(before: TaskActivityState, after: TaskActivityState, at: Date, now: Date,
                              calendar: Calendar) -> String {
        let beforeWhen = TaskWhen(date: before.dueDate, includesTime: before.includesTime,
                                  isEvening: before.isEvening ?? false, isSomeday: before.isSomeday ?? false)
        let afterWhen = TaskWhen(date: after.dueDate, includesTime: after.includesTime,
                                 isEvening: after.isEvening ?? false, isSomeday: after.isSomeday ?? false)
        var parts: [String] = []
        if beforeWhen != afterWhen {
            if let words = day(afterWhen, at: at, now: now, calendar: calendar) {
                parts.append((beforeWhen.hasDay || beforeWhen.isSomeday ? "Moved to " : "Scheduled for ") + words)
            } else {
                parts.append("Date cleared")
            }
        }
        if before.deadline != after.deadline {
            let words = after.deadline.map { "Deadline set to \(deadline($0, now: now, calendar: calendar))" } ?? "Deadline cleared"
            parts.append(parts.isEmpty ? words : words.prefix(1).lowercased() + words.dropFirst())
        }
        return parts.isEmpty ? "Date changed" : parts.joined(separator: ", ")
    }

    /// An agent's change in a few words, with its name: "Moved to tomorrow
    /// by Claude", "Deadline set to Mon 7 by Claude".
    static func text(for change: AgentChange, listTitle: (UUID?) -> String?, now: Date = .now,
                     calendar: Calendar = .current) -> String? {
        let by = " by \(change.agent)"
        switch change.kind {
        case .added: return "Added" + by
        case .completed: return "Completed" + by
        case .trashed: return "Moved to Trash" + by
        case .moved, .edited:
            guard let before = change.before, let after = change.after else { return "Changed" + by }
            if before.when != after.when {
                guard let words = day(after.when, at: change.at, now: now, calendar: calendar) else { return "Date cleared" + by }
                return (before.when.hasDay || before.when.isSomeday ? "Moved to " : "Scheduled for ") + words + by
            }
            if before.listID != after.listID {
                return (listTitle(after.listID).map { "Moved to \($0)" } ?? "Moved to another list") + by
            }
            if before.deadline != after.deadline {
                return (after.deadline.map { "Deadline set to \(deadline($0, now: now, calendar: calendar))" }
                    ?? "Deadline cleared") + by
            }
            if before.title != after.title { return "Renamed" + by }
            if before.isStarred != after.isStarred { return (after.isStarred ? "Flagged" : "Unflagged") + by }
            return "Edited" + by
        }
    }

    /// When a task is planned, in a sentence's words: "today", "tonight",
    /// "tomorrow" for a change made today, as it was meant; for an older
    /// one, the day itself, "Fri 11", which still reads right later on.
    /// "Someday"; nil for no day.
    static func day(_ when: TaskWhen, at: Date, now: Date, calendar: Calendar = .current) -> String? {
        if when.isSomeday { return "Someday" }
        guard let date = when.date else { return nil }
        guard calendar.isDate(at, inSameDayAs: now) else { return deadline(date, now: now, calendar: calendar) }
        switch TaskWhen.dayOffset(from: at, to: date, calendar: calendar) {
        case 0: return when.isEvening ? "tonight" : "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        default: return deadline(date, now: now, calendar: calendar)
        }
    }

    /// A day as the card's chips name it: "Mon 7" within a week back and
    /// two ahead, else "8 Jan", with the year when it isn't this one.
    static func deadline(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: date, calendar: calendar)
        return TaskWhen.shortDay(date, offset: (-1...1).contains(offset) ? 2 : offset, now: now, calendar: calendar)
    }

    /// When, beside a line: "now", "2 min", "10:40" earlier today,
    /// "Yesterday", "Tue" within the week, then "12 Sep".
    static func time(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        let offset = TaskWhen.dayOffset(from: now, to: date, calendar: calendar)
        switch offset {
        case 0: return TaskWhen.clock(date, calendar: calendar)
        case -1: return "Yesterday"
        case -6 ... -2:
            return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).locale(calendar.locale ?? .current))
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            let style = sameYear ? Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
                                 : Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated).year()
            return date.formatted(style.locale(calendar.locale ?? .current))
        }
    }
}

extension NXTaskHistory {
    /// The card's deadline chip: "Due today", "Due tomorrow", then the
    /// day as the card names it, "Due Mon 7" (MacTask).
    static func deadlineChip(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: date, calendar: calendar)
        if (-1...1).contains(offset) { return TaskDeadline.label(date, now: now, calendar: calendar) }
        return "Due " + deadline(date, now: now, calendar: calendar)
    }
}
