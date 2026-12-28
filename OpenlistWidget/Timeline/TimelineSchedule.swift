//
//  TimelineSchedule.swift
//  OpenlistWidget
//

import Foundation

/// When each kind of widget needs a fresh entry.
///
/// Widgets cannot run code on their own, so anything that changes with the
/// clock (an Inbox capture's age, the Up Next countdown, the agenda's now
/// line) has to be an entry prepared in advance. Tasks turn late by day, at
/// the reload a minute past midnight. The app reloads the timelines a
/// change affects: every widget for tasks, counts and lists; only Up Next and
/// Agenda when just the plan moved, at most every quarter hour while the app
/// is in the background. These dates cover the time in between.
nonisolated enum TimelineSchedule {
    /// Entries far enough apart to stay inside WidgetKit's budget.
    static let maximumEntries = 120

    /// Now, each moment a pending tap stops being drawn, and each moment the
    /// age label of one of the Inbox's newest `captures` changes ("now",
    /// "15m", "2h"). The system prepares every entry's view in advance, so a
    /// widget asks only for the ages it draws: most draw none.
    static func snapshotDates(for snapshot: WidgetSnapshot, captures: Int = 0, pending: [WidgetCommand] = [], now: Date,
                              calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let ages = snapshot.inboxItems.prefix(captures).flatMap { ageChanges(of: $0.createdAt, after: now, until: midnight) }
        return tidy([now] + ages + expiries(of: pending, after: now, calendar: calendar), now: now)
    }

    /// Today, which draws what's next: Today's dates plus every start and end
    /// still ahead today and the due times Next names, so "next" moves on
    /// while the app, suspended, publishes nothing.
    static func todayPlanDates(for snapshot: WidgetSnapshot, pending: [WidgetCommand] = [], now: Date, calendar: Calendar = .current) -> [Date] {
        tidy(snapshotDates(for: snapshot, pending: pending, now: now, calendar: calendar)
            + boundaries(of: snapshot, after: now, calendar: calendar)
            + dueTimes(of: snapshot, pending: pending, after: now, calendar: calendar)
            + focusEnds(of: snapshot, after: now, calendar: calendar), now: now)
    }

    /// Up next: every start and end still ahead today, each of Focus's rounds
    /// ending while the work records (or its break ending), and each moment
    /// a pending tap stops being drawn. Its clocks are live
    /// (`Text(timerInterval:)`), so nothing needs a step a minute.
    static func upNextDates(for snapshot: WidgetSnapshot, pending: [WidgetCommand] = [], now: Date, calendar: Calendar = .current) -> [Date] {
        tidy([now] + boundaries(of: snapshot, after: now, calendar: calendar) + expiries(of: pending, after: now, calendar: calendar)
            + focusEnds(of: snapshot, after: now, calendar: calendar), now: now)
    }

    /// When Up Next's timeline runs out: its last entry, or tomorrow when the
    /// day's plan is over.
    static func upNextReload(after dates: [Date], now: Date, calendar: Calendar = .current) -> Date {
        let last = dates.last ?? now
        return last > now ? last : nextDay(after: now, calendar: calendar)
    }

    /// Agenda: every quarter hour until midnight, so the now line moves, plus
    /// every start and end today and each moment a pending tap stops being drawn.
    static func agendaDates(for snapshot: WidgetSnapshot, pending: [WidgetCommand] = [], now: Date, calendar: Calendar = .current) -> [Date] {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let quarters = steps(from: now, every: 15 * 60, until: midnight, calendar: calendar)
        return tidy([now] + quarters + boundaries(of: snapshot, after: now, calendar: calendar)
            + expiries(of: pending, after: now, calendar: calendar), now: now)
    }

    /// When a timeline that covers the rest of the day runs out: a minute
    /// past midnight, or its last entry when the entry cap cut the day short.
    static func reload(after dates: [Date], now: Date, calendar: Calendar = .current) -> Date {
        let tomorrow = nextDay(after: now, calendar: calendar)
        guard dates.count >= maximumEntries, let last = dates.last, last > now else { return tomorrow }
        return min(last, tomorrow)
    }

    /// A minute past the coming midnight, when "today" itself changes.
    static func nextDay(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(3600)
    }

    // MARK: - Building blocks

    /// Starts and ends of today's meetings and blocks still ahead.
    private static func boundaries(of snapshot: WidgetSnapshot, after now: Date, calendar: Calendar) -> [Date] {
        snapshot.agenda
            .filter { calendar.isDate($0.start, inSameDayAs: now) }
            .flatMap { [$0.start, $0.end] }
            .filter { $0 > now && calendar.isDate($0, inSameDayAs: now) }
    }

    /// The second after a time due today passes, if Next names it until then
    /// ("Next · 14:00"), as it does for a task with no block. A tap waiting
    /// for the app can change which task is next, so then every time counts.
    private static func dueTimes(of snapshot: WidgetSnapshot, pending: [WidgetCommand], after now: Date, calendar: Calendar) -> [Date] {
        let rows = WidgetState(snapshot: snapshot, now: now, calendar: calendar).dayRows(excluding: nil)
        return rows.filter(\.includesTime).compactMap(\.dueDate)
            .filter { due in
                guard due >= now, calendar.isDate(due, inSameDayAs: now) else { return false }
                if !pending.isEmpty { return true }
                let next = DayNext(state: WidgetState(snapshot: snapshot, now: due, calendar: calendar))
                return next.phase == .next && next.start == due
            }
            .map { $0.addingTimeInterval(1) }
    }

    /// When each of Focus's rounds still to come ends today while the work
    /// records, and a break when it's on one: the eyebrow's live countdown
    /// stops at 0:00 there, and the entry starts the next round's (or, after
    /// a break, shows it held).
    static func focusEnds(of snapshot: WidgetSnapshot, after now: Date, calendar: Calendar) -> [Date] {
        guard let work = snapshot.work else { return [] }
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let pomodoro = work.pomodoro(at: now)
        // Each entry lands a hair after its boundary, so the round it draws
        // is the next one however the recorded time rounds there.
        let settle = 0.01
        if pomodoro.phase == .rest {
            return pomodoro.end > now && pomodoro.end <= midnight ? [pomodoro.end.addingTimeInterval(settle)] : []
        }
        return pomodoro.roundEnds(after: now, until: midnight).map { $0.addingTimeInterval(settle) }
    }

    /// When each tap still waiting for the app expires today. The app drops
    /// it then, so the widget stops drawing it at that entry rather than
    /// showing it until the next reload.
    private static func expiries(of pending: [WidgetCommand], after now: Date, calendar: Calendar) -> [Date] {
        pending.map(\.expiry).filter { $0 > now && calendar.isDate($0, inSameDayAs: now) }
    }

    /// Each moment after `now`, up to `end`, when a capture's age label changes.
    private static func ageChanges(of created: Date, after now: Date, until end: Date) -> [Date] {
        var result: [Date] = []
        var next = WidgetFormat.ageChange(of: created, after: now)
        while next <= end, result.count < maximumEntries {
            result.append(next)
            next = WidgetFormat.ageChange(of: created, after: next)
        }
        return result
    }

    /// Clock-aligned steps after `now`: 10:41, 10:42… or 10:45, 11:00…
    private static func steps(from now: Date, every interval: TimeInterval, until end: Date, calendar: Calendar) -> [Date] {
        let dayStart = calendar.startOfDay(for: now)
        let elapsed = now.timeIntervalSince(dayStart)
        var next = dayStart.addingTimeInterval((elapsed / interval).rounded(.down) * interval + interval)
        var result: [Date] = []
        while next <= end, result.count < maximumEntries {
            result.append(next)
            next = next.addingTimeInterval(interval)
        }
        return result
    }

    /// Sorted, without duplicates or past dates, and capped.
    private static func tidy(_ dates: [Date], now: Date) -> [Date] {
        Array(Set(dates.filter { $0 >= now })).sorted().prefix(maximumEntries).map { $0 }
    }
}
