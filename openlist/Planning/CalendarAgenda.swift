import Foundation

/// A read-only week shared by Calendar's agenda, date strip and hours.
/// Fetch external calendars once for the whole interval. A task's day or
/// time can put it on the agenda without reserving any time on the grid.
@MainActor
struct CalendarAgenda {
    let days: [CalendarDay]

    init(containing date: Date, now: Date, calendar: Calendar, library: NextLibrary,
         coordinator: CalendarCoordinator, meetings: WidgetSnapshotSources.MeetingCache, closing: Set<UUID>) {
        let span = CalendarWeek.span(from: date, calendar: calendar)
        self.init(containing: date, now: now, calendar: calendar, library: library,
                  blocks: coordinator.visibleBlocks.filter { $0.end > span.start && $0.start < span.end },
                  busy: meetings.busyTimes(in: span, from: coordinator.externalCalendars), closing: closing)
    }

    init(containing date: Date, now: Date, calendar: Calendar, library: NextLibrary,
         blocks: [PlannedBlock], busy: [FixedBusyTime], closing: Set<UUID> = []) {
        let today = calendar.startOfDay(for: now)
        let dates = CalendarWeek.days(count: 7, from: date, calendar: calendar)
        let visible = Set(dates)
        var dated: [Date: [Block]] = [:]
        let placed = Set(blocks.map(\.taskID))
        var byID: [UUID: Block] = [:]
        for task in library.open {
            if placed.contains(task.id) { byID[task.id] = task }
            if let due = task.dueDate {
                let key = calendar.startOfDay(for: due)
                if visible.contains(key) { dated[key, default: []].append(task) }
            } else if visible.contains(today), task.isPlanned(on: now, calendar: calendar) {
                dated[today, default: []].append(task)
            }
        }
        let history = Set(blocks.lazy.filter(\.isCompleted).map(\.taskID))
        if !history.isEmpty {
            for task in library.tasks where history.contains(task.id) { byID[task.id] = task }
        }
        days = dates.map { day in
            let schedule = TodaySchedule(blocks: blocks, busy: busy, now: now, day: day, calendar: calendar,
                                         title: { byID[$0.taskID]?.displayTitle ?? $0.titleSnapshot ?? "Task" },
                                         isDone: { $0.isCompleted || byID[$0.taskID]?.isCompleted == true || closing.contains($0.taskID) })
            return CalendarDay(day: day, today: today, calendar: calendar, schedule: schedule,
                               dated: dated[day] ?? [], byID: byID)
        }
    }

    /// Keep a completely empty selected date available for capture. In
    /// the current week, earlier days can be folded away as a group.
    struct Sections {
        let past: [CalendarDay]
        let main: [CalendarDay]

        func visible(earlier: Bool) -> [CalendarDay] { earlier ? past + main : main }
    }

    func sections(selected: Date) -> Sections {
        let current = days.contains(where: \.isToday)
        let relevant = days.filter { !$0.isEmpty || $0.day == selected || $0.isToday }
        return Sections(past: relevant.filter { current && $0.offset < 0 },
                        main: relevant.filter { !current || $0.offset >= 0 })
    }

    var dates: [Date] { days.map(\.day) }
    var load: [Date: Int] { Dictionary(uniqueKeysWithValues: days.map { ($0.day, $0.count) }) }
    var isEmpty: Bool { days.allSatisfy(\.isEmpty) }
}

struct CalendarDay: Identifiable {
    /// A meeting keeps its duration. A plain time on a task has no
    /// duration until someone explicitly puts it on the calendar.
    struct Row: Identifiable {
        enum Content {
            case meeting(FixedBusyTime)
            case task(Block)
        }

        let id: String
        let content: Content
        let time: Date?
        var fromSlot = false

        var task: Block? {
            if case let .task(task) = content { task } else { nil }
        }
    }

    let day: Date
    let offset: Int
    let title: String
    let subtitle: String
    let schedule: TodaySchedule
    let rows: [Row]
    var id: Date { day }
    var isToday: Bool { offset == 0 }
    var tasks: [Block] { rows.compactMap(\.task) }
    var count: Int { rows.count + schedule.holds.count }
    var isEmpty: Bool { count == 0 }

    @MainActor
    init(day: Date, today: Date, calendar: Calendar, schedule: TodaySchedule,
         dated: [Block], byID: [UUID: Block]) {
        self.day = day
        self.schedule = schedule
        offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        title = switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: day.formatted(format.weekday(.wide))
        }
        subtitle = abs(offset) <= 1
            ? day.formatted(format.weekday(.abbreviated).day())
            : day.formatted(format.day().month(.abbreviated))

        // One interactive row per task per day, in order of its first
        // session. The hours keep every slot and the completed history.
        var slotted = Set<UUID>()
        var entries: [Row] = []
        for item in schedule.items {
            if let meeting = item.meeting {
                entries.append(Row(id: item.id, content: .meeting(meeting), time: max(day, item.start)))
            } else if let block = item.block, !block.isCompleted, let task = byID[block.taskID],
                      !task.isCompleted, task.occurrenceID == block.occurrenceID, slotted.insert(task.id).inserted {
                entries.append(Row(id: task.id.uuidString, content: .task(task), time: max(day, item.start), fromSlot: true))
            }
        }
        for task in dated where !slotted.contains(task.id) {
            entries.append(Row(id: task.id.uuidString, content: .task(task), time: task.includesTime ? task.dueDate : nil))
        }
        rows = entries.sorted { lhs, rhs in
            if lhs.time != rhs.time { return (lhs.time ?? .distantFuture) < (rhs.time ?? .distantFuture) }
            if (lhs.task == nil) != (rhs.task == nil) { return lhs.task == nil }
            if let a = lhs.task, let b = rhs.task, a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return lhs.id < rhs.id
        }
    }
}
