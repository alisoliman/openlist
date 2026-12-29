//
//  RecurrenceEngine.swift
//  openlist
//

import Foundation

/// Computes when a repeating task is next due.
enum RecurrenceEngine {
    static func nextDate(
        rule: Recurrence,
        dueDate: Date?,
        completedAt: Date = .now,
        calendar: Calendar = .current
    ) -> Date? {
        nextOccurrence(rule: rule, dueDate: dueDate, completedAt: completedAt, calendar: calendar)?.date
    }

    /// Both the preview and the store advance the rule along with the date.
    static func nextOccurrence(
        rule: Recurrence,
        dueDate: Date?,
        completedAt: Date,
        calendar: Calendar = .current
    ) -> (date: Date, rule: Recurrence)? {
        guard !rule.isLastOccurrence, !rule.isPaused else { return nil }

        let scheduled = rule.scheduledDate?.date ?? dueDate ?? completedAt
        let intended = rule.scheduledDate?.intended ?? scheduled
        let next: Date
        switch rule.anchor {
        case .dueDate:
            let after = max(completedAt, scheduled, dueDate ?? scheduled)
            guard let date = advance(intended, past: after, by: rule, calendar: calendar) else { return nil }
            next = date
        case .completionDate:
            // Apply the clock on the next day. It may not exist on the
            // completion day itself, when the clocks go forward.
            let day = calendar.startOfDay(for: completedAt)
            guard let date = advance(day, past: completedAt, by: rule, calendar: calendar) else { return nil }
            next = transplantTime(of: intended, onto: date, calendar: calendar)
        }

        if let endDate = rule.endDate, next > endDate { return nil }

        var updated = rule
        updated.completedOccurrences += 1
        updated.reminderBeforeSnooze = nil
        // Keep the intended clock across a missing hour, and 29 February
        // across shorter years. An ordinary move is spent after one tick.
        var parts: Set<Calendar.Component> = [.hour, .minute]
        if rule.frequency == .yearly && rule.anchor == .dueDate { parts.formUnion([.month, .day]) }
        updated.scheduledDate = calendar.dateComponents(parts, from: intended) == calendar.dateComponents(parts, from: next)
            ? nil : .init(date: next, intended: intended)
        return (next, updated)
    }

    /// Jump to the last whole interval, then check the boundary. Measuring
    /// from the original date avoids both a catch-up limit and drift after a
    /// shorter month, a leap day or a daylight-saving change.
    private static func advance(_ date: Date, past cutoff: Date, by rule: Recurrence, calendar: Calendar) -> Date? {
        let interval = max(1, rule.interval)
        let unit: Calendar.Component
        switch rule.frequency {
        case .daily: unit = .day
        case .weekly:
            if !rule.weekdays.isEmpty {
                return nextWeekdayOccurrence(from: date, past: max(date, cutoff), rule: rule, interval: interval, calendar: calendar)
            }
            unit = .weekOfYear
        case .monthly: unit = .month
        case .yearly: unit = .year
        }

        let elapsed = calendar.dateComponents([unit], from: date, to: cutoff).value(for: unit) ?? 0
        var offset = max(1, elapsed / interval) * interval
        while var candidate = calendar.date(byAdding: unit, value: offset, to: date) {
            if rule.frequency == .monthly, let day = rule.dayOfMonth {
                candidate = clampDay(day, in: candidate, calendar: calendar) ?? candidate
            }
            if candidate > cutoff { return candidate }
            guard candidate > date, offset <= Int.max - interval else { return nil }
            offset += interval
        }
        return nil
    }

    private static func nextWeekdayOccurrence(
        from date: Date, past cutoff: Date, rule: Recurrence, interval: Int, calendar: Calendar
    ) -> Date? {
        let anchorWeek = startOfWeek(containing: date, calendar: calendar)
        let currentWeek = startOfWeek(containing: cutoff, calendar: calendar)
        let elapsed = calendar.dateComponents([.weekOfYear], from: anchorWeek, to: currentWeek).weekOfYear ?? 0
        let last = elapsed / interval * interval
        let days = rule.weekdays.filter { (1...7).contains($0) }.map { ($0 - calendar.firstWeekday + 7) % 7 }.sorted()
        // A remaining day in this cycle, or the first day in the next.
        for offset in [last, last + interval] {
            guard let week = calendar.date(byAdding: .weekOfYear, value: offset, to: anchorWeek) else { return nil }
            for day in days {
                guard let candidate = calendar.date(byAdding: .day, value: day, to: week) else { continue }
                let timed = transplantTime(of: date, onto: candidate, calendar: calendar)
                if timed > cutoff { return timed }
            }
        }
        return nil
    }

    private static func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    private static func clampDay(_ day: Int, in date: Date, calendar: Calendar) -> Date? {
        guard let range = calendar.range(of: .day, in: .month, for: date) else { return nil }
        var components = calendar.dateComponents([.year, .month, .hour, .minute, .second], from: date)
        components.day = min(day, range.upperBound - 1)
        return calendar.date(from: components)
    }

    private static func transplantTime(of source: Date, onto target: Date, calendar: Calendar) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: source)
        var components = calendar.dateComponents([.year, .month, .day], from: target)
        components.hour = time.hour
        components.minute = time.minute
        components.second = time.second
        return calendar.date(from: components) ?? target
    }

    /// Preview of the next few occurrences, shown in the repeat picker.
    static func upcoming(rule: Recurrence, from dueDate: Date?, count: Int = 3, now: Date = .now,
                         calendar: Calendar = .current) -> [Date] {
        var results: [Date] = []
        var workingRule = rule
        while results.count < count {
            let due = results.last ?? dueDate
            guard let next = nextOccurrence(rule: workingRule, dueDate: due, completedAt: max(due ?? now, now),
                                            calendar: calendar) else { break }
            results.append(next.date)
            workingRule = next.rule
        }
        return results
    }
}
