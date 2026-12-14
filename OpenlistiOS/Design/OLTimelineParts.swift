//
//  OLTimelineParts.swift
//  OpenlistiOS
//
//  Session A's parts for the Timeline (docs/design/ios-taste/A.md), kept
//  apart from the foundation's OLCalendarViews.swift so they can be promoted
//  into it later: a week strip with a scale (today larger, days gone by
//  quieter, each day's load as dots) and the day's timeline with meetings
//  told from tasks by shape as well as colour.
//

import SwiftUI

// MARK: - Week scale

/// Seven days, the week-start setting's first, as a scale rather than seven
/// equal chips: today's date larger, rounded and bold under "Today", the
/// days gone by quieter, the picked day filled in the accent. Under each
/// date, up to four dots for what's on it (`load`), as Calendar's month marks
/// its days. VoiceOver hears the day, "Today" after today's, and the count as
/// its value.
struct OLWeekScale: View {
    let days: [Date]
    @Binding var selection: Date
    var today: Date
    /// What's on each day, by its start: meetings, planned slots and tasks due.
    var load: [Date: Int] = [:]
    var calendar: Calendar = .current
    @Environment(\.olStyle) private var style

    private static let daySpacing: CGFloat = 4
    static let minimumWidth: CGFloat = 7 * 44 + 6 * daySpacing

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
        let isPast = !isToday && day < today
        let count = load[calendar.startOfDay(for: day)] ?? 0
        let ink = isSelected ? OL.onAccent : isPast ? OL.muted : OL.ink
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            withAnimation(style.animation(OLStyle.press)) { selection = day }
        } label: {
            VStack(spacing: 3) {
                Group {
                    if isToday {
                        Text("Today").font(OLFont.weekday).textCase(.uppercase)
                    } else {
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).font(OLFont.weekday)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .opacity(isSelected ? 0.9 : 0.75)
                Text(day.formatted(.dateTime.day()))
                    .font(isToday ? .system(.title2, design: .rounded, weight: .bold)
                        : .system(.body, design: .rounded, weight: isPast ? .medium : .semibold))
                    .monospacedDigit()
                dots(count, color: isSelected ? OL.onAccent : isPast ? OL.lineStrong : OL.accentRing)
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background {
                if isSelected {
                    shape.fill(OL.accent)
                } else if isToday {
                    shape.fill(OL.accentSoft)
                    shape.strokeBorder(OL.accentRing, lineWidth: 1.5)
                }
            }
            .contentShape(.rect(cornerRadius: 16))
            .contentShape(.hoverEffect, .rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(OLFormat.eyebrowDate(day, calendar: calendar) + (isToday ? ", Today" : ""))
        .accessibilityValue(count == 0 ? "" : count == 1 ? "1 thing on" : "\(count) things on")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Up to four dots, a fifth day's worth and more alike; none for an empty
    /// day, which keeps the room so the dates line up.
    private func dots(_ count: Int, color: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<min(count, 4), id: \.self) { _ in
                Circle().fill(color).frame(width: 4, height: 4)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

// MARK: - Day timeline

/// The day's hour grid in its card, as `OLTimeline` lays it out and with the
/// same drag, nudge, check and VoiceOver, drawing its blocks with
/// `OLDayBlock`: a meeting reads apart from a task by shape (a solid bar
/// down its edge, no checkbox) as well as colour.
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

    /// The hours' column, as `OLTimeline`'s: 52 pt at the default text size,
    /// widening with the hours as the text grows, up to twice that.
    @ScaledMetric(relativeTo: .caption2) private var scaledGutter: CGFloat = 52
    private var gutter: CGFloat { min(scaledGutter, 104) }
    /// Where the blocks start, 6 pt past the gutter.
    private var leading: CGFloat { gutter + 6 }

    var body: some View {
        let height = scale.position(CGFloat(hours.count - 1) * hourHeight)
        GeometryReader { proxy in
            canvas(width: max(0, proxy.size.width - leading - OLTimeline.trailing))
        }
        .frame(height: height, alignment: .topLeading)
        .padding(.vertical, OLTimeline.inset)
    }

    private func canvas(width: CGFloat) -> some View {
        let frames = OLTimeline.frames(items, top: offset(of:), minimum: OLTimeline.minimumHeight)
        return ZStack(alignment: .topLeading) {
            OLTimelineGrid(hours: hours, hourHeight: hourHeight, scale: scale, gutter: gutter)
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
                    .frame(width: width, height: max(OLTimeline.minimumHeight, offset(of: ghost.end) - offset(of: ghost.start)))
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
        let drawn = OLDayBlock(item: item, height: height, width: width, calendar: calendar, check: tick)
        switch item.kind {
        case .event:
            let meeting = drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
            if let openMeeting {
                meeting
                    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 7, style: .continuous))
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
                        OLDayBlock(item: item, calendar: calendar).frame(width: 220, height: 22)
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
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let on = item.emphasis == .now
        let over = item.isPast && !on
        let twoLines = height >= OLTimelineBlock.twoLines
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title.isEmpty ? "Busy" : item.title)
                    .font(OLFont.timelineBlock.weight(on ? .bold : .semibold))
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
        .padding(.vertical, 3)
        .padding(.leading, 11)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OL.info.opacity(on ? 0.2 : over ? 0.06 : 0.12), in: shape)
        // Solid, so the grid's lines and the now-line pass under it.
        .background(OL.surface, in: shape)
        .overlay(alignment: .leading) {
            Rectangle().fill(item.calendarColor.opacity(over ? 0.45 : 1)).frame(width: 3)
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
        .background(item.kind == .working ? OL.accentSoft : .clear)
        .contentShape(.rect)
        switch item.kind {
        case .event:
            let meeting = drawn
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OLTimeline.spoken(item, calendar: calendar))
            if let openMeeting {
                meeting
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
        let missed = item.kind == .missed
        return VStack(alignment: .leading, spacing: 3) {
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
