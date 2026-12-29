//
//  OLCalendarViews.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C29 Week strip

enum OLWeekStrip {
    /// The week holding `date`, from `calendar.firstWeekday`.
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: day) else { return [day] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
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
    /// Width of the hours column.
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

/// A scheduled task and its checkbox on the day's timeline.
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

    private func clock(_ date: Date) -> String { CompactText.clock(date, calendar: calendar) }

    private var range: String { OLFormat.range(item.start, item.end, calendar: calendar) }

    var body: some View {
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

/// Layout and VoiceOver descriptions for the day timeline.
enum OLTimeline {
    static let inset: CGFloat = 10
    static let trailing: CGFloat = 10
    /// The shortest block: the smallest target the HIG allows (Accessibility
    /// › Mobility: 28 by 28 pt), however short its time.
    static let minimumHeight: CGFloat = 28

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
}
