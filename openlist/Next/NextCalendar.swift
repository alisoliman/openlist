//
//  NextCalendar.swift
//  openlist
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NextCalendarScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library

    var body: some View {
        let workbench = env.workbench
        let days = workbench.calendarDays
        // The tasks on show, the blocks in time order and then Not planned
        // yet, for J/K, Return and the row keys, as any screen's rows.
        NXPage(measure: nil, rowIDs: rowIDs(days: days)) {
            // The range comes from the timeline's date, so a screen left open
            // overnight moves to the new day with its header, from whatever
            // range it was stepped or planned to the day before.
            TimelineView(.everyMinute) { context in
                // Week is the settings week around today, as Plan searches it,
                // or around the day stepped to or planned on.
                let calendar = env.settings.calendar
                let dates = CalendarWeek.days(count: days, from: workbench.calendarStart(now: context.now), calendar: calendar)
                let controls = HStack(spacing: 10) {
                    NXCalendarStepper(dates: dates, now: context.now, calendar: calendar)
                    // The range re-renders at once, as the design's.
                    NXSegmented(options: [(1, "Day"), (3, "3 days"), (7, "Week")], selection: days) { workbench.calendarDays = $0 }
                }
                VStack(alignment: .leading, spacing: 0) {
                    // The range control trails the title, wrapping under it as
                    // every header's controls do.
                    header(dates) { controls }
                    NXCalendarBody(dates: dates, now: context.now)
                        .padding(.top, 18)
                }
            }
        }
        .onAppear(perform: chooseRange)
    }

    /// Week, unless everything on this week's calendar is today's: then
    /// today and the two days after it, where today's sessions and meetings
    /// have the room to read whole instead of seven columns of six empty
    /// days. Chosen once a launch, as the Calendar first opens, and never
    /// over a day stepped or planned to; a range picked by hand stays.
    private func chooseRange() {
        let workbench = env.workbench
        guard !workbench.calendarRangeChosen else { return }
        workbench.calendarRangeChosen = true
        let now = Date.now, calendar = env.settings.calendar
        guard workbench.calendarDays == 7, calendar.isDate(workbench.calendarStart(now: now), inSameDayAs: now) else { return }
        let week = CalendarWeek.span(from: now, calendar: calendar)
        let starts = env.calendar.visibleBlocks.filter { $0.end > week.start && $0.start < week.end }.map(\.start)
            + env.calendar.externalCalendars.busyTimes(in: week).filter { !$0.isAllDayHold }.map(\.start)
        guard !starts.isEmpty, starts.allSatisfy({ calendar.isDate($0, inSameDayAs: now) }) else { return }
        // At once, as the range control's own change re-renders.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { workbench.calendarDays = 3 }
    }

    private func header<Trailing: View>(_ dates: [Date], @ViewBuilder trailing: @escaping () -> Trailing) -> some View {
        NXScreenHeader(tile: .icon("calendar"), place: .straw, title: "Calendar", subtitle: Self.rangeText(dates), trailing: trailing)
    }

    /// Each task once, at its first block in the days on show, then the
    /// tasks waiting for one.
    private func rowIDs(days: Int) -> [UUID] {
        let now = Date.now
        let calendar = env.settings.calendar
        let dates = CalendarWeek.days(count: days, from: env.workbench.calendarStart(now: now), calendar: calendar)
        guard let first = dates.first, let last = dates.last,
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return [] }
        let start = calendar.startOfDay(for: first)
        var seen = Set<UUID>()
        let blocks = env.calendar.visibleBlocks.filter { $0.end > start && $0.start < end }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .map(\.taskID).filter { seen.insert($0).inserted }
        let waiting = NXUnplannedColumn.tasks(library: library, workbench: env.workbench, now: now, calendar: calendar)
            .map(\.id).filter { seen.insert($0).inserted }
        return blocks + waiting
    }

    static func rangeText(_ dates: [Date]) -> String {
        guard let first = dates.first, let last = dates.last else { return "" }
        if dates.count == 1 { return first.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        // The locale orders day and month, and drops a shared month once. The
        // dash gets the design's plain spaces, not the formatter's thin ones.
        return (first..<last).formatted(.interval.day().month(.wide)).replacingOccurrences(of: "\u{2009}", with: " ")
    }
}

/// Steps the Calendar's range on or back a day, three days or a week at a
/// time, and back to the one around today. A native extra: Plan goes on into
/// the next week once this one has no hours left, which the design's week,
/// always around a Wednesday, never needs.
private struct NXCalendarStepper: View {
    @Environment(AppEnvironment.self) private var env
    let dates: [Date]
    let now: Date
    let calendar: Calendar

    var body: some View {
        let showsToday = dates.contains { calendar.isDate($0, inSameDayAs: now) }
        // As tall as the range switch beside it, 28pt: each button is 6 + 12 + 6,
        // its Today in the switch's 500 12/1 box.
        HStack(spacing: 2) {
            step(-1)
            if !showsToday {
                Button { move(to: nil) } label: {
                    Text("Today").font(.system(size: NXType.callout, weight: .medium))
                        .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                }
                .buttonStyle(buttonStyle(horizontal: 9))
            }
            step(1)
        }
        .padding(2)
        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// Named as View ▸ Previous and Next name the same step.
    private func step(_ direction: Int) -> some View {
        let label = (direction < 0 ? "Previous " : "Next ") + env.workbench.calendarRangeName
        return Button { env.workbench.stepCalendar(by: direction, now: now) } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: NXType.caption, weight: .semibold))
                .frame(width: 12, height: 12)
        }
        .buttonStyle(buttonStyle(horizontal: 6))
        .help(label)
        .accessibilityLabel(label)
    }

    private func buttonStyle(horizontal: CGFloat) -> NXHoverButtonStyle {
        NXHoverButtonStyle(hover: NX.ink(0.08), radius: 7, padding: EdgeInsets(top: 6, leading: horizontal, bottom: 6, trailing: horizontal),
                           foreground: NX.textTertiary, hoverForeground: NX.ink)
    }

    /// Moves the range at once, its Today button with it, as the design's
    /// range re-renders.
    private func move(to anchor: Date?) { env.workbench.calendarAnchor = anchor }
}

private enum NXCal {
    /// An estimate as the calendar's cards say it: "30 min", "1h 30m".
    static func estimate(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) min" : NXFormat.minutes(minutes) }

    static let hourHeight: CGFloat = 40
    nonisolated static let gutter: CGFloat = 52
    nonisolated static let minColumn: CGFloat = 92
    /// Narrower than this, a block in a column under 100pt, its title takes
    /// the checkbox's room and the list's colour runs down its leading edge.
    static let compactBlock: CGFloat = 94
    /// Blocks' and meetings' 11/1.25 titles and 10/1.3 time and state
    /// lines, as the Today schedule's, over SwiftUI's 14 and 13pt lines:
    /// the titles 0.25pt tighter, half of it above the first line and
    /// below the last, and the times right on SwiftUI's line.
    static let titleLeading = NXType.caption * 1.25 - NX.lineHeight(NXType.caption)
    static let timeLeading = NXType.micro * 1.3 - NX.lineHeight(NXType.micro)

    /// How many title lines a meeting or block `height` tall has room for
    /// above its time line, inside its 3pt padding; nil when it has room for
    /// only one line, which then holds the title and its start.
    static func titleLines(height: CGFloat) -> Int? {
        let title = NXType.caption * 1.25, time = NXType.micro * 1.3
        let room = height - 6 - time - 1
        guard room >= title else { return nil }
        return max(1, Int((room / title).rounded(.down)))
    }

    /// Two title lines inside a block's 3pt padding, the height a short
    /// block grows to for a title one line cuts short.
    static let twoLines: CGFloat = (6 + 2 * NXType.caption * 1.25).rounded(.up)

    /// How many title lines the slot holds with its time line given up:
    /// where a one-line title would be cut short over its time, the title
    /// takes the time's room and the time stays under the pointer and with
    /// VoiceOver, so "Design review" reads whole in a week's narrow column.
    static func bareTitleLines(height: CGFloat) -> Int {
        max(1, Int(((height - 6) / (NXType.caption * 1.25)).rounded(.down)))
    }

    /// A short meeting's or block's one line: "Team standup · 09:30", or,
    /// where the column can't hold both, the title alone, cut at its tail
    /// only if it can't fit by itself either.
    static func oneLine(_ title: String, start: Date, color: Color? = nil) -> some View {
        let time = Text(" · \(NXFormat.clock(start))").font(.system(size: NXType.micro, weight: .medium))
            .foregroundStyle(color ?? NX.textTertiary)
        let name = Text(title).font(.system(size: NXType.caption, weight: .semibold))
        return ViewThatFits(in: .horizontal) {
            Text("\(name)\(time)").lineLimit(1).fixedSize()
            name.lineLimit(1).truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NXCalendarBody: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let dates: [Date]
    let now: Date
    @State private var meetings = NXCalendarMeetings()
    @State private var drag = NXCalendarDrag()

    var body: some View {
        let range = hourRange
        VStack(alignment: .leading, spacing: 12) {
            if let current = plannedNow, let task = env.store.block(id: current.taskID) {
                banner(current, task: task)
            }
            NXCalendarColumns(days: dates.count) {
                grid(range)
                NXUnplannedColumn(now: now)
            }
        }
        .environment(drag)
    }

    /// 8–21 by default, stretched to fit anything scheduled outside it, and
    /// to the hour it is while today shows, so the now line is never missing.
    private var hourRange: ClosedRange<Int> {
        let cal = Calendar.current
        var low = 8
        var high = 21
        if dates.contains(where: { cal.isDate($0, inSameDayAs: now) }) {
            let hour = cal.component(.hour, from: now)
            low = min(low, hour)
            high = max(high, hour + 1)
        }
        let visible = blocks.map { ($0.start, $0.end) } + events.map { ($0.start, $0.end) }
        for (start, end) in visible {
            low = min(low, cal.component(.hour, from: start))
            let endHour = cal.component(.hour, from: end) + (cal.component(.minute, from: end) > 0 ? 1 : 0)
            high = max(high, cal.isDate(end, inSameDayAs: start) ? endHour : 24)
        }
        return max(0, low)...min(24, max(high, low + 1))
    }

    /// A day's header opens that day on its own.
    private func showDay(_ date: Date) {
        let workbench = env.workbench
        workbench.calendarDays = 1
        workbench.revealOnCalendar(date)
    }

    private var span: DateInterval? {
        guard let first = dates.first, let last = dates.last,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return nil }
        return DateInterval(start: first, end: end)
    }

    private var blocks: [PlannedBlock] {
        guard let span else { return [] }
        return env.calendar.visibleBlocks.filter { $0.end > span.start && $0.start < span.end }
    }

    /// Busy time in the days shown, earlier ones and weeks stepped to
    /// included, where the planner's own range, from today, doesn't reach.
    private var busy: [FixedBusyTime] {
        guard let span else { return [] }
        return meetings.busyTimes(in: span, from: env.calendar.externalCalendars)
    }

    private var events: [FixedBusyTime] {
        busy.filter { !$0.isAllDayHold }
    }

    /// Holds of 20 hours or more, like Out of office: no meeting to draw, but
    /// Plan keeps clear of them, so the day's header names them.
    private var holds: [FixedBusyTime] {
        busy.filter(\.isAllDayHold)
    }

    /// The slot running now, with nothing to work on in hand: the design's
    /// banner hides while there's work, running or paused.
    private var plannedNow: PlannedBlock? {
        guard env.workbench.workTask == nil else { return nil }
        return env.calendar.visibleBlocks.first { block in
            guard !block.isCompleted, block.start <= now, now < block.end,
                  let task = env.store.block(id: block.taskID) else { return false }
            return !task.isCompleted && task.trashID == nil && env.workbench.closing[task.id] == nil
        }
    }

    private func banner(_ block: PlannedBlock, task: Block) -> some View {
        // The texts' exact 11/1, 13/1.2 and 12/1 lines, raised by half what
        // they trim off SwiftUI's so the ink sits where CSS centres it, and
        // Start's line-height 1 box, so the banner is its 48pt, 10 + 28 + 10,
        // until a text wraps.
        let titleLine = 13 * 1.2
        let time = "\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))"
        // The design's flex row: the title wraps first, then the label and
        // time, none inside a word; Start keeps to the trailing edge.
        return NXFlexRow(spacing: 12) {
            NXBreathingDot(color: style.accentMark, size: 8)
            Text("Planned now")
                .font(.system(size: NXType.caption, weight: .semibold))
                .kerning(0.66)
                .textCase(.uppercase)
                .foregroundStyle(NX.textTertiary)
                .lineHeight(.exact(points: NXType.caption))
                .offset(y: (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
                .nxWordFloor(NX.wordFloor("PLANNED NOW", size: NXType.caption, weight: .semibold, kerning: 0.66))
                .layoutPriority(1)
            Text(task.displayTitle)
                .font(.system(size: NXType.body, weight: .semibold))
                .foregroundStyle(NX.ink)
                .lineHeight(.exact(points: titleLine))
                .offset(y: (titleLine - NX.lineHeight(NXType.body)) / 2)
                .nxWordFloor(NX.wordFloor(task.displayTitle, size: NXType.body, weight: .semibold))
            Text(time)
                .font(.system(size: NXType.callout, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .lineHeight(.exact(points: NXType.callout))
                .offset(y: (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                .nxWordFloor(NX.wordFloor(time, size: NXType.callout, weight: .medium))
                .layoutPriority(1)
            Button { env.workbench.startWork(task.id) } label: {
                // The design's 14pt icon box, whatever the symbol's height,
                // so the button is its 28pt: 7 + 14 + 7.
                HStack(spacing: 5) {
                    Image(systemName: "play.fill").font(.system(size: NXType.caption))
                        .frame(height: 14)
                    Text("Start").font(.system(size: NXType.callout, weight: .semibold))
                        .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                }
            }
            .buttonStyle(NXHoverButtonStyle(hover: style.accentHover, rest: style.accent, radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12),
                                            foreground: style.onAccent, hoverForeground: style.onAccent))
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 12))
        .background(NX.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(NX.ink(0.1), lineWidth: 1))
        .modifier(NXLiftIn(animation: NX.cssEase(260)))
    }

    private func grid(_ range: ClosedRange<Int>) -> some View {
        let minWidth = NXCal.gutter + CGFloat(dates.count) * NXCal.minColumn
        return ScrollView(.horizontal) {
            // Days share the card's width down to their minimum, then the card scrolls.
            columns(range).containerRelativeFrame(.horizontal) { length, _ in max(length, minWidth) }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background(NX.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 12, style: .continuous), NX.ink(0.12)))
        // A new hour range re-lays the grid at once, as the design's range
        // re-renders, whatever change brought it.
        .transaction(value: range) { $0.animation = nil }
    }

    private func columns(_ range: ClosedRange<Int>) -> some View {
        let height = CGFloat(range.upperBound - range.lowerBound) * NXCal.hourHeight
        let cal = Calendar.current
        let blocksByDay = Dictionary(grouping: blocks) { cal.startOfDay(for: $0.start) }
        let eventsByDay = Dictionary(grouping: events) { cal.startOfDay(for: $0.start) }
        let holds = self.holds
        // Each task's first block, which the page scrolls to as its row takes the focus.
        var seen = Set<UUID>()
        let anchors = Set(blocks.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .filter { seen.insert($0.taskID).inserted }.map(\.id))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: NXCal.gutter, height: 1)
                ForEach(dates, id: \.self) { date in
                    let day = cal.startOfDay(for: date)
                    let next = cal.date(byAdding: .day, value: 1, to: day) ?? day
                    NXDayHead(date: date, now: now, load: Self.hours(blocksByDay[day] ?? [], eventsByDay[day] ?? []),
                              holds: holds.filter { $0.end > day && $0.start < next }, reservesHold: !holds.isEmpty,
                              open: dates.count > 1 ? { showDay(date) } : nil)
                }
            }
            .overlay(alignment: .bottom) { NXHairline(NX.ink(0.09)) }
            HStack(alignment: .top, spacing: 0) {
                NXHourGutter(range: range, now: now, showsNow: dates.contains { cal.isDate($0, inSameDayAs: now) })
                    .frame(width: NXCal.gutter, height: height)
                ForEach(dates, id: \.self) { date in
                    let day = cal.startOfDay(for: date)
                    NXDayColumn(date: date, now: now, range: range,
                                blocks: blocksByDay[day] ?? [], events: eventsByDay[day] ?? [], anchors: anchors)
                        .frame(minWidth: NXCal.minColumn, maxWidth: .infinity)
                        .frame(height: height)
                }
            }
        }
    }

    /// Booked hours in one day's blocks and events.
    private static func hours(_ blocks: [PlannedBlock], _ events: [FixedBusyTime]) -> Double {
        let seconds = blocks.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            + events.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        return seconds / 3600
    }
}

/// The days' busy time, read again only when the days or the calendars change.
private final class NXCalendarMeetings {
    private var key: [Double] = []
    private var busy: [FixedBusyTime] = []

    func busyTimes(in span: DateInterval, from source: ExternalCalendarSource) -> [FixedBusyTime] {
        let key = [span.start.timeIntervalSinceReferenceDate, span.end.timeIntervalSinceReferenceDate, Double(source.revision)]
        if key != self.key {
            self.key = key
            busy = source.busyTimes(in: span)
        }
        return busy
    }
}

/// The grid (basis 640, or what its days need at their narrowest, so a
/// week never scrolls a day out of sight beside the tray) and the tray
/// (basis 236) side by side, sharing any extra width equally; once both
/// don't fit, each takes a full-width line.
private struct NXCalendarColumns: Layout {
    let days: Int
    private var grid: CGFloat { max(640, NXCal.gutter + CGFloat(days) * NXCal.minColumn) }
    private let tray: CGFloat = 236
    private let spacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let width = width.flatMap { $0.isFinite ? $0 : nil } ?? grid + spacing + tray
        func height(_ index: Int, _ width: CGFloat) -> CGFloat {
            subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        if width >= grid + spacing + tray {
            let extra = (width - grid - spacing - tray) / 2
            return [CGRect(x: 0, y: 0, width: grid + extra, height: height(0, grid + extra)),
                    CGRect(x: grid + extra + spacing, y: 0, width: tray + extra, height: height(1, tray + extra))]
        }
        let top = height(0, width)
        return [CGRect(x: 0, y: 0, width: width, height: top),
                CGRect(x: 0, y: top + spacing, width: width, height: height(1, width))]
    }
}

private struct NXDayHead: View {
    @Environment(\.nextStyle) private var style
    let date: Date
    let now: Date
    let load: Double
    /// The day's all-day holds, and whether any day shown has one, so every
    /// header keeps the same height.
    let holds: [FixedBusyTime]
    let reservesHold: Bool
    /// Opens the day in Day view; nil in Day view itself.
    var open: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        let cal = Calendar.current
        let isToday = cal.isDate(date, inSameDayAs: now)
        let weekend = cal.isDateInWeekend(date)
        // Each label takes the design's line-height 1 box, so the head is its
        // 48pt: 9 + 10 + 4 + 17 + 8.
        VStack(alignment: .leading, spacing: 4) {
            Text(isToday ? "Today" : date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(size: NXType.micro, weight: .semibold))
                .kerning(0.4)
                .textCase(.uppercase)
                .foregroundStyle(isToday ? style.accentText : NX.textTertiary)
                .lineLimit(1)
                .padding(.vertical, (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
            // The design's grid aligns the date and the load at the foot of their boxes.
            HStack(alignment: .bottom, spacing: 4) {
                // Today's date sits on the accent, as the iPad's day strip
                // marks it; the pill reaches past its box, so the head keeps
                // its height.
                Text("\(cal.component(.day, from: date))")
                    .font(.system(size: NXType.title, weight: isToday ? .semibold : .medium))
                    .monospacedDigit()
                    // Two digits stay on one line beside the day's load.
                    .fixedSize()
                    .foregroundStyle(isToday ? style.onAccent : weekend ? NX.textTertiary : NX.ink)
                    .padding(.vertical, (NXType.title - NX.lineHeight(NXType.title)) / 2)
                    .padding(.horizontal, isToday ? 6 : 0)
                    .background {
                        if isToday { Capsule().fill(style.accent).padding(.vertical, -3) }
                    }
                Spacer(minLength: 0)
                if load > 0 {
                    // Said as what it is where the column has room, "1.8h
                    // booked", and as the figure alone where it hasn't.
                    let hours = Self.hours(load)
                    ViewThatFits(in: .horizontal) {
                        loadText("\(hours) booked")
                        // A clock says it's time when "booked" has no room.
                        HStack(spacing: 2) {
                            Image(systemName: "clock")
                                .font(.system(size: NXType.micro, weight: .medium))
                                .foregroundStyle(NX.textTertiary)
                            loadText(hours)
                        }
                        loadText(hours)
                    }
                    .accessibilityLabel("\(hours) booked")
                }
            }
            if reservesHold {
                hold.frame(height: 16)
            }
        }
        .padding(EdgeInsets(top: 9, leading: 9, bottom: 8, trailing: 9))
        .frame(minWidth: NXCal.minColumn, maxWidth: .infinity, alignment: .leading)
        .background(open != nil && hovering ? NX.ink(0.035) : .clear)
        .animation(NX.cssEase(hovering ? 60 : 140), value: hovering)
        .overlay(alignment: .leading) { NXHairline(NX.ink(0.07), axis: .vertical) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { open?() }
        .nxHelp(open == nil ? (load > 0 ? "\(Self.hours(load)) booked" : nil)
                : "Show \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))) on its own"
                    + (load > 0 ? " · \(Self.hours(load)) booked" : ""))
        .accessibilityElement(children: .combine)
        .modifier(NXPressable(action: open))
    }

    /// Whole hours plain, anything else to a tenth, and never 0h for a day
    /// that has something in it.
    static func hours(_ load: Double) -> String {
        abs(load - load.rounded()) > 0.001 ? String(format: "%.1fh", max(0.1, (load * 10).rounded() / 10)) : "\(Int(load.rounded()))h"
    }

    private func loadText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: NXType.micro, weight: .medium))
            .foregroundStyle(NX.textTertiary)
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
    }

    @ViewBuilder private var hold: some View {
        let names = holds.map { $0.title.isEmpty ? "Busy" : $0.title }
        if let first = names.first {
            Text(names.count > 1 ? "\(first) +\(names.count - 1)" : first)
                .font(.system(size: NXType.micro, weight: .semibold))
                .foregroundStyle(NX.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .help(names.joined(separator: ", "))
                .accessibilityLabel(names.joined(separator: ", ") + ", all day")
        } else {
            Color.clear
        }
    }
}

private struct NXHourGutter: View {
    let range: ClosedRange<Int>
    let now: Date
    let showsNow: Bool

    var body: some View {
        let nowY = showsNow ? NXDayColumn.offset(of: now, range: range) : nil
        ZStack(alignment: .topTrailing) {
            ForEach(Array(range.dropFirst().dropLast()), id: \.self) { hour in
                let y = CGFloat(hour - range.lowerBound) * NXCal.hourHeight
                // The design's 500 10/1 box (SF Mono has SF's line), so the
                // label sits where the design's top puts it on its hour line.
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: NXType.micro, weight: .medium).monospacedDigit())
                    .foregroundStyle(NX.textTertiary)
                    .padding(.vertical, (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
                    .padding(.trailing, 8)
                    .offset(y: y - 6)
                    // A label the now pill sits on gives way to it, as on Today.
                    .opacity(nowY.map { abs($0 - y) < 14 } == true ? 0 : 1)
            }
            if let y = nowY {
                // 600 10/1 in its 2pt padding: a 14pt pill.
                Text(NXFormat.clock(now))
                    .font(.system(size: NXType.micro, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.vertical, (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 4)
                    .background(NX.red, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(.trailing, 4)
                    .offset(y: y - 7)
                    .zIndex(6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

private struct NXDayColumn: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(\.displayScale) private var displayScale
    let date: Date
    let now: Date
    let range: ClosedRange<Int>
    let blocks: [PlannedBlock]
    let events: [FixedBusyTime]
    /// The blocks named for their task, which the page scrolls to.
    let anchors: Set<String>

    static func offset(of time: Date, range: ClosedRange<Int>) -> CGFloat? {
        let cal = Calendar.current
        let hours = Double(cal.component(.hour, from: time)) + Double(cal.component(.minute, from: time)) / 60
        guard hours >= Double(range.lowerBound), hours <= Double(range.upperBound) else { return nil }
        return CGFloat(hours - Double(range.lowerBound)) * NXCal.hourHeight
    }

    /// Where `time` falls, by the clock as the hour labels and the now line
    /// are, so nothing drifts an hour off them on a day the clocks change.
    private func top(_ time: Date) -> CGFloat {
        let hours = CalendarOverlapLayout.hours(time, on: date, calendar: .current)
        return CGFloat(min(max(hours, Double(range.lowerBound)), Double(range.upperBound)) - Double(range.lowerBound)) * NXCal.hourHeight
    }

    var body: some View {
        let cal = Calendar.current
        let isToday = cal.isDate(date, inSameDayAs: now)
        let isPast = date < cal.startOfDay(for: now)
        let weekend = cal.isDateInWeekend(date)
        let layout = arrange()
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                (weekend ? NX.ink(0.015) : Color.clear)
                ForEach(1..<(range.upperBound - range.lowerBound), id: \.self) { index in
                    // Just above the hour, on whole pixels, so a 1x screen shows it too.
                    NXHairline(NX.ink(0.06))
                        .offset(y: CGFloat(index) * NXCal.hourHeight - 1 / displayScale)
                }
                ForEach(Array(breaks.enumerated()), id: \.offset) { _, window in
                    NXHatch()
                        .fill(NX.ink(0.035))
                        .frame(height: max(0, top(window.end) - top(window.start)))
                        .clipped()
                        .offset(y: top(window.start))
                }
                if isPast {
                    NX.ink(0.022)
                } else if isToday {
                    // After the last hour, the whole of today has gone by.
                    NX.ink(0.022).frame(height: Self.offset(of: now, range: range)
                        ?? (cal.component(.hour, from: now) >= range.upperBound ? geo.size.height : 0))
                }

                ForEach(events) { event in
                    if let slot = layout[event.id] {
                        eventView(event, height: slot.height)
                            .frame(width: width(slot, geo.size.width), height: slot.height)
                            .offset(x: x(slot, geo.size.width), y: slot.top)
                            .zIndex(1)
                    }
                }
                ForEach(blocks) { block in
                    if let slot = layout[block.id] {
                        let compact = width(slot, geo.size.width) < NXCal.compactBlock
                        let height = grown(block, slot, layout: layout, width: width(slot, geo.size.width),
                                           compact: compact, columnHeight: geo.size.height) ?? slot.height
                        NXCalendarBlock(block: block, now: now, height: height, isToday: isToday, isPastDay: isPast,
                                        compact: compact)
                            .frame(width: width(slot, geo.size.width), height: height)
                            .offset(x: x(slot, geo.size.width), y: slot.top)
                            .zIndex(2)
                            .id(anchors.contains(block.id) ? AnyHashable(block.taskID) : AnyHashable(block.id))
                    }
                }

                if let target = drag.target, cal.isDate(target.day, inSameDayAs: date) {
                    NXDropGhost(target: target)
                        .frame(width: max(0, geo.size.width - 6), height: max(18, top(target.end) - top(target.start) - 2))
                        .offset(x: 3, y: top(target.start) + 1)
                        .animation(NX.cssEase(90), value: target)
                        .zIndex(4)
                }

                if isToday, let y = Self.offset(of: now, range: range) {
                    // From the time down, as the design's: the line starts where
                    // today's shading ends. It runs between the day's meetings
                    // and sessions, not through their words, as Today's
                    // schedule's does; its dot, 0.5pt above its middle, stays on top.
                    Rectangle().fill(NX.red)
                        .frame(height: 2)
                        .offset(y: y)
                        .allowsHitTesting(false)
                        .zIndex(0.5)
                    Circle().fill(NX.red).frame(width: 8, height: 8)
                        .offset(x: -4, y: y - 3.5)
                        .allowsHitTesting(false)
                        .zIndex(5)
                }
            }
            // Nor does a new hour range play the 420ms below: blocks, meetings,
            // breaks and the now line move at once, in line with the hour labels.
            .transaction(value: range) { $0.animation = nil }
            // The design's 420ms top and height, whatever the Motion setting.
            .animation(NX.ease(420), value: layout.mapValues { [$0.top, $0.height, Double($0.lane), Double($0.laneCount)] })
        }
        .overlay(alignment: .leading) { NXHairline(NX.ink(0.07), axis: .vertical) }
        .onDrop(of: [NXCalendarDrag.type], delegate: NXDayDrop(date: date, range: range, drag: drag, workbench: env.workbench,
                                                               session: env.navigator.blockDragSessionID))
    }

    private func x(_ slot: CalendarOverlapLayout.Placement, _ width: CGFloat) -> CGFloat {
        slot.laneCount > 1 ? width * CGFloat(slot.lane) / CGFloat(slot.laneCount) + 2 : 3
    }

    private func width(_ slot: CalendarOverlapLayout.Placement, _ width: CGFloat) -> CGFloat {
        max(0, slot.laneCount > 1 ? width / CGFloat(slot.laneCount) - 4 : width - 6)
    }

    /// A block too short for a second line whose title its one line cuts
    /// short ("Write interview feedback for…") takes two lines' height,
    /// drawn on past its end into free time below, never over the next thing
    /// on the column; its time stays under the pointer and with VoiceOver.
    /// Nil where the title fits or there's no room for it.
    private func grown(_ block: PlannedBlock, _ slot: CalendarOverlapLayout.Placement,
                       layout: [String: CalendarOverlapLayout.Placement], width: CGFloat, compact: Bool,
                       columnHeight: CGFloat) -> CGFloat? {
        guard slot.height < NXCal.twoLines else { return nil }
        let title = env.store.block(id: block.taskID)?.displayTitle ?? block.titleSnapshot ?? "Task"
        let font = NSFont.systemFont(ofSize: NXType.caption, weight: .semibold)
        // The block's padding, and its checkbox and gap unless it's compact.
        let room = width - (compact ? 11 : 29)
        guard (title as NSString).size(withAttributes: [.font: font]).width > room else { return nil }
        let next = layout.values.filter { $0.id != slot.id && $0.top > slot.top + 0.5 }.map(\.top).min()
        let free = (next.map { CGFloat($0) } ?? columnHeight) - CGFloat(slot.top) - 2
        return free >= NXCal.twoLines ? NXCal.twoLines : nil
    }

    /// Lanes over the items' times, as the design's: one starting when another
    /// ends keeps the full width, drawn over what a minimum height put past
    /// that end. Recorded work away from any slot keeps its whole box.
    private func arrange() -> [String: CalendarOverlapLayout.Placement] {
        let y = { (time: Date) in Double(top(time)) }
        let items = events.map { CalendarOverlapLayout.Item.event($0, y: y) }
            + blocks.map { CalendarOverlapLayout.Item.block($0, y: y) }
        let placements = CalendarOverlapLayout.arrange(items)
        return Dictionary(placements.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Break windows (lunch) from the work hours, where the planner has them:
    /// a date override's when it sets them, else the weekday's. On the clock,
    /// as the planner keeps clear of them.
    private var breaks: [(start: Date, end: Date)] {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        return env.calendar.preferences.profile(for: .work).breaks(on: day, calendar: cal).map {
            (CalendarOverlapLayout.time(minute: $0.startMinute, on: day, calendar: cal),
             CalendarOverlapLayout.time(minute: $0.endMinute, on: day, calendar: cal))
        }
    }

    private func eventView(_ event: FixedBusyTime, height: CGFloat) -> some View {
        let title = event.title.isEmpty ? "Busy" : event.title
        let span = "\(NXFormat.clock(event.start))–\(NXFormat.clock(event.end))"
        let name = Text(title).font(.system(size: NXType.caption, weight: .semibold))
        let time = Text(span)
            .font(.system(size: NXType.micro, weight: .medium))
            .foregroundStyle(NX.textTertiary)
            .lineLimit(1)
            .lineSpacing(NXCal.timeLeading)
            .padding(.vertical, NXCal.timeLeading / 2)
        return VStack(alignment: .leading, spacing: 1) {
            if let lines = NXCal.titleLines(height: height), lines == 1, NXCal.bareTitleLines(height: height) > 1 {
                // Its whole title over its time where one line holds it;
                // otherwise the title on two lines and the time under the
                // pointer, as a narrow week column needs.
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 1) {
                        name.lineLimit(1).fixedSize()
                            .lineSpacing(NXCal.titleLeading)
                            .padding(.vertical, NXCal.titleLeading / 2)
                        time
                    }
                    name.lineLimit(NXCal.bareTitleLines(height: height))
                        .truncationMode(.tail)
                        .lineSpacing(NXCal.titleLeading)
                        .padding(.vertical, NXCal.titleLeading / 2)
                }
            } else if let lines = NXCal.titleLines(height: height) {
                // The title takes the lines the slot has room for over its
                // time, ending in an ellipsis rather than under the edge.
                name
                    .lineLimit(lines)
                    .truncationMode(.tail)
                    .lineSpacing(NXCal.titleLeading)
                    .padding(.vertical, NXCal.titleLeading / 2)
                time
            } else {
                // Too short for two lines: one, the title and when it starts.
                NXCal.oneLine(title, start: event.start)
            }
        }
        .foregroundStyle(NX.textSecondary)
        .padding(.vertical, NXCal.titleLines(height: height) == nil ? 1 : 3)
        .padding(.horizontal, 6)
        // No taller than its slot, so what overflows is cut at the bottom.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        // Solid, so the now line passes under it.
        .background(NX.card, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        // Its edge, as Today's schedule draws a meeting, so a short one in a
        // lane beside a task's card reads as a box, not a label, on the
        // day's shaded past too.
        .overlay { NXHairlineBorder(RoundedRectangle(cornerRadius: 6, style: .continuous), NX.ink(0.1)) }
        .help("\(title), \(span)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(NXFormat.clock(event.start)) to \(NXFormat.clock(event.end))")
    }
}

/// The 135° stripes used for breaks: 4pt wide and 8pt apart measured across
/// them, as the design's repeating gradient runs.
private nonisolated struct NXHatch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Measured along the rows, the stripes are √2 times wider and further apart.
        let step: CGFloat = 8 * 2.squareRoot()
        let width: CGFloat = 4 * 2.squareRoot()
        var x = -rect.height
        while x < rect.width {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            path.addLine(to: CGPoint(x: x + rect.height + width, y: rect.minY))
            path.addLine(to: CGPoint(x: x + width, y: rect.maxY))
            path.closeSubpath()
            x += step
        }
        return path
    }
}

/// A focused block's accent ring, outside its edge as the design's
/// `0 0 0 2px` box-shadow is. Its spread animates, so it grows out from the
/// edge and shrinks back as the shadow's does. A card's follows its corners.
nonisolated struct NXFocusRing: Shape {
    var spread: CGFloat
    var radius: CGFloat = 7

    var animatableData: CGFloat {
        get { spread }
        set { spread = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard spread > 0 else { return Path() }
        var path = Path(roundedRect: rect.insetBy(dx: -spread, dy: -spread), cornerRadius: radius + spread, style: .continuous)
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        return path
    }
}

/// A planned task session as the Calendar and Today's schedule draw it: a
/// grey card with the task's checkbox in its list's colour, work under way
/// solid ink, done a green tint, and a slot gone by without work dashed red.
struct NXSessionLook {
    var working: Bool
    var done: Bool
    var missed: Bool
    /// The task's list's colour, for its checkbox.
    var listColor: Color?
    /// Work under way's fill and words: the accent's, honey on the phone's
    /// timeline too.
    var accent: Color = NX.primaryButton
    var onAccent: Color = NX.onPrimary
    /// Work under way on the raised fill with the ink's words and a 3pt ink
    /// rule down its leading edge, rather than filled with the accent: the
    /// Neutral accent in dark mode, whose ink fill is white and made the
    /// block a glaring slab, the brightest thing on a dark screen
    /// (`raises(_:_:)`).
    var raised = false

    /// Whether work under way is `raised`: in dark mode, while the accent
    /// is Neutral. A hue's fill stays as dark mode draws it.
    static func raises(_ scheme: ColorScheme, _ style: NextStyle) -> Bool {
        scheme == .dark && style.accentChoice == .neutral
    }

    private var filled: Bool { working && !raised }
    var foreground: Color { filled ? onAccent : done ? NX.ink(0.5) : NX.ink }
    var fill: Color { filled ? accent : working ? NX.surface : done ? NX.green.opacity(0.1) : missed ? NX.card.opacity(0.7) : NX.surface }
    var ring: Color { filled ? .clear : working ? NX.ink(0.2) : done ? NX.green.opacity(0.28) : missed ? NX.red.opacity(0.35) : NX.ink(0.12) }
    /// The checkbox's ring while the task is open.
    var circle: Color { filled ? onAccent : working ? NX.ink : listColor ?? NX.ink(0.45) }
    /// The time and state under the title.
    var detail: Color { filled ? onAccent.opacity(0.85) : working ? NX.textSecondary : missed ? NX.redText : NX.textTertiary }
    /// The raised work's leading rule, in the ink.
    var rule: Color? { working && raised ? NX.ink : nil }
    /// The dashes around a slot gone by.
    static let missedDash = NX.red.opacity(0.45)
}

private struct NXCalendarBlock: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.nextLibrary) private var library
    let block: PlannedBlock
    let now: Date
    let height: CGFloat
    let isToday: Bool
    let isPastDay: Bool
    /// Too narrow for its checkbox: its title starts at its edge, the
    /// list's colour a bar down that edge, and Complete is in its menu.
    var compact = false
    @Environment(NXCalendarDrag.self) private var drag
    @State private var entered = true
    @State private var hovering = false
    @State private var pointer = NXPointer()
    /// Briefly true after running work pushed this block to a new time.
    @State private var shifted = false
    @State private var shifts = 0
    /// Move Planned Time…'s picker, from the block's menu.
    @State private var moving = false

    var body: some View {
        let workbench = env.workbench
        let task = env.store.block(id: block.taskID)
        let closing = workbench.closing[block.taskID] != nil
        let done = block.isCompleted || task?.isCompleted == true || closing
        let running = block.isActive
        // Paused work keeps its block drawn as the work, as the design's does.
        let paused = env.calendar.pausedBlockID == block.id
        let working = running || paused
        // Work still running is never carried forward.
        let missed = !running && (isPastDay || (isToday && block.end <= now)) && !done
        let isNow = isToday && block.start <= now && now < block.end
        let meta = note(missed: missed, running: running, working: working, isNow: isNow)
        // Inspected, or its row focused for the keys.
        let focused = env.navigator.openTaskID == block.taskID || workbench.focusID == block.taskID
        // The list's colour marks only the block's circle: the block is a
        // grey card, and work under way is solid ink, as on Today.
        let look = NXSessionLook(working: working, done: done, missed: missed, listColor: library.list(task?.listID)?.nxColor,
                                 accent: style.accent, onAccent: style.onAccent,
                                 raised: NXSessionLook.raises(colorScheme, style))
        let fg = look.foreground
        let background = look.fill
        let ring = look.ring
        let fresh = workbench.freshBlockTaskID == block.taskID
        let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
        // A slot of open work moves; running work and what's done stay put.
        let movable = block.placementID != nil && !block.isActive && !done && task?.occurrenceID == block.occurrenceID
        let lifted = drag.target != nil && drag.source?.block?.id == block.id

        let lines = NXCal.titleLines(height: height)
        let bare = NXCal.bareTitleLines(height: height)
        let detail = Text(time + (meta.map { " · " + $0 } ?? ""))
            .font(.system(size: NXType.micro, weight: .medium))
            .foregroundStyle(look.detail)
            .lineSpacing(NXCal.timeLeading)
            .padding(.vertical, NXCal.timeLeading / 2)
            .padding(.leading, compact ? 0 : 17)
        VStack(alignment: .leading, spacing: 1) {
            if lines == 1, bare > 1 {
                // Its whole title over its time where one line holds it;
                // otherwise the title on two lines and the time under the
                // pointer and with VoiceOver, as a narrow week column needs.
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .top, spacing: 5) {
                            if !compact { checkbox(done: done, closing: closing, look: look) }
                            titleText(title, done: done, foreground: fg, lines: 1).fixedSize()
                        }
                        detail
                    }
                    HStack(alignment: .top, spacing: 5) {
                        if !compact { checkbox(done: done, closing: closing, look: look) }
                        titleText(title, done: done, foreground: fg, lines: bare)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .top, spacing: 5) {
                    if !compact { checkbox(done: done, closing: closing, look: look) }
                    // The lines its slot has room for over the time, never
                    // more, so the title ends in an ellipsis, not under the edge.
                    titleText(title, done: done, foreground: fg, lines: lines ?? 1)
                }
                // The title keeps all its lines, as the design's, whose row never
                // shrinks; the time and state wrap into what's left under it, and
                // the block's edge cuts off what doesn't fit.
                .fixedSize(horizontal: false, vertical: true)
                if lines != nil { detail }
            }
        }
        .padding(.vertical, 3)
        .padding(.leading, (compact ? 7 : 6) + (look.rule != nil && !compact ? 3 : 0))
        .padding(.trailing, compact ? 4 : 6)
        // A missed block's content keeps inside its dashed border, as the design's does.
        .padding(missed ? 1 : 0)
        // No taller than its slot, so what overflows is cut at the bottom
        // instead of the block growing past its hours.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        // Solid under a done or missed block's tint, so the now line passes under it.
        .background(NX.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        // The design's inset ring, which a missed block's border keeps inside
        // it: a solid line within the dashes, the fill showing between them.
        .overlay(RoundedRectangle(cornerRadius: missed ? 6 : 7, style: .continuous)
            .strokeBorder(ring, lineWidth: 1)
            .padding(missed ? 1 : 0))
        .overlay {
            if missed {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(NXSessionLook.missedDash, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        // A narrow block's checkbox colour, as its edge, and raised work's rule.
        .overlay(alignment: .leading) {
            if let rule = look.rule {
                Rectangle().fill(rule).frame(width: 3)
            } else if compact {
                Rectangle().fill(done ? NX.green : look.circle).frame(width: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        // The design eases its 2pt accent ring in and out with the rest of
        // the box-shadow, 240ms, clicking from block to block too.
        .overlay {
            NXFocusRing(spread: focused ? 2 : 0)
                .fill(style.accent.opacity(focused ? 1 : 0), style: FillStyle(eoFill: true))
                .animation(NX.cssEase(240), value: focused)
        }
        .brightness(hovering ? -0.03 : 0)
        // The design's rowIn entrance.
        .offset(y: entered ? 0 : -8)
        .scaleEffect(entered ? 1 : 0.99)
        .opacity(entered ? 1 : 0)
        .opacity(lifted ? 0.35 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            if case let .active(point) = phase { pointer.y = point.y }
        }
        .onTapGesture(perform: open)
        .modifier(NXCalendarDragSource(isEnabled: movable) {
            // Held where the pointer was, so the block keeps under it as it moves.
            NXCalendarDrag.Source(taskID: block.taskID, block: block, minutes: max(5, Int(block.durationMinutes.rounded())),
                                  grab: Double(pointer.y + 1) / NXCal.hourHeight * 60)
        })
        // The design's `background 240ms ease, box-shadow 240ms ease`.
        .animation(NX.cssEase(240), value: done)
        .animation(NX.cssEase(240), value: working)
        .onChange(of: fresh, initial: true) { _, isFresh in
            if isFresh { enter() }
        }
        .onChange(of: block.start) { _, _ in
            guard env.calendar.workExtension?.movedTaskIDs.contains(block.taskID) == true else { return }
            shifted = true
            shifts += 1
            enter()
        }
        .task(id: shifts) {
            guard shifted else { return }
            try? await Task.sleep(for: .milliseconds(1400))
            if !Task.isCancelled { shifted = false }
        }
        .help(task.map { "\($0.displayTitle), \(time)" } ?? "")
        // What a drag does, from the keyboard too: the slot moved or taken
        // off, then everything a task's row offers.
        .contextMenu {
            if movable {
                Button("Move Planned Time…") { moving = true }
                Button("Remove from Calendar") { workbench.unplace(block) }
                Divider()
            }
            if task != nil { NXTaskMenu(ids: [block.taskID]) }
        }
        .sheet(isPresented: $moving) {
            WorkMovePicker(block: block) { moving = false }
                .padding(24)
                .frame(width: 400)
                .presentationBackground(NX.card)
                .environment(env)
                .environment(\.nextStyle, style)
        }
        // One element: the title, its time and state, opened by default, with its check as an action.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spokenState(done: done, missed: missed, paused: paused, note: meta))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityAction(named: done ? "Reopen" : "Complete", check)
        .accessibilityActions {
            if movable {
                Button("Move Planned Time…") { moving = true }
                Button("Remove from Calendar") { workbench.unplace(block) }
            }
        }
    }

    private var time: String { "\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))" }

    private func checkbox(done: Bool, closing: Bool, look: NXSessionLook) -> some View {
        ZStack {
            if done {
                // The design's `background 200ms ease`, from the accent to
                // green as the completion settles.
                Circle().animation(NX.cssEase(200)) { $0.foregroundStyle(closing ? style.accent : NX.green) }
                Image(systemName: "checkmark").font(.system(size: NXGlyph.tick, weight: .bold))
                    .foregroundStyle(closing ? style.onAccent : .white)
            } else {
                Circle().strokeBorder(look.circle, lineWidth: 1.3)
            }
        }
        .frame(width: 12, height: 12)
        .padding(.top, 1)
        // Wider than the 12pt circle it draws, as a row's checkbox is,
        // so a near miss completes rather than opening the task.
        .contentShape(Circle().inset(by: -5))
        .onTapGesture(perform: check)
        .help(done ? "Reopen" : "Mark as done")
    }

    private func titleText(_ title: String, done: Bool, foreground: Color, lines: Int) -> some View {
        Text(title)
            .font(.system(size: NXType.caption, weight: .semibold))
            .strikethrough(done)
            .foregroundStyle(foreground)
            .lineLimit(lines)
            .truncationMode(.tail)
            .lineSpacing(NXCal.titleLeading)
            .padding(.vertical, NXCal.titleLeading / 2)
    }

    /// As a row's click: the task takes the focus, for the keys, and opens in
    /// the details.
    private func open() {
        env.workbench.inspect(block.taskID)
    }

    /// A done block reopens its task where it was, unless a repeat has moved on since.
    private func check() {
        if block.isCompleted { env.workbench.reopen(block: block) } else { env.workbench.toggle(block.taskID) }
    }

    private func enter() {
        entered = false
        // A planned block usually arrives already fresh. Animating back on
        // the next update keeps both changes from merging into one. The
        // design's rowIn takes 380ms here whatever the Motion setting.
        Task { @MainActor in withAnimation(NX.ease(380)) { entered = true } }
    }

    /// The note after the slot, in the design's order of precedence. Work that
    /// can grow no further runs into what stopped it for as long as it runs,
    /// and paused work reads as it did when it paused.
    private func note(missed: Bool, running: Bool, working: Bool, isNow: Bool) -> String? {
        if missed { return "carried forward" }
        if working {
            let calendar = env.calendar
            let paused = running ? nil : calendar.pausedWorkNote
            if let conflict = running ? calendar.workConflict : paused?.conflict, conflict.occurrenceID == block.occurrenceID {
                return "runs into " + env.workbench.conflictName(conflict)
            }
            let extended = running ? calendar.workExtension?.occurrenceID == block.occurrenceID : paused?.extended == true
            return extended ? "extended" : "working"
        }
        if shifted { return "rescheduled" }
        return isNow ? "now" : nil
    }

    private func spokenState(done: Bool, missed: Bool, paused: Bool, note: String?) -> String {
        let time = "\(NXFormat.clock(block.start)) to \(NXFormat.clock(block.end))"
        // Paused work says so, then what it ran into or that it was extended.
        let pausedState = ["paused", note == "working" ? nil : note].compactMap { $0 }.joined(separator: ", ")
        let state = done ? "done" : missed ? "missed, carried forward" : paused ? pausedState : note
        return [time, state].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A header that opens its day, to VoiceOver a button; in Day view, where
/// there's nothing to open, plain text.
private struct NXPressable: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.accessibilityAddTraits(.isButton).accessibilityAction { action() }
        } else {
            content
        }
    }
}

/// A card that opens on a click and drags: under the pointer its edge
/// firms up and it lifts a little off the page.
private struct NXCardHover: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 10, style: .continuous),
                NX.ink(hovering ? 0.1 : 0)))
            .shadow(color: NX.shadowWarm.opacity(hovering ? 0.09 : 0), radius: 6, y: 3)
            .animation(NX.cssEase(hovering ? 80 : 160), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Open tasks due soon or picked for today that have no block yet.
private struct NXUnplannedColumn: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(NXCalendarDrag.self) private var drag
    let now: Date
    /// Plan at…'s picker: the task, as the block it would become.
    @State private var planning: PlannedBlock?
    /// The card under the pointer, which shows its own Find a Slot.
    @State private var hoveredID: UUID?

    var body: some View {
        let tasks = unplanned
        // The design's 12/1.45 empty state: the extra leading between lines
        // and, halved, above the first and below the last.
        let emptyLeading = NXType.callout * 1.45 - NX.lineHeight(NXType.callout)
        VStack(alignment: .leading, spacing: 8) {
            // 600 13/1 and 500 11/1.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Not planned yet").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.ink)
                    .padding(.vertical, (NXType.body - NX.lineHeight(NXType.body)) / 2)
                Text("\(tasks.count)").font(.system(size: NXType.caption, weight: .medium)).foregroundStyle(NX.textTertiary)
                    .monospacedDigit()
                    .padding(.vertical, (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
            }
            .padding(EdgeInsets(top: 4, leading: 2, bottom: tasks.isEmpty ? 6 : 2, trailing: 2))
            // One Fit for them all, the width of the cards, where each
            // card's own Find a Slot waits for the pointer or the keys.
            if !tasks.isEmpty {
                Button { env.workbench.fit(tasks.map(\.id)) } label: {
                    Label(tasks.count == 1 ? "Fit into Calendar" : "Fit All into Calendar", systemImage: "sparkles")
                        .labelStyle(NXTightLabel())
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 15)
                }
                // Grey, as Today's Fit into Calendar.
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.09), rest: NX.ink(0.05), radius: 8,
                                                padding: EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8),
                                                foreground: NX.textSecondary, hoverForeground: NX.ink))
                .help(tasks.count == 1 ? "Plan it into the next free slot on the calendar"
                      : "Plan each into the next free slot on the calendar")
                .padding(.bottom, 2)
            }
            ForEach(tasks) { task in
                // Each card plays the design's liftIn as it appears, the Calendar
                // opening too. A planned one goes at once and the cards under
                // it close up at once, as the design's list re-renders.
                card(task)
                    .modifier(NXLiftIn(animation: NX.cssEase(220)))
                    .transition(.identity)
            }
            if tasks.isEmpty {
                Text("Everything due this week has a slot.")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textQuaternary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(emptyLeading)
                    .padding(.vertical, emptyLeading / 2)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(NX.ink(0.16), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
        }
        .transaction(value: tasks.map(\.id)) { $0.animation = nil }
        // A block held over the column comes off the calendar when dropped.
        .overlay {
            if drag.unplanning {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(NX.dropRing, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .background(NX.ink(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(-6)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [NXCalendarDrag.type], delegate: NXUnplanDrop(drag: drag, workbench: env.workbench,
                                                                  session: env.navigator.blockDragSessionID))
        .sheet(item: $planning) { block in
            WorkMovePicker(block: block, plans: true) { planning = nil }
                .padding(24)
                .frame(width: 400)
                .presentationBackground(NX.card)
                .environment(env)
                .environment(\.nextStyle, style)
        }
    }

    private var unplanned: [Block] {
        Self.tasks(library: library, workbench: env.workbench, now: now, calendar: env.settings.calendar)
    }

    /// The open tasks due soon or picked for today with no block yet, the
    /// soonest due first.
    @MainActor
    static func tasks(library: NextLibrary, workbench: Workbench, now: Date, calendar: Calendar) -> [Block] {
        // A block on the calendar keeps a task out, as Today's Fit into calendar counts it:
        // running or paused work, or a slot this week or later.
        let placed = workbench.placedTaskIDs(now: now)
        return library.open.filter { task in
            guard !placed.contains(task.id), workbench.closing[task.id] == nil else { return false }
            if let due = task.dueDate, CalendarWeek.isDueSoon(due, now: now, calendar: calendar) { return true }
            return workbench.isPlanned(task)
        }
        .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    private func card(_ task: Block) -> some View {
        let overdue = task.dueDate.map { NXFormat.dayOffset($0, now: now) < 0 } ?? false
        let focused = env.workbench.focusID == task.id || env.navigator.openTaskID == task.id
        let showsFind = focused || hoveredID == task.id
        let minutes = task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : env.workbench.defaultEstimate
        // The title's 13/1.35, as the hint's; the due date and estimate are 11/1.
        let titleLeading = NXType.body * 1.35 - NX.lineHeight(NXType.body)
        let chipLine = (NXType.caption - NX.lineHeight(NXType.caption)) / 2
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 7) {
                if let list = library.list(task.listID) { NXListGlyph(list: list, size: 12) }
                Text(task.displayTitle)
                    .font(.system(size: NXType.body, weight: .medium))
                    .foregroundStyle(NX.ink)
                    .lineSpacing(titleLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, titleLeading / 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                // Late as the rows and the phone say it, "3d late".
                let dueText = task.dueDate.map { NXFormat.late($0, now: now) ?? NXFormat.dueLabel($0, now: now) } ?? "Picked for today"
                let spokenLate = task.dueDate.flatMap { due in
                    NXFormat.spokenLate(due, now: now).map { "Due \(NXFormat.dueLabel(due, now: now)), \($0)" }
                }
                Text(dueText)
                    .font(.system(size: NXType.caption, weight: .medium))
                    .foregroundStyle(overdue ? NX.redText : NX.textTertiary)
                    .padding(.vertical, chipLine)
                    .accessibilityLabel(spokenLate ?? dueText)
                Text(NXCal.estimate(minutes))
                    .font(.system(size: NXType.caption, weight: .medium)).foregroundStyle(NX.textTertiary)
                    .padding(.vertical, chipLine)
                Spacer(minLength: 4)
                Button { env.workbench.fit(task.id) } label: {
                    // Named, as the inspector's Find a Slot is: a bare ✦ said
                    // nothing. The design's 13pt line, so the button, the
                    // row's tallest, is its 23pt: 5 + 13 + 5.
                    Label("Find a Slot", systemImage: "sparkles")
                        .labelStyle(NXTightLabel())
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .frame(height: 13)
                }
                .buttonStyle(NXHoverButtonStyle(hover: style.chosenFill.opacity(0.7), rest: style.chosenFill, radius: 6,
                                                padding: EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8),
                                                foreground: style.chosenText, hoverForeground: style.chosenText))
                .help("Plan it into the next free slot on the calendar")
                // Only on the card under the pointer or picked, so the rail
                // isn't a stack of the same button; it keeps its room, so
                // the card never changes height. VoiceOver has it as the
                // card's action.
                .opacity(showsFind ? 1 : 0)
                .allowsHitTesting(showsFind)
                .accessibilityHidden(!showsFind)
                .animation(NX.cssEase(120), value: showsFind)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 11)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 10, style: .continuous), NX.ink(0.12)))
        .modifier(NXCardHover())
        .onHover { inside in
            if inside { hoveredID = task.id } else if hoveredID == task.id { hoveredID = nil }
        }
        // Its row focused for the keys, or inspected, as a block's is.
        .overlay {
            NXFocusRing(spread: focused ? 2 : 0, radius: 10)
                .fill(style.accent.opacity(focused ? 1 : 0), style: FillStyle(eoFill: true))
                .animation(NX.cssEase(240), value: focused)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { env.workbench.inspect(task.id) }
        // Held by its middle, as its preview is, to land on the calendar.
        .modifier(NXCalendarDragSource(isEnabled: true, preview: { NXDragPreview(task: task, minutes: minutes) }) {
            NXCalendarDrag.Source(taskID: task.id, block: nil, minutes: minutes, grab: Double(minutes) / 2)
        })
        // A time of its choosing, as a drop on the calendar gives it, from
        // the keyboard too; then everything a task's row offers.
        .contextMenu {
            Button("Plan At…") { planning = Self.slot(for: task, minutes: minutes, calendar: env.settings.calendar) }
            Divider()
            NXTaskMenu(ids: [task.id])
        }
        .id(task.id)
        // Keeps the Plan button its own element under the card's tap target.
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open details") { env.workbench.inspect(task.id) }
        .accessibilityAction(named: "Find a Slot") { env.workbench.fit(task.id) }
        .accessibilityAction(named: "Plan at…") {
            planning = Self.slot(for: task, minutes: minutes, calendar: env.settings.calendar)
        }
    }

    /// The block a task would be at the next quarter hour, as long as its
    /// estimate, which Plan at… starts from.
    private static func slot(for task: Block, minutes: Int, calendar: Calendar) -> PlannedBlock {
        let start = ReminderPicker.upcoming(nil, calendar: calendar)
        return PlannedBlock(id: "plan-\(task.id)", taskID: task.id, occurrenceID: task.occurrenceID, start: start,
                            end: start.addingTimeInterval(TimeInterval(minutes * 60)), isPinned: true, conflicts: [])
    }
}

// MARK: - Drag and drop

/// What the Calendar has picked up and where it would land: a block moved to
/// another time, or a task from Not planned yet given one.
@Observable
private final class NXCalendarDrag {
    static let type = UTType(exportedAs: DragPayload.blockTypeIdentifier)

    struct Source: Sendable {
        let taskID: UUID
        /// The slot being moved; nil for a task being planned.
        let block: PlannedBlock?
        let minutes: Int
        /// How far below its start the item is held, in minutes.
        let grab: Double
    }

    struct Target: Equatable {
        let day: Date
        let start: Date
        let end: Date
        /// Not in the past, which nothing can be planned for.
        let isOpen: Bool
    }

    enum Landing: Sendable { case at(Date), off }

    var source: Source?
    var target: Target?
    /// A block is over Not planned yet.
    var unplanning = false

    func begin(_ source: Source) {
        self.source = source
        target = nil
        unplanning = false
    }

    /// Lands what was picked up once the drop's payload proves it's the drag
    /// begun here, not one left over from a drag that ended elsewhere.
    func land(_ info: DropInfo, _ landing: Landing, workbench: Workbench, session: UUID) -> Bool {
        let source = self.source
        self.source = nil
        target = nil
        unplanning = false
        guard let source, let provider = info.itemProviders(for: [Self.type]).first else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: DragPayload.blockTypeIdentifier) { data, _ in
            let value = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            Task { @MainActor in
                guard DragPayload.blockDrop(value, session: session) == .blocks([source.taskID]) else { return }
                switch (landing, source.block) {
                case let (.at(start), block?): workbench.movePlacement(block, to: start)
                case let (.at(start), nil): workbench.plan(source.taskID, at: start)
                case let (.off, block?): workbench.unplace(block)
                case (.off, nil): break
                }
            }
        }
        return true
    }
}

/// Picks an item up in the rows' own payload, so a list in the sidebar takes
/// it as it takes a row, and tells the Calendar what it is.
private struct NXCalendarDragSource<Preview: View>: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    let isEnabled: Bool
    /// The picture dragged; nil drags the view as it's drawn.
    var preview: (() -> Preview)?
    let source: () -> NXCalendarDrag.Source

    func body(content: Content) -> some View {
        if !isEnabled {
            content
        } else if let preview {
            content.onDrag(provider, preview: preview)
        } else {
            content.onDrag(provider)
        }
    }

    private func provider() -> NSItemProvider {
        let source = source()
        drag.begin(source)
        return NXBlockDrag.provider(for: [source.taskID], session: env.navigator.blockDragSessionID)
    }
}

extension NXCalendarDragSource where Preview == EmptyView {
    init(isEnabled: Bool, source: @escaping () -> NXCalendarDrag.Source) {
        self.init(isEnabled: isEnabled, preview: nil, source: source)
    }
}

/// A day column taking a drop: the time under the pointer, snapped to the
/// quarter hour, drawn as a ghost until it lands.
private struct NXDayDrop: DropDelegate {
    let date: Date
    let range: ClosedRange<Int>
    let drag: NXCalendarDrag
    let workbench: Workbench
    let session: UUID

    func validateDrop(info: DropInfo) -> Bool { drag.source != nil }

    func dropEntered(info: DropInfo) { aim(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        aim(info)
        return DropProposal(operation: drag.target?.isOpen == false ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        if isHere(drag.target) { drag.target = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let target = drag.target, isHere(target), target.isOpen else {
            drag.target = nil
            return false
        }
        return drag.land(info, .at(target.start), workbench: workbench, session: session)
    }

    private func isHere(_ target: NXCalendarDrag.Target?) -> Bool {
        target.map { Calendar.current.isDate($0.day, inSameDayAs: date) } ?? false
    }

    private func aim(_ info: DropInfo) {
        guard let source = drag.source else { return }
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        let minute = CalendarOverlapLayout.dropMinute(y: Double(info.location.y), hourHeight: Double(NXCal.hourHeight), hours: range,
                                                      grab: source.grab, duration: source.minutes)
        let start = CalendarOverlapLayout.time(minute: minute, on: day, calendar: cal)
        let target = NXCalendarDrag.Target(day: day, start: start, end: start.addingTimeInterval(TimeInterval(source.minutes * 60)),
                                           isOpen: start >= .now)
        drag.unplanning = false
        if drag.target != target { drag.target = target }
    }
}

/// Not planned yet taking a block off the calendar.
private struct NXUnplanDrop: DropDelegate {
    let drag: NXCalendarDrag
    let workbench: Workbench
    let session: UUID

    func validateDrop(info: DropInfo) -> Bool { drag.source?.block != nil }

    func dropEntered(info: DropInfo) {
        drag.target = nil
        drag.unplanning = true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func dropExited(info: DropInfo) { drag.unplanning = false }

    func performDrop(info: DropInfo) -> Bool {
        drag.land(info, .off, workbench: workbench, session: session)
    }
}

/// Where a dragged item would land, with its times.
private struct NXDropGhost: View {
    let target: NXCalendarDrag.Target

    var body: some View {
        // Grey where it fits, red where it would clash.
        let color = target.isOpen ? NX.ink : NX.red
        Text("\(NXFormat.clock(target.start))–\(NXFormat.clock(target.end))")
            .font(.system(size: NXType.micro, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(target.isOpen ? NX.textSecondary : NX.redText)
            .lineLimit(1)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.opacity(target.isOpen ? 0.05 : 0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(color.opacity(target.isOpen ? 0.4 : 0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A card dragged from Not planned yet, drawn as the block it would become.
private struct NXDragPreview: View {
    let task: Block
    let minutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(task.displayTitle)
                .font(.system(size: NXType.caption, weight: .semibold))
                .foregroundStyle(NX.ink)
                .lineLimit(2)
            Text(NXCal.estimate(minutes))
                .font(.system(size: NXType.micro, weight: .medium))
                .foregroundStyle(NX.textTertiary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 7)
        .frame(width: 150, height: min(160, max(30, CGFloat(minutes) / 60 * NXCal.hourHeight)), alignment: .topLeading)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NX.ink(0.16), lineWidth: 1))
    }
}

/// Where the pointer last was over a block, kept out of the view's state so
/// following it redraws nothing.
private final class NXPointer {
    var y: CGFloat = 0
}
