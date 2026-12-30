//
//  OLCalendarViews.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C29 Week strip

enum OLWeekStrip {
    /// The week holding `date`, from `calendar.firstWeekday`.
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        CalendarWeek.days(count: 7, from: date, calendar: calendar)
    }
}

/// Previous and next day controls that also work when seven date chips would crowd.
struct OLDayStepper: View {
    @Binding var selection: Date
    let today: Date
    let calendar: Calendar
    var identifierPrefix = "agenda"
    var hasHaptics = true
    var showsReturn = true

    var body: some View {
        HStack(spacing: 8) {
            OLIconButton("chevron.backward", label: "Previous day", iconSize: 15) { step(-1) }
                .accessibilityIdentifier("\(identifierPrefix).previousDay")
            VStack(spacing: 0) {
                let date = OLFormat.eyebrowDate(selection, calendar: calendar)
                Text(date)
                    .font(OLFont.groupHeader)
                    .multilineTextAlignment(.center)
                    .rollingValue(date)
                    .accessibilityAddTraits(.isHeader)
                if showsReturn && !calendar.isDate(selection, inSameDayAs: today) {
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
        selection = day
    }
}

// MARK: - C30 Timeline

/// One block on the timeline card.
struct OLTimelineItem: Identifiable, Equatable {
    enum Kind: Equatable {
        /// Done: struck through, its checkbox ticked.
        case done
        /// The work on now: solid ink, as tall as it runs.
        case working
        /// A task's slot with a checkbox.
        case planned
        /// A slot gone by without work: dashed, carried forward.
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
    var allDay = false
    var busyOnly = false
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

/// Keep overlapping items legible on a phone. Reserve space for a
/// single 44 pt control at each collision, only in clusters that need it.
struct OLTimelineColumns {
    struct More: Identifiable {
        let id: String
        let top: CGFloat
        var items: [OLTimelineItem]
    }

    var blocks: [String: CGRect] = [:]
    var more: [More] = []

    init(items: [OLTimelineItem], frames: [String: OLTimelineFrame], width: CGFloat) {
        let gap: CGFloat = 4
        let lane: CGFloat = 92
        let button = OLTimeline.minimumHeight
        let fits = max(1, Int((width + gap) / (lane + gap)))
        let withButton = max(1, Int((width - button) / (lane + gap)))
        let working = items.first { $0.kind == .working }.flatMap { frames[$0.id] }
        var hidden: [(OLTimelineItem, CGFloat)] = []
        for item in items {
            guard let frame = frames[item.id] else { continue }
            let crowded = frame.count > fits
            let count = crowded ? withButton : frame.count
            let column = (crowded ? width - button : width + gap) / CGFloat(count)
            var index = frame.index
            // A running task stays reachable even when it started after
            // all visible lanes filled. Only displace what it covers.
            if crowded, let working, working.index >= count {
                if item.id == working.id {
                    index = count - 1
                } else if index == count - 1, frame.top < working.top + working.height,
                          working.top < frame.top + frame.height {
                    index = count
                }
            }
            guard index < count else {
                hidden.append((item, frame.top))
                continue
            }
            blocks[item.id] = CGRect(x: CGFloat(index) * column, y: frame.top,
                                     width: max(0, column - gap), height: frame.height)
        }
        for (item, top) in hidden.sorted(by: { ($0.1, $0.0.id) < ($1.1, $1.0.id) }) {
            if let last = more.last, top - last.top < button {
                more[more.count - 1].items.append(item)
            } else {
                more.append(More(id: item.id, top: top, items: [item]))
            }
        }
    }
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

    /// Fit complete hour labels in the iPad's opening viewport. A
    /// short meeting can stretch the space *between* those labels.
    /// Near midnight the scroll view is pinned to the bottom instead.
    func fittingHeight(in height: CGFloat, from hour: Int, through end: Int, hourHeight: CGFloat) -> CGFloat {
        let edges = 2 * OLTimeline.inset
        let available = max(0, height - edges)
        let top = position(CGFloat(hour) * hourHeight)
        let bottom = position(CGFloat(end) * hourHeight)
        let span: CGFloat
        if top + available >= bottom {
            let first = (clock(max(0, bottom - available)) / hourHeight).rounded(.up)
            span = bottom - position(first * hourHeight)
        } else {
            let last = (clock(top + available) / hourHeight).rounded(.down)
            span = position(last * hourHeight) - top
        }
        return span > 0 ? min(height, span + edges) : height
    }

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

/// The hour and current-time labels share the same gutter. As the
/// minute hand approaches an hour, leave its line but yield its label.
struct OLTimelineGrid: View {
    let hours: ClosedRange<Int>
    var hourHeight: CGFloat = 60
    var scale = OLTimelineScale()
    var gutter: CGFloat = 50
    var currentY: CGFloat?
    @ScaledMetric(relativeTo: .caption) private var labelHeight: CGFloat = 16

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(hours), id: \.self) { hour in
                let y = scale.position(CGFloat(hour - hours.lowerBound) * hourHeight)
                Rectangle().fill(OL.line).frame(height: 1)
                    .padding(.leading, gutter).offset(y: y)
                if abs((currentY ?? .infinity) - y) > labelHeight + 3 {
                    Text(String(format: "%02d:00", hour))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(OL.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: gutter - 10, height: labelHeight, alignment: .leading)
                        .offset(x: OLMetrics.contentInset, y: y - labelHeight / 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// A task uses a checkbox, a meeting a calendar rule. Running sessions
/// have an ink fill in light mode, a raised fill and ink rule in dark.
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
    var fill: Color { inverted ? OL.ink : working ? OL.raised : done ? OL.sunken : OL.card }
    var ring: Color {
        if working || missed { return .clear }
        if done { return .clear }
        return switch emphasis {
        case .now: OL.ink.opacity(0.6)
        case .next: OL.ink.opacity(0.3)
        case .none: .clear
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
    static let twoLines: CGFloat = 48
    /// Wide enough for a start time after the title on one line.
    static let trailingRoom: CGFloat = 194

    private func clock(_ date: Date) -> String { CompactText.clock(date, calendar: calendar) }

    private var range: String { OLFormat.range(item.start, item.end, calendar: calendar) }

    var body: some View {
        let look = OLSessionLook(kind: item.kind, emphasis: item.emphasis,
                                 isDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let missed = item.kind == .missed
        let twoLines = height >= Self.twoLines && item.kind != .timed
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                checkbox(look)
                Text(item.title)
                    .font(OLFont.meta.weight(item.emphasis == .none ? .medium : .semibold))
                    .strikethrough(item.kind == .done, color: OL.muted)
                    .foregroundStyle(look.foreground)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !twoLines, let trailing, width >= Self.trailingRoom {
                    time(trailing, color: look.detail, fixed: true)
                }
            }
            if twoLines {
                time([item.kind == .working ? nil : range, note].compactMap(\.self).joined(separator: " · "),
                     color: look.detail)
                    .padding(.leading, 24)
            }
        }
        .padding(.vertical, twoLines ? 6 : 2)
        .padding(.leading, look.rule == nil ? 10 : 13)
        .padding(.trailing, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: twoLines ? .topLeading : .leading)
        .background(look.fill, in: shape)
        // Solid underneath a tint, so the grid and the now-line pass under it.
        .background(OL.ground, in: shape)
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
            let side = min(height, 44)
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
        .frame(width: 16, height: 16)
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
    var allDay = false
    let now: Date
    var calendar: Calendar = .current

    init(_ item: OLTimelineItem, now: Date, calendar: Calendar = .current) {
        self.init(title: item.title, start: item.start, end: item.end, location: item.location,
                  calendarTitle: item.calendarTitle, now: now, calendar: calendar)
        allDay = item.allDay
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
            if allDay {
                Text("All day").font(OLFont.note.weight(.medium)).foregroundStyle(OL.ink)
            } else {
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

/// Keep the current minute legible even when a session covers the rule.
struct OLNowLine: View {
    let now: Date
    var gutter: CGFloat = 50
    var calendar: Calendar = .current

    var body: some View {
        Rectangle()
            .fill(OL.ink)
            .frame(height: 1.5)
            .overlay(alignment: .leading) {
                Circle().fill(OL.ink).frame(width: 7, height: 7).offset(x: -3.5)
            }
            .padding(.leading, gutter)
            .overlay(alignment: .leading) {
                Text(CompactText.clock(now, calendar: calendar))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .frame(width: gutter - 10, alignment: .leading)
                    .padding(.leading, OLMetrics.contentInset)
            }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Now, \(now.formatted(date: .omitted, time: .shortened))")
    }
}

/// Layout and VoiceOver descriptions for the day timeline.
enum OLTimeline {
    static let inset: CGFloat = 10
    static let trailing: CGFloat = 4
    /// Even a short meeting needs a full touch target. The scale also
    /// maps dragging through these expanded intervals back to clock time.
    static let minimumHeight: CGFloat = 44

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
