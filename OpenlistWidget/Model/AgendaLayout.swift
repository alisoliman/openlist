//
//  AgendaLayout.swift
//  OpenlistWidget
//

import CoreGraphics
import Foundation

/// One day column of the agenda.
nonisolated struct AgendaDay: Equatable, Identifiable, Sendable {
    /// Start of the day.
    var date: Date
    var isToday: Bool
    /// "Wed 23"; uppercase it in the view.
    var label: String
    /// In time order, meetings first when two events start together.
    var events: [WidgetSnapshot.AgendaEvent]

    var id: Date { date }
    var meetingCount: Int { events.count { $0.kind == .meeting } }
    var plannedCount: Int { events.count { $0.kind == .task } }
}

/// Pure helpers behind the Agenda widget.
nonisolated enum AgendaLayout {
    /// One column of the week.
    static func day(_ date: Date, snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> AgendaDay {
        let start = calendar.startOfDay(for: date)
        let events = snapshot.agenda.filter { calendar.isDate($0.start, inSameDayAs: start) }
        return AgendaDay(
            date: start,
            isToday: calendar.isDate(start, inSameDayAs: now),
            label: WidgetFormat.dayLabel(start, calendar: calendar),
            events: events.sorted { ($0.start, $0.kind == .meeting ? 0 : 1) < ($1.start, $1.kind == .meeting ? 0 : 1) }
        )
    }

    /// The seven days of the week containing `now`, starting on the app's
    /// first weekday (or the published `weekStart` when it covers today).
    static func week(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> [AgendaDay] {
        let first = weekStart(snapshot: snapshot, now: now, calendar: calendar)
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: first).map { day($0, snapshot: snapshot, now: now, calendar: calendar) }
        }
    }

    /// The first day of the week the agenda shows.
    static func weekStart(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> Date {
        if let published = snapshot.weekStart,
           let end = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: published)),
           published <= now, now < end {
            return calendar.startOfDay(for: published)
        }
        // A snapshot from last week (the app has not run since): fall back to
        // this week's own start so the columns still line up with today.
        return calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
    }

    /// "Wed 23 · 4 meetings · 5 planned", leaving out whichever count is
    /// zero, or "Wed 23 · No calendar events" when both are.
    static func summary(for day: AgendaDay) -> String {
        var parts = [day.label]
        if day.meetingCount > 0 { parts.append(WidgetFormat.count(day.meetingCount, "meeting")) }
        if day.plannedCount > 0 { parts.append("\(day.plannedCount) planned") }
        if parts.count == 1 { parts.append("No calendar events") }
        return parts.joined(separator: " · ")
    }
}

/// The large Agenda's day as the artboard lists it: today's meetings and
/// planned tasks as blocks in time order, each as tall as its length (a
/// half-hour 44, an hour and a half 70, never under 40), the red now line
/// between the last begun and the next, and "No time yet" under them with
/// today's open tasks that have no time.
nonisolated struct AgendaDayPlan: Equatable, Sendable {
    struct Block: Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        /// "10:30" for a meeting or a task due at a time, "14:00–15:30" for a
        /// planned block.
        var time: String
        var height: CGFloat
        /// The meeting's calendar colour; `nil` for tasks, which take the ink.
        var calendarHex: UInt32?
        var start: Date
        var end: Date
        var taskID: UUID?
        var isDone: Bool
        /// Being recorded right now.
        var isActive: Bool
    }

    var blocks: [Block]
    /// Where the now line goes: before `blocks[nowIndex]`, after them all at
    /// `blocks.count`. `nil` without blocks.
    var nowIndex: Int?
    /// Today's open daytime tasks with no time and no block, in Today's order.
    var untimed: [WidgetSnapshot.Item]
    /// Tonight stays out of "No time yet" but still counts toward the day.
    let emptyScheduleText: String?

    static let minimumHeight: CGFloat = 40

    /// 31 points and 0.43 a minute: the artboard's 44 for half an hour and
    /// 70 for ninety minutes, between 40 and 96.
    static func height(minutes: Double) -> CGFloat {
        min(96, max(minimumHeight, (31 + 0.433 * minutes).rounded()))
    }

    init(state: WidgetState) {
        let calendar = state.calendar, now = state.now
        let events = state.snapshot.agenda.filter { calendar.isDate($0.start, inSameDayAs: now) }
        let planned = Set(events.compactMap(\.taskID))
        let rows = state.dayRows(excluding: nil)
        // A task due at a time today, with no block of its own, sits at its time.
        let timed = rows.filter { item in
            item.includesTime && !planned.contains(item.id) && item.dueDate.map { calendar.isDate($0, inSameDayAs: now) } == true
        }
        var blocks = events.map { event in
            let minutes = event.end.timeIntervalSince(event.start) / 60
            let isTask = event.kind == .task
            return Block(id: event.id, title: event.title,
                         time: isTask ? WidgetFormat.range(event.start, event.end, calendar: calendar)
                                      : WidgetFormat.clock(event.start, calendar: calendar),
                         height: Self.height(minutes: minutes), calendarHex: isTask ? nil : event.accentHex,
                         start: event.start, end: event.end, taskID: event.taskID,
                         isDone: event.isCompleted || (event.taskID.map { id in rows.contains { $0.id == id && state.isClosing($0) } } ?? false),
                         isActive: event.isActive)
        }
        blocks += timed.compactMap { item in
            item.dueDate.map {
                Block(id: "due-\(item.occurrenceID)", title: item.title, time: WidgetFormat.clock($0, calendar: calendar),
                      height: Self.minimumHeight, calendarHex: nil, start: $0, end: $0, taskID: item.id,
                      isDone: state.isClosing(item), isActive: false)
            }
        }
        blocks.sort { ($0.start, $0.title) < ($1.start, $1.title) }
        self.blocks = blocks
        nowIndex = blocks.isEmpty ? nil : (blocks.firstIndex { $0.start > now } ?? blocks.count)
        if blocks.isEmpty {
            emptyScheduleText = rows.isEmpty ? "Nothing planned today" : "No meetings today"
        } else {
            emptyScheduleText = nil
        }
        untimed = rows.filter { item in
            !item.isEvening && !planned.contains(item.id) && !timed.contains { $0.id == item.id }
        }
    }

    /// The blocks that fit in `height` points, `spacing` apart, with the now
    /// line's `lineHeight`: the next ones first, then the latest begun, so
    /// what's ahead is never what's left out. Heights shrink toward the
    /// minimum before a block is dropped.
    func fitting(height: CGFloat, spacing: CGFloat, lineHeight: CGFloat) -> (blocks: [Block], nowIndex: Int?) {
        guard !blocks.isEmpty, let nowIndex else { return ([], nil) }
        func total(_ shown: [Block]) -> CGFloat {
            shown.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, shown.count - 1)) + lineHeight
        }
        // Ahead first, then begun from the latest back.
        let order = Array(blocks[nowIndex...].indices) + Array(blocks[..<nowIndex].indices.reversed())
        var chosen: [Int] = []
        for index in order {
            let trial = (chosen + [index]).sorted().map { blocks[$0] }
            let squeezed = trial.map { block -> Block in
                var block = block
                block.height = Self.minimumHeight
                return block
            }
            if total(squeezed) <= height { chosen.append(index) } else if index >= nowIndex { break }
        }
        chosen.sort()
        var shown = chosen.map { blocks[$0] }
        // Give the room back, longest first, up to each block's own height.
        var spare = height - total(shown.map { block -> Block in
            var block = block
            block.height = Self.minimumHeight
            return block
        })
        for index in shown.indices { shown[index].height = Self.minimumHeight }
        for index in chosen.indices.sorted(by: { blocks[chosen[$0]].height > blocks[chosen[$1]].height }) {
            let want = blocks[chosen[index]].height - Self.minimumHeight
            let give = min(want, max(0, spare))
            shown[index].height += give
            spare -= give
        }
        let line = chosen.firstIndex { $0 >= nowIndex } ?? chosen.count
        return (shown, line)
    }
}
