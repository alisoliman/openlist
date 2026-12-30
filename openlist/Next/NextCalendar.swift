//
//  NextCalendar.swift
//  openlist
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Three ways to read the same week. The date controls stay put while
/// scrolling the hours, and keep their selection when the view changes.
struct NextCalendarScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @State private var drag = NXCalendarDrag()
    @State private var hidden = NXCalendarHidden()
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var showsPlanner = false
    @State private var page: CGFloat = 0

    var body: some View {
        let workbench = env.workbench
        TimelineView(.everyMinute) { context in
            let now = context.now
            let calendar = env.settings.calendar
            let selected = calendar.startOfDay(for: workbench.calendarStart(now: now))
            let agenda = CalendarAgenda(containing: selected, now: now, calendar: calendar, library: library,
                                        coordinator: env.calendar, meetings: meetings, closing: Set(workbench.closing.keys))
            GeometryReader { room in
                let canPlan = selected >= calendar.startOfDay(for: now) || workbench.calendarShows(now, now: now)
                let layout = NXCalendarLayout(width: room.size.width, inspecting: workbench.inspectedTaskID != nil,
                                              display: workbench.calendarDisplay, canPlan: canPlan)
                calendarPage(agenda, selected: selected, now: now, layout: layout, height: room.size.height)
            }
        }
        .environment(drag)
        .environment(hidden)
    }

    private func calendarPage(_ agenda: CalendarAgenda, selected: Date, now: Date, layout: NXCalendarLayout,
                              height: CGFloat) -> some View {
        let workbench = env.workbench
        let mode = workbench.calendarDisplay
        let days = mode == .day ? agenda.days.filter { $0.day == selected } : agenda.days
        let expanded = layout.canExpand && showsPlanner
        let inGrid = mode == .week && layout.content < NXCalendarLayout.gridWidth
        let earlier = workbench.showsEarlierCalendarDays
        let sections = agenda.sections(selected: selected)
        let waiting = expanded || layout.docked
            ? NXCalendarRail.unplanned(library: library, workbench: workbench, now: now, calendar: env.settings.calendar)
            : []
        let plannerIDs = Set(waiting.map(\.id))
        let extra = mode == .day ? days.first?.untimed.filter { row in
            row.task.map { !plannerIDs.contains($0.id) } == true
        } ?? [] : []
        let ids = rowIDs(days: days, agenda: sections.visible(earlier: earlier), extra: extra, waiting: waiting)
        let range = mode == .agenda ? nil : hourRange(days, now: now, calendar: env.settings.calendar)
        let requested = workbench.calendarRequestedTime.flatMap { time in
            env.settings.calendar.isDate(time, inSameDayAs: selected) ? time : nil
        }
        let moment = requested ?? (days.contains(where: \.isToday) ? now : nil)
        let beforeHours = mode == .day ? NXDayExtras.height(rows: (days.first?.schedule.holds.count ?? 0) + extra.count) : 0
        let offset = NXCal.openingOffset(range: range, hourHeight: workbench.calendarHourHeight, around: moment,
                                         calendar: env.settings.calendar, beforeHours: beforeHours)
        let start = NXPageStart(key: Period(mode: mode, first: days.first?.day, requested: requested),
                                offset: expanded || workbench.shownNewTask != nil ? 0 : offset)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                NXCalendarHeader(selected: selected, now: now, layout: layout, showsPlanner: $showsPlanner)
                if !inGrid {
                    NXCalendarDates(agenda: agenda, now: now, selected: selected, gutter: mode == .week ? NXCal.gutter : 0)
                        .padding(.top, 8)
                }
                NXPageScroll(rowIDs: ids, topMargin: 0, footerRoom: NXNewTaskHints.fadeHeight, start: start) {
                    VStack(alignment: .leading, spacing: 0) {
                        if !layout.docked { NXNewTaskSlot(top: 10, card: NXNewTaskCard(compact: true)) }
                        if expanded {
                            NXCalendarRail(now: now, waiting: waiting, inline: true, split: layout.split)
                                .frame(height: layout.split ? 214 : 408)
                                .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .padding(.vertical, 12)
                                .transition(NXMotion.appearing(.opacity.combined(with: .offset(y: -6)), style))
                        }
                        if mode == .agenda {
                            if !layout.docked && !expanded && env.calendar.externalCalendars.access != .allowed {
                                NXCalendarAllow(compact: true)
                                    .padding(.bottom, 12)
                            }
                            NXCalendarAgenda(sections: sections, now: now, earlier: earlier)
                                .transition(.opacity)
                        } else if let range {
                            NXCalendarWeek(agenda: agenda, days: days, selected: selected, now: now, range: range,
                                           extra: extra, inGrid: inGrid)
                                .transition(.opacity)
                        }
                    }
                    .modifier(CalendarPageTurn(page))
                    .nxPartsForNewTask(workbench, style: style)
                    .frame(width: layout.content, alignment: .leading)
                }
                .padding(.top, 8)
                .nxNewTaskHints(leading: 0, trailing: 0)
            }
            .padding(.leading, layout.leading)
            .padding(.trailing, layout.trailing)
            .padding(.top, (height < 650 ? NXShellMetrics.pageTop : NXShellMetrics.taskPageTop) + NXShellMetrics.titleOffset)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .top)
            .modifier(NXPageEntrance())
            if layout.docked {
                NXCalendarRail(now: now, waiting: waiting)
                    .frame(width: NXCalendarRail.width)
                    .frame(maxHeight: .infinity)
                    .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.vertical, NXShellMetrics.inset)
                    .padding(.leading, NXShellMetrics.gap)
                    .padding(.trailing, NXShellMetrics.inset)
                    .transition(NXMotion.appearing(.move(edge: .trailing).combined(with: .opacity), style))
            }
        }
        .onChange(of: selected) { old, date in
            guard mode == .day || !env.settings.calendar.isDate(old, equalTo: date, toGranularity: .weekOfYear) else { return }
            withAnimation(CalendarPageTurn.animation) { page += date > old ? 1 : -1 }
        }
        .onChange(of: mode) { _, _ in
            drag.end()
            if mode == .agenda { hidden.stripes = false }
            if layout.docked { showsPlanner = false }
        }
    }

    /// Clamp an overnight commitment to each day's boundaries. The night
    /// before's tail belongs at the top of this day's grid.
    private func hourRange(_ days: [CalendarDay], now: Date, calendar: Calendar) -> ClosedRange<Int> {
        let profile = env.calendar.preferences.profile(for: .work)
        let windows = days.flatMap { profile.windows(on: $0.day, calendar: calendar) }
        var times: [(Date, Date)] = []
        for day in days {
            guard let end = calendar.date(byAdding: .day, value: 1, to: day.day) else { continue }
            times += day.schedule.items.map { (max(day.day, $0.start), min(end, $0.end)) }
            times += day.timed.map { ($0.time, min(end, $0.time.addingTimeInterval(60))) }
        }
        return CalendarFreeTime.hourRange(windows: windows, items: times,
                                          now: days.contains(where: \.isToday) ? now : nil, calendar: calendar)
    }

    private struct Period: Hashable {
        let mode: CalendarDisplay
        let first: Date?
        let requested: Date?
    }

    /// The order on screen drives keyboard navigation. Visit each task
    /// once, even if it has several sessions or also appears in the queue.
    private func rowIDs(days: [CalendarDay], agenda: [CalendarDay], extra: [CalendarDay.Row], waiting: [Block]) -> [UUID] {
        let calendar = env.settings.calendar
        let workbench = env.workbench
        guard let first = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last.day) else { return [] }
        var seen = Set<UUID>()
        let ids: [UUID]
        if workbench.calendarDisplay == .agenda {
            ids = agenda.flatMap { $0.tasks.map(\.id) }
        } else {
            let blocks = Self.blockRows(env.calendar.visibleBlocks, from: first.day, to: end,
                                        pilled: Set(hidden.blocks.values.joined()), timed: days.flatMap(\.timed))
            let summaries = workbench.calendarDisplay == .week ? days.compactMap { $0.summaryTask?.id } : []
            ids = summaries + extra.compactMap { $0.task?.id } + blocks
        }
        return (ids + waiting.map(\.id)).filter { seen.insert($0).inserted }
    }

    /// The week's blocks' tasks in time order, each once, passing by the
    /// blocks in a "+N" pill.
    static func blockRows(_ blocks: [PlannedBlock], from start: Date, to end: Date, pilled: Set<String>,
                          timed: [NXCalendarTime] = []) -> [UUID] {
        var seen = Set<UUID>()
        var items: [(id: String, date: Date, task: UUID)] = blocks
            .filter { $0.end > start && $0.start < end }
            .map { ($0.id, $0.start, $0.taskID) }
        items += timed.map { ($0.id, $0.time, $0.task.id) }
        return items.filter { !pilled.contains($0.id) }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .map(\.task).filter { seen.insert($0).inserted }
    }
}

/// The blocks each narrow day keeps in a "+N" pill.
@Observable
final class NXCalendarHidden {
    var blocks: [Date: Set<String>] = [:]
    /// The week in view draws striped busy time, which the rail explains.
    var stripes = false
}

/// Measure the space left by the sidebar and inspector. Keep all seven
/// columns aligned even when midnight moves the current day forward.
struct NXCalendarLayout {
    let docked: Bool
    let canExpand: Bool
    let content: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    var split: Bool { content >= 580 }

    init(width: CGFloat, inspecting: Bool, display: CalendarDisplay = .week, canPlan: Bool = true) {
        let rail = NXCalendarRail.width + NXShellMetrics.gap + NXShellMetrics.inset
        leading = width < 480 ? 16 : NXShellMetrics.pageSide
        trailing = width < 480 ? 16 : 28
        let usable = width - leading - trailing
        // Day only needs one readable column. Keep its tasks close enough
        // to drag straight onto the hours, including on a laptop.
        let minimum = display == .day ? 500 : Self.gridWidth
        docked = canPlan && !inspecting && usable - rail >= minimum
        canExpand = canPlan && !inspecting && !docked
        content = max(0, usable - (docked ? rail : 0))
    }

    static let gridWidth = NXCal.gutter + 7 * NXCal.minColumn
}

/// The sizes the week is drawn at (MacCalendar).
enum NXCal {
    /// An hour at rest; pinch and ⌘+/⌘− change it between these.
    static let hourHeight: CGFloat = 64
    static let hourHeights: ClosedRange<CGFloat> = 28...220
    /// The hour labels' column.
    nonisolated static let gutter: CGFloat = 50
    /// A day column at its narrowest, before the week scrolls sideways.
    nonisolated static let minColumn: CGFloat = 82
    /// Give a linked slot or the current hour some context. Short
    /// mornings still open on the day's heading.
    static func openingOffset(range: ClosedRange<Int>?, hourHeight: CGFloat, around moment: Date?, calendar: Calendar,
                              beforeHours: CGFloat = 0) -> CGFloat {
        guard let range, let moment else { return 0 }
        let passed = calendar.component(.hour, from: moment) - range.lowerBound
        let position = beforeHours + CGFloat(passed) * hourHeight
        return position < 3 * hourHeight ? 0 : position - hourHeight
    }

    /// The day's items, at their times, with what takes the first columns:
    /// the work going on or paused, then meetings, then tasks; the task with
    /// the keyboard or open in its details is marked, to be brought into
    /// view if it's hidden.
    static func hourItems(events: [FixedBusyTime], blocks: [PlannedBlock], timed: [NXCalendarTime],
                          env: AppEnvironment, minimumHeight: Double = 26, top: (Date) -> CGFloat) -> [CalendarFreeTime.DayItem] {
        func y(_ time: Date) -> Double { Double(top(time)) }
        let workbench = env.workbench
        let meetings = events.map { event in
            let item = CalendarOverlapLayout.Item.event(event, y: y)
            return CalendarFreeTime.DayItem(id: item.id, top: item.top, height: max(minimumHeight, item.height), end: item.end, tier: 1)
        }
        let tasks = blocks.map { block in
            let item = CalendarOverlapLayout.Item.block(block, y: y)
            return CalendarFreeTime.DayItem(id: item.id, top: item.top, height: max(minimumHeight, item.height), end: item.end,
                                            tier: block.isActive || env.calendar.pausedBlockID == block.id ? 0 : 2,
                                            focused: workbench.focusID == block.taskID || env.navigator.openTaskID == block.taskID)
        }
        let times = timed.map { entry in
            CalendarFreeTime.DayItem(id: entry.id, top: y(entry.time) + 1, height: minimumHeight,
                                     focused: workbench.focusID == entry.task.id || env.navigator.openTaskID == entry.task.id)
        }
        return meetings + tasks + times
    }

    static func positions(_ slots: [String: CalendarFreeTime.DayItem], in day: CalendarFreeTime.DayLayout) -> [String: [Double]] {
        slots.mapValues { item in
            [item.top, item.height, Double(day.frames[item.id]?.column ?? -1), Double(day.frames[item.id]?.columns ?? 0)]
        }
    }

    /// Keep a time and title readable beside the tasks on Today.
    static let scheduleMinimum: CGFloat = 108

    static let nowLine = NX.ink
    /// A planned task's grey block, the ink at 14%.
    static let taskFill = NX.ink(0.14)

    /// The "+N" list's height: its rows', scrolling past ten.
    static func moreHeight(rows: Int) -> CGFloat { min(CGFloat(rows) * 32 + 14, 334) }

    /// Whether `title` wraps between its words on lines `width` wide: when
    /// a word is wider than that, the title keeps to one line, cut short,
    /// rather than breaking the word.
    static func wraps(_ title: String, in width: CGFloat) -> Bool {
        guard width.isFinite else { return true }
        let font = NSFont.systemFont(ofSize: NXType.callout, weight: .semibold)
        return title.split(whereSeparator: \.isWhitespace).allSatisfy {
            // A point to spare for glyphs rounding up as SwiftUI lays them out.
            (String($0) as NSString).size(withAttributes: [.font: font]).width + 1 <= width
        }
    }
}

// MARK: - Header

private struct NXCalendarHeader: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let selected: Date
    let now: Date
    let layout: NXCalendarLayout
    @Binding var showsPlanner: Bool

    var body: some View {
        let workbench = env.workbench
        let separate = layout.content < 410
        VStack(alignment: .leading, spacing: 8) {
            NXBarePageHeader(title: "Calendar") {
                if !separate { modes }
                NXNewTaskButton()
            }
            if separate { modes }
            HStack(spacing: 8) {
                monthTitle
                Spacer(minLength: 0)
                if layout.content >= 485, workbench.calendarDisplay != .agenda {
                    HStack(spacing: 0) {
                        zoom(-1)
                        zoom(1)
                    }
                }
                if layout.canExpand, layout.content >= 360 { planner }
                if !env.settings.calendar.isDate(selected, inSameDayAs: now) {
                    Button("Today") { workbench.selectCalendarDate(now, now: now) }
                        .font(.system(size: NXType.body, weight: .semibold))
                        .buttonStyle(NXPressable(.well(8)))
                        .help("Jump to today")
                        .transition(.opacity)
                }
                HStack(spacing: 2) {
                    step(-1)
                    step(1)
                }
            }
        }
        .padding(.bottom, NXShellMetrics.titleOffset)
    }

    private var modes: some View {
        CalendarViewSwitch(selection: env.workbench.calendarDisplay, compact: layout.content < 500) { display in
            withAnimation(NXMotion.fade) { env.workbench.calendarDisplay = display }
        }
    }

    private var planner: some View {
        Button {
            withAnimation(NXMotion.state(style)) { showsPlanner.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet")
                if layout.content >= 550 { Text("Unplanned") }
            }
            .font(.system(size: NXType.body, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .foregroundStyle(showsPlanner ? NX.onPrimary : NX.textSecondary)
            .background(showsPlanner ? NX.ink : NX.well, in: .capsule)
        }
        .buttonStyle(NXPressable(.dim))
        .accessibilityLabel("Unplanned tasks")
        .accessibilityValue(showsPlanner ? "Expanded" : "Collapsed")
        .help(showsPlanner ? "Hide unplanned tasks" : "Show unplanned tasks and free time")
    }

    @ViewBuilder private var monthTitle: some View {
        let calendar = env.settings.calendar
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        let month = selected.formatted(format.month(.wide).year())
        let title = ViewThatFits(in: .horizontal) {
            Text(month).fixedSize()
            Text(selected.formatted(format.month(.abbreviated).year()))
        }
        .font(.system(size: NXType.row, weight: .medium))
        .foregroundStyle(NX.textSecondary)
        .lineLimit(1)
        if let offset = CalendarFreeTime.upcomingMonth(of: [selected], now: now, calendar: calendar) {
            Button { env.workbench.openUpcoming(.month, offset: offset) } label: {
                HStack(spacing: 6) {
                    title
                    Image(systemName: "chevron.forward")
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(NXPressable(.dim))
            .help("Show \(month) tasks in Upcoming")
            .accessibilityLabel(month)
            .accessibilityHint("Shows this month in Upcoming")
        } else {
            title
        }
    }

    private func zoom(_ direction: Int) -> some View {
        let out = direction < 0
        let limit = out ? NXCal.hourHeights.lowerBound : NXCal.hourHeights.upperBound
        return Button { env.workbench.zoomCalendar(by: direction) } label: {
            Image(systemName: out ? "minus.magnifyingglass" : "plus.magnifyingglass")
                .font(.system(size: NXGlyph.bar, weight: .medium))
        }
        .buttonStyle(NXIconButtonStyle(size: 32, radius: 16))
        .disabled(env.workbench.calendarHourHeight == limit)
        .help(out ? "Zoom out (⌘−)" : "Zoom in (⌘+)")
        .accessibilityLabel(out ? "Zoom out" : "Zoom in")
    }

    private func step(_ direction: Int) -> some View {
        let unit = env.workbench.calendarDisplay == .day ? "day" : "week"
        let label = direction < 0 ? "Previous \(unit)" : "Next \(unit)"
        return Button { env.workbench.stepCalendar(by: direction, now: now) } label: {
            Image(systemName: direction < 0 ? "chevron.backward" : "chevron.forward")
                .font(.system(size: NXGlyph.bar, weight: .medium))
        }
        .buttonStyle(NXIconButtonStyle(size: 34, radius: 10))
        .help(label)
        .accessibilityLabel(label)
    }
}

struct NXCalendarDateDrop: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    let date: Date

    func body(content: Content) -> some View {
        content
            .overlay { NXDayTargetRing(shown: drag.dayTarget == date) }
            .onDrop(of: [NXCalendarDrag.type], delegate: NXDayHeadDrop(date: date, drag: drag, workbench: env.workbench,
                                                                       session: env.navigator.blockDragSessionID,
                                                                       calendar: env.settings.calendar))
    }
}

// MARK: - Week and Day

/// On a narrow window the hour labels stay visible as you scroll the
/// seven days. The headings and all-day items travel with their columns.
private struct NXCalendarWeek: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(NXCalendarHidden.self) private var hidden
    let agenda: CalendarAgenda
    let days: [CalendarDay]
    let selected: Date
    let now: Date
    let range: ClosedRange<Int>
    let extra: [CalendarDay.Row]
    let inGrid: Bool
    @State private var pinchBase: CGFloat?

    var body: some View {
        let hourHeight = env.workbench.calendarHourHeight
        let height = CGFloat(range.upperBound - range.lowerBound) * hourHeight
        let showsToday = days.contains(where: \.isToday)
        let striped = days.contains { $0.events.contains(where: \.isBusyOnly) }
        let first = firstBlocks
        VStack(alignment: .leading, spacing: 0) {
            if days.count == 1, let day = days.first {
                NXDayExtras(day: day, rows: extra, now: now)
            }
            HStack(alignment: .bottom, spacing: 0) {
                NXHourGutter(range: range, hourHeight: hourHeight, now: showsToday ? now : nil)
                    .frame(width: NXCal.gutter, height: height, alignment: .topLeading)
                if inGrid {
                    ScrollView(.horizontal) {
                        VStack(spacing: 0) {
                            NXCalendarDates(agenda: agenda, now: now, selected: selected)
                            hours(range: range, hourHeight: hourHeight, height: height, first: first)
                        }
                        .frame(width: NXCalendarLayout.gridWidth - NXCal.gutter)
                    }
                    .defaultScrollAnchor(UnitPoint(x: CGFloat(agenda.dates.firstIndex(of: selected) ?? 0) / 6, y: 0))
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                } else {
                    hours(range: range, hourHeight: hourHeight, height: height, first: first)
                }
            }
            // Even a task at 23:59 gets its full hit area and time label.
            .padding(.bottom, 28)
        }
        .onChange(of: striped, initial: true) { _, striped in
            if hidden.stripes != striped { hidden.stripes = striped }
        }
        .gesture(MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let base = pinchBase ?? hourHeight
                if pinchBase == nil { pinchBase = base }
                env.workbench.calendarHourHeight = Workbench.clampHourHeight(base * value.magnification)
            }
            .onEnded { _ in pinchBase = nil })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Zoom in") { env.workbench.zoomCalendar(by: 1) }
        .accessibilityAction(named: "Zoom out") { env.workbench.zoomCalendar(by: -1) }
    }

    /// The first visible slot per task is the scroll destination. An
    /// overnight slot can occur in two columns with the same block ID.
    private var firstBlocks: [Date: Set<String>] {
        var seen = Set<UUID>()
        var first: [Date: Set<String>] = [:]
        for day in days {
            let pilled = hidden.blocks[day.day] ?? []
            for block in day.blocks where !pilled.contains(block.id) && seen.insert(block.taskID).inserted {
                first[day.day, default: []].insert(block.id)
            }
        }
        return first
    }

    private func hours(range: ClosedRange<Int>, hourHeight: CGFloat, height: CGFloat,
                       first: [Date: Set<String>]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(range), id: \.self) { hour in
                NXHairline(NX.ink(0.08))
                    .offset(y: CGFloat(hour - range.lowerBound) * hourHeight)
            }
            HStack(spacing: 0) {
                ForEach(days) { day in
                    NXDayColumn(date: day.day, now: now, range: range, hourHeight: hourHeight,
                                blocks: day.blocks, events: day.events, timed: day.timed, anchors: first[day.day] ?? [])
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .overlay(alignment: .leading) {
                            if days.count > 1 {
                                Rectangle().fill(NX.ink(0.05)).frame(width: 0.5).allowsHitTesting(false)
                            }
                        }
                        .overlay { NXDayTargetRing(shown: drag.dayTarget == day.day, fills: true) }
                }
            }
        }
        .frame(height: height, alignment: .top)
        .padding(.top, 14)
        .transaction(value: range) { $0.animation = nil }
    }
}

private struct NXHourGutter: View {
    @Environment(AppEnvironment.self) private var env
    let range: ClosedRange<Int>
    let hourHeight: CGFloat
    let now: Date?

    var body: some View {
        let calendar = env.settings.calendar
        let y = now.map { CGFloat(CalendarOverlapLayout.hours($0, on: $0, calendar: calendar) - Double(range.lowerBound)) * hourHeight }
        ZStack(alignment: .topLeading) {
            ForEach(Array(range), id: \.self) { hour in
                let offset = CGFloat(hour - range.lowerBound) * hourHeight
                if y.map({ abs($0 - offset) > 16 }) ?? true {
                    Text(String(format: "%02d:00", hour))
                        .font(.system(size: NXType.caption).monospacedDigit())
                        .foregroundStyle(NX.textSecondary)
                        .offset(y: offset - 7)
                }
            }
            if let now, let y {
                Text(NXFormat.clock(now))
                    .font(.system(size: NXType.caption, weight: .semibold).monospacedDigit())
                    .foregroundStyle(NX.ink)
                    .offset(y: y - 7)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One day of the week: today's well, its meetings, busy time and planned
/// tasks on the hours, where a dragged task would land, and the now line.
private struct NXDayColumn: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(NXCalendarHidden.self) private var hidden
    @Environment(\.nextStyle) private var style
    let date: Date
    let now: Date
    let range: ClosedRange<Int>
    let hourHeight: CGFloat
    let blocks: [PlannedBlock]
    let events: [FixedBusyTime]
    let timed: [NXCalendarTime]
    /// The blocks named for their task, which the page scrolls to.
    let anchors: Set<String>

    /// Where `time` falls, by the clock as the hour labels are.
    private func top(_ time: Date) -> CGFloat {
        let hours = CalendarOverlapLayout.hours(time, on: date, calendar: env.settings.calendar)
        return CGFloat(min(max(hours, Double(range.lowerBound)), Double(range.upperBound)) - Double(range.lowerBound)) * hourHeight
    }

    var body: some View {
        let calendar = env.settings.calendar
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let isPast = date < calendar.startOfDay(for: now)
        let dayItems = NXCal.hourItems(events: events, blocks: blocks, timed: timed, env: env, top: top)
        let layout = Dictionary(dayItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        GeometryReader { geo in
            let minimum: CGFloat = env.workbench.calendarDisplay == .day ? 128 : 56
            let day = CalendarFreeTime.day(dayItems, width: geo.size.width, minimumColumn: minimum)
            let stops = layout.count + day.overflows.count
            ZStack(alignment: .topLeading) {
                if isToday {
                    Rectangle().fill(NX.ink(0.022))
                        .accessibilityHidden(true)
                }
                ForEach(events) { event in
                    if let slot = layout[event.id], let frame = day.frames[event.id] {
                        NXCalendarEvent(event: event, height: slot.height, width: frame.width, now: now)
                            .padding(.vertical, 1)
                            .frame(width: frame.width, height: slot.height)
                            .offset(x: frame.x, y: slot.top)
                            .zIndex(1 + Double(frame.layer))
                            .accessibilitySortPriority(Double(stops - frame.reading))
                    }
                }
                ForEach(blocks) { block in
                    if let slot = layout[block.id], let frame = day.frames[block.id] {
                        NXCalendarBlock(block: block, now: now, height: slot.height, hourHeight: hourHeight,
                                        isToday: isToday, isPastDay: isPast,
                                        width: frame.width)
                            .padding(.vertical, 1)
                            .frame(width: frame.width, height: slot.height)
                            .offset(x: frame.x, y: slot.top)
                            .zIndex(1 + Double(frame.layer))
                            .accessibilitySortPriority(Double(stops - frame.reading))
                            .id(anchors.contains(block.id) ? AnyHashable(block.taskID) : AnyHashable(block.id))
                    }
                }
                ForEach(timed) { entry in
                    if let slot = layout[entry.id], let frame = day.frames[entry.id] {
                        NXTimedTask(entry: entry, width: frame.width, now: now)
                            .frame(width: frame.width, height: slot.height)
                            .offset(x: frame.x, y: slot.top)
                            .zIndex(1 + Double(frame.layer))
                            .accessibilitySortPriority(Double(stops - frame.reading))
                            .id(entry.task.id)
                    }
                }
                NXCalendarOverflows(day: day, events: events, blocks: blocks, timed: timed, now: now)
                NXDayGhost(date: date, calendar: calendar, width: geo.size.width, top: top)
                    .zIndex(Double(stops + 2))
                if isToday, now >= calendar.date(bySettingHour: range.lowerBound, minute: 0, second: 0, of: date) ?? now,
                   CalendarOverlapLayout.hours(now, on: date, calendar: calendar) <= Double(range.upperBound) {
                    // The now line runs under what's planned, so it never
                    // crosses a block's words; its dot at the day's edge stays
                    // over them, so the time still shows through a block.
                    Rectangle().fill(NXCal.nowLine)
                        .frame(height: 1.5)
                        .offset(y: top(now) - 0.75)
                        .animation(style.slides ? .linear(duration: 0.6) : nil, value: top(now))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(0.5)
                    Circle().fill(NXCal.nowLine)
                        .frame(width: 7, height: 7)
                        .offset(x: -3.5, y: top(now) - 3.5)
                        .animation(style.slides ? .linear(duration: 0.6) : nil, value: top(now))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(Double(stops + 1))
                }
            }
            // A new hour range re-lays the column at once; a zoom, a move or a
            // new block moves its items into place.
            .transaction(value: range) { $0.animation = nil }
            .animation(NXMotion.layout(style), value: NXCal.positions(layout, in: day))
            // Blocks in a "+N" pill, which J/K passes by.
            .onChange(of: Set(day.overflows.flatMap(\.hidden)), initial: true) { _, ids in
                if hidden.blocks[date, default: []] != ids { hidden.blocks[date] = ids }
            }
        }
        .onDisappear { hidden.blocks[date] = nil }
        .onDrop(of: [NXCalendarDrag.type], delegate: NXDayDrop(date: date, range: range, hourHeight: hourHeight, drag: drag,
                                                               workbench: env.workbench, session: env.navigator.blockDragSessionID,
                                                               calendar: calendar))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }
}

/// Where a dragged task would land on a day, apart from the day's items so a
/// drag's snaps from quarter to quarter redraw only this.
private struct NXDayGhost: View {
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(\.nextStyle) private var style
    let date: Date
    let calendar: Calendar
    let width: CGFloat
    let top: (Date) -> CGFloat

    var body: some View {
        if let target = drag.target, calendar.isDate(target.day, inSameDayAs: date) {
            NXDropGhost(target: target)
                .frame(width: max(0, width - 6), height: max(24, top(target.end) - top(target.start) - 4))
                .offset(x: 3, y: top(target.start) + 2)
                .animation(NXMotion.layout(style, NXMotion.press), value: target)
        }
    }
}

/// Show the complete name and meeting details even from a narrow lane.
private struct NXCalendarEvent: View {
    let event: FixedBusyTime
    let height: CGFloat
    let width: CGFloat
    let now: Date
    @State private var showsDetails = false

    var body: some View {
        let live = event.start <= now && now < event.end
        let title = event.isBusyOnly || event.title.isEmpty ? "Busy" : event.title
        Button { showsDetails = true } label: {
            NXScheduleMeeting(meeting: event, height: height, width: width, now: now, emphasis: live ? .current : .none)
        }
        .buttonStyle(NXPressable(.dim))
        .help(title + " · " + NXMeetingDetails.spoken(event))
        .accessibilityLabel(title)
        .accessibilityValue(NXMeetingDetails.spoken(event))
        .popover(isPresented: $showsDetails) {
            NXMeetingDetails(meeting: event, now: now)
                .frame(width: 276)
        }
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
    var foreground: Color { filled ? onAccent : done ? NX.textSecondary : NX.ink }
    var fill: Color { filled ? accent : done ? NX.well : missed ? NX.card.opacity(0.7) : NX.surface }
    var ring: Color { filled || done || missed ? .clear : working ? NX.ink(0.2) : NX.border }
    /// The checkbox's ring while the task is open.
    var circle: Color { filled ? onAccent : working ? NX.ink : listColor ?? NX.ink(0.45) }
    /// The time and state under the title.
    var detail: Color { filled ? onAccent.opacity(0.85) : NX.textSecondary }
    /// The raised work's leading rule, in the ink.
    var rule: Color? { working && raised ? accent : nil }
    /// The dashes around a slot gone by.
    static let missedDash = NX.ink(0.36)
}

/// A block placed from either Calendar or Today arrives as its row leaves
/// the planning list. Both screens use the same order and the same clock.
struct NXPlannedArrival: ViewModifier {
    let taskID: UUID
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var appeared = false

    func body(content: Content) -> some View {
        let place = env.workbench.freshBlockQueue.firstIndex(of: taskID)
            ?? (env.workbench.freshBlockTaskID == taskID ? 0 : nil)
        // A new block starts out of sight. Replanning an existing block
        // never hides it for a frame while the rest of the day moves.
        let waiting = place != nil && !appeared
        content
            .offset(y: waiting && style.slides ? -8 : 0)
            .opacity(waiting ? 0 : 1)
            .onAppear {
                guard !appeared else { return }
                if let place {
                    withAnimation(NXMotion.stagger(style, index: place, NXMotion.snappy)) { appeared = true }
                } else { appeared = true }
            }
    }
}

/// A task planned on the calendar: a paper block with its title, ink while
/// it's being worked on, struck through once done, dashed when its time
/// went by without it. A click opens it; it drags to another time, or back
/// onto Not planned yet.
private struct NXCalendarBlock: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(\.colorScheme) private var scheme
    @Environment(\.nextLibrary) private var library
    let block: PlannedBlock
    let now: Date
    let height: CGFloat
    let hourHeight: CGFloat
    let isToday: Bool
    let isPastDay: Bool
    let width: CGFloat
    @State private var hovering = false
    @State private var pointer = NXPointer()
    /// Move Planned Time…'s picker, from the block's menu.
    @State private var moving = false

    var body: some View {
        let workbench = env.workbench
        let task = env.store.block(id: block.taskID)
        let closing = workbench.closing[block.taskID] != nil
        let done = block.isCompleted || task?.isCompleted == true || closing
        let running = block.isActive
        let paused = env.calendar.pausedBlockID == block.id
        let working = running || paused
        let missed = !running && (isPastDay || (isToday && block.end <= now)) && !done
        let focused = env.navigator.openTaskID == block.taskID || workbench.focusID == block.taskID
        let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
        let movable = block.placementID != nil && !block.isActive && !done && task?.occurrenceID == block.occurrenceID
        // Only the block being dragged follows the drop's target.
        let lifted = drag.source?.block?.id == block.id && drag.target != nil
        let look = NXSessionLook(working: working, done: done, missed: missed, listColor: library.list(task?.listID)?.nxColor,
                                 accent: style.accent, onAccent: style.onAccent, raised: NXSessionLook.raises(scheme, style))
        let ringSpread: CGFloat = focused ? 2 : 0
        let ringOpacity: Double = focused ? 1 : 0
        let shade: Double = hovering ? -0.03 : 0
        let liftedOpacity: Double = lifted ? 0.35 : 1
        let spokenState: String? = done ? "done" : missed ? "missed" : paused ? "paused" : working ? "working" : nil
        panel(title: title, hasTask: task != nil, look: look, paused: paused)
        .overlay {
            NXFocusRing(spread: ringSpread, radius: 10)
                .fill(NX.ink.opacity(ringOpacity), style: FillStyle(eoFill: true))
                .animation(NXMotion.state(style), value: focused)
        }
        .brightness(shade)
        .animation(NXMotion.hover, value: hovering)
        .modifier(NXPlannedArrival(taskID: block.taskID))
        .opacity(liftedOpacity)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            if case let .active(point) = phase { pointer.y = point.y }
        }
        .onTapGesture { workbench.inspect(block.taskID) }
        .modifier(NXCalendarDragSource(isEnabled: movable) { dragSource() })
        .help("\(title), \(time)")
        .contextMenu { menu(movable: movable, hasTask: task != nil) }
        .sheet(isPresented: $moving) {
            WorkMovePicker(block: block) { moving = false }
                .padding(24)
                .frame(width: 400)
                .presentationBackground(NX.card)
                .environment(env)
                .environment(\.nextStyle, style)
        }
        // A stop for the keyboard, which opens it on Return as a click does.
        .focusable()
        .onKeyPress(.return) { workbench.inspect(block.taskID); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(NXCalendarBlock.spoken(title: title, start: block.start, end: block.end, state: spokenState))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { workbench.inspect(block.taskID) }
        .accessibilityAction(named: done ? "Reopen" : "Complete") {
            if block.isCompleted { workbench.reopen(block: block) } else { workbench.toggle(block.taskID) }
        }
        .accessibilityActions { actions(movable: movable, startsFocus: !done && task != nil) }
    }

    private func panel(title: String, hasTask: Bool, look: NXSessionLook, paused: Bool) -> some View {
        let workbench = env.workbench
        let done = look.done, working = look.working, missed = look.missed
        let shape = RoundedRectangle(cornerRadius: height < 30 ? 6 : 8, style: .continuous)
        let short = height < 42
        let verticalPadding: CGFloat = height < 28 ? 1 : short ? 3 : 6
        let horizontalPadding: CGFloat = width < 92 ? 4 : 8
        return HStack(alignment: .top, spacing: 6) {
            if hasTask, width >= 176 {
                NXSessionCheck(done: done, look: look) {
                    if block.isCompleted { workbench.reopen(block: block) } else { workbench.toggle(block.taskID) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                words(title, short: short, done: done, working: working, paused: paused, missed: missed, look: look)
            }
        }
        .foregroundStyle(look.foreground)
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: short ? .leading : .topLeading)
        .overlay(alignment: .leading) {
            if let rule = look.rule { Capsule().fill(rule).frame(width: 3).padding(.vertical, 4) }
        }
        .background(look.fill, in: shape)
        .background(NX.ground, in: shape)
        .overlay {
            if missed {
                shape.strokeBorder(NXSessionLook.missedDash, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            } else {
                NXHairlineBorder(shape, look.ring)
            }
        }
        .clipShape(shape)
    }

    @ViewBuilder private func words(_ title: String, short: Bool, done: Bool, working: Bool, paused: Bool,
                                    missed: Bool, look: NXSessionLook) -> some View {
        let size: CGFloat = width >= 240 && height >= 24 ? NXType.subhead : width < 92 ? NXType.caption : NXType.callout
        let room: CGFloat = width - (width >= 176 ? 34 : width < 92 ? 8 : 16)
        let showTime = !short && width >= 82
        let tall: CGFloat = height - 2 - (showTime ? 16 : 0)
        let lines: Int = short || !NXCal.wraps(title, in: room) ? 1
            : CalendarFreeTime.titleLines(height: tall, padding: 6, line: size * 1.25)
        let state = paused ? " · paused" : working ? " · working" : missed ? " · missed" : ""
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title)
                .font(.system(size: size, weight: .semibold))
                .strikethrough(done)
                .lineSpacing(1)
                .lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
            if short, width > 240 {
                Spacer(minLength: 0)
                Text(NXFormat.clock(block.start))
                    .font(.system(size: NXType.caption).monospacedDigit())
                    .foregroundStyle(look.detail)
                    .fixedSize()
            }
        }
        if showTime {
            Text(width >= 146 ? time + state : time)
                .font(.system(size: width >= 240 ? NXType.callout : NXType.caption).monospacedDigit())
                .foregroundStyle(look.detail)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
    }

    @ViewBuilder private func menu(movable: Bool, hasTask: Bool) -> some View {
        let workbench = env.workbench
        if movable {
            Button("Move Planned Time…") { moving = true }
            Button("Remove from Calendar") { workbench.unplace(block) }
            Divider()
        }
        if hasTask { NXTaskMenu(ids: [block.taskID], surface: .calendar, session: block) }
    }

    @ViewBuilder private func actions(movable: Bool, startsFocus: Bool) -> some View {
        let workbench = env.workbench
        if movable {
            Button("Move Planned Time…") { moving = true }
            Button("Remove from Calendar") { workbench.unplace(block) }
        }
        if startsFocus { Button("Start Focus") { workbench.openFocus(on: block.taskID) } }
    }

    private var time: String { "\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))" }

    /// Held where the pointer was, so the block keeps under it as it moves.
    private func dragSource() -> NXCalendarDrag.Source {
        NXCalendarDrag.Source(taskID: block.taskID, block: block, minutes: max(5, Int(block.durationMinutes.rounded())),
                              grab: Double(pointer.y + 1) / Double(hourHeight) * 60)
    }

    /// What VoiceOver says: "Draft Q3 OKRs, 13:00 to 14:30, working".
    static func spoken(title: String, start: Date, end: Date, state: String?) -> String {
        ([title, "\(NXFormat.clock(start)) to \(NXFormat.clock(end))"] + (state.map { [$0] } ?? [])).joined(separator: ", ")
    }

}

// MARK: - The rail

/// What fits the free time now, Not planned yet with its estimates and
/// Plan, and what the stripes are.
private struct NXCalendarRail: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(NXCalendarHidden.self) private var hidden
    let now: Date
    let waiting: [Block]
    var inline = false
    var split = false
    /// Keep a task in the list until its block appears on the calendar.
    @State private var landed: Set<UUID> = []

    /// 300 inside its 16pt sides.
    static let width: CGFloat = 332

    var body: some View {
        let landing = env.workbench.freshBlockQueue.filter { id in !landed.contains(id) && !waiting.contains { $0.id == id } }
            .compactMap { env.store.block(id: $0) }
        let tasks = (waiting + landing).sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        let layout = split
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 18))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        layout {
            if split {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        suggestions(waiting)
                        hours
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 230)
            } else {
                suggestions(waiting)
            }
            queue(tasks: tasks, waiting: waiting)
            if !split { hours }
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        // A block dropped on the rail comes off the calendar.
        .overlay {
            if drag.unplanning {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(NX.dropRing, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .padding(4)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(NXMotion.hover, value: drag.unplanning)
        .contentShape(Rectangle())
        .onDrop(of: [NXCalendarDrag.type], delegate: NXUnplanDrop(drag: drag, workbench: env.workbench,
                                                                  session: env.navigator.blockDragSessionID))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Not planned yet")
    }

    /// Automatic planning starts now. While browsing another day or
    /// week, offer direct placement on that date instead.
    private var includesToday: Bool { env.workbench.calendarShows(now, now: now) }

    /// What the stripes are, only while the week draws some, and the working hours.
    private var footnote: String {
        let hours = CalendarFreeTime.workingHours(env.calendar.preferences.profile(for: .work))
        return ((hidden.stripes ? ["Striped blocks are busy time from your other calendars."] : [])
                + (hours.map { ["Working hours \($0)."] } ?? [])).joined(separator: " ")
    }

    @ViewBuilder private func suggestions(_ waiting: [Block]) -> some View {
        // Until Openlist may read the calendar, the week shows the tasks
        // alone, and this asks for the events beside them.
        if env.calendar.externalCalendars.access != .allowed {
            NXCalendarAllow(compact: true)
                .transition(.opacity)
        }
        if includesToday {
            NXFreeTimeCard(now: now, candidates: waiting)
        }
    }

    private var hours: some View {
        Text(footnote)
            .font(.system(size: NXType.callout))
            .foregroundStyle(NX.textSecondary)
            .lineSpacing(NXType.callout * 0.5 - (NX.lineHeight(NXType.callout) - NXType.callout))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func queue(tasks: [Block], waiting: [Block]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Not planned yet")
                    .font(.system(size: NXType.row, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if includesToday {
                    Button { env.workbench.fit(waiting.map(\.id)) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                            Text("Plan").font(.system(size: NXType.body, weight: .semibold))
                        }
                        .foregroundStyle(NX.ink)
                        .frame(height: 30)
                        .padding(.horizontal, 12)
                        .background(NX.chosenFill, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NXPressable(.dim))
                    .disabled(waiting.isEmpty)
                    .opacity(waiting.isEmpty ? 0.4 : 1)
                    .help("Place everything in free time")
                }
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    // The new-task row, for the day in view, ahead of what waits.
                    if !inline { NXNewTaskSlot(card: NXNewTaskCard(compact: true)) }
                    ForEach(tasks) { task in
                        NXUnplannedRow(task: task, now: now, canFit: includesToday)
                            .transition(NXMotion.row(style))
                    }
                    if tasks.isEmpty {
                        Text("No tasks waiting for a slot.")
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .transition(NXMotion.appearing(.opacity, style))
                    }
                }
                .padding(.bottom, 8)
                .animation(NXMotion.layout(style), value: tasks.map(\.id))
                .nxPartsForNewTask(env.workbench, style: style)
            }
            // A new Plan cancels any arrivals from the previous one.
            .task(id: env.workbench.freshBlockQueue) {
                landed = []
                await NXMotion.animateBatch(env.workbench.freshBlockQueue, style: style) {
                    landed.formUnion($0)
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The open tasks due soon or picked for today with no block yet, the
    /// soonest due first.
    static func unplanned(library: NextLibrary, workbench: Workbench, now: Date, calendar: Calendar) -> [Block] {
        let placed = workbench.placedTaskIDs(now: now)
        let day = workbench.calendarStart(now: now)
        let today = calendar.isDate(day, inSameDayAs: now)
        let week = CalendarWeek.span(from: day, calendar: calendar)
        let currentWeek = now >= week.start && now < week.end
        return library.open.filter { task in
            guard !task.includesTime, !placed.contains(task.id), workbench.closing[task.id] == nil, workbench.handoffs?.isAway(task.id) != true else { return false }
            if workbench.calendarDisplay == .day {
                if let due = task.dueDate {
                    return calendar.isDate(due, inSameDayAs: day) || (today && due < calendar.startOfDay(for: now))
                }
                return today && workbench.isPlanned(task)
            }
            if !currentWeek {
                guard let due = task.dueDate else { return false }
                return due >= week.start && due < week.end
            }
            if let due = task.dueDate, CalendarWeek.isDueSoon(due, now: now, calendar: calendar) { return true }
            return workbench.isPlanned(task)
        }
        .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    /// Plan At opens on the selected day. A task's own future time
    /// takes priority over the first working hour on that day.
    static func slot(for task: Block, minutes: Int, now: Date, env: AppEnvironment) -> PlannedBlock {
        let calendar = env.settings.calendar
        let date = env.workbench.calendarDisplay == .day ? env.workbench.calendarStart(now: now) : task.dueDate ?? now
        let category = env.store.list(id: task.listID).flatMap { AvailabilityCategory(rawValue: $0.availabilityCategoryRaw) } ?? .work
        let windows = env.calendar.preferences.profile(for: category).windows(on: date, calendar: calendar)
        let start = CalendarFreeTime.proposedStart(on: date, at: task.includesTime ? task.dueDate : nil,
                                                   windows: windows, now: now, calendar: calendar)
        return PlannedBlock(id: "plan-\(task.id)", taskID: task.id, occurrenceID: task.occurrenceID, start: start,
                            end: start.addingTimeInterval(TimeInterval(minutes * 60)), isPinned: true)
    }
}

/// "Free until 14:00": the free stretch now, a task that fits it, Start
/// and Suggest another.
private struct NXFreeTimeCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let now: Date
    let candidates: [Block]
    /// How many times Suggest another was pressed.
    @State private var turn = 0
    /// Today's meetings, read again only when the calendars change.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()

    var body: some View {
        let workbench = env.workbench
        if let task = workbench.workTask {
            // While there's work under way, the card is that work.
            let paused = workbench.isWorkPaused
            card(eyebrow: paused ? "Paused" : "Working now", title: task.displayTitle, id: task.id) {
                // Focus as it is: Resume beside it sets paused work going.
                Button { workbench.openFocus(on: task.id, resumes: false) } label: {
                    primaryLabel(symbol: "scope", text: "Focus")
                }
                .buttonStyle(NXPressable(.lift))
                .help("Open Focus")
                Button { workbench.toggleWorkPause() } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: NXGlyph.row, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffectsRemoved(!style.slides)
                        .foregroundStyle(NX.ink)
                        .frame(width: 36, height: 36)
                        .background(NX.well, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help(paused ? "Resume" : "Pause")
                .accessibilityLabel(paused ? "Resume" : "Pause")
            }
        } else if let window = freeWindow(), let task = suggestion(fitting: window) {
            let minutes = estimate(task)
            card(eyebrow: CalendarFreeTime.label(window, now: now), title: task.displayTitle, id: task.id) {
                Button { workbench.openFocus(on: task.id) } label: {
                    primaryLabel(symbol: "play.fill", text: "Start \(CalendarFreeTime.estimate(minutes))")
                }
                .buttonStyle(NXPressable(.lift))
                .help("Focus on it now")
                Button { turn += 1 } label: {
                    Image(systemName: "forward.end").font(.system(size: NXGlyph.row, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .frame(width: 36, height: 36)
                        .background(NX.well, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Suggest another")
                .accessibilityLabel("Suggest another")
            }
        }
    }

    private func estimate(_ task: Block) -> Int {
        task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : env.workbench.defaultEstimate
    }

    private func card<Buttons: View>(eyebrow: String, title: String, id: UUID,
                                     @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow)
                .font(.system(size: NXType.callout, weight: .semibold))
                .foregroundStyle(NX.ink)
                .contentTransition(.opacity)
            Text(title)
                .font(.system(size: NXType.row, weight: .semibold))
                .foregroundStyle(NX.ink)
                .lineLimit(2)
                .padding(.top, 4)
                .id(id)
                .transition(NXMotion.transition(.opacity.combined(with: .offset(y: 4)), style))
            HStack(spacing: 8) { buttons() }
                .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(NXMotion.state(style), value: id)
        .accessibilityElement(children: .contain)
    }

    private func primaryLabel(symbol: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: NXGlyph.chip))
            Text(text)
                .font(.system(size: NXType.body, weight: .semibold))
                .contentTransition(NXMotion.number(style))
        }
        .foregroundStyle(NX.onPrimary)
        .frame(height: 36)
        .padding(.horizontal, 14)
        .background(NX.primaryButton, in: Capsule())
        .contentShape(Capsule())
    }

    /// The free stretch from now until what's next on today's calendar, or
    /// the end of today's hours; nil while work is under way.
    private func freeWindow() -> DateInterval? {
        guard env.workbench.workTask == nil else { return nil }
        let calendar = env.settings.calendar
        let day = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
        let windows = env.calendar.preferences.profile(for: .work).windows(on: day, calendar: calendar)
        let endMinute = windows.map(\.endMinute).max() ?? 18 * 60
        var end = CalendarOverlapLayout.time(minute: endMinute, on: day, calendar: calendar)
        if end <= now { end = tomorrow }
        let busy = meetings.busyTimes(in: DateInterval(start: day, end: tomorrow), from: env.calendar.externalCalendars)
            .filter { !$0.isAllDayHold }.map { DateInterval(start: $0.start, end: $0.end) }
            + env.calendar.visibleBlocks.filter { $0.end > now && $0.start < tomorrow && $0.end > $0.start }
            .map { DateInterval(start: $0.start, end: $0.end) }
        guard let window = CalendarFreeTime.window(now: now, busy: busy, dayEnd: end),
              window.duration >= 10 * 60 else { return nil }
        return window
    }

    /// Flagged first, then the soonest due, among those that fit the free
    /// time; Suggest another goes on to the next.
    private func suggestion(fitting window: DateInterval) -> Block? {
        let minutes = Int(window.duration / 60)
        let fitting = candidates.filter { estimate($0) <= minutes }
        let pool = (fitting.isEmpty ? candidates : fitting).sorted { a, b in
            a.isFlagged != b.isFlagged ? a.isFlagged : (a.dueDate ?? .distantFuture) < (b.dueDate ?? .distantFuture)
        }
        guard !pool.isEmpty else { return nil }
        return pool[turn % pool.count]
    }
}

/// A task waiting for a time: its grip, title and estimate. It drags onto
/// a day, lifting off the rail as it goes.
private struct NXUnplannedRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(NXCalendarDrag.self) private var drag
    let task: Block
    let now: Date
    let canFit: Bool
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        // A length of its own shows; one without is planned at the default, unsaid.
        let estimate = task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : nil
        let deadline = task.deadline.flatMap { task.isCompleted ? nil : TaskDeadline.label($0, now: now) }
        let focused = workbench.focusID == task.id || env.navigator.openTaskID == task.id
        let lifted = drag.source?.taskID == task.id && drag.source?.block == nil
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        // Typed and out of the views below, which take the compiler long enough.
        let fill: Color = lifted || hovering ? NX.card : NX.rowHover
        let shadow: Color = lifted ? NX.raisedShadow : .clear
        let ringSpread: CGFloat = focused ? 2 : 0
        let ringOpacity: Double = focused ? 1 : 0
        let tilt: Double = lifted && style.slides ? -1.5 : 0
        let scale: CGFloat = lifted && style.slides ? 1.01 : 1
        let spoken: [String?] = [deadline, estimate.map(CalendarFreeTime.estimate)]
        HStack(spacing: 10) {
            words(estimate: estimate)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background {
            shape.fill(fill)
                .shadow(color: shadow, radius: 14, y: 12)
        }
        .overlay {
            NXFocusRing(spread: ringSpread, radius: 14)
                .fill(NX.ink.opacity(ringOpacity), style: FillStyle(eoFill: true))
                .animation(NXMotion.state(style), value: focused)
                .allowsHitTesting(false)
        }
        .rotationEffect(.degrees(tilt))
        .scaleEffect(scale)
        .animation(NXMotion.state(style), value: lifted)
        .animation(NXMotion.hover, value: hovering)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .onTapGesture { workbench.inspect(task.id) }
        .id(task.id)
        // One element, its title once, the deadline and length in its value.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(task.displayTitle)
        .accessibilityValue(spoken.compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { workbench.inspect(task.id) }
        .accessibilityActions {
            if deadline != nil {
                Button("Change deadline") {
                    workbench.openDatePanel([task.id], anchor: NXDatePanelAnchor.deadline(task.id), hangsFromRow: false, deadline: true)
                }
            }
        }
        .modifier(NXCalendarTaskActions(task: task, now: now, canFit: canFit))
    }

    @ViewBuilder private func words(estimate: Int?) -> some View {
        NXGrip().foregroundStyle(NX.textTertiary)
        VStack(alignment: .leading, spacing: 2) {
            Text(task.displayTitle)
                .font(.system(size: NXType.subhead))
                .foregroundStyle(NX.ink)
                .lineLimit(2)
            NXRowDeadline(task: task, now: now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let estimate {
            Text(CalendarFreeTime.estimate(estimate))
                .font(.system(size: NXType.callout).monospacedDigit())
                .foregroundStyle(NX.textSecondary)
                .fixedSize()
        }
    }
}

/// The rail rows' drag handle: two columns of three dots.
private struct NXGrip: View {
    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 2.5, height: 2.5)
                    Circle().frame(width: 2.5, height: 2.5)
                }
            }
        }
        .frame(width: 12)
        .accessibilityHidden(true)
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
    var target: Target? {
        didSet {
            // The trackpad's click as the drop snaps to the next quarter hour.
            guard let target, target != oldValue else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }
    /// A block is over Not planned yet.
    var unplanning = false
    /// The day rows dragged from a list, Today or the Inbox are over
    /// (MacDragSelect), outlined in the ink: dropped, they're planned for it.
    var dayTarget: Date?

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

    /// A drag that ended outside the Calendar leaves nothing lifted.
    func end() {
        source = nil
        target = nil
        unplanning = false
        dayTarget = nil
    }

    /// Rows dragged in from elsewhere, dropped on `day`: planned for it, as
    /// one change with its Undo, once the payload proves they're this
    /// library's own.
    func planDay(_ info: DropInfo, day: Date, workbench: Workbench, session: UUID) -> Bool {
        end()
        guard let provider = info.itemProviders(for: [Self.type]).first else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: DragPayload.blockTypeIdentifier) { data, _ in
            let value = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            Task { @MainActor in
                guard case let .blocks(ids) = DragPayload.blockDrop(value, session: session) else { return }
                workbench.plan(ids, forDay: day)
            }
        }
        return true
    }
}

/// Tasks above the hours, point-in-time tasks and the planning list
/// all support direct placement and the same non-drag alternative.
struct NXCalendarTaskActions: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var planning: PlannedBlock?
    let task: Block
    let now: Date
    var canFit = false

    func body(content: Content) -> some View {
        let workbench = env.workbench
        let minutes = task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : workbench.defaultEstimate
        let enabled = !task.isCompleted && workbench.closing[task.id] == nil && workbench.handoffs?.isAway(task.id) != true
        content.modifier(NXCalendarDragSource(isEnabled: enabled, preview: { NXDragPreview(task: task, minutes: minutes) }) {
            NXCalendarDrag.Source(taskID: task.id, block: nil, minutes: minutes, grab: 0)
        })
        .contextMenu {
            if enabled {
                actions(minutes: minutes)
                Divider()
            }
            NXTaskMenu(ids: [task.id], surface: .calendar)
        }
        .accessibilityActions {
            if enabled { actions(minutes: minutes) }
        }
        .sheet(item: $planning) { block in
            WorkMovePicker(block: block, plans: true) { planning = nil }
                .padding(24)
                .frame(width: 400)
                .presentationBackground(NX.card)
                .environment(env)
                .environment(\.nextStyle, style)
        }
    }

    @ViewBuilder private func actions(minutes: Int) -> some View {
        Button("Plan At…") { planning = NXCalendarRail.slot(for: task, minutes: minutes, now: now, env: env) }
        if canFit { Button("Find a Slot") { env.workbench.fit(task.id) } }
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
/// quarter hour, drawn as "Drop · 11:00" until it lands.
private struct NXDayDrop: DropDelegate {
    let date: Date
    let range: ClosedRange<Int>
    let hourHeight: CGFloat
    let drag: NXCalendarDrag
    let workbench: Workbench
    let session: UUID
    let calendar: Calendar

    /// What the Calendar lifted lands at a time; rows dragged in from a
    /// list, Today or the Inbox plan the whole day.
    func validateDrop(info: DropInfo) -> Bool { drag.source != nil || info.hasItemsConforming(to: [NXCalendarDrag.type]) }

    func dropEntered(info: DropInfo) { aim(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        aim(info)
        if drag.source == nil { return DropProposal(operation: NXDayTarget.isOpen(date, calendar: calendar) ? .move : .forbidden) }
        return DropProposal(operation: drag.target?.isOpen == false ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        if isHere(drag.target) { drag.target = nil }
        if drag.dayTarget.map({ calendar.isDate($0, inSameDayAs: date) }) == true { drag.dayTarget = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        if drag.source == nil {
            guard NXDayTarget.isOpen(date, calendar: calendar) else { drag.end(); return false }
            return drag.planDay(info, day: calendar.startOfDay(for: date), workbench: workbench, session: session)
        }
        guard let target = drag.target, isHere(target), target.isOpen else {
            drag.end()
            return false
        }
        return drag.land(info, .at(target.start), workbench: workbench, session: session)
    }

    private func isHere(_ target: NXCalendarDrag.Target?) -> Bool {
        target.map { calendar.isDate($0.day, inSameDayAs: date) } ?? false
    }

    private func aim(_ info: DropInfo) {
        guard let source = drag.source else {
            let day = calendar.startOfDay(for: date)
            if drag.dayTarget != day { drag.dayTarget = NXDayTarget.isOpen(date, calendar: calendar) ? day : nil }
            return
        }
        let day = calendar.startOfDay(for: date)
        let minute = CalendarOverlapLayout.dropMinute(y: Double(info.location.y), hourHeight: Double(hourHeight), hours: range,
                                                      grab: source.grab, duration: source.minutes)
        let start = CalendarOverlapLayout.time(minute: minute, on: day, calendar: calendar)
        let target = NXCalendarDrag.Target(day: day, start: start, end: start.addingTimeInterval(TimeInterval(source.minutes * 60)),
                                           isOpen: start >= .now)
        if drag.unplanning { drag.unplanning = false }
        if drag.dayTarget != nil { drag.dayTarget = nil }
        if drag.target != target { drag.target = target }
    }
}

/// The drop target round a day rows dragged in would be planned for: 1.5pt
/// of ink, radius 9, as a list in the sidebar is outlined (MacDragSelect).
private struct NXDayTargetRing: View {
    let shown: Bool
    /// Its column, which also takes the raised wash.
    var fills = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        ZStack {
            if fills { shape.fill(NX.rowRaised.opacity(0.5)) }
            shape.strokeBorder(NX.ink, lineWidth: 1.5)
        }
        .padding(2)
        .opacity(shown ? 1 : 0)
        .animation(NXMotion.hover, value: shown)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A day rows can be planned for: today or later.
enum NXDayTarget {
    static func isOpen(_ date: Date, calendar: Calendar, now: Date = .now) -> Bool {
        calendar.startOfDay(for: date) >= calendar.startOfDay(for: now)
    }
}

/// A day's head taking rows dragged in from elsewhere, which plans them for
/// the day, as its column does.
private struct NXDayHeadDrop: DropDelegate {
    let date: Date
    let drag: NXCalendarDrag
    let workbench: Workbench
    let session: UUID
    let calendar: Calendar

    func validateDrop(info: DropInfo) -> Bool { drag.source?.block == nil && info.hasItemsConforming(to: [NXCalendarDrag.type]) }

    func dropEntered(info: DropInfo) {
        drag.target = nil
        drag.dayTarget = NXDayTarget.isOpen(date, calendar: calendar) ? calendar.startOfDay(for: date) : nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: NXDayTarget.isOpen(date, calendar: calendar) ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) {
        if drag.dayTarget.map({ calendar.isDate($0, inSameDayAs: date) }) == true { drag.dayTarget = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard NXDayTarget.isOpen(date, calendar: calendar) else { drag.end(); return false }
        return drag.planDay(info, day: calendar.startOfDay(for: date), workbench: workbench, session: session)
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

/// Where a dragged item would land: "Drop · 11:00" in a dashed outline,
/// red where the time has gone by.
private struct NXDropGhost: View {
    let target: NXCalendarDrag.Target

    var body: some View {
        let color = target.isOpen ? NX.ink : NX.deadline
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Text("Drop · \(NXFormat.clock(target.start))")
            .font(.system(size: NXType.callout, weight: .semibold).monospacedDigit())
            .foregroundStyle(target.isOpen ? NX.ink : NX.deadline)
            .contentTransition(.identity)
            .lineLimit(1)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.opacity(0.05), in: shape)
            .overlay(shape.strokeBorder(color.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A task dragged from Not planned yet, drawn as the grey block it would become.
private struct NXDragPreview: View {
    let task: Block
    let minutes: Int

    var body: some View {
        Text(task.displayTitle)
            .font(.system(size: NXType.callout, weight: .semibold))
            .foregroundStyle(NX.ink)
            .lineLimit(2)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(width: 120, height: min(160, max(30, CGFloat(minutes) / 60 * NXCal.hourHeight - 4)), alignment: .topLeading)
            .background(NX.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(NXCal.taskFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Where the pointer last was over a block, kept out of the view's state so
/// following it redraws nothing.
private final class NXPointer {
    var y: CGFloat = 0
}

/// A count next to overlapping items. A click or Return reveals the
/// full names and times of the events and tasks that didn't fit.
struct NXCalendarOverflows: View {
    let day: CalendarFreeTime.DayLayout
    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    let timed: [NXCalendarTime]
    let now: Date

    var body: some View {
        let stops = events.count + blocks.count + timed.count + day.overflows.count
        // Put each +N next to the collision it explains. The
        // count stays in reach when the hours are scrolled.
        ForEach(day.overflows, id: \.hidden) { group in
            NXCalendarMore(ids: group.hidden, events: events, blocks: blocks, timed: timed, now: now)
                .frame(width: group.width, height: group.height)
                .offset(x: group.x, y: group.top)
                .zIndex(1 + Double(group.layer))
                .accessibilitySortPriority(Double(stops - group.reading))
        }
    }
}

private struct NXCalendarMore: View {
    @Environment(AppEnvironment.self) private var env
    let ids: [String]
    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    let timed: [NXCalendarTime]
    let now: Date
    @State private var showing = false
    @State private var hovering = false

    var body: some View {
        let hidden = Set(ids)
        let events = events.filter { hidden.contains($0.id) }
        let blocks = blocks.filter { hidden.contains($0.id) }
        let timed = timed.filter { hidden.contains($0.id) }
        let names = events.map { $0.isBusyOnly ? "Busy" : $0.title } + blocks.map {
            env.store.block(id: $0.taskID)?.displayTitle ?? $0.titleSnapshot ?? "Task"
        }
        let details = (names + timed.map { $0.task.displayTitle }).joined(separator: ", ")
        Button { showing = true } label: {
            Text("+\(ids.count)")
                .font(.system(size: NXType.caption, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(NX.textStrong)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(hovering ? NX.ink(0.16) : NX.ink(0.1), in: Capsule())
                .background(NX.ground, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(.dim))
        .animation(NXMotion.hover, value: hovering)
        .onHover { hovering = $0 }
        .focusable()
        .onKeyPress(.return) { showing = true; return .handled }
        .help(details)
        .accessibilityLabel("Show \(ids.count) more")
        .accessibilityValue(details)
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            NXDayAgenda(events: events, blocks: blocks, timed: timed, now: now, showing: $showing)
        }
    }
}

private struct NXDayAgenda: View {
    @Environment(AppEnvironment.self) private var env
    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    let timed: [NXCalendarTime]
    let now: Date
    @Binding var showing: Bool

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let taskID: UUID?
        var meeting: FixedBusyTime?
    }

    private var entries: [Entry] {
        let meetings = events.map { event in
            Entry(id: "event-\(event.id)", title: event.isBusyOnly ? "Busy" : event.title,
                  start: event.start, end: event.end, taskID: nil, meeting: event)
        }
        let tasks = blocks.map { block in
            let task = env.store.block(id: block.taskID)
            return Entry(id: "block-\(block.id)", title: task?.displayTitle ?? block.titleSnapshot ?? "Task",
                         start: block.start, end: block.end, taskID: task?.trashID == nil ? task?.id : nil)
        }
        let times = timed.map { Entry(id: $0.id, title: $0.task.displayTitle, start: $0.time, end: $0.time, taskID: $0.task.id) }
        return (meetings + tasks + times).sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entries) { entry in
                        if let meeting = entry.meeting {
                            NXMeetingDetails(meeting: meeting, now: now)
                                .accessibilityElement(children: .combine)
                        } else if let taskID = entry.taskID {
                            Button {
                                showing = false
                                env.workbench.inspect(taskID)
                            } label: { row(entry) }
                            .buttonStyle(NXHoverButtonStyle(padding: EdgeInsets()))
                        } else {
                            row(entry).accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: NXCal.moreHeight(rows: 10))
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 320)
        .padding(8)
    }

    private func row(_ entry: Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.start == entry.end ? NXFormat.clock(entry.start) : "\(NXFormat.clock(entry.start))–\(NXFormat.clock(entry.end))")
                .font(.system(size: NXType.callout).monospacedDigit())
                .foregroundStyle(NX.textSecondary)
                .fixedSize()
            Text(entry.title)
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if entry.taskID != nil {
                Image(systemName: "chevron.forward")
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 34)
        .contentShape(.rect)
    }
}
