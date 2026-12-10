//
//  DayNext.swift
//  OpenlistWidget
//

import Foundation

/// What the Today and Up next widgets put under their ring: "Next · 14:00"
/// and the task, as the iPhone's Today leads with Up next.
///
/// The work in hand wins, as it does on Today: running, then paused. Else the
/// planned block under way, then the next one today. Else the day's first
/// open task, by the time it's due if it has one. Else the day is clear.
nonisolated struct DayNext: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Work is recording: the eyebrow counts it, ▶ becomes Pause.
        case working
        /// Work is paused: ▶ resumes it.
        case paused
        /// A planned block is under way, not started.
        case now
        /// The next planned block, or a task due at a time, later today.
        case next
        /// An open task for today with no time: next by Today's order.
        case task
        /// Nothing open for today.
        case clear
    }

    let phase: Phase
    let title: String
    let taskID: UUID?
    let occurrenceID: UUID?
    /// When it starts, for "Next · 14:00".
    let start: Date?
    /// When the block under way or the recording's slot ends.
    let end: Date?
    /// While recording, where `Text(timerInterval:)` counts from, so the
    /// clock ticks between timeline entries.
    let timerOrigin: Date?
    /// Recorded seconds at this moment, for paused work.
    let elapsed: TimeInterval
    /// When paused work paused for Focus's break.
    let breakSince: Date?
    /// The entry's moment, which `elapsed` was read at.
    let now: Date
    let calendar: Calendar

    init(state: WidgetState) {
        let calendar = state.calendar
        self.calendar = calendar
        now = state.now
        let upNext = state.upNext
        switch upNext.phase {
        case .working, .paused, .now, .next:
            phase = switch upNext.phase {
            case .working: .working
            case .paused: .paused
            case .now: .now
            default: .next
            }
            title = upNext.title
            taskID = upNext.taskID
            occurrenceID = upNext.occurrenceID
            start = upNext.start
            end = upNext.end
            timerOrigin = upNext.timerOrigin
            elapsed = upNext.elapsed
            breakSince = upNext.isRecording ? state.snapshot.work?.breakSince : nil
        case .none:
            if let first = state.dayRows(excluding: nil).first(where: { !state.isClosing($0) }) {
                let timed = first.includesTime && first.dueDate.map { calendar.isDate($0, inSameDayAs: state.now) } == true
                    && (first.dueDate ?? .distantPast) >= state.now
                phase = timed ? .next : .task
                title = first.title
                taskID = first.id
                occurrenceID = first.occurrenceID
                start = timed ? first.dueDate : nil
            } else {
                phase = .clear
                title = state.isOutdated ? "Open Openlist" : "All clear"
                taskID = nil
                occurrenceID = nil
                start = nil
            }
            end = nil
            timerOrigin = nil
            elapsed = 0
            breakSince = nil
        }
    }

    /// While the work records or is paused, Focus's round as the Live
    /// Activity counts it, from the time recorded at the entry's moment.
    var pomodoro: Pomodoro? {
        switch phase {
        case .working: Pomodoro.at(recorded: elapsed, running: true, breakSince: nil, now: now)
        case .paused: Pomodoro.at(recorded: elapsed, running: false, breakSince: breakSince, now: now)
        default: nil
        }
    }

    /// "Next · 14:00", "Now · until 15:30", "Now", "Paused", "Next", "Today".
    /// A recording's eyebrow adds its live clock beside "Now" in the view.
    var eyebrow: String {
        switch phase {
        case .working: "Now"
        case .paused: "Paused"
        case .now: end.map { "Now · until \(WidgetFormat.clock($0, calendar: calendar))" } ?? "Now"
        case .next: start.map { "Next · \(WidgetFormat.clock($0, calendar: calendar))" } ?? "Next"
        case .task: "Next"
        case .clear: "Today"
        }
    }

    /// Whether ▶ has something to start, pause or resume.
    var canPlay: Bool { taskID != nil && occurrenceID != nil && phase != .clear }

    /// What VoiceOver says for the block: "Next at 14:00, Excellence proposal".
    var spoken: String {
        switch phase {
        case .clear: title
        case .working: "Working on \(title)"
        case .paused: "Paused, \(title)"
        case .now: "Now, \(title)"
        case .next, .task: start.map { "Next at \(WidgetFormat.clock($0, calendar: calendar)), \(title)" } ?? "Next, \(title)"
        }
    }
}

nonisolated extension WidgetState {
    /// Done today out of everything Today shows: done, late, due and planned
    /// (not what's only flagged), "4 of 9". The ring's fill, on the Mac as on
    /// the iPhone.
    var dayProgress: (done: Int, total: Int) {
        let progress = todayProgress
        return (progress.done, progress.total + snapshot.plannedTodayCount)
    }

    /// How much of the day is done, 0–1: the ring's pie.
    var dayFraction: Double {
        let progress = dayProgress
        return progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
    }

    /// Today's open tasks in Today's order (late first, then by their time
    /// today, the untimed last), Tonight's after the rest, leaving out the
    /// one `excluding` names (what the Next block shows). A row being ticked
    /// keeps its place until the app settles it.
    func dayRows(excluding taskID: UUID?) -> [WidgetSnapshot.Item] {
        let plan = snapshot.todayPlan.isEmpty ? snapshot.todayItems : snapshot.todayPlan
        var seen: Set<UUID> = []
        let rows = plan.filter { item in
            (!item.isCompleted || isClosing(item)) && item.id != taskID && seen.insert(item.occurrenceID).inserted
        }
        return rows.filter { !$0.isEvening } + rows.filter(\.isEvening)
    }

    /// The trailing word on a row, as Today's rows end: the deadline in red
    /// when it's today or past ("Today", "Mon 30"), else "18:00" for a time
    /// today, or the day a late task was planned for ("Yesterday", "Thu 3"),
    /// in secondary ink: a past when-date is not red (PLAN.md, Model).
    func rowTrailing(for item: WidgetSnapshot.Item) -> (text: String, isDeadline: Bool)? {
        if item.isDeadlineUrgent(at: now, calendar: calendar), let deadline = item.deadline {
            let offset = WidgetFormat.dayOffset(from: now, to: deadline, calendar: calendar)
            return (offset == 0 ? "Today" : WidgetFormat.dayLabel(deadline, calendar: calendar), true)
        }
        guard let due = item.dueDate else { return nil }
        if item.isOverdue(at: now, calendar: calendar) {
            let offset = WidgetFormat.dayOffset(from: now, to: due, calendar: calendar)
            return (offset == -1 ? "Yesterday" : WidgetFormat.dayLabel(due, calendar: calendar), false)
        }
        if item.includesTime, calendar.isDate(due, inSameDayAs: now) {
            return (WidgetFormat.clock(due, calendar: calendar), false)
        }
        return nil
    }
}
