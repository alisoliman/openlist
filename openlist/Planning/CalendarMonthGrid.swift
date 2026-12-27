import Foundation

/// Calendar arithmetic shared by the full-width date grid and its checks.
/// Add calendar days, never fixed seconds, so DST cannot duplicate or skip cells.
nonisolated enum CalendarMonthGrid {
    static func days(in month: Date, calendar: Calendar) -> [Date] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start else { return [] }
        let offset = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        guard let first = calendar.date(byAdding: .day, value: -offset, to: start) else { return [] }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    /// Whether `day` comes before the day of `earliest`, so it can't be picked.
    static func isBefore(_ day: Date, earliest: Date?, calendar: Calendar) -> Bool {
        guard let earliest else { return false }
        return calendar.startOfDay(for: day) < calendar.startOfDay(for: earliest)
    }

    /// Where the arrow keys take focus from `day`, `amount` days on: never to
    /// a day before `earliest`, which can't be picked, but to the earliest's own.
    static func day(_ day: Date, movedBy amount: Int, earliest: Date?, calendar: Calendar) -> Date? {
        guard let moved = calendar.date(byAdding: .day, value: amount, to: day) else { return nil }
        guard let earliest, isBefore(moved, earliest: earliest, calendar: calendar) else { return moved }
        return calendar.startOfDay(for: earliest)
    }

    /// The wall-clock time of `date`, in minutes after midnight.
    static func minute(of date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// `day` at `minute` after midnight on the wall clock, and never before
    /// `earliest`. A time a clock change skips becomes the next one there is.
    static func date(_ day: Date, atMinute minute: Int, notBefore earliest: Date? = nil, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: day)
        let minute = min(max(minute, 0), 1439)
        let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start) ?? start
        return earliest.map { max($0, date) } ?? date
    }
}

extension CalendarMonthGrid {
    /// Navigate from the first of a month. Moving a selected day like
    /// January 31 directly would cause subsequent months to drift.
    static func start(of month: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
    }

    /// Browsing a year back can land in the earliest allowed year, but
    /// never on an unavailable month when the year chooser closes.
    static func browse(from month: Date, by step: Int, years: Bool, earliest: Date?, calendar: Calendar) -> Date? {
        let unit: Calendar.Component = years ? .year : .month
        guard let target = calendar.date(byAdding: unit, value: step, to: start(of: month, calendar: calendar)) else { return nil }
        guard let earliest else { return target }
        guard calendar.compare(target, to: earliest, toGranularity: unit) != .orderedAscending else { return nil }
        return max(target, start(of: earliest, calendar: calendar))
    }

    static func months(in year: Date, calendar: Calendar) -> [Date] {
        guard let interval = calendar.dateInterval(of: .year, for: year),
              let range = calendar.range(of: .month, in: .year, for: year) else { return [] }
        return (0..<range.count).compactMap { calendar.date(byAdding: .month, value: $0, to: interval.start) }
    }
}
