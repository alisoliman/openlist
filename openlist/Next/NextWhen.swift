//
//  NextWhen.swift
//  openlist
//
//  When a task is for, as the 2030 date panel and rows say and set it: a
//  day (and a time if typed), Tonight, or Someday, apart from a deadline.
//
//  The 2030 model (`Block.deadline`, `isSomeday`, `isEvening`, `isFlagged`,
//  busy counts and the natural-language parser) is being added on
//  2030/model-foundation. Until it lands, the adapters below read and write
//  what the model has (`dueDate`, `includesTime`, `isStarred`, `priority`),
//  so wiring the new fields means changing only this file.
//

import Foundation

// MARK: - Model adapters

@MainActor
extension Block {
    /// The deadline, the only red in a row. Not in the model yet.
    var nxDeadline: Date? { nil }

    /// Someday: no day, on purpose. Not in the model yet; a task with no day
    /// reads as no date.
    var nxIsSomeday: Bool { false }

    /// Tonight: the evening of its day, a time of 18:00 or later (`Tonight`).
    var nxIsEvening: Bool {
        guard let due = dueDate else { return false }
        return Tonight.contains(due, includesTime: includesTime)
    }

    /// The one flag: the star, or a priority, which the 2030 design reads as flagged.
    var nxIsFlagged: Bool { isStarred || priority != .none }
}

enum NXWhenModel {
    /// Whether the model stores a deadline yet; the date panel's Deadline row waits for it.
    static let hasDeadlines = false
}

// MARK: - When

/// Where a task is moved to.
enum NXWhen: Equatable {
    /// A day, and a time on it if one was typed. With no time, a timed task
    /// keeps its time of day, as moving it a day does elsewhere.
    case day(Date, time: Date?)
    /// The evening of a day, from 18:00 (`Tonight`).
    case tonight(Date)
    case someday
    /// No date at all.
    case none
}

enum NXWhenText {
    private static var calendar: Calendar { .current }

    /// A row's date chip and the toast's words: "Today", "Tomorrow",
    /// "Yesterday", "Fri 11" (or "3 Nov" further off), "Tonight", "Someday",
    /// "No date", with " · 15:00" for a time.
    static func chip(for task: Block, now: Date = .now) -> String {
        if task.nxIsSomeday { return "Someday" }
        guard let due = task.dueDate else { return "No date" }
        let offset = NXFormat.dayOffset(due, now: now)
        if offset == 0, task.nxIsEvening { return "Tonight" }
        let day = dayWord(due, now: now)
        return task.includesTime ? "\(day) · \(NXFormat.clock(due))" : day
    }

    /// The chip's words for where a move lands, for the toast.
    static func chip(for when: NXWhen, keepingTimeOf task: Block?, now: Date = .now) -> String {
        switch when {
        case .someday: return "Someday"
        case .none: return "No date"
        case let .tonight(day):
            return NXFormat.dayOffset(day, now: now) == 0 ? "Tonight" : "\(dayWord(day, now: now)) evening"
        case let .day(day, time):
            let word = dayWord(day, now: now)
            if let time { return "\(word) · \(NXFormat.clock(time))" }
            if let task, task.includesTime, let due = task.dueDate, !task.nxIsEvening { return "\(word) · \(NXFormat.clock(due))" }
            return word
        }
    }

    /// "Today", "Tomorrow", "Yesterday", "Fri 11" within two weeks either
    /// side, else "3 Nov".
    static func dayWord(_ day: Date, now: Date = .now) -> String {
        let offset = NXFormat.dayOffset(day, now: now)
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case -13...13: return day.formatted(.dateTime.weekday(.abbreviated).day())
        default: return day.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    /// What the type box understood, in full: "Friday 11 December, 15:00",
    /// "Tomorrow", "Tonight", "Someday".
    static func preview(_ when: NXWhen, now: Date = .now) -> String {
        switch when {
        case .someday: return "Someday"
        case .none: return "No date"
        case let .tonight(day):
            return NXFormat.dayOffset(day, now: now) == 0 ? "Tonight" : "\(long(day, now: now)), evening"
        case let .day(day, time):
            let words = long(day, now: now)
            return time.map { "\(words), \(NXFormat.clock($0))" } ?? words
        }
    }

    private static func long(_ day: Date, now: Date) -> String {
        switch NXFormat.dayOffset(day, now: now) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default:
            // "Friday 11 December", as the design writes it, with the year when it isn't this one.
            let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: now)
            let words = [day.formatted(.dateTime.weekday(.wide)), day.formatted(.dateTime.day().month(.wide))]
                .joined(separator: " ")
            return sameYear ? words : "\(words) \(calendar.component(.year, from: day))"
        }
    }
}

// MARK: - Typing a date

/// What the date panel's type box reads: "fri 3pm", "tomorrow", "next
/// week", "tonight", "someday", a weekday, a time alone ("3pm" is today),
/// and anything the capture parser reads ("23 oct", "in 3 days").
enum NXWhenParser {
    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> NXWhen? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        let today = calendar.startOfDay(for: now)
        // A time at the end: "3pm", "15:00", "9:30 am"; a bare number is a day.
        var time: (hour: Int, minute: Int)?
        if let match = s.range(of: #"(\d{1,2})(?::(\d{2}))?\s*(am|pm|a|p)?$"#, options: .regularExpression) {
            let piece = String(s[match])
            let digits = piece.split(whereSeparator: { !$0.isNumber })
            let suffix = piece.filter(\.isLetter)
            if !suffix.isEmpty || digits.count == 2, var hour = digits.first.flatMap({ Int($0) }) {
                let minute = digits.count > 1 ? Int(digits[1]) ?? 0 : 0
                if suffix.hasPrefix("p"), hour < 12 { hour += 12 }
                if suffix.hasPrefix("a"), hour == 12 { hour = 0 }
                if hour < 24, minute < 60 {
                    time = (hour, minute)
                    s = String(s[..<match.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if s.hasSuffix(" at") || s == "at" { s = String(s.dropLast(2)).trimmingCharacters(in: .whitespaces) }
                }
            }
        }
        func at(_ day: Date) -> NXWhen {
            guard let time, let moment = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day)
            else { return .day(day, time: nil) }
            return .day(day, time: moment)
        }
        func offset(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }

        if s.isEmpty { return time == nil ? nil : at(today) }
        if s.hasPrefix("tod") { return at(today) }
        if s.hasPrefix("tom") || s == "tmr" || s == "tmrw" { return at(offset(1)) }
        if s.hasPrefix("some") { return .someday }
        if s.hasPrefix("toni") || s.hasPrefix("eve") || s == "tn" {
            return time.map { _ in at(today) } ?? .tonight(today)
        }
        if s.hasPrefix("next w") { return at(Store.nextWeekDay(from: now, calendar: calendar)) }
        // A weekday, the coming one (a week on if it's today's), or the one
        // after with "next".
        let next = s.hasPrefix("next ")
        let name = next ? String(s.dropFirst(5)) : s
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        if name.count >= 3, let index = names.firstIndex(where: { name.hasPrefix($0) }) {
            let weekday = index + 1
            let todays = calendar.component(.weekday, from: today)
            var days = (weekday - todays + 7) % 7
            if days == 0 { days = 7 }
            if next { days += 7 }
            return at(offset(days))
        }
        // The capture parser's phrases: "23 oct", "in 3 days", "next month".
        let parsed = DateParser.parse(text, reference: now)
        guard let date = parsed.date else { return nil }
        if parsed.includesTime { return .day(calendar.startOfDay(for: date), time: date) }
        return at(calendar.startOfDay(for: date))
    }
}

// MARK: - Busy days

enum NXBusyDays {
    /// How busy each of `days` is, 0–3: its open tasks and its meetings, as
    /// the date panel's dots draw it.
    static func counts(for days: [Date], tasks: [Block], meetings: [FixedBusyTime],
                       calendar: Calendar = .current) -> [Int] {
        var byDay: [Date: Int] = [:]
        for task in tasks where !task.isCompleted && task.trashID == nil {
            guard let due = task.dueDate else { continue }
            byDay[calendar.startOfDay(for: due), default: 0] += 1
        }
        for meeting in meetings where !meeting.isAllDayHold {
            byDay[calendar.startOfDay(for: meeting.start), default: 0] += 1
        }
        return days.map { min(3, byDay[calendar.startOfDay(for: $0)] ?? 0) }
    }
}
