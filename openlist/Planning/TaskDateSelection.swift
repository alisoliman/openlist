import Foundation

/// What can honestly be shown as selected, even when the tasks have different
/// times on the same day. A mixed value is distinct from an empty one.
struct TaskDateSelection {
    let when: TaskWhen?
    let day: Date?
    let deadline: Date?
    let mixedDeadlines: Bool
    /// Two tasks can share Today but have different times. Only a mix of
    /// day and evening makes the two shortcuts ambiguous.
    private let evening: Bool?

    init(when: TaskWhen, deadline: Date?, calendar: Calendar) {
        self.when = when
        day = when.day(calendar: calendar)
        evening = when.isEvening
        self.deadline = deadline.map(calendar.startOfDay(for:))
        mixedDeadlines = false
    }

    init(tasks: [Block], calendar: Calendar) {
        let first = tasks.first?.when ?? .unscheduled
        let date = first.day(calendar: calendar)
        let due = tasks.first?.deadline.map(calendar.startOfDay(for:))
        when = tasks.allSatisfy { $0.when == first } ? first : nil
        day = tasks.allSatisfy { $0.when.day(calendar: calendar) == date } ? date : nil
        evening = tasks.allSatisfy { $0.when.isEvening == first.isEvening } ? first.isEvening : nil
        mixedDeadlines = tasks.contains { $0.deadline.map(calendar.startOfDay(for:)) != due }
        deadline = mixedDeadlines ? nil : due
    }

    func canClear(deadline pickingDeadline: Bool) -> Bool {
        pickingDeadline ? mixedDeadlines || deadline != nil : when != .unscheduled
    }

    /// Mark only the active field's shortcut. Its day can have a time,
    /// while Today and Tonight always stay distinct.
    func selects(_ shortcut: TaskWhen, deadline pickingDeadline: Bool, calendar: Calendar) -> Bool {
        if pickingDeadline {
            return shortcut.isDeadlineDay && deadline == shortcut.day(calendar: calendar)
        }
        if shortcut.isSomeday { return when == .someday }
        return shortcut.hasDay && day == shortcut.day(calendar: calendar) && evening == shortcut.isEvening
    }

    func label(now: Date, calendar: Calendar) -> String {
        if let when { return when.label(now: now, calendar: calendar) }
        return day == nil ? "Different days" : "Different times"
    }

    /// Browsing starts on the day being changed. For an empty value, use
    /// the task's other date for context without marking it as selected.
    func referenceDay(deadline pickingDeadline: Bool) -> Date? {
        pickingDeadline ? deadline ?? day : day ?? deadline
    }

    /// Existing minutes are kept. Otherwise suggest the next whole hour
    /// today, 9am on another day, or the start of an explicit evening.
    func initialTime(on highlighted: Date? = nil, now: Date, calendar: Calendar) -> Date {
        let target = highlighted ?? day ?? now
        if let when, when.includesTime, let value = when.moved(to: target, calendar: calendar).date { return value }
        let evening = when?.isEvening == true && day == calendar.startOfDay(for: target)
        let earliest = evening ? Tonight.hour : 9
        let hour = calendar.isDate(target, inSameDayAs: now) ? max(earliest, calendar.component(.hour, from: now) + 1) : earliest
        return TaskWhen.day(target, hour: min(hour, 23), minute: hour == 24 ? 59 : 0, calendar: calendar).date ?? target
    }

    /// Changing the time on a task marked Tonight keeps it in Tonight.
    /// A time on its own never moves a task into the evening group.
    func timed(_ date: Date, calendar: Calendar) -> TaskWhen {
        let evening = when?.isEvening == true && day == calendar.startOfDay(for: date)
            && calendar.component(.hour, from: date) >= Tonight.hour
        return TaskWhen(date: date, includesTime: true, isEvening: evening)
    }
}

extension TaskWhen {
    /// A time, an evening and Someday are never silently cast to a deadline.
    var isDeadlineDay: Bool { hasDay && !includesTime && !isEvening }
}
