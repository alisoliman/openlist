//
//  TaskNotifications.swift
//  openlist
//
//  What a task's notifications say and offer (artboards MacNotify and
//  PhoneNotify): a reminder reads as its title over "Home · 10:00", with
//  Done and the snoozes In 1 hour, This evening and Tomorrow (and on the
//  Mac, Pick a day…); a deadline's morning notice reads "Due Sunday: Renew
//  passport" over "Travel · not planned yet". UI-free, so both apps and
//  their checks share the words and the day rules.
//

import Foundation

/// A task notification's buttons, by the identifiers the system hands back.
enum TaskNotificationAction: String, CaseIterable, Sendable {
    case done = "openlist.task.done"
    case inOneHour = "openlist.task.in-1-hour"
    case thisEvening = "openlist.task.this-evening"
    case tomorrow = "openlist.task.tomorrow"
    /// The Mac's last item: opens the app's date panel on the task.
    case pickDay = "openlist.task.pick-day"

    /// As the artboards word them.
    var title: String {
        switch self {
        case .done: "Done"
        case .inOneHour: "In 1 hour"
        case .thisEvening: "This evening"
        case .tomorrow: "Tomorrow"
        case .pickDay: "Pick a day…"
        }
    }
}

/// The categories a task's notifications are posted in, which say which
/// buttons the system shows.
enum TaskNotificationCategory {
    /// A reminder before the evening: Done, In 1 hour, This evening,
    /// Tomorrow (and Pick a day… on the Mac).
    static let reminder = "openlist.task.reminder"
    /// A reminder in the evening, when This evening has nothing to move to.
    static let eveningReminder = "openlist.task.reminder.evening"
    /// A deadline's morning notice, which a click opens.
    static let deadline = "openlist.task.deadline"

    /// The buttons each reminder category offers, in their order.
    static func actions(for category: String, picksDay: Bool) -> [TaskNotificationAction] {
        let snoozes: [TaskNotificationAction] = category == eveningReminder
            ? [.inOneHour, .tomorrow] : [.inOneHour, .thisEvening, .tomorrow]
        return [.done] + snoozes + (picksDay ? [.pickDay] : [])
    }

    static func isTaskReminder(_ category: String) -> Bool {
        category == reminder || category == eveningReminder
    }
}

/// The hour a day's own notices go off: a day without a time reminds at
/// it, and a deadline's morning notice comes at it.
enum MorningNotice {
    static let hour = 9
}

/// The line under a reminder's title: its list, and when the task is
/// planned as the day it goes off reads it ("Home · 10:00", "Home ·
/// Tomorrow · 10:00", "Home · Tonight").
enum ReminderWording {
    static func detail(list: String, due: Date?, includesTime: Bool, isEvening: Bool, remindsAt: Date,
                       calendar: Calendar = .current) -> String {
        var when: String?
        if let due {
            let sameDay = calendar.isDate(due, inSameDayAs: remindsAt)
            if sameDay {
                when = includesTime ? TaskWhen.clock(due, calendar: calendar) : isEvening ? "Tonight" : nil
            } else {
                when = TaskWhen(date: due, includesTime: includesTime, isEvening: isEvening).label(now: remindsAt, calendar: calendar)
            }
        }
        return [list, when ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A deadline's morning notice, on one task.
struct DeadlineNotice: Equatable, Sendable {
    /// The task's.
    let id: UUID
    let occurrenceID: UUID
    /// "Due Sunday: Renew passport".
    let title: String
    /// "Travel · not planned yet", or the day it's planned for.
    let detail: String
    let date: Date
    /// Its deadline's `key(for:)`, under which the moment it's set for is kept.
    var key = ""

    /// The system's identifier for it, apart from the task's reminder's.
    var identifier: String { Self.prefix + id.uuidString }
    static let prefix = "openlist.deadline."

    /// The most notices the OS keeps pending for the app at once, beside
    /// the reminders (`NotificationService.pendingReminderLimit`).
    #if os(iOS)
    static let pendingLimit: Int? = 8
    #else
    static let pendingLimit: Int? = nil
    #endif

    /// What a deadline notice needs from its task.
    struct Subject: Equatable, Sendable {
        var id: UUID
        var occurrenceID: UUID
        var title: String
        var list: String
        var deadline: Date
        var due: Date?
        var includesTime = false
        var isEvening = false
    }

    /// What a deadline's morning notice needs from each open task with a
    /// deadline in a list that's in use, the lists named as `lists` names them.
    static func subjects(_ tasks: [Block], listName: (Block) -> String?) -> [Subject] {
        tasks.compactMap { task in
            guard task.isTask, !task.isCompleted, !task.isTrashed, let deadline = task.deadline,
                  let list = listName(task) else { return nil }
            return Subject(id: task.id, occurrenceID: task.occurrenceID, title: task.displayTitle, list: list,
                                          deadline: deadline, due: task.dueDate, includesTime: task.includesTime,
                                          isEvening: task.isEvening)
        }
    }

    /// How many days before its deadline a notice comes, at the most.
    static let daysAhead = 2

    /// The notices due, and the moments to keep for them, keyed by
    /// `key(for:)`. Each deadline gets one, the morning `daysAhead` days
    /// before it (`MorningNotice.hour`), or the first morning after that
    /// still to come, the deadline's own at the latest; once its moment has
    /// gone by it isn't set again, so a deadline gets one notice, not one a
    /// day. `scheduled` is what earlier passes set and the OS took. Only the
    /// soonest `limit` notices are admitted, and only they and the moments
    /// already gone by are kept: a notice past the limit, or whose deadline
    /// has gone, isn't recorded, so it's planned afresh next time. The
    /// caller keeps a moment only once the OS has taken its notice.
    static func plan(_ subjects: [Subject], scheduled: [String: Date], now: Date, limit: Int? = pendingLimit,
                     calendar: Calendar = .current) -> (notices: [DeadlineNotice], scheduled: [String: Date]) {
        var kept: [String: Date] = [:]
        var notices: [DeadlineNotice] = []
        let today = calendar.startOfDay(for: now)
        for subject in subjects {
            let deadlineDay = calendar.startOfDay(for: subject.deadline)
            guard deadlineDay >= today else { continue }
            let key = key(for: subject, calendar: calendar)
            let moment: Date
            if let earlier = scheduled[key] {
                guard earlier > now else {
                    // Gone off already: noticed, and never again.
                    kept[key] = earlier
                    continue
                }
                moment = earlier
            } else {
                let mornings = (0...daysAhead).reversed().compactMap { back in
                    calendar.date(byAdding: .day, value: -back, to: deadlineDay)
                        .flatMap { calendar.date(bySettingHour: MorningNotice.hour, minute: 0, second: 0, of: $0) }
                }
                guard let first = mornings.first(where: { $0 > now }) else { continue }
                moment = first
            }
            notices.append(DeadlineNotice(id: subject.id, occurrenceID: subject.occurrenceID,
                                          title: title(subject, on: moment, calendar: calendar),
                                          detail: detail(subject, on: moment, calendar: calendar), date: moment, key: key))
        }
        notices.sort { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        if let limit { notices = Array(notices.prefix(max(0, limit))) }
        for notice in notices { kept[notice.key] = notice.date }
        return (notices, kept)
    }

    /// One deadline of one task: a new deadline is a new notice.
    static func key(for subject: Subject, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: subject.deadline)
        return "\(subject.id.uuidString).\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }

    /// "Due today: …", "Due tomorrow: …", "Due Sunday: …" for a day in the
    /// coming week, else "Due 14 Dec: …", as the morning it comes reads it.
    static func title(_ subject: Subject, on morning: Date, calendar: Calendar = .current) -> String {
        let offset = TaskWhen.dayOffset(from: morning, to: subject.deadline, calendar: calendar)
        let day: String
        switch offset {
        case ...0: day = "today"
        case 1: day = "tomorrow"
        case 2...6: day = format(subject.deadline, "EEEE", calendar: calendar)
        default: day = format(subject.deadline, "d MMM", calendar: calendar)
        }
        return "Due \(day): \(subject.title)"
    }

    /// "Travel · not planned yet", or "Travel · planned for Fri 11".
    static func detail(_ subject: Subject, on morning: Date, calendar: Calendar = .current) -> String {
        let plan: String
        if let due = subject.due {
            let label = TaskWhen(date: due, includesTime: subject.includesTime, isEvening: subject.isEvening)
                .label(now: morning, calendar: calendar)
            let offset = TaskWhen.dayOffset(from: morning, to: due, calendar: calendar)
            plan = "planned for " + ((-1...1).contains(offset) || label.hasPrefix("Tonight") ? label.lowercased() : label)
        } else {
            plan = "not planned yet"
        }
        return [subject.list, plan].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What to take back and what to add so the OS holds `desired`: pending
    /// notices that are no longer wanted or no longer read the same go, and
    /// the wanted ones it doesn't hold yet are added.
    static func changes(desired: [DeadlineNotice], pending: [DeadlineNotice]) -> (remove: [String], add: [DeadlineNotice]) {
        let wanted = Dictionary(desired.map { ($0.identifier, $0) }, uniquingKeysWith: { _, last in last })
        var held: [String: DeadlineNotice] = [:]
        var remove: [String] = []
        for notice in pending {
            if let want = wanted[notice.identifier], want.reads(as: notice) { held[notice.identifier] = notice }
            else { remove.append(notice.identifier) }
        }
        return (remove, desired.filter { held[$0.identifier] == nil })
    }

    /// The same notice, its moment to the second.
    func reads(as other: DeadlineNotice) -> Bool {
        id == other.id && occurrenceID == other.occurrenceID && title == other.title && detail == other.detail
            && abs(date.timeIntervalSince(other.date)) < 1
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

/// When a snoozed reminder comes back, by the app's own day rules.
enum ReminderSnooze: String, Sendable {
    case inOneHour, thisEvening, tomorrow

    /// The moment the reminder moves to. In 1 hour counts from now, to the
    /// minute; This evening is today at the evening's hour (`Tonight.hour`),
    /// or in an hour once that has gone by; Tomorrow is the day after today
    /// at the clock time the reminder went off at.
    func date(remindedAt: Date, now: Date, calendar: Calendar = .current) -> Date {
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let inAnHour = minute.addingTimeInterval(3_600)
        switch self {
        case .inOneHour:
            return inAnHour
        case .thisEvening:
            guard let evening = calendar.date(bySettingHour: Tonight.hour, minute: 0, second: 0, of: now),
                  evening > now else { return inAnHour }
            return evening
        case .tomorrow:
            let clock = calendar.dateComponents([.hour, .minute], from: remindedAt)
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
                  let date = calendar.date(bySettingHour: clock.hour ?? MorningNotice.hour, minute: clock.minute ?? 0,
                                           second: 0, of: tomorrow)
            else { return now.addingTimeInterval(86_400) }
            return date
        }
    }
}

extension TaskNotificationAction {
    /// The snooze it is, for the three that move the reminder.
    var snooze: ReminderSnooze? {
        switch self {
        case .inOneHour: .inOneHour
        case .thisEvening: .thisEvening
        case .tomorrow: .tomorrow
        case .done, .pickDay: nil
        }
    }
}

extension TaskNotificationCategory {
    /// A reminder's category for the moment it goes off: from the evening's
    /// hour on, there's no This evening to move to.
    static func reminder(at date: Date, calendar: Calendar = .current) -> String {
        calendar.component(.hour, from: date) >= Tonight.hour ? eveningReminder : reminder
    }
}
