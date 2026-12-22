//
//  TaskWhen.swift
//  openlist
//

import Foundation

/// When a task is planned: a day (`Block.dueDate`), optionally at a time,
/// optionally that day's evening ("Tonight"), or Someday, or nothing yet.
/// The date panel, capture and the store's `setWhen` all speak it, and
/// `label`/`description` are the words the rows and the panel show.
///
/// The invariants are the model's: Someday has no day, and only a day can
/// have a time or an evening. The initialiser enforces them.
nonisolated struct TaskWhen: Hashable, Sendable {
    /// The day's start, or with `includesTime` the exact moment; nil for
    /// Someday or no date.
    private(set) var date: Date?
    private(set) var includesTime: Bool
    /// The evening of `date`: Today's quiet Tonight section.
    private(set) var isEvening: Bool
    private(set) var isSomeday: Bool

    init(date: Date?, includesTime: Bool = false, isEvening: Bool = false, isSomeday: Bool = false) {
        if isSomeday || date == nil {
            self.date = nil
            self.includesTime = false
            self.isEvening = false
            self.isSomeday = isSomeday
        } else {
            self.date = date
            self.includesTime = includesTime
            self.isEvening = isEvening
            self.isSomeday = false
        }
    }

    /// No day and not Someday: the date cleared.
    static let unscheduled = TaskWhen(date: nil)
    static let someday = TaskWhen(date: nil, isSomeday: true)

    /// `day` with no time.
    static func day(_ day: Date, calendar: Calendar = .current) -> TaskWhen {
        TaskWhen(date: calendar.startOfDay(for: day))
    }

    /// `day` at `hour`:`minute`.
    static func day(_ day: Date, hour: Int, minute: Int = 0, calendar: Calendar = .current) -> TaskWhen {
        guard let moment = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: day))
        else { return .day(day, calendar: calendar) }
        return TaskWhen(date: moment, includesTime: true)
    }

    static func today(now: Date = .now, calendar: Calendar = .current) -> TaskWhen { .day(now, calendar: calendar) }

    static func tomorrow(now: Date = .now, calendar: Calendar = .current) -> TaskWhen {
        .day(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now, calendar: calendar)
    }

    /// Tonight: this evening, no time of its own.
    static func tonight(now: Date = .now, calendar: Calendar = .current) -> TaskWhen {
        evening(of: now, calendar: calendar)
    }

    /// The evening of `day`.
    static func evening(of day: Date, calendar: Calendar = .current) -> TaskWhen {
        TaskWhen(date: calendar.startOfDay(for: day), isEvening: true)
    }

    /// "Next week" (`nextWeekDay`), as the panel's tile, Snooze and typed
    /// dates all read it.
    static func nextWeek(now: Date = .now, calendar: Calendar = .current) -> TaskWhen {
        .day(nextWeekDay(from: now, calendar: calendar), calendar: calendar)
    }

    /// "Next week": the coming Monday, whichever day the week starts on here.
    /// When that Monday is tomorrow it's the one after, so it never repeats
    /// Tomorrow.
    static func nextWeekDay(from now: Date = .now, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        guard let monday = calendar.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)
        else { return calendar.date(byAdding: .day, value: 7, to: today) ?? today }
        guard calendar.dateComponents([.day], from: today, to: monday).day == 1 else { return monday }
        return calendar.date(byAdding: .day, value: 7, to: monday) ?? monday
    }

    // MARK: Changing it, as the date panel does

    /// On `day`, keeping the time of day: a day tapped in the panel's grid
    /// moves the task and keeps its time, and is no longer an evening.
    func moved(to day: Date, calendar: Calendar = .current) -> TaskWhen {
        guard includesTime, let date else { return .day(day, calendar: calendar) }
        let clock = calendar.dateComponents([.hour, .minute], from: date)
        return .day(day, hour: clock.hour ?? 0, minute: clock.minute ?? 0, calendar: calendar)
    }

    /// At `hour`:`minute` on its own day, or today when it has none (or is
    /// Someday), as the panel's time buttons set it.
    func at(hour: Int, minute: Int = 0, now: Date = .now, calendar: Calendar = .current) -> TaskWhen {
        .day(date ?? now, hour: hour, minute: minute, calendar: calendar)
    }

    /// The same day with no time ("Any time").
    func withoutTime(calendar: Calendar = .current) -> TaskWhen {
        guard let date else { return self }
        return TaskWhen(date: calendar.startOfDay(for: date), isEvening: isEvening)
    }

    // MARK: Reading it

    /// Whether it has a day.
    var hasDay: Bool { date != nil }

    /// A plain planned day adds nothing beside the very same deadline.
    /// An evening or exact time still tells the reader when to work on it.
    func repeatsDeadline(_ deadline: Date?, calendar: Calendar = .current) -> Bool {
        guard let date, let deadline, !includesTime, !isEvening else { return false }
        return calendar.isDate(date, inSameDayAs: deadline)
    }

    /// The start of its day.
    func day(calendar: Calendar = .current) -> Date? { date.map(calendar.startOfDay(for:)) }

    /// Calendar days from `now`'s day to its day; negative for an earlier day.
    func dayOffset(now: Date = .now, calendar: Calendar = .current) -> Int? {
        date.map { Self.dayOffset(from: now, to: $0, calendar: calendar) }
    }

    /// The short words a row's date chip shows, as the design's `label()`:
    /// "Today", "Tomorrow", "Yesterday", "Fri 11 · 15:00", "Tonight",
    /// "Tonight · 20:00", "Someday", "No date"; a day past the next two
    /// weeks is "8 Jan".
    func label(now: Date = .now, calendar: Calendar = .current) -> String {
        if isSomeday { return "Someday" }
        guard let date else { return "No date" }
        let offset = Self.dayOffset(from: now, to: date, calendar: calendar)
        let time = includesTime ? " · \(Self.clock(date, calendar: calendar))" : ""
        if isEvening {
            return (offset == 0 ? "Tonight" : "\(Self.shortDay(date, offset: offset, now: now, calendar: calendar)) · Evening") + time
        }
        return Self.shortDay(date, offset: offset, now: now, calendar: calendar) + time
    }

    /// The full words the date panel's preview line and capture's understood
    /// line show: "Friday 11 December, 15:00", "Today", "Tomorrow",
    /// "Tonight", "Someday", "No date".
    func description(now: Date = .now, calendar: Calendar = .current) -> String {
        if isSomeday { return "Someday" }
        guard let date else { return "No date" }
        let offset = Self.dayOffset(from: now, to: date, calendar: calendar)
        let time = includesTime ? ", \(Self.clock(date, calendar: calendar))" : ""
        if isEvening {
            switch offset {
            case 0: return "Tonight" + time
            case 1: return "Tomorrow evening" + time
            default: return Self.longDay(date, offset: offset, now: now, calendar: calendar) + " evening" + time
            }
        }
        return Self.longDay(date, offset: offset, now: now, calendar: calendar) + time
    }

    // MARK: Formatting

    static func dayOffset(from now: Date, to date: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "09:05": 24-hour, as everywhere in the app.
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "Today", "Tomorrow", "Yesterday", "Fri 11" within a week back and two
    /// weeks ahead, else "8 Jan", with the year when it isn't this one.
    static func shortDay(_ date: Date, offset: Int, now: Date, calendar: Calendar) -> String {
        switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case -6...13: format(date, "EEE d", calendar: calendar)
        default: format(date, sameYear(date, now, calendar) ? "d MMM" : "d MMM yyyy", calendar: calendar)
        }
    }

    /// "Today", "Tomorrow", "Yesterday", else "Friday 11 December", with
    /// the year when it isn't this one.
    static func longDay(_ date: Date, offset: Int, now: Date, calendar: Calendar) -> String {
        switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: format(date, sameYear(date, now, calendar) ? "EEEE d MMMM" : "EEEE d MMMM yyyy", calendar: calendar)
        }
    }

    private static func sameYear(_ date: Date, _ now: Date, _ calendar: Calendar) -> Bool {
        calendar.component(.year, from: date) == calendar.component(.year, from: now)
    }

    private static func format(_ date: Date, _ pattern: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// A task's deadline (`Block.deadline`): a day, apart from the day a task
/// is planned for, always drawn in red, the one red a row has, however far
/// off it is (MacList's "Due Mon").
nonisolated enum TaskDeadline {
    /// "Due today", "Due tomorrow", "Due yesterday", "Due Mon" for a day in
    /// the coming week, else "Due 14 Dec" (with the year when it isn't this one).
    static func label(_ deadline: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: deadline, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        switch offset {
        case 0: return "Due today"
        case 1: return "Due tomorrow"
        case -1: return "Due yesterday"
        case 2...6: formatter.dateFormat = "EEE"
        default:
            let sameYear = calendar.component(.year, from: deadline) == calendar.component(.year, from: now)
            formatter.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
        }
        return "Due " + formatter.string(from: deadline)
    }
}

/// Tonight: the evening of a day, from 18:00, the hour capture reads
/// "evening" as. Choosing Tonight makes a task this evening's
/// (`Block.isEvening`), which Today keeps apart from the day's own; a task
/// merely timed at 18:00 or later stays the day's, at its time. A
/// reminder snoozed to This evening comes at this hour too.
enum Tonight {
    static let hour = 18
}
