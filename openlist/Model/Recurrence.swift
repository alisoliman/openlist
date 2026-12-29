//
//  Recurrence.swift
//  openlist
//

import Foundation

/// A repeat rule for a task. Stored as JSON on the owning block.
///
/// Declared `nonisolated` so `Block`'s computed accessors — which SwiftData
/// generates outside the actor — can encode and decode it directly.
nonisolated struct Recurrence: Codable, Hashable, Sendable {
    enum Frequency: String, Codable, CaseIterable, Sendable {
        case daily, weekly, monthly, yearly

        var singular: String {
            switch self {
            case .daily: "day"
            case .weekly: "week"
            case .monthly: "month"
            case .yearly: "year"
            }
        }

        var plural: String { singular + "s" }
    }

    /// Whether the next occurrence is measured from the original due date or
    /// from the moment the task was actually ticked off.
    enum Anchor: String, Codable, CaseIterable, Sendable {
        case dueDate
        case completionDate

        var title: String {
            switch self {
            case .dueDate: "On schedule"
            case .completionDate: "After completion"
            }
        }
    }

    var frequency: Frequency = .daily
    /// Repeat every `interval` units of `frequency`.
    var interval: Int = 1
    /// For weekly rules: 1 = Sunday … 7 = Saturday, matching `Calendar` weekday.
    var weekdays: Set<Int> = []
    /// For monthly rules: day of month. `nil` keeps the day of the due date.
    var dayOfMonth: Int?
    var anchor: Anchor = .dueDate
    /// Stop repeating after this date.
    var endDate: Date?
    /// Stop repeating after this many occurrences.
    var occurrenceLimit: Int?
    /// How many times this rule has already fired.
    var completedOccurrences: Int = 0
    /// Present only when the day on the task cannot describe the whole
    /// schedule. A 29 February series may have its 28 February occurrence
    /// moved one day early. Both dates matter on completion.
    struct ScheduledDate: Codable, Hashable, Sendable {
        var date: Date
        var intended: Date?
    }
    var scheduledDate: ScheduledDate?
    /// A nil date means the task's automatic due-time alert. No snapshot
    /// means this occurrence hasn't been snoozed.
    struct Reminder: Codable, Hashable, Sendable {
        var date: Date?
    }
    var reminderBeforeSnooze: Reminder?
    /// Paused: completing the task makes no next occurrence, and the rule
    /// stays on it for when it resumes. Absent from rules saved before it.
    var isPaused: Bool = false

    static let daily = Recurrence(frequency: .daily, interval: 1)
    static let weekdaysOnly = Recurrence(frequency: .weekly, interval: 1, weekdays: [2, 3, 4, 5, 6])
    static let weekly = Recurrence(frequency: .weekly, interval: 1)
    static let monthly = Recurrence(frequency: .monthly, interval: 1)
    static let yearly = Recurrence(frequency: .yearly, interval: 1)

    /// Pins `dayOfMonth` for monthly rules so the series remembers that it
    /// started on, say, the 31st even after a February clamps it to the 28th.
    func anchored(to dueDate: Date?, calendar: Calendar = .current) -> Recurrence {
        guard frequency == .monthly, dayOfMonth == nil, let dueDate else { return self }
        var copy = self
        copy.dayOfMonth = calendar.component(.day, from: dueDate)
        return copy
    }

    /// The `endDate` that ends a series on `day`: its last second, so the
    /// series keeps that day's occurrences and none after, however many hours
    /// a daylight-saving change gives the day.
    static func endDate(onDay day: Date, calendar: Calendar = .current) -> Date {
        let end = calendar.dateInterval(of: .day, for: day)?.end
            ?? calendar.startOfDay(for: day).addingTimeInterval(86_400)
        return end.addingTimeInterval(-1)
    }

    /// Completing the current occurrence counts towards the limit too.
    var isLastOccurrence: Bool {
        guard let occurrenceLimit else { return false }
        return occurrenceLimit <= 1 || completedOccurrences >= occurrenceLimit - 1
    }

    func replacingCadence(with rule: Recurrence) -> Recurrence {
        var copy = self
        copy.frequency = rule.frequency
        copy.interval = rule.interval
        copy.weekdays = rule.weekdays
        copy.dayOfMonth = rule.dayOfMonth
        copy.scheduledDate = nil
        return copy
    }

    // MARK: - Moving one occurrence

    /// The rule that keeps the series on its own days when one occurrence,
    /// due `originalDue`, moves to another day ("Just this time"): a weekly
    /// rule with no days of its own learns the original weekday, and a
    /// monthly one its day of the month, so the next occurrence after the
    /// moved one lands back on the schedule.
    func keepingSchedule(of originalDue: Date, calendar: Calendar = .current) -> Recurrence {
        var copy = self
        if scheduledDate == nil { copy.scheduledDate = ScheduledDate(date: originalDue) }
        switch frequency {
        case .weekly where weekdays.isEmpty: copy.weekdays = [calendar.component(.weekday, from: originalDue)]
        case .monthly where dayOfMonth == nil: copy.dayOfMonth = calendar.component(.day, from: originalDue)
        default: break
        }
        return copy
    }

    /// The rule that moves the series to `newDay` from now on ("Repeat on
    /// Thursdays from now on"): a weekly rule on one day (or none) moves to
    /// that weekday, a monthly rule to that day of the month. Nil when the
    /// rule has no day to change: daily and yearly rules, and weekly rules
    /// on several days, just move the one occurrence.
    func movingSchedule(from originalDue: Date, to newDay: Date, calendar: Calendar = .current) -> Recurrence? {
        var copy = self
        copy.scheduledDate = nil
        switch frequency {
        case .weekly:
            // A rule with no days of its own repeats on the occurrence's weekday.
            let old = weekdays.isEmpty ? [calendar.component(.weekday, from: originalDue)] : weekdays
            let new = calendar.component(.weekday, from: newDay)
            guard old.count == 1, old != [new] else { return nil }
            copy.weekdays = [new]
        case .monthly:
            // A rule with no day of its own repeats on the occurrence's day.
            let new = calendar.component(.day, from: newDay)
            guard (dayOfMonth ?? calendar.component(.day, from: originalDue)) != new else { return nil }
            copy.dayOfMonth = new
        case .daily, .yearly:
            return nil
        }
        return copy
    }

    /// PhoneRepeatMove's second choice for moving an occurrence due
    /// `originalDue` to `newDay`: "Repeat on Thursdays from now on", "Repeat
    /// on the 12th from now on"; nil when only "Just this time" makes sense.
    func moveFromNowOnTitle(from originalDue: Date, to newDay: Date, calendar: Calendar = .current) -> String? {
        guard let moved = movingSchedule(from: originalDue, to: newDay, calendar: calendar) else { return nil }
        switch moved.frequency {
        case .weekly:
            let name = calendar.weekdaySymbols[calendar.component(.weekday, from: newDay) - 1]
            return "Repeat on \(name)s from now on"
        default:
            return "Repeat on the \(calendar.component(.day, from: newDay).ordinalString) from now on"
        }
    }

    // MARK: - Description

    var displayText: String {
        var base: String
        switch frequency {
        case .daily:
            base = interval == 1 ? "Every day" : "Every \(interval) days"
        case .weekly:
            if !weekdays.isEmpty {
                if weekdays == [2, 3, 4, 5, 6] {
                    base = "Every weekday"
                } else if weekdays == [1, 7] {
                    base = "Every weekend"
                } else if weekdays.count == 1, let weekday = weekdays.first {
                    // One day in full, as the design's "Every Wednesday".
                    base = "Every \(Recurrence.weekdayName(weekday))"
                } else {
                    let names = weekdays.sorted().map { Recurrence.shortWeekdayName($0) }
                    base = "Every \(names.formatted(.list(type: .and)))"
                }
                if interval > 1 { base += " every \(interval) weeks" }
            } else {
                base = interval == 1 ? "Every week" : "Every \(interval) weeks"
            }
        case .monthly:
            base = interval == 1 ? "Every month" : "Every \(interval) months"
            if let dayOfMonth { base += " on the \(dayOfMonth.ordinalString)" }
        case .yearly:
            base = interval == 1 ? "Every year" : "Every \(interval) years"
        }
        if anchor == .completionDate { base += ", after completion" }
        if isPaused { base += " (paused)" }
        return base
    }

    static func shortWeekdayName(_ weekday: Int) -> String {
        symbol(weekday, in: Calendar.current.shortWeekdaySymbols)
    }

    static func weekdayName(_ weekday: Int) -> String {
        symbol(weekday, in: Calendar.current.weekdaySymbols)
    }

    private static func symbol(_ weekday: Int, in symbols: [String]) -> String {
        symbols[max(0, min(symbols.count - 1, weekday - 1))]
    }

    // MARK: - Codable payload

    /// Fields added after the first release decode to their defaults when a
    /// rule saved before them lacks them.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        frequency = try container.decode(Frequency.self, forKey: .frequency)
        interval = try container.decode(Int.self, forKey: .interval)
        weekdays = try container.decode(Set<Int>.self, forKey: .weekdays)
        dayOfMonth = try container.decodeIfPresent(Int.self, forKey: .dayOfMonth)
        anchor = try container.decode(Anchor.self, forKey: .anchor)
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        occurrenceLimit = try container.decodeIfPresent(Int.self, forKey: .occurrenceLimit)
        completedOccurrences = try container.decode(Int.self, forKey: .completedOccurrences)
        scheduledDate = try container.decodeIfPresent(ScheduledDate.self, forKey: .scheduledDate)
        reminderBeforeSnooze = try container.decodeIfPresent(Reminder.self, forKey: .reminderBeforeSnooze)
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
    }

    init(frequency: Frequency = .daily, interval: Int = 1, weekdays: Set<Int> = [], dayOfMonth: Int? = nil,
         anchor: Anchor = .dueDate, endDate: Date? = nil, occurrenceLimit: Int? = nil,
         completedOccurrences: Int = 0, isPaused: Bool = false) {
        self.frequency = frequency
        self.interval = interval
        self.weekdays = weekdays
        self.dayOfMonth = dayOfMonth
        self.anchor = anchor
        self.endDate = endDate
        self.occurrenceLimit = occurrenceLimit
        self.completedOccurrences = completedOccurrences
        self.isPaused = isPaused
    }

    var jsonData: Data? { try? JSONEncoder().encode(self) }

    static func decode(_ data: Data?) -> Recurrence? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(Recurrence.self, from: data)
    }
}

nonisolated extension Int {
    /// "1st", "2nd", "3rd", …
    var ordinalString: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: self)) ?? "\(self)"
    }
}
