//
//  NextCalendar.swift
//  openlist
//
//  The Calendar (MacCalendar): the month's title with Pinch to zoom
//  and the week's arrows, Monday to Sunday on the working hours, meetings
//  tinted in their calendar's colour, busy time from other calendars
//  striped, planned tasks as grey blocks and the now line; beside it a rail
//  with what fits the free time now and Not planned yet, which Plan places.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NextCalendarScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    /// The rail slides in from the trailing edge as the Calendar opens.
    @State private var railShown = false
    @State private var showsPlanner = ReviewSession.identifier != nil
        && ProcessInfo.processInfo.environment["OpenlistOpenRoute"] == "calendar:plan"
    @State private var drag = NXCalendarDrag()
    @State private var hidden = NXCalendarHidden()

    var body: some View {
        let workbench = env.workbench
        // The range comes from the timeline's date, so a screen left open
        // overnight moves on to the new week with its title.
        TimelineView(.everyMinute) { context in
            let now = context.now
            let calendar = env.settings.calendar
            let dates = CalendarWeek.days(count: 7, from: workbench.calendarStart(now: now), calendar: calendar)
            GeometryReader { room in
                let layout = NXCalendarLayout(width: room.size.width, inspecting: workbench.inspectedTaskID != nil)
                let expanded = layout.canExpand && showsPlanner
                HStack(spacing: 0) {
                    NXPageScroll(rowIDs: rowIDs(dates: dates, now: now, includesPlanner: layout.docked || expanded),
                                 topMargin: NXShellMetrics.pageTop + NXShellMetrics.titleOffset,
                                 footerRoom: NXNewTaskHints.fadeHeight) {
                        VStack(alignment: .leading, spacing: 0) {
                            Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                            NXCalendarHeader(dates: dates, now: now, layout: layout, showsPlanner: $showsPlanner)
                            if !layout.docked {
                                NXNewTaskSlot(top: 14, card: NXNewTaskCard(compact: true))
                            }
                            if expanded {
                                NXCalendarRail(now: now, inline: true, split: layout.split)
                                    .frame(height: layout.split ? 214 : 408)
                                    .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .padding(.top, 16)
                                    .transition(NXMotion.transition(.opacity.combined(with: .offset(y: -6)), style))
                            }
                            NXCalendarWeek(dates: dates, now: now, available: layout.content)
                                .padding(.top, 22)
                        }
                        .nxPartsForNewTask(workbench, style: style)
                        .frame(width: layout.content, alignment: .leading)
                        .padding(.leading, layout.leading)
                        .padding(.trailing, layout.trailing)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .modifier(NXPageEntrance())
                    .nxNewTaskHints(leading: layout.leading, trailing: layout.trailing)
                    if railShown, layout.docked {
                        NXCalendarRail(now: now)
                            .frame(width: NXCalendarRail.width)
                            .frame(maxHeight: .infinity)
                            .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .padding(.vertical, NXShellMetrics.inset)
                            .padding(.leading, NXShellMetrics.gap)
                            .padding(.trailing, NXShellMetrics.inset)
                            .transition(NXMotion.appearing(.move(edge: .trailing).combined(with: .opacity), style))
                    }
                }
            }
        }
        .environment(drag)
        .environment(hidden)
        .onAppear {
            withAnimation(NXMotion.panel(style)) { railShown = true }
        }
    }

    /// Each task once, at its first block in the week, then the tasks
    /// waiting for one, for J/K, Return and the row keys; none in a "+N"
    /// pill, which has no ring to show.
    private func rowIDs(dates: [Date], now: Date, includesPlanner: Bool) -> [UUID] {
        let calendar = env.settings.calendar
        guard let first = dates.first, let last = dates.last,
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return [] }
        let start = calendar.startOfDay(for: first)
        var seen = Set<UUID>()
        let blocks = Self.blockRows(env.calendar.visibleBlocks, from: start, to: end, pilled: Set(hidden.blocks.values.joined()))
            .filter { seen.insert($0).inserted }
        guard includesPlanner else { return blocks }
        let waiting = NXCalendarRail.unplanned(library: library, workbench: env.workbench, now: now, calendar: calendar)
            .map(\.id).filter { seen.insert($0).inserted }
        return blocks + waiting
    }

    /// The week's blocks' tasks in time order, each once, passing by the
    /// blocks in a "+N" pill.
    static func blockRows(_ blocks: [PlannedBlock], from start: Date, to end: Date, pilled: Set<String>) -> [UUID] {
        var seen = Set<UUID>()
        return blocks.filter { $0.end > start && $0.start < end && !pilled.contains($0.id) }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .map(\.taskID).filter { seen.insert($0).inserted }
    }

    static func rangeText(_ dates: [Date]) -> String {
        guard let first = dates.first, let last = dates.last else { return "" }
        if dates.count == 1 { return first.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        return (first..<last).formatted(.interval.day().month(.wide)).replacingOccurrences(of: "\u{2009}", with: " ")
    }
}

/// The blocks each narrow day keeps in a "+N" pill.
@Observable
@MainActor
final class NXCalendarHidden {
    var blocks: [Date: Set<String>] = [:]
    /// Each day's items past the columns that fit, in time order, which its
    /// head's "+N" lists.
    var more: [Date: [String]] = [:]
    /// The week in view draws striped busy time, which the rail explains.
    var stripes = false
}

/// Use the page's actual width after the sidebar and inspector. The widest
/// minimum occurs when one earlier day gives today a wider column.
struct NXCalendarLayout {
    let docked: Bool
    let canExpand: Bool
    let content: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    var split: Bool { content >= 580 }

    init(width: CGFloat, inspecting: Bool) {
        let rail = NXCalendarRail.width + NXShellMetrics.gap + NXShellMetrics.inset
        leading = width < 480 ? 16 : NXShellMetrics.pageSide
        trailing = width < 480 ? 16 : 28
        let usable = width - leading - trailing
        docked = !inspecting && usable - rail >= Self.gridWidth(today: 1)
        canExpand = !inspecting && !docked
        content = max(0, usable - (docked ? rail : 0))
    }

    static func gridWidth(today: Int?) -> CGFloat {
        guard let index = today, index > 0 else { return NXCal.gutter + 7 * NXCal.minColumn }
        return NXCal.gutter + CGFloat(index) * NXCal.pastColumn + NXCal.todayColumn
            + CGFloat(6 - index) * NXCal.minColumn
    }
}

/// The sizes the week is drawn at (MacCalendar).
enum NXCal {
    /// An hour at rest; pinch and ⌘+/⌘− change it between these.
    static let hourHeight: CGFloat = 64
    static let hourHeights: ClosedRange<CGFloat> = 28...220
    /// The hour labels' column.
    nonisolated static let gutter: CGFloat = 44
    /// A day column at its narrowest, before the week scrolls sideways.
    nonisolated static let minColumn: CGFloat = 72
    /// A day gone by in the week of today: narrow, so the days to come read.
    nonisolated static let pastColumn: CGFloat = 44
    /// Today, in a week with narrowed past days, takes at least this much of
    /// what they gave up, so its blocks read at a laptop's width.
    nonisolated static let todayColumn: CGFloat = 150
    /// Shorter than this, a block is one 11/600 title line and no time.
    static let shortMinutes: Double = 45
    /// The blocks' 12/1.25 titles over SwiftUI's line.
    static let titleLeading = NXType.callout * 1.25 - NX.lineHeight(NXType.callout)
    static let titleLine = NXType.callout * 1.25
    /// The list red of the now line, #E5484D.
    static let nowLine = NX.dynamic(light: 0xE5484D, dark: 0xFF6369, increasedLight: 0xC8282E, increasedDark: 0xFF8B8F)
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

/// "December", 700 40/1.05, with the zoom controls and the week’s arrows.
private struct NXCalendarHeader: View {
    @Environment(AppEnvironment.self) private var env
    let dates: [Date]
    let now: Date

    let layout: NXCalendarLayout
    @Binding var showsPlanner: Bool

    var body: some View {
        let workbench = env.workbench
        let calendar = env.settings.calendar
        let showsToday = dates.contains { calendar.isDate($0, inSameDayAs: now) }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                monthTitle(calendar: calendar).fixedSize()
                Spacer(minLength: 0)
                actions(showsToday: showsToday, workbench: workbench).fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                monthTitle(calendar: calendar)
                actions(showsToday: showsToday, workbench: workbench)
            }
        }
        .padding(.bottom, NXShellMetrics.titleOffset)
    }

    private func actions(showsToday: Bool, workbench: Workbench) -> some View {
        HStack(spacing: layout.content < 380 ? 6 : 14) {
            if layout.content < 280 {
                Menu {
                    Button("Zoom in") { workbench.zoomCalendar(by: 1) }
                        .disabled(workbench.calendarHourHeight == NXCal.hourHeights.upperBound)
                    Button("Zoom out") { workbench.zoomCalendar(by: -1) }
                        .disabled(workbench.calendarHourHeight == NXCal.hourHeights.lowerBound)
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: NXGlyph.bar, weight: .medium))
                        .frame(width: 32, height: 32)
                }
                .menuStyle(.button)
                .buttonStyle(NXPressable(.dim))
                .menuIndicator(.hidden)
                .accessibilityLabel("Calendar zoom")
            } else {
                HStack(spacing: 0) {
                    zoom(-1)
                    zoom(1)
                }
                .background(NX.ink(0.05), in: .capsule)
            }
            HStack(spacing: 2) {
                step(-1)
                if !showsToday {
                    Button("Today") { env.workbench.calendarAnchor = nil }
                        .font(.system(size: NXType.body, weight: .semibold))
                        .buttonStyle(NXHoverButtonStyle(hover: NX.hoverWell, radius: 10,
                                                        padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10),
                                                        foreground: NX.ink, hoverForeground: NX.ink))
                        .help("Jump to this week")
                        .transition(.opacity)
                }
                step(1)
            }
            .animation(NXMotion.state(workbench.style), value: showsToday)
            if layout.canExpand {
                Button {
                    withAnimation(NXMotion.state(workbench.style)) { showsPlanner.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "list.bullet")
                        if layout.content >= 380 { Text("Unplanned") }
                    }
                    .font(.system(size: NXType.body, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .foregroundStyle(showsPlanner ? NX.onPrimary : NX.ink)
                    .background(showsPlanner ? NX.ink : NX.chosenFill, in: .capsule)
                }
                .buttonStyle(NXPressable(.dim))
                .accessibilityLabel("Unplanned tasks")
                .accessibilityValue(showsPlanner ? "Expanded" : "Collapsed")
                .help(showsPlanner ? "Hide unplanned tasks" : "Show unplanned tasks and free time")
            }
            NXNewTaskButton()
        }
    }

    @ViewBuilder private func monthTitle(calendar: Calendar) -> some View {
        let month = CalendarFreeTime.month(of: dates, calendar: calendar)
        let title = Text(month)
            .font(.system(size: NXType.pageTitle, weight: .bold))
            .kerning(-NXType.pageTitle * 0.025)
            .foregroundStyle(NX.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        let spoken = "\(month), \(NextCalendarScreen.rangeText(dates))"
        if let offset = CalendarFreeTime.upcomingMonth(of: dates, now: now, calendar: calendar) {
            Button { env.workbench.openUpcoming(.month, offset: offset) } label: {
                HStack(spacing: 8) {
                    title
                    Image(systemName: "chevron.forward")
                        .font(.system(size: NXGlyph.row, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(NXPressable(.dim))
            .help("Show \(month) tasks in Upcoming")
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint("Shows this month in Upcoming")
        } else {
            title.accessibilityLabel(spoken).accessibilityAddTraits(.isHeader)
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
        let label = direction < 0 ? "Previous week" : "Next week"
        return Button { env.workbench.stepCalendar(by: direction, now: now) } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: NXGlyph.bar, weight: .medium))
        }
        .buttonStyle(NXIconButtonStyle(size: 34, radius: 10))
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - The week

/// The day heads over the hour grid: seven columns beside the hours, today's
/// on a faint well, with what each day holds.
private struct NXCalendarWeek: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(NXCalendarDrag.self) private var drag
    let dates: [Date]
    let now: Date
    let available: CGFloat
    @State private var meetings = NXCalendarMeetings()
    @Environment(NXCalendarHidden.self) private var hidden
    /// The hour height when the pinch began.
    @State private var pinchBase: CGFloat?

    var body: some View {
        let calendar = env.settings.calendar
        let hourHeight = env.workbench.calendarHourHeight
        let span = self.span(calendar)
        let blocks = span.map { span in env.calendar.visibleBlocks.filter { $0.end > span.start && $0.start < span.end } } ?? []
        let busy = span.map { meetings.busyTimes(in: $0, from: env.calendar.externalCalendars) } ?? []
        let events = busy.filter { !$0.isAllDayHold }
        let range = hourRange(blocks: blocks, events: events, calendar: calendar)
        let height = CGFloat(range.upperBound - range.lowerBound) * hourHeight
        let blocksByDay = Dictionary(grouping: blocks) { calendar.startOfDay(for: $0.start) }
        let eventsByDay = Dictionary(grouping: events) { calendar.startOfDay(for: $0.start) }
        var seen = Set<UUID>()
        // Where the page scrolls to for a task: its first block in view, not one in a "+N".
        let pilled = Set(hidden.blocks.values.joined())
        let anchors = Set(blocks.filter { !pilled.contains($0.id) }
            .sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
            .filter { seen.insert($0.taskID).inserted }.map(\.id))
        // A "+N" goes under its day's number, in a row every head keeps while
        // any day has one, so it never covers a narrow past day's number.
        let reservesMore = dates.contains { !(hidden.more[calendar.startOfDay(for: $0)] ?? []).isEmpty }
        let days = VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(dates, id: \.self) { date in
                    let day = calendar.startOfDay(for: date)
                    NXDayHead(date: date, now: now, calendar: calendar,
                              events: eventsByDay[day] ?? [], blocks: blocksByDay[day] ?? [])
                        .padding(.bottom, reservesMore ? 22 : 0)
                        .modifier(NXDayWidth(narrow: narrows(date, calendar: calendar), widens: widens(date, calendar: calendar)))
                        .overlay(alignment: .bottom) {
                            // What the day's columns had no room for, at its top.
                            if let more = hidden.more[day], !more.isEmpty {
                                NXCalendarMore(ids: more, events: eventsByDay[day] ?? [], blocks: blocksByDay[day] ?? [])
                                    .frame(width: 28, height: 18)
                                    .padding(.bottom, 6)
                                    .transition(.opacity)
                            }
                        }
                        .overlay { NXDayTargetRing(shown: isDayTarget(date, calendar: calendar)) }
                        .onDrop(of: [NXCalendarDrag.type], delegate: NXDayHeadDrop(date: date, drag: drag, workbench: env.workbench,
                                                                                    session: env.navigator.blockDragSessionID,
                                                                                    calendar: calendar))
                }
            }
            ZStack(alignment: .topLeading) {
                // The hour lines run under every day.
                ForEach(0..<(range.upperBound - range.lowerBound), id: \.self) { index in
                    NXHairline(NX.ink(0.06))
                        .offset(y: CGFloat(index) * hourHeight)
                }
                HStack(spacing: 0) {
                    ForEach(dates, id: \.self) { date in
                        let day = calendar.startOfDay(for: date)
                        NXDayColumn(date: date, now: now, range: range, hourHeight: hourHeight,
                                    blocks: blocksByDay[day] ?? [], events: eventsByDay[day] ?? [], anchors: anchors)
                            .modifier(NXDayWidth(narrow: narrows(date, calendar: calendar), widens: widens(date, calendar: calendar)))
                            .frame(height: height)
                            .overlay { NXDayTargetRing(shown: isDayTarget(date, calendar: calendar), fills: true) }
                    }
                }
            }
            .frame(height: height, alignment: .top)
            .transaction(value: range) { $0.animation = nil }
        }
        let today = dates.firstIndex { calendar.isDate($0, inSameDayAs: now) }
        let minimum = NXCalendarLayout.gridWidth(today: today)
        // Keep the hours beside the grid even when only a few days fit.
        HStack(alignment: .bottom, spacing: 0) {
            NXHourGutter(range: range, hourHeight: hourHeight)
                .frame(width: NXCal.gutter, height: height, alignment: .topLeading)
            if available < minimum {
                ScrollView(.horizontal) {
                    days.frame(width: minimum - NXCal.gutter)
                }
                .defaultScrollAnchor(UnitPoint(x: CGFloat(today ?? 0) / 6, y: 0))
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            } else {
                days
            }
        }
        .onChange(of: busy.contains(where: \.isBusyOnly), initial: true) { _, striped in
            if hidden.stripes != striped { hidden.stripes = striped }
        }
        // A pinch zooms the hours continuously, as ⌘+ and ⌘− step them.
        .gesture(MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                let base = pinchBase ?? hourHeight
                if pinchBase == nil { pinchBase = base }
                env.workbench.calendarHourHeight = Workbench.clampHourHeight(base * value.magnification)
            }
            .onEnded { _ in pinchBase = nil })
        #if DEBUG
        // A review script's drag: the task held over a day, as a drag holds it.
        .onChange(of: env.workbench.reviewDrop) { _, held in
            guard let held else { return drag.end() }
            let minutes = env.store.block(id: held.taskID).map {
                $0.schedulingEstimateMinutes > 0 ? $0.schedulingEstimateMinutes : env.workbench.defaultEstimate
            } ?? 30
            if drag.source?.taskID != held.taskID {
                drag.begin(NXCalendarDrag.Source(taskID: held.taskID, block: nil, minutes: minutes, grab: 0))
            }
            drag.target = NXCalendarDrag.Target(day: calendar.startOfDay(for: held.start), start: held.start,
                                                end: held.start.addingTimeInterval(TimeInterval(minutes * 60)), isOpen: true)
        }
        // Rows a review script holds over a day, as a drag from a list holds them.
        .onChange(of: env.workbench.reviewLift?.day, initial: true) { _, day in
            drag.dayTarget = day.map { calendar.startOfDay(for: $0) }
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Zoom in") { env.workbench.zoomCalendar(by: 1) }
        .accessibilityAction(named: "Zoom out") { env.workbench.zoomCalendar(by: -1) }
    }

    /// A day gone by narrows while today is in the week; a week all gone
    /// by keeps its days wide.
    private func narrows(_ date: Date, calendar: Calendar) -> Bool {
        date < calendar.startOfDay(for: now) && dates.contains { calendar.isDate($0, inSameDayAs: now) }
    }

    /// Today, when days before it in the week are narrowed.
    private func widens(_ date: Date, calendar: Calendar) -> Bool {
        calendar.isDate(date, inSameDayAs: now) && dates.contains { narrows($0, calendar: calendar) }
    }

    /// Rows dragged in from elsewhere are over this day.
    private func isDayTarget(_ date: Date, calendar: Calendar) -> Bool {
        drag.dayTarget.map { calendar.isDate($0, inSameDayAs: date) } ?? false
    }

    private func span(_ calendar: Calendar) -> DateInterval? {
        guard let first = dates.first, let last = dates.last,
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) else { return nil }
        return DateInterval(start: calendar.startOfDay(for: first), end: end)
    }

    /// The working hours of the days shown, stretched to what they hold.
    private func hourRange(blocks: [PlannedBlock], events: [FixedBusyTime], calendar: Calendar) -> ClosedRange<Int> {
        let profile = env.calendar.preferences.profile(for: .work)
        let windows = dates.flatMap { profile.windows(on: $0, calendar: calendar) }
        let showsToday = dates.contains { calendar.isDate($0, inSameDayAs: now) }
        return CalendarFreeTime.hourRange(windows: windows,
                                          items: blocks.map { ($0.start, $0.end) } + events.map { ($0.start, $0.end) },
                                          now: showsToday ? now : nil, calendar: calendar)
    }
}

/// A day's width in the week: narrow once gone by, or a share of the rest.
private struct NXDayWidth: ViewModifier {
    let narrow: Bool
    var widens = false

    func body(content: Content) -> some View {
        if narrow {
            content.frame(width: NXCal.pastColumn)
        } else if widens {
            content.frame(minWidth: NXCal.todayColumn, maxWidth: .infinity)
        } else {
            content.frame(minWidth: NXCal.minColumn, maxWidth: .infinity)
        }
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

/// "Mon" over "30": the weekday 12 in the secondary ink, the day 20/500,
/// grey once gone by and today's in ink, bold.
private struct NXDayHead: View {
    let date: Date
    let now: Date
    let calendar: Calendar

    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    @State private var showsAgenda = false

    var body: some View {
        let total = events.count + blocks.count
        if total == 0 {
            heading
        } else {
            Button { showsAgenda = true } label: {
                heading
                    .background(NX.ink(0.05), in: .rect(cornerRadius: 10))
                    .contentShape(.rect)
            }
            .buttonStyle(NXPressable(.dim))
            .accessibilityValue(total == 1 ? "1 scheduled item" : "\(total) scheduled items")
            .accessibilityHint("Shows the day’s schedule")
            .help("Show the day’s schedule")
            .popover(isPresented: $showsAgenda) {
                NXDayAgenda(date: date, events: events, blocks: blocks, showing: $showsAgenda)
            }
        }
    }

    private var heading: some View {
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let isPast = date < calendar.startOfDay(for: now)
        return VStack(spacing: 0) {
            Text(date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textSecondary)
            Text("\(calendar.component(.day, from: date))")
                .font(.system(size: NXType.dayNumber, weight: isToday ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isPast ? NX.textTertiary : NX.ink)
        }
        .lineLimit(1)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((isToday ? "Today, " : "") + date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityAddTraits(.isHeader)
    }
}

/// The hours down the side: "09:00", 11 in the secondary ink, centred on
/// each hour's line.
private struct NXHourGutter: View {
    let range: ClosedRange<Int>
    let hourHeight: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(range.dropLast()), id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: NXType.caption).monospacedDigit())
                    .foregroundStyle(NX.textSecondary)
                    .offset(y: CGFloat(hour - range.lowerBound) * hourHeight - 7)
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
        let dayItems = arrange()
        let layout = Dictionary(dayItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        GeometryReader { geo in
            let day = CalendarFreeTime.day(dayItems, width: geo.size.width, strip: false)
            let stops = layout.count + day.overflows.count
            ZStack(alignment: .topLeading) {
                if isToday {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(NX.ink(0.05))
                        .accessibilityHidden(true)
                }
                ForEach(events) { event in
                    if let slot = layout[event.id], let frame = day.frames[event.id] {
                        NXCalendarEvent(event: event, height: slot.height, overlaps: frame.shared, shared: frame.shared,
                                        width: frame.width)
                            .padding(.vertical, 1)
                            .frame(width: frame.width, height: slot.height)
                            .offset(x: frame.x, y: slot.top)
                            .opacity(isPast ? 0.5 : 1)
                            .zIndex(1 + Double(frame.layer))
                            .accessibilitySortPriority(Double(stops - frame.reading))
                    }
                }
                ForEach(blocks) { block in
                    if let slot = layout[block.id], let frame = day.frames[block.id] {
                        NXCalendarBlock(block: block, now: now, height: slot.height, hourHeight: hourHeight,
                                        isToday: isToday, isPastDay: isPast, overlaps: frame.shared, shared: frame.shared,
                                        width: frame.width)
                            .padding(.vertical, 1)
                            .frame(width: frame.width, height: slot.height)
                            .offset(x: frame.x, y: slot.top)
                            .opacity(isPast ? 0.5 : 1)
                            .zIndex(1 + Double(frame.layer))
                            .accessibilitySortPriority(Double(stops - frame.reading))
                            .id(anchors.contains(block.id) ? AnyHashable(block.taskID) : AnyHashable(block.id))
                    }
                }
                NXDayGhost(date: date, calendar: calendar, width: geo.size.width, top: top)
                    .zIndex(Double(stops + 2))
                if isToday, now >= calendar.date(bySettingHour: range.lowerBound, minute: 0, second: 0, of: date) ?? now,
                   CalendarOverlapLayout.hours(now, on: date, calendar: calendar) <= Double(range.upperBound) {
                    // The now line runs under what's planned, so it never
                    // crosses a block's words; its dot at the day's edge stays
                    // over them, so the time still shows through a block.
                    Rectangle().fill(NXCal.nowLine)
                        .frame(height: 2)
                        .offset(y: top(now) - 1)
                        .animation(style.slides ? .linear(duration: 0.6) : nil, value: top(now))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(0.5)
                    Circle().fill(NXCal.nowLine)
                        .frame(width: 8, height: 8)
                        .offset(x: -4, y: top(now) - 4)
                        .animation(style.slides ? .linear(duration: 0.6) : nil, value: top(now))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(Double(stops + 1))
                }
            }
            // A new hour range re-lays the column at once; a zoom, a move or a
            // new block moves its items into place.
            .transaction(value: range) { $0.animation = nil }
            .animation(NXMotion.state(style), value: layout.mapValues { item in
                [item.top, item.height, Double(day.frames[item.id]?.column ?? -1), Double(day.frames[item.id]?.columns ?? 0)]
            })
            // Blocks in a "+N" pill, which J/K passes by.
            .onChange(of: Set(day.overflows.flatMap(\.hidden)).intersection(blocks.map(\.id)), initial: true) { _, ids in
                if hidden.blocks[date, default: []] != ids { hidden.blocks[date] = ids }
            }
            .onChange(of: day.overflows.flatMap(\.hidden), initial: true) { _, ids in
                let key = env.settings.calendar.startOfDay(for: date)
                if hidden.more[key, default: []] != ids { withAnimation(NXMotion.hover) { hidden.more[key] = ids } }
            }
        }
        .onDisappear {
            hidden.blocks[date] = nil
            hidden.more[env.settings.calendar.startOfDay(for: date)] = nil
        }
        .onDrop(of: [NXCalendarDrag.type], delegate: NXDayDrop(date: date, range: range, hourHeight: hourHeight, drag: drag,
                                                               workbench: env.workbench, session: env.navigator.blockDragSessionID,
                                                               calendar: calendar))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
    }

    /// The day's items, at their times, with what takes the first columns:
    /// the work going on or paused, then meetings, then tasks; the task with
    /// the keyboard or open in its details is marked, to be brought into
    /// view if it's hidden.
    private func arrange() -> [CalendarFreeTime.DayItem] {
        let y = { (time: Date) in Double(top(time)) }
        let workbench = env.workbench
        let meetings = events.map { event in
            let item = CalendarOverlapLayout.Item.event(event, y: y)
            return CalendarFreeTime.DayItem(id: item.id, top: item.top, height: item.height, end: item.end, tier: 1)
        }
        let tasks = blocks.map { block in
            let item = CalendarOverlapLayout.Item.block(block, y: y)
            return CalendarFreeTime.DayItem(id: item.id, top: item.top, height: item.height, end: item.end,
                                            tier: block.isActive || env.calendar.pausedBlockID == block.id ? 0 : 2,
                                            focused: workbench.focusID == block.taskID || env.navigator.openTaskID == block.taskID)
        }
        return meetings + tasks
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
                // It snaps from quarter to quarter as the pointer moves.
                .animation(NXMotion.state(style), value: target)
        }
    }
}

/// A meeting, tinted in its calendar's colour with its title in a deeper
/// shade of it; busy time from other calendars, striped.
private struct NXCalendarEvent: View {
    @Environment(\.colorScheme) private var scheme
    let event: FixedBusyTime
    let height: CGFloat
    /// Beside or over another item: a little less padding.
    var overlaps = false
    /// Sharing the day's width with items that start with it: less still.
    var shared = false
    var width: CGFloat = .infinity
    @State private var hovering = false

    var body: some View {
        let busy = event.isBusyOnly
        let title = busy ? "Busy" : event.title
        let span = "\(NXFormat.clock(event.start))–\(NXFormat.clock(event.end))"
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        // A short one is a single 11/600 line, so a narrow day still names it.
        let short = event.end.timeIntervalSince(event.start) < NXCal.shortMinutes * 60
        let padding: CGFloat = short ? 3 : overlaps ? 5 : 6
        Text(title)
            .font(.system(size: short ? NXType.caption : NXType.callout, weight: .semibold))
            .lineSpacing(short ? 0 : NXCal.titleLeading)
            // As many lines as its height holds, cut short at the last.
            .lineLimit(short ? 1 : NXCal.wraps(title, in: width - (shared ? 8 : overlaps ? 12 : 16))
                       ? CalendarFreeTime.titleLines(height: height - 2, padding: padding, line: NXCal.titleLine) : 1)
            .foregroundStyle(busy ? NX.icon : event.colorHex.map { NXListTone.text($0) } ?? NX.textStrong)
            .padding(.vertical, padding + (short ? 0 : NXCal.titleLeading / 2))
            .padding(.horizontal, shared || short ? 5 : overlaps ? 6 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                if busy {
                    ZStack {
                        shape.fill(NX.ink(0.05))
                        NXHatch(width: 6, step: 12).fill(NX.ink(0.04)).clipShape(shape)
                    }
                } else if let hex = event.colorHex {
                    shape.fill(Color(nsColor: NSColor(hex: hex)).opacity(scheme == .dark ? 0.26 : 0.14))
                } else {
                    shape.fill(NX.ink(0.08))
                }
            }
            // Solid under its tint where it sits beside or over another.
            .background { if overlaps { shape.fill(NX.ground) } }
            .clipShape(shape)
            .brightness(hovering ? (scheme == .dark ? 0.04 : -0.02) : 0)
            .animation(NXMotion.hover, value: hovering)
            .onHover { hovering = $0 }
            .help("\(title), \(span)")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(busy ? "Busy, from another calendar" : title)
            .accessibilityValue("\(NXFormat.clock(event.start)) to \(NXFormat.clock(event.end))")
    }
}

/// The 135° stripes of busy time: `width` wide and `step` apart measured
/// across them, as the design's repeating gradient runs.
private nonisolated struct NXHatch: Shape {
    var width: CGFloat = 4
    var step: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Measured along the rows, the stripes are √2 times wider and further apart.
        let along = step * 2.squareRoot()
        let wide = width * 2.squareRoot()
        var x = -rect.height
        while x < rect.width {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            path.addLine(to: CGPoint(x: x + rect.height + wide, y: rect.minY))
            path.addLine(to: CGPoint(x: x + wide, y: rect.maxY))
            path.closeSubpath()
            x += along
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

/// A task planned on the calendar: a grey block with its title, ink while
/// it's being worked on, struck through once done, dashed when its time
/// went by without it. A click opens it; it drags to another time, or back
/// onto Not planned yet.
private struct NXCalendarBlock: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(NXCalendarDrag.self) private var drag
    let block: PlannedBlock
    let now: Date
    let height: CGFloat
    let hourHeight: CGFloat
    let isToday: Bool
    let isPastDay: Bool
    /// Beside or over another item: a little less padding.
    var overlaps = false
    /// Sharing the day's width with items that start with it: less still.
    var shared = false
    var width: CGFloat = .infinity
    /// Whether it has come in: nil until its entrance decides, so a block
    /// placed just now starts out of sight rather than drawn for a frame.
    @State private var entered: Bool?
    @State private var hovering = false
    @State private var pointer = NXPointer()
    /// Move Planned Time…'s picker, from the block's menu.
    @State private var moving = false

    var body: some View {
        let workbench = env.workbench
        let fresh = workbench.freshBlockTaskID == block.taskID || workbench.freshBlockQueue.contains(block.taskID)
        let shown = entered ?? !fresh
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
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let foreground = working ? NX.onPrimary : done ? NX.textSecondary : NX.ink
        // A short one is a single 11/600 line and no time, so a narrow day still names it.
        let short = block.end.timeIntervalSince(block.start) < NXCal.shortMinutes * 60
        // These have their types written out and stay out of the views below:
        // inside that one long expression they take the compiler many seconds.
        let verticalPadding: CGFloat = height < 28 || short ? 3 : overlaps ? 5 : 6
        let horizontalPadding: CGFloat = shared || short ? 5 : overlaps ? 6 : 8
        let fill: Color = working ? NX.ink : NXCal.taskFill
        let ringSpread: CGFloat = focused ? 2 : 0
        let ringOpacity: Double = focused ? 1 : 0
        let shade: Double = hovering ? -0.03 : 0
        let rise: CGFloat = shown || !style.slides ? 0 : -8
        let presence: Double = shown ? 1 : 0
        let liftedOpacity: Double = lifted ? 0.35 : 1
        let spokenState: String? = done ? "done" : missed ? "missed" : paused ? "paused" : working ? "working" : nil
        VStack(alignment: .leading, spacing: 2) {
            words(title, short: short, done: done, working: working, paused: paused, missed: missed)
        }
        .foregroundStyle(foreground)
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(fill, in: shape)
        // Solid under the grey, so a block cascading over another reads as its own.
        .background(NX.ground, in: shape)
        .overlay {
            if missed {
                shape.strokeBorder(NXSessionLook.missedDash, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .clipShape(shape)
        .overlay {
            NXFocusRing(spread: ringSpread, radius: 10)
                .fill(NX.ink.opacity(ringOpacity), style: FillStyle(eoFill: true))
                .animation(NXMotion.state(style), value: focused)
        }
        .brightness(shade)
        .animation(NXMotion.hover, value: hovering)
        // A block Plan or a drop just placed comes in from above, one after
        // another when Plan placed several; with Reduce Motion it fades in.
        .offset(y: rise)
        .opacity(presence)
        .opacity(liftedOpacity)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            if case let .active(point) = phase { pointer.y = point.y }
        }
        .onTapGesture { workbench.inspect(block.taskID) }
        .modifier(NXCalendarDragSource(isEnabled: movable) { dragSource() })
        // A block just placed comes in, one after another, or all at once with
        // Reduce Motion; a task that starts over as that changes, and leaves
        // the block in once it's no longer new.
        .task(id: fresh) { await enter(workbench, fresh: fresh) }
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

    /// The title and, where the block has room for it, the time under it.
    @ViewBuilder private func words(_ title: String, short: Bool, done: Bool, working: Bool, paused: Bool, missed: Bool) -> some View {
        let size: CGFloat = short ? NXType.caption : NXType.callout
        let leading: CGFloat = short ? 0 : NXCal.titleLeading
        let room: CGFloat = width - (shared ? 8 : overlaps ? 12 : 16)
        let tall: CGFloat = height - 2 - (height >= 52 ? 16 : 0)
        let padding: CGFloat = height < 28 ? 3 : overlaps ? 5 : 6
        // As many lines as its height holds, cut short at the last.
        let lines: Int = short || !NXCal.wraps(title, in: room) ? 1
            : CalendarFreeTime.titleLines(height: tall, padding: padding, line: NXCal.titleLine)
        // A narrow day drops only "working": the dark block says it.
        let state: String = working ? (paused ? " · paused" : width < 120 ? "" : " · working") : missed ? " · missed" : ""
        let timeColor: Color = working ? NX.onPrimary.opacity(0.75) : NX.textSecondary
        Text(title)
            .font(.system(size: size, weight: .semibold))
            .strikethrough(done)
            .lineSpacing(leading)
            .padding(.vertical, leading / 2)
            .lineLimit(lines)
        if height >= 52, !short {
            Text(time + state)
                .font(.system(size: NXType.caption).monospacedDigit())
                .foregroundStyle(timeColor)
                .lineLimit(1)
                // A narrow day keeps the whole span, a little smaller.
                .minimumScaleFactor(0.85)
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

    private func enter(_ workbench: Workbench, fresh: Bool) async {
        guard fresh else {
            // No longer new before its turn came (a second Plan): it
            // still comes in, not snaps.
            if entered == false { withAnimation(NXMotion.state(style)) { entered = true } } else { entered = true }
            return
        }
        entered = false
        let place = workbench.freshBlockQueue.firstIndex(of: block.taskID) ?? 0
        let delay: Double = style.slides ? Double(place) * 0.14 : 0
        try? await Task.sleep(for: .milliseconds(Int(delay * 1000) + 16))
        guard !Task.isCancelled else { return }
        withAnimation(NXMotion.state(style)) { entered = true }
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
    @Environment(\.nextLibrary) private var library
    @Environment(NXCalendarDrag.self) private var drag
    @Environment(NXCalendarHidden.self) private var hidden
    let now: Date
    var inline = false
    var split = false
    /// Plan at…'s picker: the task, as the block it would become.
    @State private var planning: PlannedBlock?
    /// Plan's tasks whose blocks have come in on the calendar: until then
    /// each stays in the list, so they leave one after another as the
    /// blocks arrive (`Workbench.freshBlockQueue`).
    @State private var landed: Set<UUID> = []

    /// 300 inside its 16pt sides.
    static let width: CGFloat = 332

    var body: some View {
        let calendar = env.settings.calendar
        let waiting = Self.unplanned(library: library, workbench: env.workbench, now: now, calendar: calendar)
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
        .sheet(item: $planning) { block in
            WorkMovePicker(block: block, plans: true) { planning = nil }
                .padding(24)
                .frame(width: 400)
                .presentationBackground(NX.card)
                .environment(env)
                .environment(\.nextStyle, style)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Not planned yet")
    }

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
        NXFreeTimeCard(now: now, candidates: waiting)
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
            ScrollView {
                LazyVStack(spacing: 6) {
                    // The new-task row, for the day in view, ahead of what waits.
                    if !inline { NXNewTaskSlot(card: NXNewTaskCard(compact: true)) }
                    ForEach(tasks) { task in
                        NXUnplannedRow(task: task, now: now, planning: $planning)
                            .transition(NXMotion.row(style))
                    }
                    if tasks.isEmpty {
                        Text("Everything due this week has a time.")
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .transition(.opacity)
                    }
                }
                .padding(.bottom, 8)
                .animation(NXMotion.state(style), value: tasks.map(\.id))
                .nxPartsForNewTask(env.workbench, style: style)
            }
            // Each of Plan's rows goes as its block comes in, 140 ms apart,
            // or all in one fade with Reduce Motion. A new queue, or none,
            // starts over; one shown here first, from a Plan made elsewhere,
            // plays too.
            .task(id: env.workbench.freshBlockQueue) {
                landed = []
                let queue = env.workbench.freshBlockQueue
                guard !queue.isEmpty else { return }
                guard style.slides else {
                    withAnimation(NXMotion.fade) { landed = Set(queue) }
                    return
                }
                for (index, id) in queue.enumerated() {
                    if index > 0 { try? await Task.sleep(for: .milliseconds(140)) }
                    guard !Task.isCancelled else { return }
                    withAnimation(NXMotion.state(style)) { _ = landed.insert(id) }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The open tasks due soon or picked for today with no block yet, the
    /// soonest due first.
    @MainActor
    static func unplanned(library: NextLibrary, workbench: Workbench, now: Date, calendar: Calendar) -> [Block] {
        let placed = workbench.placedTaskIDs(now: now)
        return library.open.filter { task in
            guard !placed.contains(task.id), workbench.closing[task.id] == nil else { return false }
            if let due = task.dueDate, CalendarWeek.isDueSoon(due, now: now, calendar: calendar) { return true }
            return workbench.isPlanned(task)
        }
        .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    /// The block a task would be at the next quarter hour, as long as its
    /// estimate, which Plan at… starts from.
    static func slot(for task: Block, minutes: Int, calendar: Calendar) -> PlannedBlock {
        let start = ReminderPicker.upcoming(nil, calendar: calendar)
        return PlannedBlock(id: "plan-\(task.id)", taskID: task.id, occurrenceID: task.occurrenceID, start: start,
                            end: start.addingTimeInterval(TimeInterval(minutes * 60)), isPinned: true, conflicts: [])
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
    @State private var meetings = NXCalendarMeetings()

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
    @Binding var planning: PlannedBlock?
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        // A length of its own shows; one without is planned at the default, unsaid.
        let estimate = task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : nil
        let minutes = estimate ?? workbench.defaultEstimate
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
        .modifier(NXCalendarDragSource(isEnabled: true, preview: { NXDragPreview(task: task, minutes: minutes) }) {
            NXCalendarDrag.Source(taskID: task.id, block: nil, minutes: minutes, grab: 0)
        })
        .contextMenu {
            Button("Plan At…") { planning = NXCalendarRail.slot(for: task, minutes: minutes, calendar: env.settings.calendar) }
            Button("Find a Slot") { workbench.fit(task.id) }
            Divider()
            NXTaskMenu(ids: [task.id], surface: .calendar)
        }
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
        .accessibilityAction(named: "Find a Slot") { workbench.fit(task.id) }
        .accessibilityAction(named: "Plan at…") {
            planning = NXCalendarRail.slot(for: task, minutes: minutes, calendar: env.settings.calendar)
        }
    }

    /// Its grip, its title over its deadline, and its estimate.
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
        dayTarget = nil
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

    func validateDrop(info: DropInfo) -> Bool { drag.source == nil && info.hasItemsConforming(to: [NXCalendarDrag.type]) }

    func dropEntered(info: DropInfo) {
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

/// "+2": a pill at a day's top, under its date, for items past the columns
/// that fit. A click, or Return, lists them with their times, in
/// time order; a task opens from there as its block would.
private struct NXCalendarMore: View {
    @Environment(AppEnvironment.self) private var env
    let ids: [String]
    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    @State private var showing = false
    @State private var hovering = false

    var body: some View {
        let hidden = Set(ids)
        let events = events.filter { hidden.contains($0.id) }
        let blocks = blocks.filter { hidden.contains($0.id) }
        let names = events.map { $0.isBusyOnly ? "Busy" : $0.title } + blocks.map {
            env.store.block(id: $0.taskID)?.displayTitle ?? $0.titleSnapshot ?? "Task"
        }
        let details = names.joined(separator: ", ")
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
            NXDayAgenda(date: nil, events: events, blocks: blocks, showing: $showing)
        }
    }
}

/// A day's header opens every block, including the ones obscured by an
/// overlap. The overflow pill opens the same list for just the hidden items.
private struct NXDayAgenda: View {
    @Environment(AppEnvironment.self) private var env
    let date: Date?
    let events: [FixedBusyTime]
    let blocks: [PlannedBlock]
    @Binding var showing: Bool

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let taskID: UUID?
    }

    private var entries: [Entry] {
        let meetings = events.map { event in
            Entry(id: "event-\(event.id)", title: event.isBusyOnly ? "Busy" : event.title,
                  start: event.start, end: event.end, taskID: nil)
        }
        let tasks = blocks.map { block in
            let task = env.store.block(id: block.taskID)
            return Entry(id: "block-\(block.id)", title: task?.displayTitle ?? block.titleSnapshot ?? "Task",
                         start: block.start, end: block.end, taskID: task?.trashID == nil ? task?.id : nil)
        }
        return (meetings + tasks).sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let date {
                Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.system(size: NXType.subhead, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(entries) { entry in
                        if let taskID = entry.taskID {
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
            Text("\(NXFormat.clock(entry.start))–\(NXFormat.clock(entry.end))")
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
