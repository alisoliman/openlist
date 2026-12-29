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

    /// A day is selectable through either endpoint. A month or year is
    /// browsable if it contains at least one selectable day.
    static func allows(_ date: Date, unit: Calendar.Component = .day, earliest: Date?, latest: Date? = nil,
                       calendar: Calendar) -> Bool {
        if let earliest, calendar.compare(date, to: earliest, toGranularity: unit) == .orderedAscending { return false }
        if let latest, calendar.compare(date, to: latest, toGranularity: unit) == .orderedDescending { return false }
        return true
    }

    /// The initial selection and arrow keys stop at the same two day cells.
    static func clampedDay(_ day: Date, earliest: Date?, latest: Date?, calendar: Calendar) -> Date {
        var date = day
        if let earliest { date = max(date, earliest) }
        if let latest { date = min(date, latest) }
        return calendar.startOfDay(for: date)
    }

    static func day(_ day: Date, movedBy amount: Int, earliest: Date?, latest: Date? = nil, calendar: Calendar) -> Date? {
        guard let moved = calendar.date(byAdding: .day, value: amount, to: day) else { return nil }
        return clampedDay(moved, earliest: earliest, latest: latest, calendar: calendar)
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

    /// A jump into a partially available year must land on a month
    /// the user can open. Browsing never changes the actual selection.
    static func browse(from month: Date, by step: Int, years: Bool, earliest: Date?, latest: Date? = nil,
                       calendar: Calendar) -> Date? {
        let unit: Calendar.Component = years ? .year : .month
        guard let target = calendar.date(byAdding: unit, value: step, to: start(of: month, calendar: calendar)),
              allows(target, unit: unit, earliest: earliest, latest: latest, calendar: calendar) else { return nil }
        return start(of: clampedDay(target, earliest: earliest, latest: latest, calendar: calendar), calendar: calendar)
    }

    static func months(in year: Date, calendar: Calendar) -> [Date] {
        guard let interval = calendar.dateInterval(of: .year, for: year),
              let range = calendar.range(of: .month, in: .year, for: year) else { return [] }
        return (0..<range.count).compactMap { calendar.date(byAdding: .month, value: $0, to: interval.start) }
    }
}
