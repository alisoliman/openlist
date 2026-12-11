//
//  PhoneSchedule.swift
//  OpenlistiOS
//

import Foundation
import UIKit

/// The day's meetings and planned sessions as the phone reads them, through
/// the Mac's model (`TodaySchedule`): the blocks the calendar draws and the
/// calendars' busy time, so Today, the Timeline and the Mac's Today agree on
/// what's on now and what comes next. It reads; it never plans.
@MainActor
enum PhoneSchedule {
    /// `day`'s schedule, today's unless given, read as the calendar draws it:
    /// a session's title is its task's, and one ticked and still settling is
    /// done. `meetings` keeps the calendars' busy time between reloads.
    static func make(env: PhoneEnvironment, now: Date, day: Date? = nil,
                     meetings: WidgetSnapshotSources.MeetingCache? = nil) -> TodaySchedule {
        let calendar = env.settings.calendar
        let start = calendar.startOfDay(for: day ?? now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let source = env.calendar.externalCalendars
        let span = DateInterval(start: start, end: end)
        let busy = meetings?.busyTimes(in: span, from: source) ?? source.busyTimes(in: span)
        let store = env.store
        let actions = env.actions
        return TodaySchedule(blocks: env.calendar.visibleBlocks, busy: busy, now: now, day: day, calendar: calendar,
                             title: { store.block(id: $0.taskID)?.displayTitle ?? $0.titleSnapshot ?? "Task" },
                             isDone: { block in
                                 block.isCompleted || store.block(id: block.taskID)?.isCompleted == true
                                     || actions.isClosing(block.taskID)
                             })
    }

    /// Today's tasks with no time yet, as the Mac's Today counts them: late,
    /// due or planned for today, with no slot on the calendar today and no
    /// time of day, and not the work in hand or a tick still settling. Fit
    /// gives each the next free slot.
    static func unplaced(_ scheduled: [Block], slotted: (UUID) -> Bool, workID: UUID?, closing: Set<UUID>) -> [Block] {
        scheduled.filter {
            !$0.isCompleted && !$0.includesTime && !slotted($0.id) && $0.id != workID && !closing.contains($0.id)
        }
    }

    /// The Calendar app at `date`, for a meeting's Open in Calendar.
    static func calendarApp(at date: Date) -> URL? {
        URL(string: "calshow:\(Int(date.timeIntervalSinceReferenceDate))")
    }
}
