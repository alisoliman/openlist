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

    /// A suggestion for the editable Plan At picker. A manually entered
    /// time only applies to its own day. No time is reserved here.
    static func proposedStart(on day: Date, at time: Date?, windows: [AvailabilityWindow], now: Date,
                              calendar: Calendar) -> Date {
        if let time, time > now, calendar.isDate(time, inSameDayAs: day) { return time }
        if calendar.startOfDay(for: day) > now {
            return CalendarOverlapLayout.time(minute: windows.map(\.startMinute).min() ?? 9 * 60, on: day, calendar: calendar)
        }
        return ReminderPicker.upcoming(nil, now: now, calendar: calendar)
    }

    /// The footnote's "09:00–17:30": the earliest start and latest end of
    /// the week's working hours; nil when there are none.
    static func workingHours(_ profile: AvailabilityProfile) -> String? {
        let windows = profile.weekly.values.flatMap { $0 }
        guard let start = windows.map(\.startMinute).min(), let end = windows.map(\.endMinute).max() else { return nil }
        // NXHours' clock: the end of the day is 24:00, not 00:00.
        return "\(NXHours.clock(start))–\(NXHours.clock(end))"
    }

    /// The narrowest a column of a day gets; past that many, the rest of
    /// the items at a time are "+N" pills.
    static let minimumColumn: CGFloat = 40
    /// The gap between columns.
    static let columnGap: CGFloat = 2
    /// The strip the pills take on the day's right, and the least of it a
    /// day too narrow for that keeps.
    static let pillStrip: CGFloat = 28
    static let narrowestPillStrip: CGFloat = 16
    /// A pill's height, and how close the tops of the items it stands for
    /// are: within this of the first of them.
    static let pillHeight: CGFloat = 18

    /// An item in a day column.
    struct DayItem: Equatable {
        let id: String
        let top: Double
        /// Its drawn height, which a short item's least height may take past its end.
        let height: Double
        /// Where its time ends: an item starting there doesn't overlap it.
        let end: Double
        /// Which takes the first columns: 0 for work going on or paused, 1
        /// for meetings, 2 for tasks.
        let tier: Int
        /// The task with the keyboard or open in its details, brought into
        /// view if it would be hidden.
        let focused: Bool

        init(id: String, top: Double, height: Double, end: Double? = nil, tier: Int = 2, focused: Bool = false) {
            self.id = id
            self.top = top
            self.height = height
            self.end = end ?? top + height
            self.tier = tier
            self.focused = focused
        }

        /// How far down it takes its column: to its end, or what it draws
        /// less its 1pt insets when that's further, and a point at least.
        var reach: Double { max(end, top + height - 2, top + 1) }

        func overlaps(_ other: DayItem) -> Bool { top < other.reach && other.top < reach }
    }

    /// Where an item is drawn: `column` of the `columns` in view in its
    /// cluster, `shared` when it shares the width with another column or a
    /// pill; `layer` and `reading`, its place in the stack and in VoiceOver's
    /// order, top to bottom, left to right.
    struct DayFrame: Equatable {
        var x: CGFloat
        var width: CGFloat
        var column = 0
        var columns = 1
        var shared = false
        var layer = 0
        var reading = 0
    }

    /// A "+N" pill on the day's right, at the top of the first of the
    /// hidden items it stands for, in time order.
    struct DayOverflow: Equatable {
        var hidden: [String]
        var x: CGFloat
        var width: CGFloat
        var top: Double
        var height: Double
        var layer = 0
        var reading = 0
    }

    /// A day's layout: the items drawn, the pills for the rest, and for
    /// each item its column and how many of its cluster's columns show.
    struct DayLayout {
        var frames: [String: DayFrame] = [:]
        var overflows: [DayOverflow] = []
        var columns: [String: Int] = [:]
        var visible: [String: Int] = [:]
    }

    /// Where a day column `width` wide draws its items, as Calendar's week
    /// view does. Items connected by overlapping times form a cluster, and
    /// share its width in equal columns, side by side. Each takes the first
    /// column where nothing overlaps it, the work going on first, then
    /// meetings, then tasks, each by start and the longer first; so a
    /// column's items never overlap, nor do the columns. Past what fits at
    /// `minimumColumn` each beside a strip on the right, the rest of the
    /// columns are hidden, and the strip has a "+N" pill at each of their
    /// items' times, for those starting within `pillHeight` of one another.
    /// A focused item that would be hidden trades places with what it
    /// overlaps in a column in view, and nothing else moves.
    static func day(_ items: [DayItem], width: CGFloat,
                    minimumColumn: CGFloat = CalendarFreeTime.minimumColumn) -> DayLayout {
        var layout = DayLayout()
        let inner = max(0, width - 6)
        let fits = max(1, Int((inner + columnGap) / (minimumColumn + columnGap)))
        let byTime = { (a: DayItem, b: DayItem) in (a.top, -a.reach, a.id) < (b.top, -b.reach, b.id) }
        let sorted = items.sorted(by: byTime)
        let layer = Dictionary(sorted.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })

        // Clusters: items connected by overlap, in time order.
        var clusters: [[DayItem]] = []
        var clusterEnd = -Double.infinity
        for item in sorted {
            if item.top >= clusterEnd || clusters.isEmpty { clusters.append([]) }
            clusters[clusters.count - 1].append(item)
            clusterEnd = clusters[clusters.count - 1].count == 1 ? item.reach : max(clusterEnd, item.reach)
        }

        for (index, cluster) in clusters.enumerated() {
            // First-fit, by tier, then start, then the longer first.
            var columns: [[DayItem]] = []
            for item in cluster.sorted(by: { ($0.tier, $0.top, -$0.reach, $0.id) < ($1.tier, $1.top, -$1.reach, $1.id) }) {
                if let free = columns.firstIndex(where: { !$0.contains(where: item.overlaps) }) {
                    columns[free].append(item)
                } else {
                    columns.append([item])
                }
            }
            let count = columns.count
            let strip: CGFloat
            if count <= fits {
                strip = 0
            } else if fits >= 2 {
                strip = pillStrip
            } else {
                strip = min(pillStrip, max(inner - minimumColumn - columnGap, min(narrowestPillStrip, inner / 2)))
            }
            let room = inner - strip - (strip > 0 ? columnGap : 0)
            let shown = count <= fits ? count : max(1, Int((room + columnGap) / (minimumColumn + columnGap)))
            promote(in: &columns, shown: shown)
            // Bringing a focused task into view can empty every hidden
            // column: then there are no pills, and the columns take the strip.
            let overflowing = columns.dropFirst(shown).contains { !$0.isEmpty }
            let column = max(0, ((overflowing ? room : inner) - columnGap * CGFloat(shown - 1)) / CGFloat(shown))
            for (number, items) in columns.enumerated() {
                for item in items {
                    layout.columns[item.id] = number
                    layout.visible[item.id] = shown
                    guard number < shown else { continue }
                    layout.frames[item.id] = DayFrame(x: 3 + CGFloat(number) * (column + columnGap), width: column,
                                                      column: number, columns: shown, shared: count > 1,
                                                      layer: layer[item.id] ?? 0)
                }
            }
            // Pills at the hidden items' own times, down to where the next cluster starts at most.
            let hidden = columns.dropFirst(shown).joined().sorted(by: byTime)
            let next = index + 1 < clusters.count ? clusters[index + 1][0].top : .infinity
            var groups: [[DayItem]] = []
            for item in hidden {
                if let first = groups.last?.first, item.top < first.top + Double(pillHeight) {
                    groups[groups.count - 1].append(item)
                } else {
                    groups.append([item])
                }
            }
            for group in groups {
                let top = group[0].top
                layout.overflows.append(DayOverflow(hidden: group.map(\.id), x: 3 + inner - strip, width: strip, top: top,
                                                    height: min(Double(pillHeight), next - top),
                                                    layer: items.count + layout.overflows.count))
            }
        }

        // VoiceOver's order: top to bottom, then left to right.
        let tops = Dictionary(items.map { ($0.id, $0.top) }, uniquingKeysWith: { first, _ in first })
        var stops: [(top: Double, x: CGFloat, id: String, pill: Int?)] = layout.frames.map { (tops[$0.key] ?? 0, $0.value.x, $0.key, nil) }
        stops += layout.overflows.indices.map { (layout.overflows[$0].top, layout.overflows[$0].x, "", $0) }
        for (index, stop) in stops.sorted(by: { ($0.top, $0.x, $0.id) < ($1.top, $1.x, $1.id) }).enumerated() {
            if let pill = stop.pill { layout.overflows[pill].reading = index } else { layout.frames[stop.id]?.reading = index }
        }
        return layout
    }

    /// Brings a focused item in a hidden column into view, where it can
    /// trade places with tasks alone: in the last column in view whose items
    /// at its time are tasks that overlap nothing else in its own column, it
    /// takes their place and they take its, then each moves on to a column
    /// in view that's free at its time if there is one. Work and meetings
    /// never give way, and nothing else moves.
    private static func promote(in columns: inout [[DayItem]], shown: Int) {
        guard let hidden = columns.indices.dropFirst(shown).first(where: { columns[$0].contains(where: \.focused) }),
              let focus = columns[hidden].first(where: \.focused) else { return }
        for visible in (0..<shown).reversed() {
            let blocking = columns[visible].filter { $0.overlaps(focus) }
            guard blocking.allSatisfy({ item in
                item.tier == 2 && !columns[hidden].contains { $0.id != focus.id && $0.overlaps(item) }
            }) else { continue }
            let gone = Set(blocking.map(\.id))
            columns[visible] = columns[visible].filter { !gone.contains($0.id) } + [focus]
            columns[hidden] = columns[hidden].filter { $0.id != focus.id }
            for item in blocking {
                if let free = (0..<shown).first(where: { index in !columns[index].contains(where: item.overlaps) }) {
                    columns[free].append(item)
                } else {
                    columns[hidden].append(item)
                }
            }
            return
        }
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

    /// The month containing the most visible days. Keep its year too, so
    /// a week straddling New Year opens the right January in Upcoming.
    private static func headingMonth(_ days: [Date], calendar: Calendar) -> Date? {
        let starts = days.compactMap { calendar.dateInterval(of: .month, for: $0)?.start }
        let counts = Dictionary(starts.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }

    /// Upcoming browses from the current month onwards.
    static func upcomingMonth(of days: [Date], now: Date, calendar: Calendar) -> Int? {
        guard let target = headingMonth(days, calendar: calendar),
              let current = calendar.dateInterval(of: .month, for: now)?.start, target >= current else { return nil }
        return calendar.dateComponents([.month], from: current, to: target).month
    }

    static func month(of days: [Date], calendar: Calendar) -> String {
        guard let date = headingMonth(days, calendar: calendar) else { return "" }
        var style = Date.FormatStyle.dateTime.month(.wide)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
