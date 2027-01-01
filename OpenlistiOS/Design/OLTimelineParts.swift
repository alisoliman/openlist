import SwiftUI

/// Each date has its own touch and drop target, including days with
/// nothing on them. Only the date number moves its selection.
struct OLWeekScale: View {
    let days: [Date]
    @Binding var selection: Date
    var today: Date
    var load: [Date: Int] = [:]
    var calendar: Calendar = .current
    var showsAgenda = false
    @Environment(\.showsWorkspaceToolbar) private var workspace
    @Environment(\.olStyle) private var style
    @Namespace private var selectedDay

    static let minimumWidth: CGFloat = 7 * 44

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                dayButton(day)
            }
        }
        // Keep the new week stationary when stepping across a boundary.
        .animation(style.fading(OLStyle.snappy), value: selection)
        .transaction(value: days.first) { $0.animation = nil }
        .olFeedback(.selection, trigger: selection)
    }

    private func dayButton(_ day: Date) -> some View {
        let focused = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let count = load[calendar.startOfDay(for: day)] ?? 0
        let date = OLFormat.eyebrowDate(day, calendar: calendar)
        let offset = CompactText.dayOffset(from: today, to: day, calendar: calendar)
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        return Button { selection = day } label: {
            VStack(spacing: 4) {
                Text(day.formatted(format.weekday(.narrow)))
                    .font(OLFont.weekday)
                    .foregroundStyle(focused ? OL.ink : OL.muted)
                OLCalendarDate(number: day.formatted(format.day()), selected: focused, today: isToday,
                               count: count, foreground: offset < 0 ? OL.muted : OL.ink, namespace: selectedDay)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
            .contentShape(.hoverEffect, .rect(cornerRadius: 12))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(date + (isToday ? ", Today" : ""))
        .accessibilityValue(count == 0 ? "Nothing planned" : count == 1 ? "1 item" : "\(count) items")
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityHint(showsAgenda ? "Shows the day’s hours" : "")
        .accessibilityIdentifier("calendar.date.\(offset)")
        .modifier(PadRowDrop(target: workspace && showsAgenda && offset >= 0 ? .day(day) : nil))
    }
}

/// Tapping a meeting stays in Openlist. Opening Apple's Calendar is
/// always an explicit choice, also available on hold and to VoiceOver.
struct CalendarMeetingActions: ViewModifier {
    let item: OLTimelineItem
    let now: Date
    let calendar: Calendar
    let open: () -> Void
    @State private var details = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onTapGesture { details = true }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Shows meeting details")
            .accessibilityAction { details = true }
            .accessibilityAction(named: "Open in Calendar", open)
            .contextMenu {
                Button("Open in Calendar", systemImage: "calendar", action: open)
            } preview: {
                OLMeetingDetails(item, now: now, calendar: calendar)
            }
            .popover(isPresented: $details) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        OLMeetingDetails(item, now: now, calendar: calendar)
                        Divider()
                        Button {
                            details = false
                            open()
                        } label: {
                            Label("Open in Calendar", systemImage: "calendar")
                                .font(OLFont.link).foregroundStyle(OL.ink)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(.rect)
                        }
                        .buttonStyle(OLPressStyle())
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .presentationSizing(.fitted)
                .presentationCompactAdaptation(.popover)
                .accessibilityIdentifier("calendar.meetingDetails")
            }
    }
}

// MARK: - Day timeline

/// The day's hour grid supports dragging, nudging, completion and VoiceOver.
/// `OLDayBlock` distinguishes meetings from tasks by shape as well as colour.
struct OLDayTimeline: View {
    let items: [OLTimelineItem]
    var hours: ClosedRange<Int> = 8...19
    /// Where the now-line goes: today's time, nil on another day.
    var now: Date?
    var hourHeight: CGFloat = 44
    let scale: OLTimelineScale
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

    /// The hours column grows from 52 pt at the default text size to at most twice that.
    @ScaledMetric(relativeTo: .caption2) private var scaledGutter: CGFloat = 52
    private var gutter: CGFloat { min(scaledGutter, 104) }
    /// Where the blocks start, 6 pt past the gutter.
    private var leading: CGFloat { gutter + 6 }
    @State private var expanded: String?

    var body: some View {
        // The last label does not end the hit area. A task at 23:59
        // still needs its whole target above the bottom scroll inset.
        let end = scale.position(CGFloat(hours.count - 1) * hourHeight)
        let last = items.map { offset(of: $0.start) + OLTimeline.minimumHeight }.max() ?? 0
        let height = max(end, last)
        GeometryReader { proxy in
            canvas(width: max(0, proxy.size.width - leading - OLTimeline.trailing))
        }
        .frame(height: height, alignment: .topLeading)
        .padding(.vertical, OLTimeline.inset)
    }

    private func canvas(width: CGFloat) -> some View {
        let frames = OLTimeline.frames(items, top: offset(of:), minimum: OLTimeline.minimumHeight)
        let layout = OLTimelineColumns(items: items, frames: frames, width: width)
        return ZStack(alignment: .topLeading) {
            OLTimelineGrid(hours: hours, hourHeight: hourHeight, scale: scale, gutter: gutter, currentY: now.flatMap(nowOffset))
            if let now, let y = nowOffset(now) {
                OLNowLine(now: now, gutter: gutter, calendar: calendar).offset(y: y - 0.75)
            }
            ForEach(items) { item in
                if let rect = layout.blocks[item.id] {
                    block(item, height: rect.height - 3, width: rect.width)
                        .frame(width: rect.width, height: rect.height)
                        .opacity(item.taskID != nil && item.taskID == dragging ? 0.35 : 1)
                        .offset(x: leading + rect.minX, y: rect.minY)
                }
            }
            ForEach(layout.more) { group in
                more(group)
                    .offset(x: leading + width - OLTimeline.minimumHeight, y: group.top)
            }
            if let ghost {
                OLTimelineGhost(item: ghost)
                    .frame(width: width, height: max(OLTimeline.minimumHeight, offset(of: ghost.end) - offset(of: ghost.start)))
                    .offset(x: leading, y: offset(of: ghost.start))
            }
        }
    }

    private func more(_ group: OLTimelineColumns.More) -> some View {
        let shown = Binding(get: { expanded == group.id }, set: { expanded = $0 ? group.id : nil })
        return Button { expanded = group.id } label: {
            Text("+\(group.items.count)")
                .font(OLFont.meta.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(OL.ink)
                .frame(width: 40, height: 30)
                .background(OL.sunken, in: Capsule())
                .frame(width: OLTimeline.minimumHeight, height: OLTimeline.minimumHeight)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Show \(group.items.count) more")
        .accessibilityValue(group.items.map(\.title).joined(separator: ", "))
        .accessibilityIdentifier("timeline.overlap")
        .popover(isPresented: shown) {
            ScrollView {
                OLDayAgenda(items: group.items, calendar: calendar, moment: moment ?? now, nudge: nudge,
                            unplace: unplace, check: check, openMeeting: openMeeting) { item in
                    expanded = nil
                    open(item)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(idealWidth: 336, maxHeight: 450)
            .presentationSizing(.fitted)
            .presentationCompactAdaptation(.popover)
        }
    }

    @ViewBuilder private func block(_ item: OLTimelineItem, height: CGFloat, width: CGFloat) -> some View {
        let tick: (() -> Void)? = item.taskID == nil ? nil : check.map { check in { check(item) } }
        let drawn = OLDayBlock(item: item, height: height, width: width, calendar: calendar, check: tick)
            .frame(height: height).padding(.vertical, 1.5).contentShape(.rect)
        switch item.kind {
        case .event:
            let meeting = drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
            if let openMeeting {
                meeting.modifier(CalendarMeetingActions(item: item, now: moment ?? now ?? item.start,
                                                        calendar: calendar) { openMeeting(item) })
            } else {
                meeting
            }
        case .done:
            drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
        default:
            let button = Button { open(item) } label: { drawn }
                .buttonStyle(OLRowPressStyle())
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
                .accessibilityActions {
                    if let tick { Button("Complete", action: tick) }
                }
            if let drag, item.movable {
                button
                    .onDrag { drag(item) } preview: {
                        OLDayBlock(item: item, height: 44, calendar: calendar).frame(width: 220, height: 44)
                    }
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

    private func offset(of date: Date) -> CGFloat {
        scale.position(Self.offset(of: date, day: day, calendar: calendar, hours: hours, hourHeight: hourHeight))
    }

    /// Wall-clock hours down the grid, before making room for short blocks.
    static func offset(of date: Date, day: Date?, calendar: Calendar, hours: ClosedRange<Int>, hourHeight: CGFloat) -> CGFloat {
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
        return y >= 0 && y <= scale.position(CGFloat(hours.count - 1) * hourHeight) ? y : nil
    }
}

// MARK: - Day block

/// A block on the day's timeline. A meeting is fixed time from a calendar: a
/// neutral block with a solid bar down its leading edge, no checkbox, its
/// title heavier while it's on and quieter once it's over. A task's block is
/// `OLTimelineBlock`'s card with its round checkbox. Bar against checkbox
/// tells them apart without colour.
struct OLDayBlock: View {
    let item: OLTimelineItem
    var height: CGFloat = 22
    var width: CGFloat = .infinity
    var calendar: Calendar = .current
    var check: (() -> Void)?

    var body: some View {
        if item.kind == .event {
            meeting
        } else {
            OLTimelineBlock(item: item, height: height, width: width, calendar: calendar, check: check)
        }
    }

    private var meeting: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let on = item.emphasis == .now
        let over = item.isPast && !on
        let twoLines = height >= OLTimelineBlock.twoLines
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title.isEmpty ? "Busy" : item.title)
                    .font(OLFont.meta.weight(on ? .semibold : .medium))
                    .foregroundStyle(over ? OL.muted : OL.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !twoLines, width >= OLTimelineBlock.trailingRoom { time(CompactText.clock(item.start, calendar: calendar)) }
            }
            if twoLines {
                time([OLFormat.range(item.start, item.end, calendar: calendar), item.location].compactMap(\.self)
                    .joined(separator: " · "))
            }
        }
        .padding(.vertical, twoLines ? 6 : 2)
        .padding(.leading, 14)
        .padding(.trailing, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: twoLines ? .topLeading : .leading)
        .background {
            if item.busyOnly { CalendarBusyHatch().fill(OL.ink.opacity(0.055)) }
        }
        .background(OL.sunken, in: shape)
        .background(OL.ground, in: shape)
        .overlay(alignment: .leading) {
            if !item.busyOnly {
                Capsule().fill(item.calendarColor.opacity(over ? 0.55 : 1)).frame(width: 3)
                    .padding(.vertical, 7).padding(.leading, 5)
            }
        }
        .clipShape(shape)
    }

    private func time(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(OL.muted)
            .lineLimit(1)
    }
}

// MARK: - Day agenda

/// The day's timeline as a list, for the accessibility text sizes, where an
/// hour grid's blocks can't hold their words: a row for each block in the
/// day's order, its time over its title and both wrapping, and the now-line
/// between what's over and what's on. A task's row keeps the grid's
/// neutral checkbox, a meeting's the bar down its edge, so the
/// two still read apart by shape. A row opens what the block would, and
/// carries the same menu and VoiceOver actions; the card around it is the
/// caller's.
struct OLDayAgenda: View {
    let items: [OLTimelineItem]
    /// Where the now-line goes: today's time, nil on another day.
    var now: Date?
    var calendar: Calendar = .current
    /// The time a meeting's details count from, on any day.
    var moment: Date?
    var nudge: ((OLTimelineItem, Int) -> Void)?
    var unplace: ((OLTimelineItem) -> Void)?
    var check: ((OLTimelineItem) -> Void)?
    var openMeeting: ((OLTimelineItem) -> Void)?
    var open: (OLTimelineItem) -> Void = { _ in }

    var body: some View {
        let split = now.map { now in items.firstIndex { $0.end > now } ?? items.count }
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("Nothing on this day.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.horizontal, 16)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index == split, let now { nowLine(now, first: index == 0) }
                row(item)
                    .overlay(alignment: .top) {
                        OLSeparatorLine(separator: index == 0 || index == split ? .none : .plain)
                    }
            }
            if let now, split == items.count, !items.isEmpty { nowLine(now, first: false) }
        }
        .padding(.vertical, 4)
    }

    /// "Now · 10:40" on the ink line the grid draws: red is a deadline's.
    private func nowLine(_ now: Date, first: Bool) -> some View {
        // The words first, on one line where they fit; the rule takes the rest.
        HStack(spacing: 8) {
            Circle().fill(OL.ink).frame(width: 8, height: 8)
            Text("Now · \(CompactText.clock(now, calendar: calendar))")
                .font(OLFont.meta.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Rectangle().fill(OL.ink).frame(height: 2).frame(minWidth: 16)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now, \(now.formatted(date: .omitted, time: .shortened))")
    }

    @ViewBuilder private func row(_ item: OLTimelineItem) -> some View {
        let tick: (() -> Void)? = item.taskID == nil || item.kind == .done ? nil : check.map { check in { check(item) } }
        let drawn = HStack(alignment: .top, spacing: 12) {
            marker(item, tick: tick)
            words(item)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(item.kind == .working ? OL.accentSoft : .clear, in: OLTaskRowMetrics.cardHighlightShape)
        .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
        .contentShape(.rect)
        switch item.kind {
        case .event:
            let meeting = drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
            if let openMeeting {
                meeting.modifier(CalendarMeetingActions(item: item, now: moment ?? now ?? item.start,
                                                        calendar: calendar) { openMeeting(item) })
            } else {
                meeting
            }
        case .done:
            drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
        default:
            Button { open(item) } label: { drawn }
                .buttonStyle(OLRowPressStyle())
                .contextMenu {
                    if item.movable, item.placementID != nil {
                        if let nudge {
                            Button("Move 15 minutes earlier", systemImage: "arrow.up") { nudge(item, -15) }
                            Button("Move 15 minutes later", systemImage: "arrow.down") { nudge(item, 15) }
                        }
                        if let unplace {
                            Button("Take off the calendar", systemImage: "calendar.badge.minus") { unplace(item) }
                        }
                    }
                }
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
                .accessibilityActions {
                    if let tick { Button("Complete", action: tick) }
                    if let nudge, item.movable, item.placementID != nil {
                        Button("Move 15 minutes earlier") { nudge(item, -15) }
                        Button("Move 15 minutes later") { nudge(item, 15) }
                    }
                }
        }
    }

    /// A task's neutral checkbox, filled once done, its
    /// 44 pt target the row's leading edge; a meeting's bar.
    @ViewBuilder private func marker(_ item: OLTimelineItem, tick: (() -> Void)?) -> some View {
        if item.kind == .event {
            Capsule(style: .continuous)
                .fill(item.calendarColor.opacity(item.isPast && item.emphasis != .now ? 0.45 : 1))
                .frame(width: 4)
                .frame(maxHeight: .infinity)
                .frame(width: 22)
        } else {
            let look = OLSessionLook(kind: item.kind == .working ? .planned : item.kind)
            let circle = ZStack {
                if item.kind == .done {
                    Circle().fill(OL.success)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(OL.onSuccess)
                } else {
                    Circle().strokeBorder(look.circle, lineWidth: 1.8)
                }
            }
            .frame(width: 22, height: 22)
            .padding(.top, 2)
            if let tick {
                circle
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .onTapGesture(perform: tick)
                    .padding(-11)
                    .accessibilityHidden(true)
            } else {
                circle.accessibilityHidden(true)
            }
        }
    }

    /// The time, or what the block is doing now, over its title; a meeting's
    /// place under that.
    private func words(_ item: OLTimelineItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(when(item))
                .font(OLFont.meta.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(item.kind == .working ? OL.accentText : OL.muted)
            Text(item.title.isEmpty ? (item.kind == .event ? "Busy" : "Untitled") : item.title)
                .font(OLFont.rowTitle.weight(item.emphasis == .none ? .regular : .semibold))
                .strikethrough(item.kind == .done, color: OL.muted)
                .foregroundStyle(item.kind == .done || (item.kind == .event && item.isPast) ? OL.muted : OL.ink)
            if item.kind == .event, let location = item.location {
                Text(location).font(OLFont.meta).foregroundStyle(OL.muted)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func when(_ item: OLTimelineItem) -> String {
        let range = OLFormat.range(item.start, item.end, calendar: calendar)
        switch item.kind {
        case .timed: return CompactText.clock(item.start, calendar: calendar)
        case .working: return [range, item.detail].compactMap(\.self).joined(separator: " · ")
        case .missed: return "\(range) · carried forward"
        case .planned: return [range, item.detail].compactMap(\.self).joined(separator: " · ")
        case .done, .event: return range
        }
    }
}
