//
//  OLCalendarViews.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C29 Week strip

/// Seven days, Monday or the week-start setting's day first: the picked one
/// in the accent, today on a grey fill and with a dot under its date, which
/// still marks it once it's picked; VoiceOver hears "Today" after it.
struct OLWeekStrip: View {
    let days: [Date]
    @Binding var selection: Date
    var today: Date
    var calendar: Calendar = .current
    @Environment(\.olStyle) private var style

    private static let daySpacing: CGFloat = 4
    static let minimumWidth: CGFloat = 7 * 44 + 6 * daySpacing

    /// The week holding `date`, from `calendar.firstWeekday`.
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: day) else { return [day] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        HStack(spacing: Self.daySpacing) {
            ForEach(days, id: \.self) { day in
                dayButton(day)
            }
        }
        .olFeedback(.selection, trigger: selection)
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        return Button {
            withAnimation(style.animation(OLStyle.press)) { selection = day }
        } label: {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(OLFont.weekday)
                    .opacity(0.75)
                Text(day.formatted(.dateTime.day()))
                    .font(OLFont.weekDate)
                    .monospacedDigit()
            }
            .foregroundStyle(isSelected ? OL.onAccent : OL.ink)
            .frame(maxWidth: .infinity, minHeight: 56)
            // Drawn over the room under the date, so the day keeps its size.
            .overlay(alignment: .bottom) {
                if isToday {
                    Circle()
                        .fill(isSelected ? OL.onAccent : OL.accentText)
                        .frame(width: 4, height: 4)
                        .padding(.bottom, 4)
                }
            }
            .background {
                if isSelected || isToday {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isSelected ? OL.accent : OL.accentSoft)
                }
            }
            .contentShape(.rect(cornerRadius: 16))
            .contentShape(.hoverEffect, .rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(OLFormat.eyebrowDate(day, calendar: calendar) + (isToday ? ", Today" : ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Previous and next day controls that also work when seven date chips would crowd.
struct OLDayStepper: View {
    @Binding var selection: Date
    let today: Date
    let calendar: Calendar
    var identifierPrefix = "agenda"
    var hasHaptics = true
    @Environment(\.olStyle) private var style

    var body: some View {
        HStack(spacing: 8) {
            OLIconButton("chevron.backward", label: "Previous day", iconSize: 15) { step(-1) }
                .accessibilityIdentifier("\(identifierPrefix).previousDay")
            VStack(spacing: 0) {
                Text(OLFormat.eyebrowDate(selection, calendar: calendar))
                    .font(OLFont.groupHeader)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if !calendar.isDate(selection, inSameDayAs: today) {
                    Button("Back to today") { choose(calendar.startOfDay(for: today)) }
                        .font(OLFont.link)
                        .foregroundStyle(OL.accentText)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                        .buttonStyle(OLPressStyle())
                        .accessibilityIdentifier("\(identifierPrefix).returnToToday")
                }
            }
            .frame(maxWidth: .infinity)
            OLIconButton("chevron.forward", label: "Next day", iconSize: 15) { step(1) }
                .accessibilityIdentifier("\(identifierPrefix).nextDay")
        }
        .olFeedback(.selection, trigger: selection) { _, _ in hasHaptics }
    }

    private func step(_ offset: Int) {
        if let day = calendar.date(byAdding: .day, value: offset, to: selection) { choose(day) }
    }

    private func choose(_ day: Date) {
        withAnimation(style.animation(OLStyle.press)) { selection = day }
    }
}

// MARK: - C30 Timeline

/// One block on the timeline card.
struct OLTimelineItem: Identifiable, Equatable {
    enum Kind: Equatable {
        /// Done: a green tint, struck through, its checkbox ticked.
        case done
        /// The work on now: solid ink, as tall as it runs.
        case working
        /// A task's slot: a grey card with its checkbox in its list's colour.
        case planned
        /// A slot gone by without work: dashed red, carried forward.
        case missed
        /// A meeting: a quiet grey block, as tall as it runs.
        case event
        /// A timed plan with no calendar slot.
        case timed
    }

    /// What's under way now and what comes next today, a step heavier.
    enum Emphasis: Equatable { case none, now, next }

    let id: String
    var kind: Kind
    var title: String
    var start: Date
    var end: Date
    /// A note after its time: "Now · 50 min left" on the working block,
    /// "25 min left" on a slot on now.
    var detail: String?
    /// The task it is, for opening it; nil for a meeting.
    var taskID: UUID?
    /// The slot it draws, when it is one.
    var placementID: UUID?
    /// It can be dragged, or moved by a quarter hour, to another time.
    var movable = false
    var emphasis: Emphasis = .none
    /// A meeting keeps the calendar's stripe at every text size.
    var calendarColor: Color = OL.info
    /// Over: a meeting gone by is drawn lighter.
    var isPast = false
    /// A meeting's place and calendar, for its details.
    var location: String?
    var calendarTitle: String?
}

/// Where a block sits: its top and height, and its column `index` of
/// `count` among the blocks it overlaps.
struct OLTimelineFrame: Equatable {
    let id: String
    var top: CGFloat
    var height: CGFloat
    var index = 0
    var count = 1
}

/// Stretch only the gaps where a one-line block would cover the next
/// start. The grid, now-line and drop targets all use the same scale.
struct OLTimelineScale {
    private var stops: [(clock: CGFloat, drawn: CGFloat)] = []

    init() {}

    init(_ items: [OLTimelineItem], top: (Date) -> CGFloat) {
        let intervals = items.map { (start: top($0.start), end: top($0.end)) }
        var ends = intervals.filter { $0.end > $0.start }.sorted { $0.end < $1.end }[...]
        var drawn: [CGFloat: CGFloat] = [:]
        var bottom: CGFloat = 0
        var extra: CGFloat = 0
        var previous: CGFloat = 0
        for start in Set(intervals.map(\.start)).sorted() {
            // Real overlaps have their own lanes. Only finished blocks
            // can have handed their lane to this one.
            while let first = ends.first, first.end <= start {
                if let y = drawn[first.start] { bottom = max(bottom, y + OLTimeline.minimumHeight) }
                ends.removeFirst()
            }
            if bottom > start + extra {
                if stops.last?.clock != previous { stops.append((previous, previous + extra)) }
                extra = bottom - start
                stops.append((start, bottom))
            }
            drawn[start] = start + extra
            previous = start
        }
    }

    func position(_ clock: CGFloat) -> CGFloat { convert(clock, inverse: false) }
    func clock(_ position: CGFloat) -> CGFloat { convert(position, inverse: true) }

    private func convert(_ value: CGFloat, inverse: Bool) -> CGFloat {
        guard value > 0 else { return value }
        var x: CGFloat = 0, y: CGFloat = 0
        for stop in stops {
            let (nextX, nextY) = inverse ? (stop.drawn, stop.clock) : (stop.clock, stop.drawn)
            if value < nextX { return y + (value - x) * (nextY - y) / (nextX - x) }
            x = nextX
            y = nextY
        }
        return y + (value - x)
    }
}

/// The hour grid: a rule every hour from the gutter's edge, 52 pt in at the
/// default text size, the hour in mono beside it.
struct OLTimelineGrid: View {
    let hours: ClosedRange<Int>
    var hourHeight: CGFloat = 44
    var scale = OLTimelineScale()
    /// Where the rules start: the hours' column (`OLTimeline.gutter`).
    var gutter: CGFloat = 52
    /// The hour's line: 16 pt at the default text size.
    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 16

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(hours), id: \.self) { hour in
                let y = scale.position(CGFloat(hour - hours.lowerBound) * hourHeight)
                Rectangle()
                    .fill(OL.line)
                    .frame(height: 1)
                    .padding(.leading, gutter)
                    .offset(y: y)
                // Kept to the gutter before the rule, which widens as the
                // text grows, so the hour grows too; only past the gutter's
                // widest does it shrink to fit rather than run under the blocks.
                Text(String(format: "%02d:00", hour))
                    .font(OLFont.hour)
                    .foregroundStyle(OL.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: gutter - 10 - 4, height: labelHeight, alignment: .leading)
                    .offset(x: 10, y: y - labelHeight / 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// The colours a task's block wears, as the Mac's Calendar and Today draw a
/// session (`NXSessionLook`): a grey card with its checkbox in its list's
/// colour, done a green tint, a slot gone by without work dashed red. Work
/// under way is solid ink in light; in dark, where solid ink is a white
/// slab, the brightest thing on the screen, it's the raised fill with ink
/// words and an ink rule down its leading edge (`rule`). What's on now, and
/// next, is outlined a step heavier.
struct OLSessionLook {
    let kind: OLTimelineItem.Kind
    var emphasis: OLTimelineItem.Emphasis = .none
    /// Dark mode, where work under way is raised rather than inverted.
    var isDark = false

    private var working: Bool { kind == .working }
    /// Work under way as the light screen draws it: ink, with the page's
    /// words on it.
    private var inverted: Bool { working && !isDark }
    private var done: Bool { kind == .done }
    private var missed: Bool { kind == .missed }
    /// Open and on time: the plain card the emphasis outlines.
    private var plain: Bool { !working && !done && !missed }

    var foreground: Color { inverted ? OL.onAccent : done ? OL.muted : OL.ink }
    var fill: Color { inverted ? OL.accent : working ? OL.raised : done ? OL.success.opacity(0.1) : OL.surface }
    var ring: Color {
        if working || missed { return .clear }
        if done { return OL.success.opacity(0.28) }
        return switch emphasis {
        case .now: OL.ink.opacity(0.6)
        case .next: OL.ink.opacity(0.3)
        case .none: OL.ink.opacity(0.12)
        }
    }
    var ringWidth: CGFloat { plain && emphasis == .now ? 1.5 : 1 }
    /// The 3 pt ink rule down the leading edge of work under way in dark.
    var rule: Color? { working && isDark ? OL.ink : nil }
    /// The checkbox's ring while the task is open.
    var circle: Color { inverted ? OL.onAccent : working ? OL.ink : OL.lineStrong }
    /// The time and note under the title.
    var detail: Color { inverted ? OL.onAccent.opacity(0.8) : working ? OL.ink : OL.muted }
    /// The dashes around a slot gone by.
    static let missedDash = OL.muted.opacity(0.6)
}

/// A block's look, sized by the caller: a meeting a quiet grey block, its
/// title darker while it's on; a task's block a card with its checkbox
/// (`OLSessionLook`). One line holds the title and its start; from
/// `twoLines` tall, the time goes under the title.
struct OLTimelineBlock: View {
    let item: OLTimelineItem
    /// How tall it's drawn.
    var height: CGFloat = 22
    /// How wide its lane is: a narrow one keeps its room for the title.
    var width: CGFloat = .infinity
    var calendar: Calendar = .current
    /// Ticks the task from its checkbox; nil draws the checkbox alone.
    var check: (() -> Void)?
    @Environment(\.colorScheme) private var colorScheme

    /// Tall enough for the time on a line of its own.
    static let twoLines: CGFloat = 38
    /// Wide enough for a start time after the title on one line.
    static let trailingRoom: CGFloat = 150

    var body: some View {
        if item.kind == .event { meeting } else { session }
    }

    private func clock(_ date: Date) -> String { CompactText.clock(date, calendar: calendar) }

    private var range: String { OLFormat.range(item.start, item.end, calendar: calendar) }

    // MARK: Meeting

    private var meeting: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let on = item.emphasis == .now
        let twoLines = height >= Self.twoLines
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title)
                    .font(OLFont.timelineBlock.weight(on ? .semibold : .medium))
                    .foregroundStyle(item.isPast && !on ? OL.muted : OL.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !twoLines, width >= Self.trailingRoom { time(clock(item.start), color: OL.muted, fixed: true) }
            }
            if twoLines { time(range, color: OL.muted) }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OL.ink.opacity(on ? 0.085 : item.isPast ? 0.035 : 0.055), in: shape)
        // Solid, so the grid's lines and the now line pass under it.
        .background(OL.surface, in: shape)
        .clipShape(shape)
    }

    // MARK: Session

    private var session: some View {
        let look = OLSessionLook(kind: item.kind, emphasis: item.emphasis,
                                 isDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let missed = item.kind == .missed
        let twoLines = height >= Self.twoLines && item.kind != .timed
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                checkbox(look)
                Text(item.title)
                    .font(OLFont.timelineBlock)
                    .strikethrough(item.kind == .done, color: OL.muted)
                    .foregroundStyle(look.foreground)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !twoLines, let trailing, width >= Self.trailingRoom || item.kind == .timed {
                    time(trailing, color: look.detail, fixed: true)
                }
            }
            if twoLines {
                time([item.kind == .working ? nil : range, note].compactMap(\.self).joined(separator: " · "),
                     color: look.detail)
                    .padding(.leading, 19)
            }
        }
        .padding(.vertical, 3)
        .padding(.leading, look.rule == nil ? 7 : 10)
        .padding(.trailing, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(look.fill, in: shape)
        // Solid underneath a tint, so the grid and the now-line pass under it.
        .background(OL.surface, in: shape)
        .overlay {
            if missed {
                shape.strokeBorder(OLSessionLook.missedDash, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            } else {
                shape.strokeBorder(look.ring, lineWidth: look.ringWidth)
            }
        }
        .overlay(alignment: .leading) {
            if let rule = look.rule { Rectangle().fill(rule).frame(width: 3) }
        }
        .clipShape(shape)
        .contentShape(.hoverEffect, shape)
        .overlay(alignment: .topLeading) { checkTarget }
    }

    /// Keep the check inside its own block, leaving room to open the
    /// task beside it. A compact block gives it the whole line's height.
    @ViewBuilder private var checkTarget: some View {
        if let check, item.kind != .done {
            let side = min(height, width >= Self.trailingRoom ? 44 : OLTimeline.minimumHeight)
            Color.clear
                .frame(width: min(side, width / 2), height: side)
                .contentShape(.interaction, .rect)
                .onTapGesture(perform: check)
                .accessibilityHidden(true)
        }
    }

    /// The start time, or the working block's note.
    private var trailing: String? {
        switch item.kind {
        case .working: item.detail
        default: clock(item.start)
        }
    }

    /// What follows the time on the second line.
    private var note: String? {
        switch item.kind {
        case .missed: "carried forward"
        case .done, .timed, .event: nil
        case .working, .planned: item.detail
        }
    }

    /// A time or note: `fixed` after a title, which gives way first.
    private func time(_ text: String, color: Color, fixed: Bool = false) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize(horizontal: fixed, vertical: false)
    }

    /// The check's hit area is `checkTarget`.
    private func checkbox(_ look: OLSessionLook) -> some View {
        ZStack {
            if item.kind == .done {
                Circle().fill(OL.success)
                Image(systemName: "checkmark").font(.system(size: 7, weight: .bold)).foregroundStyle(OL.onSuccess)
            } else {
                Circle().strokeBorder(look.circle, lineWidth: 1.4)
            }
        }
        .frame(width: 13, height: 13)
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
    }
}

/// A meeting's details, as a long press on it shows them: its title, its
/// time and length, how far off it is, and where and on which calendar.
struct OLMeetingDetails: View {
    let title: String
    let start: Date
    let end: Date
    var location: String?
    var calendarTitle: String?
    let now: Date
    var calendar: Calendar = .current

    init(_ item: OLTimelineItem, now: Date, calendar: Calendar = .current) {
        self.init(title: item.title, start: item.start, end: item.end, location: item.location,
                  calendarTitle: item.calendarTitle, now: now, calendar: calendar)
    }

    init(title: String, start: Date, end: Date, location: String? = nil, calendarTitle: String? = nil, now: Date,
         calendar: Calendar = .current) {
        self.title = title
        self.start = start
        self.end = end
        self.location = location
        self.calendarTitle = calendarTitle
        self.now = now
        self.calendar = calendar
    }

    var body: some View {
        let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
        VStack(alignment: .leading, spacing: 10) {
            Text(title.isEmpty ? "Busy" : title)
                .font(OLFont.rowTitleStrong)
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(OLFormat.range(start, end, calendar: calendar)) · \(OLFormat.span(minutes))")
                    .font(OLFont.note.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(OL.ink)
                Text(Self.when(start: start, end: end, now: now, calendar: calendar))
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
            }
            if location != nil || calendarTitle != nil {
                VStack(alignment: .leading, spacing: 6) {
                    if let location { detail("mappin.and.ellipse", location) }
                    if let calendarTitle { detail("calendar", calendarTitle) }
                }
            }
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .background(OL.surface)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .frame(width: 16)
            Text(text)
                .font(OLFont.meta)
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "In 40 min", "Now · 25 min left", "Ended 10 min ago"; on another
    /// day, the day: "Tomorrow", "Fri".
    static func when(start: Date, end: Date, now: Date, calendar: Calendar = .current) -> String {
        if !calendar.isDate(start, inSameDayAs: now), !calendar.isDate(end, inSameDayAs: now) || end <= now {
            return CompactText.day(start, now: now, calendar: calendar)
        }
        if start > now { return "In \(OLFormat.span(PhoneWork.clockMinutes(from: now, to: start)))" }
        if end > now { return "Now · \(OLFormat.span(PhoneWork.clockMinutes(from: now, to: end))) left" }
        return "Ended " + NXFormat.relative(end, now: now)
    }

    /// The details as VoiceOver reads them with the meeting: "14:00 to
    /// 15:00, Studio, 3rd floor, Work calendar".
    static func spoken(start: Date, end: Date, location: String?, calendarTitle: String?,
                       calendar: Calendar = .current) -> String {
        ["\(CompactText.clock(start, calendar: calendar)) to \(CompactText.clock(end, calendar: calendar))", location,
         calendarTitle.map { "\($0) calendar" }].compactMap(\.self).joined(separator: ", ")
    }
}

/// Where a dragged task would land: its time and title in a dashed accent
/// outline, as long as the slot it would get.
struct OLTimelineGhost: View {
    let item: OLTimelineItem

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(alignment: .top, spacing: 6) {
            if let detail = item.detail {
                Text(detail).fontWeight(.semibold).monospacedDigit().foregroundStyle(OL.accentText)
            }
            Text(item.title).foregroundStyle(OL.ink).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(OLFont.timelineBlock)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OL.accentSoft.opacity(0.7), in: shape)
        .overlay { shape.strokeBorder(OL.accentRing, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The ink now-line: 2 pt from the gutter's edge (52 pt at the default text
/// size), with an 8 pt dot on its start.
struct OLNowLine: View {
    let now: Date
    var gutter: CGFloat = 52

    var body: some View {
        // The ink, as the design canvas keeps red for deadlines.
        Rectangle()
            .fill(OL.ink)
            .frame(height: 2)
            .overlay(alignment: .leading) {
                Circle().fill(OL.ink).frame(width: 8, height: 8).offset(x: -5)
            }
            .padding(.leading, gutter)
            .accessibilityElement()
            .accessibilityLabel("Now, \(now.formatted(date: .omitted, time: .shortened))")
    }
}

/// The timeline card's canvas: the grid for `hours`, blocks where their times
/// fall and as tall as they run (at least 28 pt, the smallest a target should
/// be; a timed plan is a 28 pt card), side by side where they overlap, in the
/// lanes the Mac's calendar lays out (`CalendarOverlapLayout`), and the
/// now-line. `hourHeight` an hour, blocks from 6 pt past the hours' gutter to
/// 10 pt short of the edge, 10 pt inside the card top and bottom. With
/// `drag`, a slot or timed plan lifts to be dropped at another time;
/// `ghost` draws where a drop would land. A planned block's long-press menu
/// moves it a quarter hour or takes it off the calendar; a meeting's shows
/// its details.
struct OLTimeline: View {
    let items: [OLTimelineItem]
    var hours: ClosedRange<Int> = 8...19
    /// Where the now-line goes: today's time, nil on another day.
    var now: Date?
    var hourHeight: CGFloat = 44
    var calendar: Calendar = .current
    /// The day drawn, so a block running to midnight ends at 24:00.
    var day: Date?
    /// The time a meeting's details count from ("In 40 min"), on any day.
    var moment: Date?
    /// Where a dragged task would land, drawn dashed.
    var ghost: OLTimelineItem?
    /// The task being dragged, faded where it was.
    var dragging: UUID?
    var drag: ((OLTimelineItem) -> NSItemProvider)?
    /// Moves a movable block by that many minutes, VoiceOver's way to drag,
    /// and the block's long-press menu's.
    var nudge: ((OLTimelineItem, Int) -> Void)?
    /// Takes a placed block's task off the calendar, from the same menu.
    var unplace: ((OLTimelineItem) -> Void)?
    /// Ticks a block's task, from its checkbox.
    var check: ((OLTimelineItem) -> Void)?
    /// Opens a meeting where it lives, from its long-press menu.
    var openMeeting: ((OLTimelineItem) -> Void)?
    var open: (OLTimelineItem) -> Void = { _ in }

    static let inset: CGFloat = 10
    static let trailing: CGFloat = 10
    /// The shortest block: the smallest target the HIG allows (Accessibility
    /// › Mobility: 28 by 28 pt), however short its time.
    static let minimumHeight: CGFloat = 28

    /// The hours' column, 52 pt at the default text size, widening with the
    /// hours as the text grows, up to twice that, so the blocks keep room.
    @ScaledMetric(relativeTo: .caption2) private var scaledGutter: CGFloat = 52
    private var gutter: CGFloat { min(scaledGutter, 104) }
    /// Where the blocks start, 6 pt past the gutter: 58 pt at the default size.
    private var leading: CGFloat { gutter + 6 }

    var body: some View {
        let height = CGFloat(hours.count - 1) * hourHeight
        GeometryReader { proxy in
            canvas(width: max(0, proxy.size.width - leading - Self.trailing))
        }
        .frame(height: height, alignment: .topLeading)
        .padding(.vertical, Self.inset)
    }

    private func canvas(width: CGFloat) -> some View {
        let frames = Self.frames(items, top: offset(of:), minimum: Self.minimumHeight)
        return ZStack(alignment: .topLeading) {
            OLTimelineGrid(hours: hours, hourHeight: hourHeight, gutter: gutter)
            // The now-line runs between the blocks, not through their words,
            // as the Mac's does; its dot sits in the gutter, clear of them.
            if let now, let y = nowOffset(now) {
                OLNowLine(now: now, gutter: gutter).offset(y: y - 1)
            }
            ForEach(items) { item in
                if let frame = frames[item.id] {
                    placed(item, frame: frame, width: width)
                }
            }
            if let ghost {
                OLTimelineGhost(item: ghost)
                    .frame(width: width, height: max(Self.minimumHeight, offset(of: ghost.end) - offset(of: ghost.start)))
                    .offset(x: leading, y: offset(of: ghost.start))
            }
        }
    }

    private func placed(_ item: OLTimelineItem, frame: OLTimelineFrame, width: CGFloat) -> some View {
        let column = (width + 2) / CGFloat(frame.count)
        let faded = item.taskID != nil && item.taskID == dragging
        return block(item, height: frame.height, width: max(0, column - 2))
            .frame(width: max(0, column - 2), height: frame.height)
            .opacity(faded ? 0.35 : 1)
            .offset(x: leading + CGFloat(frame.index) * column, y: frame.top)
    }

    @ViewBuilder private func block(_ item: OLTimelineItem, height: CGFloat, width: CGFloat) -> some View {
        let tick: (() -> Void)? = item.taskID == nil ? nil : check.map { check in { check(item) } }
        let drawn = OLTimelineBlock(item: item, height: height, width: width, calendar: calendar, check: tick)
        switch item.kind {
        case .event:
            // A meeting opens nothing: a long press shows its details.
            let meeting = drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.spoken(item, calendar: calendar))
            if let openMeeting {
                meeting
                    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contextMenu {
                        Button("Open in Calendar", systemImage: "calendar") { openMeeting(item) }
                    } preview: {
                        OLMeetingDetails(item, now: moment ?? now ?? item.start, calendar: calendar)
                    }
                    .accessibilityAction(named: "Open in Calendar") { openMeeting(item) }
            } else {
                meeting
            }
        case .done:
            // Done work opens nothing either, so it's drawn, not a button.
            drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Self.spoken(item, calendar: calendar))
        default:
            let button = Button { open(item) } label: { drawn }
                .buttonStyle(OLRowPressStyle())
                .accessibilityLabel(Self.spoken(item, calendar: calendar))
                .accessibilityActions {
                    if let tick { Button("Complete", action: tick) }
                }
            if let drag, item.movable {
                button
                    .onDrag { drag(item) } preview: {
                        OLTimelineBlock(item: item, calendar: calendar).frame(width: 220, height: 22)
                    }
                    // Another time without a drag: a quarter hour either way,
                    // or off the calendar.
                    .contextMenu {
                        if item.placementID != nil {
                            if let nudge {
                                Button("Move 15 minutes earlier", systemImage: "arrow.up") { nudge(item, -15) }
                                Button("Move 15 minutes later", systemImage: "arrow.down") { nudge(item, 15) }
                            }
                            if let unplace {
                                Button("Take off the calendar", systemImage: "calendar.badge.minus") { unplace(item) }
                            }
                        }
                    }
                    .accessibilityHint("Drag to another time")
                    .accessibilityActions {
                        if let nudge, item.placementID != nil {
                            Button("Move 15 minutes earlier") { nudge(item, -15) }
                            Button("Move 15 minutes later") { nudge(item, 15) }
                        }
                    }
            } else {
                button
            }
        }
    }

    /// Lanes follow real intervals. Only a point in time needs its drawn
    /// height to keep coincident tasks from covering one another.
    static func frames(_ items: [OLTimelineItem], top: (Date) -> CGFloat, minimum: CGFloat) -> [String: OLTimelineFrame] {
        let laid = items.map { item -> CalendarOverlapLayout.Item in
            let y = top(item.start)
            let end = top(item.end)
            let height = max(minimum, end - y)
            return CalendarOverlapLayout.Item(id: item.id, top: Double(y), height: Double(height),
                                              end: end > y ? Double(end) : nil, isEvent: item.kind == .event)
        }
        return Dictionary(CalendarOverlapLayout.arrange(laid).map {
            ($0.id, OLTimelineFrame(id: $0.id, top: CGFloat($0.top), height: CGFloat($0.height), index: $0.lane,
                                    count: $0.laneCount))
        }, uniquingKeysWith: { first, _ in first })
    }

    /// What VoiceOver reads for a block: "Write interview feedback for Priya,
    /// 11:30 to 11:50, next", "Design sync, meeting, 14:00 to 15:00, Studio,
    /// Work calendar", "Pay the ryokan deposit, 18:00".
    static func spoken(_ item: OLTimelineItem, calendar: Calendar = .current) -> String {
        let start = CompactText.clock(item.start, calendar: calendar)
        let range = "\(start) to \(CompactText.clock(item.end, calendar: calendar))"
        let emphasis: String? = switch item.emphasis {
        case .now: "now"
        case .next: "next"
        case .none: nil
        }
        let parts: [String?] = switch item.kind {
        case .timed: [item.title, start]
        case .done: [item.title, "Done", range]
        case .working: [item.title, item.detail, range]
        case .missed: [item.title, "missed, carried forward", range]
        case .planned: [item.title, range, emphasis, item.detail]
        case .event: [item.title, "meeting", OLMeetingDetails.spoken(start: item.start, end: item.end, location: item.location,
                                                                     calendarTitle: item.calendarTitle, calendar: calendar),
                      emphasis]
        }
        return parts.compactMap(\.self).joined(separator: ", ")
    }

    /// Wall-clock hours down the grid; with `day`, anything before it at
    /// 00:00 and anything after it at 24:00.
    private func offset(of date: Date) -> CGFloat {
        let hour: Double
        if let day, date <= day {
            hour = 0
        } else if let day, !calendar.isDate(date, inSameDayAs: day) {
            hour = 24
        } else {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        }
        return CGFloat(hour - Double(hours.lowerBound)) * hourHeight
    }

    private func nowOffset(_ now: Date) -> CGFloat? {
        let y = offset(of: now)
        return y >= 0 && y <= CGFloat(hours.count - 1) * hourHeight ? y : nil
    }
}
