//
//  PhoneWork.swift
//  OpenlistiOS
//

import Foundation

/// The work in hand as Today's Now card and Working show it: the running
/// session, else the paused one that can resume, else a task whose slot is
/// on now. Read from the calendar each render, so it never keeps a copy.
/// The Now card leads with it, ahead of the day's other lines (`TodayNowNext`).
@MainActor
struct PhoneWork {
    enum State: Equatable {
        /// Its slot is on now and it hasn't started: play starts it.
        case planned
        case working
        case paused
    }

    var task: Block?
    var state: State = .planned
    /// Where the work is drawn: its slot, or the running block.
    var start: Date?
    var end: Date?
    /// Minutes to go: to its estimate while it runs or is paused, to the end
    /// of its slot while planned.
    var remainingMinutes: Double = 0
    /// Minutes recorded on this occurrence so far, across its sessions: what
    /// Working leads with while the work runs or is paused.
    var workedMinutes: Double = 0
    /// The moment it was read at, which the minutes left count from.
    private var now: Date = .distantPast

    init(env: PhoneEnvironment, now: Date) {
        self.now = now
        let calendar = env.calendar
        let blocks = calendar.visibleBlocks
        if let session = calendar.activeSession, let task = env.store.block(id: session.taskID), !task.isCompleted {
            self.task = task
            state = .working
            let block = blocks.first { $0.isActive } ?? blocks.first { $0.occurrenceID == session.occurrenceID && $0.end > now }
            remainingMinutes = calendar.remainingMinutes(for: task, now: now)
            workedMinutes = calendar.trackedMinutes(for: task, now: now)
            start = block?.start ?? session.startedAt
            end = block?.end ?? now.addingTimeInterval(remainingMinutes * 60)
        } else if let task = calendar.resumableTask {
            self.task = task
            state = .paused
            let block = blocks.first { $0.id == calendar.pausedBlockID }
                ?? blocks.first { $0.occurrenceID == task.occurrenceID && !$0.isCompleted }
            remainingMinutes = calendar.remainingMinutes(for: task, now: now)
            workedMinutes = calendar.trackedMinutes(for: task, now: now)
            start = block?.start
            end = block?.end
        } else if let block = blocks.first(where: { block in
            // Not one just ticked, which is done as far as the screens go.
            !block.isCompleted && block.start <= now && now < block.end && !env.actions.isClosing(block.taskID)
                && env.store.block(id: block.taskID).map { !$0.isCompleted && $0.occurrenceID == block.occurrenceID } == true
        }), let task = env.store.block(id: block.taskID) {
            self.task = task
            state = .planned
            start = block.start
            end = block.end
            remainingMinutes = max(0, block.end.timeIntervalSince(now) / 60)
        }
    }

    /// "50 min left".
    var leftText: String { "\(minutesLeft) min left" }

    /// The minutes to its end as the clock reads them (`clockMinutes`), so
    /// they agree with "in 50 min" for what's next on the same card; paused,
    /// which no clock runs down, the minutes it has left, a started one
    /// counted.
    var minutesLeft: Int {
        guard state != .paused, remainingMinutes > 0 else { return max(0, Int(remainingMinutes.rounded(.up))) }
        return Self.clockMinutes(from: now, to: now.addingTimeInterval(remainingMinutes * 60))
    }

    /// Whole minutes from `now` to `date` as a clock reads them: from the
    /// minute one falls in to the minute the other does, so every figure on
    /// a screen counted from one reading agrees with the others and with the
    /// clock in the status bar (at 10:40, 11:30 is 50 min away whether it's
    /// the work's end or the next start). A later moment is at least 1.
    nonisolated static func clockMinutes(from now: Date, to date: Date) -> Int {
        guard date > now else { return 0 }
        func minute(_ moment: Date) -> Double { (moment.timeIntervalSinceReferenceDate / 60).rounded(.down) }
        return max(1, Int(minute(date) - minute(now)))
    }

    /// Whole minutes worked, a started one not yet counted.
    var minutesWorked: Int { max(0, Int(workedMinutes.rounded(.down))) }

    /// How far through what it's given the work is, 0–1: worked against
    /// worked and left (its estimate, or its extension) while it runs or is
    /// paused; through its slot by the clock while only planned.
    func workedFraction(now: Date) -> Double {
        guard state != .planned else { return progress(now: now) }
        let whole = workedMinutes + remainingMinutes
        return whole > 0 ? min(1, max(0, workedMinutes / whole)) : 0
    }

    /// How far through its block the work is, 0–1: by the minutes left while
    /// it runs or is paused, so a paused bar holds still; by the clock while
    /// its slot is only planned.
    func progress(now: Date) -> Double {
        guard let start, let end, end > start else { return 0 }
        let length = end.timeIntervalSince(start)
        let passed = state == .planned ? now.timeIntervalSince(start) : length - remainingMinutes * 60
        return min(1, max(0, passed / length))
    }

    /// The Now card's play: starts or resumes the work, then opens Working.
    func play(_ env: PhoneEnvironment) {
        guard let task else { return }
        if state != .working { guard env.actions.startWork(task) else { return } }
        env.navigator.open(.working)
    }

    /// Where each task sits on the calendar on `day`: its earliest drawn block
    /// that isn't done, for Today's order and times.
    static func slots(_ calendar: CalendarCoordinator, on day: Date, calendar dates: Calendar) -> [UUID: Date] {
        var slots: [UUID: Date] = [:]
        for block in calendar.visibleBlocks where !block.isCompleted && dates.isDate(block.start, inSameDayAs: day) {
            if let existing = slots[block.taskID], existing <= block.start { continue }
            slots[block.taskID] = block.start
        }
        return slots
    }
}
