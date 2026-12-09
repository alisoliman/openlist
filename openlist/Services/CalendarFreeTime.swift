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
    /// How far a later lane of a cascade starts below one that begins with
    /// it, so the earlier one's title stays readable.
    static let cascadeTitleRoom: CGFloat = 18

    /// Where an item in `lane` of `count` overlapping lanes sits in a day
    /// column `width` wide, inside the column's 3pt sides: side by side while
    /// each lane keeps `narrowestLane`, else cascading as Calendar's week
    /// view does, the first at full width and each later one indented over
    /// it, the step shrinking with many lanes so the last keeps
    /// `cascadeMinimumWidth`.
    static func lane(_ lane: Int, of count: Int, in width: CGFloat) -> (x: CGFloat, width: CGFloat, cascades: Bool) {
        guard count > 1 else { return (3, max(0, width - 6), false) }
        if width / CGFloat(count) >= narrowestLane {
            return (width * CGFloat(lane) / CGFloat(count) + 2, max(0, width / CGFloat(count) - 4), false)
        }
        let room = max(0, width - 6 - cascadeMinimumWidth)
        let step = min(cascadeIndent, room / CGFloat(count - 1))
        let indent = step * CGFloat(lane)
        return (3 + indent, max(min(cascadeMinimumWidth, width - 6), width - 6 - indent), true)
    }

    /// Whether a later lane of a cascade begins within `cascadeTitleRoom` of
    /// an earlier lane's start (`earlierTops`), over its title.
    static func startsWithEarlier(top: Double, earlierTops: [Double]) -> Bool {
        earlierTops.contains { abs($0 - top) < Double(cascadeTitleRoom) }
    }

    /// How far down a later lane of a cascade starts, so a title under it
    /// stays readable: `cascadeTitleRoom` when it begins with an earlier
    /// lane, while it's tall enough to give it.
    static func cascadeOffset(top: Double, earlierTops: [Double], height: Double) -> Double {
        guard height > Double(cascadeTitleRoom) * 2, startsWithEarlier(top: top, earlierTops: earlierTops) else { return 0 }
        return Double(cascadeTitleRoom)
    }

    /// Where a later lane that begins with an earlier one but is too short to
    /// start lower sits instead: over the column's right half, beside the
    /// earlier one's title, each lane after it a step further in.
    static func beside(_ lane: Int, in width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let inner = max(0, width - 6)
        let x = min(3 + inner / 2 + cascadeIndent * CGFloat(max(0, lane - 1)), width - 3 - min(inner / 2, 24))
        return (x, max(0, width - 3 - x))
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
