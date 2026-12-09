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
    /// Items in a cascade starting within this of one another start
    /// together: side by side, rather than one over the other's title.
    static let cascadeTitleRoom: CGFloat = 18
    /// The narrowest an item sharing the width with others that start with
    /// it gets; past that, the rest are a "+N" tile.
    static let sharedMinimumWidth: CGFloat = 40
    /// The "+N" tile's width.
    static let overflowWidth: CGFloat = 28
    /// The gap between items side by side.
    static let sharedGap: CGFloat = 2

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
        return (3 + indent, max(0, min(cascadeMinimumWidth, width - 6), width - 6 - indent), true)
    }

    /// An item in a day column, as the overlap layout lanes it.
    struct DayItem: Equatable {
        let id: String
        let top: Double
        let height: Double
        let lane: Int
        let laneCount: Int
    }

    /// Where an item is drawn: `over` when it sits over an earlier lane,
    /// `shared` when it shares the width with items that start with it.
    struct DayFrame: Equatable {
        let x: CGFloat
        let width: CGFloat
        let over: Bool
        let shared: Bool
    }

    /// The "+N" tile for items that start together past what fits side by
    /// side: all of them in lane order, and the ones it stands for.
    struct DayOverflow: Equatable {
        let ids: [String]
        let hidden: [String]
        let x: CGFloat
        let width: CGFloat
        let top: Double
        let height: Double
    }

    /// Where a day column `width` wide draws its items. With room, the lanes
    /// sit side by side; in a narrow day they cascade, each later lane
    /// indented over the one before, except items starting within
    /// `cascadeTitleRoom` of one another, which share the width from the
    /// first one's lane evenly, side by side, as Calendar's week view does,
    /// so no title is covered. Past `sharedMinimumWidth` each, the rest are
    /// a "+N" tile, and have no frame. A later lane of a cascade starts that
    /// far below every earlier one it covers, so it never lands on a title.
    static func day(_ items: [DayItem], width: CGFloat) -> (frames: [String: DayFrame], overflows: [DayOverflow]) {
        var frames: [String: DayFrame] = [:]
        var overflows: [DayOverflow] = []
        let cascades = { (item: DayItem) in item.laneCount > 1 && width / CGFloat(item.laneCount) < narrowestLane }
        for item in items where !cascades(item) {
            let place = lane(item.lane, of: item.laneCount, in: width)
            frames[item.id] = DayFrame(x: place.x, width: place.width, over: false, shared: false)
        }
        // Items start together while each starts within the room of the one
        // before and over at least one of them.
        var bunches: [[DayItem]] = []
        for item in items.filter(cascades).sorted(by: { ($0.top, $0.lane) < ($1.top, $1.lane) }) {
            if let last = bunches.last, let latest = last.last, item.top < latest.top + Double(cascadeTitleRoom),
               last.contains(where: { item.top < $0.top + $0.height }) {
                bunches[bunches.count - 1].append(item)
            } else {
                bunches.append([item])
            }
        }
        for bunch in bunches {
            let members = bunch.sorted { $0.lane < $1.lane }
            let first = members[0]
            let start = lane(first.lane, of: members.map(\.laneCount).max() ?? first.laneCount, in: width)
            guard members.count > 1 else {
                frames[first.id] = DayFrame(x: start.x, width: start.width, over: first.lane > 0, shared: false)
                continue
            }
            let region = max(0, width - 3 - start.x)
            let fits = Int((region + sharedGap) / (sharedMinimumWidth + sharedGap))
            let shown = members.count <= fits ? members.count
                : max(1, Int((region - overflowWidth) / (sharedMinimumWidth + sharedGap)))
            let tile = shown < members.count ? overflowWidth + sharedGap : 0
            let column = max(0, (region - tile - sharedGap * CGFloat(shown - 1)) / CGFloat(shown))
            for (index, item) in members.prefix(shown).enumerated() {
                frames[item.id] = DayFrame(x: start.x + CGFloat(index) * (column + sharedGap), width: column,
                                           over: first.lane > 0, shared: true)
            }
            if shown < members.count {
                let hidden = Array(members.dropFirst(shown))
                let top = hidden.map(\.top).min() ?? first.top
                let bottom = hidden.map { $0.top + $0.height }.max() ?? top
                overflows.append(DayOverflow(ids: members.map(\.id), hidden: hidden.map(\.id),
                                             x: start.x + region - overflowWidth, width: min(overflowWidth, region),
                                             top: top, height: max(18, bottom - top)))
            }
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
