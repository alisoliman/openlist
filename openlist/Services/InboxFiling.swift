//
//  InboxFiling.swift
//  openlist
//
//  What the Inbox (MacInbox) suggests for each capture, and how it
//  names where a capture came from. UI-free, so the checks and the phone's
//  filing card read the same suggestion.
//

import Foundation

/// Where the Inbox suggests filing a capture: a list, and the day the
/// capture already has or says ("Home · Mon 7"), or the list alone.
struct InboxSuggestion: Equatable {
    var listID: UUID
    var listTitle: String
    /// The day it's filed for; nil files it into the list as it is.
    var when: TaskWhen?

    /// "Home · Mon 7", "Work · Tomorrow", or "Home" with no day.
    func label(now: Date = .now, calendar: Calendar = .current) -> String {
        guard let when, when.hasDay || when.isSomeday else { return listTitle }
        return "\(listTitle) · \(when.label(now: now, calendar: calendar))"
    }
}

extension NextLibrary {
    /// The capture's suggestion: the list its words point to
    /// (`suggestedDestination`), else the list captures are most often filed
    /// into; and the day it's planned for, else a date its title or note
    /// says. Nil only when there's no list to file into.
    func inboxSuggestion(for task: Block, now: Date = .now, calendar: Calendar = .current,
                         reading filing: FilingIndex = FilingIndex()) -> InboxSuggestion? {
        guard let list = suggestedDestination(for: task, reading: filing)
                ?? mostUsedInboxDestination(excluding: task.listID, reading: filing) else { return nil }
        return InboxSuggestion(listID: list.id, listTitle: list.displayTitle,
                               when: Self.saidWhen(for: task, now: now, calendar: calendar))
    }

    /// Every capture's suggestion, with each list read once for all of them.
    func inboxSuggestions(for captures: [Block], now: Date = .now, calendar: Calendar = .current,
                          reading filing: FilingIndex = FilingIndex()) -> [UUID: InboxSuggestion] {
        captures.reduce(into: [:]) { $0[$1.id] = inboxSuggestion(for: $1, now: now, calendar: calendar, reading: filing) }
    }

    /// The list the Inbox's captures end up in most: the one holding the
    /// most tasks that came from a capture (they keep their source), then
    /// the one with the most tasks, then the first in the sidebar.
    func mostUsedInboxDestination(excluding listID: UUID? = nil, reading filing: FilingIndex = FilingIndex()) -> TaskList? {
        let candidates = destinations.filter { $0.id != listID }
        guard !candidates.isEmpty else { return nil }
        let captured = filing.captures(in: self)
        // `max(by:)` keeps the first of equals, so ties go to the sidebar's order.
        return candidates.max { a, b in
            (captured[a.id] ?? 0, tasks(in: a.id).count) < (captured[b.id] ?? 0, tasks(in: b.id).count)
        }
    }

    /// The day a capture is for: its own, once it has one (or Someday), else
    /// a date said in its title, else one said in its note. Nil says none.
    static func saidWhen(for task: Block, now: Date = .now, calendar: Calendar = .current) -> TaskWhen? {
        let own = task.when
        if own.hasDay || own.isSomeday { return own }
        for text in [task.displayTitle, task.note] where !text.isEmpty {
            if let when = DateParser.parse(text, reference: now, calendar: calendar).when { return when }
        }
        return nil
    }
}

/// How the Inbox names where a capture came from and when.
enum InboxCaptureText {
    /// "Share sheet · 2 h ago", "Voice · Yesterday", "Quick capture · Mon",
    /// "Safari · Just now"; just the age for a capture with no source.
    static func sourceLine(for task: Block, now: Date = .now, calendar: Calendar = .current) -> String {
        let age = age(task.createdAt, now: now, calendar: calendar)
        guard let source = task.inlineSource else { return age }
        let name: String = switch source.kind {
        case .browser?, .agent?: source.appName ?? source.kind!.title
        case let kind?: kind.title
        case nil: source.kindRaw
        }
        return "\(name) · \(age)"
    }

    /// "Just now", "12 min ago", "2 h ago" today; "Yesterday"; the weekday
    /// within the week ("Mon"); else the day ("3 Dec", with the year when
    /// it isn't this one).
    static func age(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        let days = TaskWhen.dayOffset(from: date, to: now, calendar: calendar)
        if days <= 0 || seconds < 6 * 3600 {
            if seconds < 60 { return "Just now" }
            if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
            return "\(Int(seconds / 3600)) h ago"
        }
        if days == 1 { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        if days < 7 {
            formatter.dateFormat = "EEE"
        } else {
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            formatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        }
        return formatter.string(from: date)
    }
}
