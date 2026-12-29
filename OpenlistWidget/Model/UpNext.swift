//
//  UpNext.swift
//  OpenlistWidget
//

import Foundation

/// What the Up Next widget shows at one moment.
///
/// A running or paused work session always wins, because it is what the
/// toolbar timer in the app shows too. Otherwise the widget follows today's
/// plan: the block under way, else the next one.
nonisolated struct UpNext: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case working
        case paused
        /// A planned block is under way but nothing is recording.
        case now
        /// The next planned block later today.
        case next
        /// Nothing else planned today.
        case none
    }

    /// The Lock Screen looks ahead to the next meeting or task.
    struct Later: Equatable, Sendable {
        var title: String
        /// "11:30".
        var time: String
    }

    let phase: Phase
    let taskID: UUID?
    let occurrenceID: UUID?
    let title: String
    let start: Date?
    let end: Date?
    /// Recorded seconds at this moment.
    let elapsed: TimeInterval
    /// While working, the date to count from with `Text(timerInterval:)`, so
    /// the clock ticks without timeline reloads.
    let timerOrigin: Date?
    let later: Later?

    var isRecording: Bool { phase == .working || phase == .paused }

    init(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) {
        let today = snapshot.agenda.filter { calendar.isDate($0.start, inSameDayAs: now) }
        let blocks = today
            .filter { $0.kind == .task && $0.taskID != nil && !$0.isCompleted }
            .sorted { $0.start < $1.start }
        // The block the header shows, which "Later today" leaves out.
        let current: WidgetSnapshot.AgendaEvent?
        // "Later today" starts where the time the header holds ends: the
        // block under way, or running work's. Otherwise it starts now.
        let laterFrom: Date

        if let work = snapshot.work {
            // The session's slot belongs in the header only when it is on
            // today's plan: paused work carries its next planned block, which
            // can be days away. Without one, the task's block under way
            // stands in; a later block is not what the session records into.
            let slotIsToday = work.blockStart.map { calendar.isDate($0, inSameDayAs: now) } ?? false
            let own = blocks.filter { $0.taskID == work.taskID }
            let block = own.first { $0.start == work.blockStart } ?? own.first { $0.start <= now && now < $0.end }
            phase = work.state == .working ? .working : .paused
            taskID = work.taskID
            occurrenceID = work.occurrenceID
            title = work.title
            start = (slotIsToday ? work.blockStart : nil) ?? block?.start
            end = (slotIsToday ? work.blockEnd : nil) ?? block?.end
            elapsed = work.elapsed(at: now)
            timerOrigin = work.state == .working ? work.timerOrigin : nil
            current = block
            // Running work holds its block until the block ends. Paused work
            // holds no time, so everything still ahead today is later.
            if work.state == .working, let start, let end, start <= now {
                laterFrom = max(end, now)
            } else {
                laterFrom = now
            }
        } else if let block = blocks.first(where: { $0.start <= now && now < $0.end }) ?? blocks.first(where: { $0.start > now }) {
            let isNow = block.start <= now
            phase = isNow ? .now : .next
            taskID = block.taskID
            occurrenceID = block.occurrenceID
            title = block.title
            start = block.start
            end = block.end
            elapsed = 0
            timerOrigin = nil
            current = block
            // A block still to come holds no time yet: meetings before it are
            // ahead too.
            laterFrom = isNow ? block.end : now
        } else {
            phase = .none
            taskID = nil
            occurrenceID = nil
            title = "Nothing else planned"
            start = nil
            end = nil
            elapsed = 0
            timerOrigin = nil
            current = nil
            laterFrom = now
        }

        later = today.lazy
            .filter { $0.id != current?.id && !$0.isCompleted && $0.start >= laterFrom }
            .min { ($0.start, $0.title) < ($1.start, $1.title) }
            .map { Later(title: $0.title, time: WidgetFormat.clock($0.start, calendar: calendar)) }
    }
}
