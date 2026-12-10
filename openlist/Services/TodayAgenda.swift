//
//  TodayAgenda.swift
//  openlist
//

import Foundation

extension Block {
    /// Whether the task is planned for the day of `now`: Plan for Today, or
    /// starting work, picked it for that day or an earlier one it's still on.
    func isPlanned(on now: Date, calendar: Calendar = .current) -> Bool {
        selectedForDay.map { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: now) } ?? false
    }

    /// Whether the task's deadline is the day of `now` or an earlier one:
    /// due, whatever day it's planned for, so Today holds it ("⚑ Due today").
    func isDue(on now: Date, calendar: Calendar = .current) -> Bool {
        deadline.map { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: now) } ?? false
    }
}

/// Tonight: the evening of a day, from 18:00, the hour capture reads
/// "evening" as. Choosing Tonight makes a task this evening's
/// (`Block.isEvening`), which Today keeps apart from the day's own; a task
/// merely timed at 18:00 or later stays the day's, at its time.
enum Tonight {
    static let hour = 18

    /// The time Tonight dates a task from `now`: 18:00, or once that has
    /// passed the next whole hour, as long as that is still today; nil
    /// after the day's last.
    static func time(now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        guard let evening = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) else { return nil }
        guard now >= evening else { return evening }
        let hour = calendar.component(.hour, from: now) + 1
        guard let next = calendar.date(byAdding: .hour, value: hour, to: today),
              calendar.isDate(next, inSameDayAs: now) else { return nil }
        return next
    }

    /// Whether a due date is tonight's, its day's evening: a time of its own
    /// at 18:00 or later.
    static func contains(_ due: Date, includesTime: Bool, calendar: Calendar = .current) -> Bool {
        includesTime && calendar.component(.hour, from: due) >= hour
    }
}

/// Today's tasks: overdue, due today, planned for today (or with a deadline
/// today or earlier) and starred, open or still in their completion dwell,
/// and those done today. A nearby day shows its dated tasks, plan and
/// completions without carrying other days forward.
struct TodayAgenda {
    enum Order {
        /// Each group in the order its tasks came, the lists' outline order,
        /// as the Mac design's groups are plain filters of its tasks.
        case outline
        /// The phone design's: overdue first, most late first, then the rest
        /// by the time of day they're placed or due, then the untimed, ties
        /// in the order the tasks came.
        case schedule
    }

    /// Due on an earlier day. By day, as the design: a timed task whose time
    /// has passed today is still due today.
    private(set) var overdue: [Block] = []
    /// Due today and not this evening's, at any time of day or none.
    private(set) var due: [Block] = []
    /// This evening's (`Block.isEvening` on today), as the Mac's Tonight: a
    /// task at 18:00 is the day's, at its time (PhoneToday, Pad and Main
    /// draw "Pair hallway Zigbee sensor · 18:00" above Tonight).
    private(set) var tonight: [Block] = []
    /// Planned for today, or with a deadline today or earlier
    /// (`Block.isDue(on:)`), and with no due date or one after today.
    private(set) var planned: [Block] = []
    /// Starred with no due date, or one after today, and not planned.
    private(set) var starred: [Block] = []
    /// Completed today, most recently first.
    private(set) var doneToday: [Block] = []
    /// Overdue, due today, tonight and planned for today as one run, in the
    /// agenda's order: the phone's untitled card above Starred.
    private(set) var scheduled: [Block] = []
    /// Only Today shows context from other days inside an eligible task's outline.
    private let showsContextualSubtasks: Bool

    /// What Today shows open: overdue, due, tonight and planned. A flag
    /// alone doesn't put a task on Today (`starred`, for the views that
    /// list flagged tasks apart), so it's no part of Today's count.
    var openCount: Int { overdue.count + due.count + tonight.count + planned.count }
    /// Done today out of everything Today shows, as its ring, the app's
    /// badge and the widgets' ring count it.
    var progress: (done: Int, total: Int) { (doneToday.count, doneToday.count + openCount) }
    /// Nothing is overdue, due, tonight's or planned.
    var isClear: Bool { openCount == 0 }

    /// - Parameters:
    ///   - tasks: every task Today may show, open and done, in the lists'
    ///     outline order (`NextLibrary.tasksInOutlineOrder`).
    ///   - closing: tasks in their completion dwell, which keep their place
    ///     until the completion is written.
    ///   - isPlanned: whether a task is planned for today; by default
    ///     `Block.isPlanned(on: now)`.
    ///   - time: where a task is placed on today's calendar, which `schedule`
    ///     orders it by ahead of a timed due date today.
    init(tasks: [Block], closing: Set<UUID> = [], now: Date = .now, calendar: Calendar = .current,
         order: Order = .outline, isPlanned: ((Block) -> Bool)? = nil, time: (Block) -> Date? = { _ in nil }) {
        self.init(tasks: tasks, on: now, now: now, calendar: calendar, closing: closing,
                  order: order, isPlanned: isPlanned, time: time)
    }

    /// On another day, a task belongs to its exact due day or plan day. A
    /// slot on that day is also a plan, even if the task was never picked
    /// for the day. `now` still decides whether this is the live Today view.
    init(tasks: [Block], on selectedDay: Date, now: Date, calendar: Calendar = .current,
         closing: Set<UUID> = [], order: Order = .outline, isPlanned: ((Block) -> Bool)? = nil,
         time: (Block) -> Date? = { _ in nil }) {
        let dayStart = calendar.startOfDay(for: selectedDay)
        let isToday = calendar.isDate(now, inSameDayAs: dayStart)
        showsContextualSubtasks = isToday
        func dayOffset(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: dayStart, to: calendar.startOfDay(for: date)).day ?? 0
        }
        func offset(_ task: Block) -> Int? { task.dueDate.map(dayOffset) }
        func plannedOnDay(_ task: Block) -> Bool {
            if let isPlanned { return isPlanned(task) }
            if isToday { return task.isPlanned(on: now, calendar: calendar) }
            return task.selectedForDay.map { dayOffset($0) == 0 } == true
                || time(task).map { dayOffset($0) == 0 } == true
        }
        // One pass, each task's day worked out once: this runs over every
        // task on each of Today's redraws and clock ticks.
        for task in tasks {
            if task.isCompleted {
                if task.completedAt.map({ dayOffset($0) == 0 }) == true { doneToday.append(task) }
                // Only a task in its completion dwell keeps its place.
                guard closing.contains(task.id) else { continue }
            }
            // Someday is a choice to leave it off every day, until a
            // deadline comes.
            if task.isSomeday, !(isToday && task.isDue(on: now, calendar: calendar)) { continue }
            let day = offset(task)
            if isToday, let day, day < 0 { overdue.append(task) }
            if day == 0 {
                if task.isEvening {
                    tonight.append(task)
                } else {
                    due.append(task)
                }
            }
            if isToday ? (day ?? 1) > 0 : day != 0 {
                // A deadline that's come puts it on Today, whenever it was
                // planned for (`PhoneToday`'s "⚑ Today").
                if plannedOnDay(task) || (isToday && task.isDue(on: now, calendar: calendar)) {
                    planned.append(task)
                } else if isToday && task.isStarred {
                    starred.append(task)
                }
            }
        }
        doneToday.sort(by: Block.byCompletionDate)
        guard order == .schedule else {
            scheduled = overdue + due + tonight + planned
            return
        }
        let position = Dictionary(tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        func place(_ task: Block) -> Int { position[task.id] ?? .max }
        // A calendar slot today first, then a timed due date today.
        func clock(_ task: Block) -> Date? {
            if let slot = time(task), dayOffset(slot) == 0 { return slot }
            guard task.includesTime, let due = task.dueDate, dayOffset(due) == 0 else { return nil }
            return due
        }
        func byTime(_ lhs: Block, _ rhs: Block) -> Bool {
            switch (clock(lhs), clock(rhs)) {
            case let (left?, right?) where left != right: left < right
            case (_?, nil): true
            case (nil, _?): false
            default: place(lhs) < place(rhs)
            }
        }
        overdue.sort { (offset($0) ?? 0, place($0)) < (offset($1) ?? 0, place($1)) }
        due.sort(by: byTime)
        tonight.sort(by: byTime)
        planned.sort(by: byTime)
        starred.sort(by: byTime)
        scheduled = overdue + (due + tonight + planned).sorted(by: byTime)
    }

    /// Saved completions other than those already represented by a live done
    /// task, including past occurrences of tasks that repeated and advanced.
    /// The supplied Activity day has already applied Undo and reopen history.
    func additionalCompletions(in day: ActivityHeatmapDay?) -> [ActivityCompletion] {
        let live = Dictionary(doneToday.map { ($0.id, $0.occurrenceID) }, uniquingKeysWith: { first, _ in first })
        return (day?.completions ?? []).reversed().filter { entry in
            guard let taskID = entry.taskID, let occurrence = live[taskID] else { return true }
            return entry.occurrenceID.map { $0 != occurrence } ?? false
        }
    }
}

/// Today's display rows. Each eligible root carries its task outline;
/// additional subtasks here don't change the agenda's counts or actions.
struct TodayAgendaRows {
    var overdue: [BlockRow]
    var due: [BlockRow]
    var tonight: [BlockRow]
    var planned: [BlockRow]
    var starred: [BlockRow]
    var doneToday: [BlockRow]
}

extension TodayAgenda {
    /// Nests tasks beneath their eligible ancestors, even when their own
    /// dates would put them in another group. An eligible task with no
    /// eligible ancestor remains a root in its own group. Roots keep the
    /// agenda's order; their subtasks keep the list's outline order.
    ///
    /// `outline` is every task row, open and done, from `taskOutline` of the
    /// whole documents flattened without respecting collapse. Missing or
    /// disconnected tasks should be appended by the caller at depth zero.
    /// Today draws these outlines expanded without changing stored folds.
    /// A task in a separate Now card can be skipped without hiding its children.
    /// `separateCompleted` puts completions of the displayed day in their own
    /// fold, while older checked children stay with an open Today parent.
    func nestedRows(in outline: [BlockRow], excluding openRowID: UUID? = nil,
                    separateCompleted: Bool = false) -> TodayAgendaRows {
        let positions = Dictionary(outline.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ends = Array(repeating: outline.count, count: outline.count)
        var path: [Int] = []
        for (index, row) in outline.enumerated() {
            while let ancestor = path.last, outline[ancestor].depth >= row.depth {
                ends[path.removeLast()] = index
            }
            path.append(index)
        }

        func roots(in selected: Set<UUID>) -> Set<UUID> {
            var result: Set<UUID> = []
            var path: [(depth: Int, selectedAbove: Bool)] = []
            for row in outline {
                while let ancestor = path.last, ancestor.depth >= row.depth { path.removeLast() }
                let selectedAbove = path.last?.selectedAbove ?? false
                let isSelected = selected.contains(row.id)
                if isSelected && !selectedAbove { result.insert(row.id) }
                path.append((row.depth, selectedAbove || isSelected))
            }
            return result
        }

        var openIDs = Set((overdue + due + tonight + planned + starred).map(\.id))
        if let openRowID { openIDs.remove(openRowID) }
        let openRoots = roots(in: openIDs)
        // Keep anything still in its completion dwell in the open branch.
        let separated = separateCompleted ? Set(doneToday.map(\.id)).subtracting(openIDs) : []
        var drawn: Set<UUID> = []
        func expanding(_ tasks: [Block]) -> [BlockRow] {
            var rows: [BlockRow] = []
            for task in tasks where openRoots.contains(task.id) {
                guard let start = positions[task.id] else { continue }
                var visibleDepths: [Int] = []
                for var row in outline[start..<ends[start]] {
                    while let depth = visibleDepths.last, depth >= row.depth { visibleDepths.removeLast() }
                    guard row.id != openRowID, !separated.contains(row.id),
                          showsContextualSubtasks || openIDs.contains(row.id) else { continue }
                    guard drawn.insert(row.id).inserted else { continue }
                    let depth = row.depth
                    row.depth = visibleDepths.count
                    visibleDepths.append(depth)
                    row.isCollapsed = false
                    rows.append(row)
                }
            }
            return rows
        }

        let overdueRows = expanding(overdue)
        let dueRows = expanding(due)
        let tonightRows = expanding(tonight)
        let plannedRows = expanding(planned)
        let starredRows = expanding(starred)

        // Done subtasks already drawn under an open root stay there. The
        // remaining done tasks nest only among other tasks done today;
        // their unrelated open or older completed descendants stay out.
        let doneIDs = Set(doneToday.map(\.id)).subtracting(drawn)
        let doneRoots = roots(in: doneIDs)
        var doneRows: [BlockRow] = []
        for task in doneToday where doneRoots.contains(task.id) {
            guard let start = positions[task.id] else { continue }
            var path: [(depth: Int, doneDepth: Int)] = []
            for var row in outline[start..<ends[start]] {
                while let ancestor = path.last, ancestor.depth >= row.depth { path.removeLast() }
                guard doneIDs.contains(row.id) else { continue }
                let doneDepth = path.last.map { $0.doneDepth + 1 } ?? 0
                path.append((row.depth, doneDepth))
                guard drawn.insert(row.id).inserted else { continue }
                row.depth = doneDepth
                row.isCollapsed = false
                doneRows.append(row)
            }
        }
        return TodayAgendaRows(overdue: overdueRows, due: dueRows, tonight: tonightRows, planned: plannedRows,
                               starred: starredRows, doneToday: doneRows)
    }
}

/// Openlist 2030's Today: every open task planned for today or an earlier
/// day (by its when-date, `Block.dueDate`) that isn't Someday, every one
/// already selected for today, and every one whose deadline is today or
/// earlier, whatever its when-date ("⚑ Due today"), split into the day's
/// main section and the quiet Tonight section at its end; and what was done
/// today.
struct TodayTasks {
    /// Planned for today or earlier, selected for today, or due by a
    /// deadline today or earlier, and not this evening's, in the order the
    /// tasks came (the lists' outline order).
    private(set) var main: [Block] = []
    /// This evening's (`Block.isEvening` on today), in the order they came.
    private(set) var tonight: [Block] = []
    /// Completed today, most recently first.
    private(set) var doneToday: [Block] = []

    var openCount: Int { main.count + tonight.count }

    /// - Parameters:
    ///   - tasks: tasks Today may show, open and done, in the lists' outline
    ///     order (`NextLibrary.tasksInOutlineOrder`).
    init(tasks: [Block], now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        for task in tasks where task.isTask {
            if task.isCompleted {
                if task.completedAt.map({ calendar.isDate($0, inSameDayAs: now) }) == true { doneToday.append(task) }
                continue
            }
            guard Self.isOnToday(task, today: today, now: now, calendar: calendar) else { continue }
            if task.isEvening, let due = task.dueDate, calendar.isDate(due, inSameDayAs: now) {
                tonight.append(task)
            } else {
                main.append(task)
            }
        }
        doneToday.sort(by: Block.byCompletionDate)
    }

    /// Whether an open task belongs on today (`belongsOnToday`).
    static func isOnToday(_ task: Block, today: Date, now: Date, calendar: Calendar) -> Bool {
        !task.isCompleted && belongsOnToday(task, today: today, now: now, calendar: calendar)
    }

    /// Whether a task, open or done, is one of today's: its when-date is
    /// today or earlier, or it's selected for today, and it isn't Someday;
    /// or its deadline is today or earlier, which holds it on Today even
    /// moved to a later day or to Someday, as its red "Due today" asks.
    static func belongsOnToday(_ task: Block, today: Date, now: Date, calendar: Calendar) -> Bool {
        if task.isDue(on: now, calendar: calendar) { return true }
        guard !task.isSomeday else { return false }
        if let due = task.dueDate, calendar.startOfDay(for: due) <= today { return true }
        return task.isPlanned(on: now, calendar: calendar)
    }

    /// The morning prompt's "N left from yesterday": open tasks whose
    /// when-date is an earlier day, which neither "Move all to today" nor
    /// "One by one" has moved yet (nor a selection for today), in the order
    /// they came.
    static func leftovers(in tasks: [Block], now: Date = .now, calendar: Calendar = .current) -> [Block] {
        let today = calendar.startOfDay(for: now)
        return tasks.filter { task in
            guard task.isTask, !task.isCompleted, !task.isSomeday, let due = task.dueDate,
                  calendar.startOfDay(for: due) < today else { return false }
            return task.selectedForDay.map { !calendar.isDate($0, inSameDayAs: today) } ?? true
        }
    }

    /// Open Someday tasks, in the order they came.
    static func someday(in tasks: [Block]) -> [Block] {
        tasks.filter { $0.isTask && !$0.isCompleted && $0.isSomeday }
    }
}

/// How busy each of the date panel's days is, for its one to three dots:
/// the open tasks planned for the day (not Someday) and the calendar events
/// on it.
enum BusyDays {
    /// One count per day from `now`'s day, `days` of them; index 0 is today.
    /// An event counts on every day it overlaps.
    static func counts(tasks: [Block], events: [DateInterval] = [], from now: Date = .now, days: Int = 14,
                       calendar: Calendar = .current) -> [Int] {
        let start = calendar.startOfDay(for: now)
        let starts = (0..<max(0, days)).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        var counts = Array(repeating: 0, count: starts.count)
        guard let end = starts.last.flatMap({ calendar.date(byAdding: .day, value: 1, to: $0) }) else { return counts }
        for task in tasks where task.isTask && !task.isCompleted && !task.isSomeday {
            guard let due = task.dueDate, due >= start, due < end else { continue }
            let index = TaskWhen.dayOffset(from: start, to: due, calendar: calendar)
            if counts.indices.contains(index) { counts[index] += 1 }
        }
        for event in events {
            for (index, day) in starts.enumerated() {
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
                // A zero-length event still sits on its day.
                if event.start < next, event.end > day || event.start == day { counts[index] += 1 }
            }
        }
        return counts
    }

    /// The dots a count draws: none, or one to three.
    static func dots(for count: Int) -> Int { min(max(count, 0), 3) }
}
