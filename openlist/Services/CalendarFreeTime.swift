//
//  CalendarFreeTime.swift
//  openlist
//
//  The Mac Calendar's sums (MacCalendar): the hours its grid spans, the
//  free time its suggestion card offers ("Free until 14:00"), the working
//  hours its footnote names and the estimates beside Not planned yet.
//

import Foundation

enum CalendarFreeTime {
    /// The free stretch from `now`, past anything busy at that moment, until
    /// the next busy time starts or `dayEnd`; nil when none is left.
    static func window(now: Date, busy: [DateInterval], dayEnd: Date) -> DateInterval? {
        var start = now
        // Busy time going on now, and any running on from it, pushes the start on.
        var moved = true
        while moved {
            moved = false
            for interval in busy where interval.start <= start && interval.end > start {
                start = interval.end
                moved = true
            }
        }
        let next = busy.filter { $0.start > start }.map(\.start).min()
        let end = min(next ?? dayEnd, dayEnd)
        return start < end ? DateInterval(start: start, end: end) : nil
    }

    /// The card's words: "Free until 14:00", or "Free 15:00–16:30" when the
    /// stretch starts later.
    static func label(_ window: DateInterval, now: Date) -> String {
        window.start <= now ? "Free until \(MomentText.clock(window.end))"
            : "Free \(MomentText.clock(window.start))–\(MomentText.clock(window.end))"
    }

    /// The hours the week's grid draws: the working hours of the days shown
    /// and the hour the last one ends in (09:00–17:30 and 09:00–17:00 both
    /// draw 9–18, so the last hour has its row), stretched to anything on the days outside
    /// them and to the hour it is while today shows, so the now line is
    /// never missing. 9–18 when no day has hours.
    static func hourRange(windows: [AvailabilityWindow], items: [(start: Date, end: Date)], now: Date?,
                          calendar: Calendar) -> ClosedRange<Int> {
        var low = windows.map { $0.startMinute / 60 }.min() ?? 9
        var high = windows.map { $0.endMinute / 60 + 1 }.max() ?? 18
        if let now {
            let hour = calendar.component(.hour, from: now)
            low = min(low, hour)
            high = max(high, hour + 1)
        }
        for (start, end) in items {
            low = min(low, calendar.component(.hour, from: start))
            let endHour = calendar.component(.hour, from: end) + (calendar.component(.minute, from: end) > 0 ? 1 : 0)
            high = max(high, calendar.isDate(end, inSameDayAs: start) ? endHour : 24)
        }
        low = max(0, low)
        return low...min(24, max(high, low + 1))
    }

    /// The footnote's "09:00–17:30": the earliest start and latest end of
    /// the week's working hours; nil when there are none.
    static func workingHours(_ profile: AvailabilityProfile) -> String? {
        let windows = profile.weekly.values.flatMap { $0 }
        guard let start = windows.map(\.startMinute).min(), let end = windows.map(\.endMinute).max() else { return nil }
        // NXHours' clock: the end of the day is 24:00, not 00:00.
        return "\(NXHours.clock(start))–\(NXHours.clock(end))"
    }

    /// The narrowest a lane of overlapping items keeps side by side; past
    /// it, they cascade.
    static let narrowestLane: CGFloat = 84
    /// How far each later lane of a cascade sits in from the one before.
    static let cascadeIndent: CGFloat = 12

    /// The least of a cascading item that stays in view, beside its indent.
    static let cascadeMinimumWidth: CGFloat = 56
    /// Items starting within this of the first of them start together: side
    /// by side, rather than one over the other's title.
    static let cascadeTitleRoom: CGFloat = 18
    /// The narrowest a column of items starting together gets; past that,
    /// the rest are a "+N" pill.
    static let sharedMinimumWidth: CGFloat = 40
    /// The "+N" pill's size.
    static let overflowWidth: CGFloat = 28
    static let overflowHeight: CGFloat = 20
    /// The gap between columns.
    static let sharedGap: CGFloat = 2

    /// Where an item in `lane` of `count` overlapping lanes sits in a day
    /// column `width` wide, inside the column's 3pt sides: side by side while
    /// each lane keeps `narrowestLane`, else cascading, each later lane
    /// indented over the one before, the step shrinking with many lanes so
    /// the last keeps `cascadeMinimumWidth`.
    static func lane(_ lane: Int, of count: Int, in width: CGFloat) -> (x: CGFloat, width: CGFloat, cascades: Bool) {
        guard count > 1 else { return (3, max(0, width - 6), false) }
        if width / CGFloat(count) >= narrowestLane {
            return (width * CGFloat(lane) / CGFloat(count) + 2, max(0, width / CGFloat(count) - 4), false)
        }
        let room = max(0, width - 6 - cascadeMinimumWidth)
        let step = min(cascadeIndent, room / CGFloat(count - 1))
        let indent = step * CGFloat(lane)
        return (3 + indent, max(0, min(cascadeMinimumWidth, width - 6), width - 6 - indent), true)
    }

    /// An item in a day column, as the overlap layout lanes it.
    struct DayItem: Equatable {
        let id: String
        let top: Double
        let height: Double
        /// Where its time ends: an item starting there doesn't overlap it.
        let end: Double
        let lane: Int
        let laneCount: Int
        /// Which stays in view first when not all fit: 0 for work going on or
        /// paused and the task with the keyboard, 1 for meetings, 2 for the
        /// other tasks.
        let priority: Int

        init(id: String, top: Double, height: Double, end: Double? = nil, lane: Int, laneCount: Int, priority: Int = 2) {
            self.id = id
            self.top = top
            self.height = height
            self.end = end ?? top + height
            self.lane = lane
            self.laneCount = laneCount
            self.priority = priority
        }
    }

    /// Where an item is drawn: `over` when it cascades over items still
    /// going on, `shared` when it's in a column beside others; `layer`, its
    /// place in the stack, a later start over an earlier one; `reading`,
    /// its place top to bottom and left to right, as VoiceOver reads.
    struct DayFrame: Equatable {
        var x: CGFloat
        var width: CGFloat
        var over = false
        var shared = false
        var layer = 0
        var reading = 0
    }

    /// The "+N" pill at the top of items that start together, for the
    /// columns past what fits: all of them, and the ones it stands for, in
    /// time order.
    struct DayOverflow: Equatable {
        var ids: [String]
        var hidden: [String]
        var x: CGFloat
        var width: CGFloat
        var top: Double
        var height: Double
        var layer = 0
        var reading = 0
    }

    /// Where a day column `width` wide draws its items. With room, the
    /// overlap layout's lanes sit side by side. In a narrow day, items are
    /// packed into columns as they start: items starting within
    /// `cascadeTitleRoom` of the first of them share the width evenly,
    /// side by side, and a later item takes a column whose item has ended;
    /// one starting later while every column is busy cascades, indented
    /// past what's still going on, so it never starts on a title. Past
    /// `sharedMinimumWidth` each, the columns with the work going on, the
    /// task with the keyboard and meetings stay, and the rest are a "+N"
    /// pill; theirs have no frame.
    static func day(_ items: [DayItem], width: CGFloat) -> (frames: [String: DayFrame], overflows: [DayOverflow]) {
        let byTime = { (a: DayItem, b: DayItem) in (a.top, a.lane, a.id) < (b.top, b.lane, b.id) }
        let visual = items.sorted(by: byTime)
        let layer = Dictionary(visual.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var frames: [String: DayFrame] = [:]
        var overflows: [DayOverflow] = []
        let narrow = { (item: DayItem) in item.laneCount > 1 && width / CGFloat(item.laneCount) < narrowestLane }
        for item in visual where !narrow(item) {
            let place = lane(item.lane, of: item.laneCount, in: width)
            frames[item.id] = DayFrame(x: place.x, width: place.width, layer: layer[item.id] ?? 0)
        }

        // A zero-length item still goes on for a point, so two at once don't
        // share one column.
        let reach = { (item: DayItem) in max(item.end, item.top + 1) }
        // The columns in view, by their best item: past `keep`, the rest go
        // in the pill.
        func visible(_ columns: [[DayItem]], region: CGFloat) -> [Int] {
            let fits = Int((region + sharedGap) / (sharedMinimumWidth + sharedGap))
            guard region > 0, columns.count > max(1, fits) else { return Array(columns.indices) }
            let keep = max(1, Int((region - min(overflowWidth, region)) / (sharedMinimumWidth + sharedGap)))
            let best = { (index: Int) in columns[index].map(\.priority).min() ?? 2 }
            return columns.indices.sorted { (best($0), $0) < (best($1), $1) }.prefix(keep).sorted()
        }
        struct Bunch {
            let top: Double
            let depth: Int
            var columns: [[DayItem]]
            /// Once its items have started together, the columns a later
            /// item may take: only ones in view, never one the pill hides.
            var open: [Int]?
        }
        var bunches: [Bunch] = []
        for item in visual where narrow(item) {
            let going = bunches.indices.filter { index in bunches[index].columns.contains { $0.contains { reach($0) > item.top } } }
            if let latest = going.last {
                if item.top < bunches[latest].top + Double(cascadeTitleRoom) {
                    if let free = bunches[latest].columns.firstIndex(where: { ($0.last.map(reach) ?? 0) <= item.top }) {
                        bunches[latest].columns[free].append(item)
                    } else {
                        bunches[latest].columns.append([item])
                    }
                    continue
                }
                // Its columns are settled: those in view at the narrowest
                // its indent could leave it, which the pass below keeps.
                if bunches[latest].open == nil {
                    let region = max(0, width - 6 - cascadeIndent * CGFloat(bunches[latest].depth))
                    bunches[latest].open = visible(bunches[latest].columns, region: region)
                }
                if let free = bunches[latest].open?.first(where: { (bunches[latest].columns[$0].last.map(reach) ?? 0) <= item.top }) {
                    bunches[latest].columns[free].append(item)
                    continue
                }
            }
            let depth = going.map { bunches[$0].depth + 1 }.max() ?? 0
            bunches.append(Bunch(top: item.top, depth: depth, columns: [[item]]))
        }

        let deepest = bunches.map(\.depth).max() ?? 0
        let step = deepest > 0 ? min(cascadeIndent, max(0, width - 6 - cascadeMinimumWidth) / CGFloat(deepest)) : 0
        for bunch in bunches {
            let start = 3 + step * CGFloat(bunch.depth)
            let region = max(0, width - 3 - start)
            let count = bunch.columns.count
            let shown = visible(bunch.columns, region: region)
            let pill: CGFloat = shown.count < count ? min(overflowWidth, region) : 0
            let gaps = sharedGap * CGFloat(shown.count - 1) + (pill > 0 ? sharedGap : 0)
            let column = max(0, (region - pill - gaps) / CGFloat(shown.count))
            for (slot, index) in shown.enumerated() {
                for item in bunch.columns[index] {
                    frames[item.id] = DayFrame(x: start + CGFloat(slot) * (column + sharedGap), width: column,
                                               over: bunch.depth > 0, shared: count > 1, layer: layer[item.id] ?? 0)
                }
            }
            let hidden = bunch.columns.indices.filter { !shown.contains($0) }.flatMap { bunch.columns[$0] }.sorted(by: byTime)
            if !hidden.isEmpty {
                overflows.append(DayOverflow(ids: bunch.columns.joined().sorted(by: byTime).map(\.id), hidden: hidden.map(\.id),
                                             x: start + region - pill, width: pill, top: bunch.top,
                                             height: Double(overflowHeight), layer: items.count + overflows.count))
            }
        }

        // VoiceOver's order: top to bottom, then left to right.
        let tops = Dictionary(items.map { ($0.id, $0.top) }, uniquingKeysWith: { first, _ in first })
        var stops: [(top: Double, x: CGFloat, id: String, pill: Int?)] = frames.map { (tops[$0.key] ?? 0, $0.value.x, $0.key, nil) }
        stops += overflows.indices.map { (overflows[$0].top, overflows[$0].x, "", $0) }
        for (index, stop) in stops.sorted(by: { ($0.top, $0.x, $0.id) < ($1.top, $1.x, $1.id) }).enumerated() {
            if let pill = stop.pill { overflows[pill].reading = index } else { frames[stop.id]?.reading = index }
        }
        return (frames, overflows)
    }

    /// How many title lines a block `height` tall holds inside `padding`
    /// above and below, a line `line` tall: never fewer than one.
    static func titleLines(height: CGFloat, padding: CGFloat, line: CGFloat) -> Int {
        max(1, Int(((height - padding * 2) / line).rounded(.down)))
    }

    /// An estimate as Not planned yet says it: "15 min", "1 h", "1 h 30 min".
    static func estimate(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        guard hours > 0 else { return "\(minutes) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// The page's title: the month most of the days shown fall in, so a
    /// week from Monday 30 November is "December".
    static func month(of days: [Date], calendar: Calendar) -> String {
        let months = days.map { calendar.component(.month, from: $0) }
        let counts = Dictionary(months.map { ($0, 1) }, uniquingKeysWith: +)
        let month = counts.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key ?? 1
        let year = days.first.map { calendar.component(.year, from: $0) } ?? 2026
        let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? .now
        var style = Date.FormatStyle.dateTime.month(.wide)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
