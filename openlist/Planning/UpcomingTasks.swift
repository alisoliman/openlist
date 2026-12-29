import Foundation

/// Calendar periods use the first weekday from Settings. Someday groups
/// tasks without a scheduled day by list.
enum PlanningPeriod: String, CaseIterable, Identifiable, Codable {
    case week, month, someday

    var id: Self { self }
    var title: String {
        switch self {
        case .week: "This week"
        case .month: "This month"
        case .someday: "Someday"
        }
    }

    func interval(now: Date, offset: Int, calendar: Calendar) -> DateInterval? {
        guard self != .someday else { return nil }
        let component: Calendar.Component = self == .week ? .weekOfYear : .month
        guard let current = calendar.dateInterval(of: component, for: now) else { return nil }
        if offset == 0 { return current }
        // A restored window can contain a stale or invalid offset. Check
        // it before handing it to Calendar or stepping to the next period.
        guard offset > 0,
              let furthest = calendar.dateComponents([component], from: current.start, to: .distantFuture).value(for: component),
              offset <= furthest,
              let start = calendar.date(byAdding: component, value: offset, to: current.start) else { return nil }
        return calendar.dateInterval(of: component, for: start)
    }
}

/// Browsing and filtering are read-only. Moving between periods keeps the
/// task filters, but a picked day or week belongs to just one period.
struct UpcomingFilters: Equatable, Codable {
    var listID: UUID?
    var labelID: UUID?
    var flagged = false
    var deadlines = false
    var offset = 0
    var slice: Date?

    var isFiltering: Bool { listID != nil || labelID != nil || flagged || deadlines || slice != nil }

    mutating func browse(_ offset: Int = 0) {
        self.offset = max(0, offset)
        slice = nil
    }

    mutating func clear() { self = UpcomingFilters(offset: offset) }

    /// A deleted or archived destination must not silently filter out the
    /// entire library. The same check applies after a remote change.
    func valid(in library: NextLibrary) -> Self {
        var copy = self
        if let listID, !library.lists.contains(where: { $0.id == listID }) { copy.listID = nil }
        if let labelID, library.label(labelID) == nil { copy.labelID = nil }
        return copy
    }

    func captureDay(period: PlanningPeriod, now: Date, calendar: Calendar) -> Date? {
        guard let span = period.interval(now: now, offset: offset, calendar: calendar) else { return nil }
        if let slice, slice >= span.start, slice < span.end {
            if period == .week { return slice }
            // A selected week can straddle today. Don't put new work in
            // the past by default if that week still includes today.
            if let week = calendar.dateInterval(of: .weekOfYear, for: slice), now >= slice, now < week.end {
                return calendar.startOfDay(for: now)
            }
            return slice
        }
        return offset == 0 ? calendar.startOfDay(for: now) : span.start
    }
}

/// Both apps use this projection for the totals, the interactive breakdown
/// and the rows. Each current occurrence gets one row, even if it has a
/// planned day, multiple calendar slots and a separate deadline.
struct UpcomingTasks {
    struct Section: Identifiable {
        enum ID: Hashable { case earlier, day(Date), someday(UUID?) }
        let id: ID
        let title: String
        var tasks: [Block]
    }

    /// A day of the week, or a calendar week clipped to the month's edges.
    struct Slice: Identifiable {
        let interval: DateInterval
        let label: String
        let spoken: String
        let isCurrent: Bool
        var count = 0
        var id: Date { interval.start }
    }

    /// A row belonging to a dated section. Its time may be the start of
    /// an actual calendar slot, even on a task with no typed time.
    struct Timing {
        let day: Date
        let time: Date?
        let coversPlannedDay: Bool
    }

    let timing: [UUID: Timing]
    let period: PlanningPeriod
    let filters: UpcomingFilters
    let rangeTitle: String
    let sections: [Section]
    let slices: [Slice]
    let selected: Slice?
    let count: Int
    let carried: Int
    let due: Int
    var ids: [UUID] { sections.flatMap { $0.tasks.map(\.id) } }

    private struct Entry {
        let task: Block
        let day: Date?
        let time: Date?
        let due: Bool
    }

    init(period: PlanningPeriod, filters: UpcomingFilters, library: NextLibrary, tasks: [Block],
         slots: [PlannedBlock], closing: Set<UUID>, now: Date, calendar: Calendar) {
        self.period = period
        var filters = filters.valid(in: library)
        var window = period.interval(now: now, offset: filters.offset, calendar: calendar)
        if window == nil, filters.offset != 0 {
            filters.browse()
            window = period.interval(now: now, offset: 0, calendar: calendar)
        }
        let today = calendar.startOfDay(for: now)
        let buckets = window.map { Self.slices(in: $0, period: period, today: today, calendar: calendar) } ?? []
        rangeTitle = window.map { Self.title(of: $0, period: period, today: today, calendar: calendar) } ?? "Unscheduled"
        // Someday checks placements anywhere, even with the deadline filter.
        // Dated periods need only the first slot in the visible window.
        let scheduled = period == .someday ? slots.scheduledOccurrenceIDs : []
        var times: [UUID: Date] = [:]
        if let window, !filters.deadlines {
            for block in slots where !block.isCompleted && block.end > block.start && block.end > window.start && block.start < window.end {
                times[block.occurrenceID] = min(times[block.occurrenceID] ?? block.start, block.start)
            }
        }

        var seen: Set<UUID> = []
        var entries: [Entry] = []
        for task in tasks {
            guard task.isTask, task.trashID == nil, !task.isCompleted || closing.contains(task.id),
                  !filters.flagged || task.isFlagged,
                  filters.listID == nil || filters.listID == task.listID,
                  filters.labelID.map({ task.labelIDs.contains($0) }) ?? true,
                  seen.insert(task.id).inserted else { continue }

            if period == .someday {
                guard task.belongsInSomeday(hasSlot: scheduled.contains(task.occurrenceID)),
                      !filters.deadlines || task.deadline != nil else { continue }
                entries.append(Entry(task: task, day: nil, time: nil, due: task.deadline != nil))
                continue
            }
            guard let window else { continue }
            let deadline = task.deadline.map(calendar.startOfDay(for:))
            let due = deadline.map { $0 < window.end && ($0 >= window.start || filters.offset == 0) } ?? false
            let slot = times[task.occurrenceID]
            var dates: [Date] = []
            if let deadline { dates.append(deadline) }
            if !filters.deadlines, !task.isSomeday {
                if let day = task.dueDate { dates.append(day) }
                if let day = task.selectedForDay { dates.append(day) }
            }
            // A real slot also schedules a task previously set aside. It
            // can run across midnight into the first day of the period.
            if let slot { dates.append(max(window.start, slot)) }
            // A missed deadline stays at the front even if the planned
            // day has been moved later. Otherwise use the earliest day in
            // view, carrying older open tasks only into the current period.
            let day: Date
            if let deadline, deadline < window.start, filters.offset == 0 {
                day = deadline
            } else if let first = dates.filter({ $0 >= window.start && $0 < window.end }).min() {
                day = calendar.startOfDay(for: first)
            } else if filters.offset == 0, let earlier = dates.filter({ $0 < window.start }).max() {
                day = calendar.startOfDay(for: earlier)
            } else {
                continue
            }
            let time = [slot, task.includesTime ? task.dueDate : nil].compactMap(\.self)
                .first { calendar.isDate($0, inSameDayAs: day) }
            entries.append(Entry(task: task, day: day, time: time, due: due))
        }
        var slices = buckets
        if !slices.isEmpty {
            for entry in entries {
                guard let day = entry.day, let index = slices.firstIndex(where: {
                    day >= $0.interval.start && day < $0.interval.end
                }) else { continue }
                slices[index].count += 1
            }
        }
        self.slices = slices
        let picked = slices.first { $0.id == filters.slice }
        selected = picked
        filters.slice = picked?.id
        self.filters = filters
        if let picked {
            entries.removeAll { entry in
                guard let day = entry.day else { return true }
                return day < picked.interval.start || day >= picked.interval.end
            }
        }
        count = entries.count
        due = entries.count(where: \.due)
        carried = window.map { span in entries.count { ($0.day ?? span.start) < span.start } } ?? 0

        // The outline is the tie-breaker. On one day, timed tasks go first,
        // then untimed work and finally Tonight.
        if period != .someday {
            entries.sort { left, right in
                if left.day != right.day { return (left.day ?? .distantFuture) < (right.day ?? .distantFuture) }
                if left.task.isEvening != right.task.isEvening { return !left.task.isEvening }
                return (left.time ?? .distantFuture) < (right.time ?? .distantFuture)
            }
        }
        var timing: [UUID: Timing] = [:]
        var grouped: [Section] = []
        var indices: [Section.ID: Int] = [:]
        for entry in entries {
            let key: Section.ID
            if let day = entry.day, let window {
                key = day < window.start ? .earlier : .day(day)
                if day >= window.start {
                    let coversPlan = entry.task.dueDate.map { calendar.isDate($0, inSameDayAs: day) } ?? true
                    timing[entry.task.id] = Timing(day: day, time: entry.time, coversPlannedDay: coversPlan)
                }
            } else {
                key = .someday(entry.task.listID)
            }
            if let index = indices[key] {
                grouped[index].tasks.append(entry.task)
                continue
            }
            let title: String = switch key {
            case .earlier: "Carried over"
            case let .day(date): Self.dayTitle(date, today: today, calendar: calendar)
            case let .someday(id): id.map { library.hierarchy.path(for: $0) } ?? "Someday"
            }
            indices[key] = grouped.count
            grouped.append(Section(id: key, title: title, tasks: [entry.task]))
        }
        self.timing = timing
        sections = grouped
    }

    private static func dateStyle(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
    }

    private static func title(of interval: DateInterval, period: PlanningPeriod, today: Date, calendar: Calendar) -> String {
        if period == .month { return interval.start.formatted(dateStyle(calendar).month(.wide).year()) }
        let end = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
        let intervalStyle = Date.IntervalFormatStyle(locale: calendar.locale ?? .current, calendar: calendar,
                                                     timeZone: calendar.timeZone).day()
        let sameMonth = calendar.isDate(interval.start, equalTo: end, toGranularity: .month)
        let format = intervalStyle.month(sameMonth ? .wide : .abbreviated)
        let thisYear = calendar.isDate(interval.start, equalTo: today, toGranularity: .year)
            && calendar.isDate(end, equalTo: today, toGranularity: .year)
        return (thisYear ? format : format.year()).format(interval.start..<end)
    }

    /// A weekday alone means its next occurrence. Keep the calendar date
    /// full in a date filter’s help text.
    static func dayTitle(_ day: Date, today: Date, calendar: Calendar, spoken: Bool = false) -> String {
        let offset = TaskWhen.dayOffset(from: today, to: day, calendar: calendar)
        let relative: String? = switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        default: nil
        }
        if !spoken, let relative { return relative }
        let weekday = dateStyle(calendar).weekday(.wide)
        if !spoken, (2...7).contains(offset) { return day.formatted(weekday) }
        let style = weekday.month(spoken ? .wide : .abbreviated).day()
        let thisYear = calendar.isDate(day, equalTo: today, toGranularity: .year)
        let date = day.formatted(thisYear ? style : style.year())
        return relative.map { "\($0), \(date)" } ?? date
    }

    private static func slices(in window: DateInterval, period: PlanningPeriod, today: Date, calendar: Calendar) -> [Slice] {
        var result: [Slice] = []
        var start = window.start
        while start < window.end {
            let unit: Calendar.Component = period == .week ? .day : .weekOfYear
            guard let boundary = calendar.dateInterval(of: unit, for: start)?.end, boundary > start else { break }
            let end = min(boundary, window.end)
            let last = calendar.date(byAdding: .day, value: -1, to: end) ?? start
            let interval = DateInterval(start: start, end: end)
            let current = start <= today && today < end
            let spoken = period == .week || last == start ? dayTitle(start, today: today, calendar: calendar, spoken: true)
                : title(of: interval, period: .week, today: today, calendar: calendar)
            let label = period == .week ? dayTitle(start, today: today, calendar: calendar)
                : current ? "This week" : spoken
            result.append(Slice(interval: interval, label: label, spoken: spoken, isCurrent: current))
            start = end
        }
        return result
    }
}
