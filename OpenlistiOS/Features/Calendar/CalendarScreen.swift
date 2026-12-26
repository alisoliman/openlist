//
//  CalendarScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Calendar as the design canvas draws it (`PhoneCalendar`): the next seven
/// days, each headed by its name and date, its events and planned sessions
/// as lines with a bar in their calendar's or list's colour, then the tasks
/// that day has with no time on it. Pinching out, or tapping a day's name,
/// opens that day's hours (`TimelineScreen`) in its place; + adds a task to
/// today.
struct CalendarScreen: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let clock = env.clock
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            CalendarDaysPage(now: clock.now)
        }
    }
}

private struct CalendarDaysPage: View {
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// Beside the iPad's sidebar: its + is the page's, and every day shows,
    /// empty ones too, so rows dragged here have each day to land on.
    @Environment(\.showsWorkspaceToolbar) private var showsSidebar
    /// The calendars' busy time, read again only when they reload.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @Environment(\.olStyle) private var style

    var body: some View {
        let navigator = env.navigator
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: now)
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let week = days.map { CalendarDay(day: $0, today: today, now: now, env: env, library: library, meetings: meetings) }
        let shown = week.filter { $0.isToday || !$0.isEmpty || showsSidebar }
        let taskIDs = shown.flatMap { $0.tasks.map(\.id) }
        // A calendar connection is optional. The day, month and new-task
        // controls work even before the first task or event arrives.
        let allowed = env.calendar.externalCalendars.access == .allowed
        let quietWeek = week.allSatisfy(\.isEmpty)
        OLScreen(identifier: PhoneRoute.calendar.screenIdentifier, mode: .dashboard) {
            // The day's + creates a task. Pull down to search, or swipe a row to select.
            OLPageBar {
                // On the iPad's sidebar layout the toolbar's + adds.
                if !showsSidebar {
                    OLRoundButton("plus", label: "New task for today", identifier: "calendar.new") {
                        navigator.open(.capture(CaptureRequest(dueToday: true)))
                    }
                }
            }
            OLPageTitle("Calendar")
                .accessibilityAction(named: "Search") { navigator.openSearch() }
                .accessibilityActions {
                    if !taskIDs.isEmpty {
                        Button("Select tasks") { env.selection.begin(in: PhoneRoute.calendar.screenIdentifier) }
                    }
                }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("Next 7 days · pinch for hours")
                        .font(OLFont.meta)
                        .foregroundStyle(OL.muted)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    monthLink
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Next 7 days").font(OLFont.meta).foregroundStyle(OL.muted)
                    monthLink
                }
            }
            .padding(.horizontal, OLMetrics.contentInset)
        } content: {
            if !allowed && (!quietWeek || showsSidebar) {
                PhoneCalendarAllow(compact: true)
                    .padding(.top, 14)
                    .transition(.opacity)
            }
            ForEach(shown) { day in
                section(day, calendar: calendar)
                    .padding(.top, 8)
            }
            if quietWeek && !showsSidebar {
                if env.awaitsFirstImport(library) {
                    OLLoadingState("Getting your tasks from iCloud…")
                        .padding(.top, 28)
                } else if allowed {
                    EmptyPage(scene: .calendar, title: "A clear week",
                              message: "Add a task with a date to see it alongside your events.",
                              action: .init(title: EmptyPage.addTask, id: "calendar.empty.add", addsItem: true) {
                                  navigator.open(.capture(CaptureRequest(dueToday: true)))
                              })
                } else {
                    PhoneCalendarAllow()
                        .padding(.top, 28)
                        .padding(.horizontal, OLMetrics.contentInset)
                        .transition(.opacity)
                }
            }
        }
        .environment(\.olRowDensity, .calendar)
        // A row coming or going moves the page in one animation, its
        // collapse (`olRow`) and the days under it together.
        .animation(style.fading(OLStyle.snappy), value: taskIDs)
        .olSelectionScope(PhoneRoute.calendar.screenIdentifier)
        // Rows done, moved or trashed while picked leave the selection.
        .onChange(of: taskIDs) { _, ids in env.selection.keep(Set(ids)) }
        .olPullToSearch { navigator.openSearch() }
        .accessibilityAction(named: "Show today’s hours") { navigator.openTimeline(on: nil) }
    }

    private var monthLink: some View {
        Button { env.navigator.openUpcoming(.month) } label: {
            HStack(spacing: 5) {
                Text("This month")
                Image(systemName: "chevron.forward").font(OLFont.meta.weight(.semibold))
            }
            .font(OLFont.chipSmall)
            .foregroundStyle(OL.ink)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityHint("Shows this month’s tasks")
        .accessibilityIdentifier("calendar.month")
    }

    private func section(_ day: CalendarDay, calendar: Calendar) -> some View {
        let navigator = env.navigator
        let title = Text(day.title)
            .font((day.isToday ? Font.title3 : Font.body).weight(.bold))
            .tracking(day.isToday ? -0.3 : -0.25)
            .foregroundStyle(OL.ink)
        let subtitle = Text(day.subtitle).font(OLFont.meta).foregroundStyle(OL.muted)
        // The day's name a text style, so it grows with the text size: 20
        // and 17 pt at the default size; its whole row a 44 pt target.
        return VStack(alignment: .leading, spacing: 0) {
            Button { navigator.openTimeline(on: day.isToday ? nil : day.day) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            title
                            subtitle
                        }
                        .fixedSize()
                        VStack(alignment: .leading, spacing: 2) {
                            title
                            subtitle
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(OLFont.meta.weight(.semibold))
                        .foregroundStyle(OL.muted)
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .olTaskRowButton()
            .olTaskHighlight(false)
            .accessibilityLabel("\(day.title), \(day.subtitle)")
            .accessibilityHint("Shows the day’s hours")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("calendar.day.\(day.offset)")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(day.lines) { line in
                    let event = OLEventLine(time: CompactText.clock(line.start, calendar: calendar), title: line.title,
                                            color: OLColorPair.color(line.colorHex), isLarge: true)
                    if line.taskID != nil {
                        // A planned session opens its task; a meeting is the calendar's.
                        Button { open(line) } label: { event.contentShape(.rect) }
                            .olTaskRowButton()
                            .olTaskHighlight(false)
                            .accessibilityHint("Opens the task")
                    } else {
                        event
                    }
                }
                ForEach(day.tasks) { task in
                    PhoneTaskRow(task: task, context: .calendar, agendaDay: day.day)
                        // A row leaving collapses, the rest closing up with it.
                        .transition(.olRow(reduceMotion: style.reduceMotion))
                }
            }
            .padding(.horizontal, OLMetrics.contentInset)
        }
        .accessibilityElement(children: .contain)
        // On an iPad, rows dragged here are dated this day.
        .modifier(PadRowDrop(target: showsSidebar ? .day(day.day) : nil))
    }

    private func open(_ line: CalendarDay.Line) {
        guard let id = line.taskID else { return }
        env.navigator.open(.taskDetail(id))
    }
}

/// One of Calendar's seven days: its events and planned sessions by start,
/// then its tasks with no slot.
@MainActor
struct CalendarDay: Identifiable {
    struct Line: Identifiable {
        let id: String
        let title: String
        let start: Date
        let colorHex: UInt32
        let taskID: UUID?
    }

    let day: Date
    let offset: Int
    let isToday: Bool
    let title: String
    let subtitle: String
    let lines: [Line]
    let tasks: [Block]

    var id: Date { day }
    var isEmpty: Bool { lines.isEmpty && tasks.isEmpty }

    init(day: Date, today: Date, now: Date, env: PhoneEnvironment, library: NextLibrary,
         meetings: WidgetSnapshotSources.MeetingCache) {
        let calendar = env.settings.calendar
        self.day = day
        offset = CompactText.dayOffset(from: today, to: day, calendar: calendar)
        isToday = offset == 0
        title = switch offset {
        case 0: "Today"
        case 1: "Tomorrow"
        default: day.formatted(Date.FormatStyle(calendar: calendar).weekday(.wide))
        }
        subtitle = offset <= 1
            ? day.formatted(Date.FormatStyle(calendar: calendar).weekday(.abbreviated).day())
            : day.formatted(Date.FormatStyle(calendar: calendar).day().month(.abbreviated))
        let schedule = PhoneSchedule.make(env: env, now: now, day: day, meetings: meetings)
        lines = schedule.items.compactMap { item in
            if item.kind == .meeting {
                guard let meeting = item.meeting, !meeting.isAllDayHold else { return nil }
                return Line(id: item.id, title: item.title, start: item.start,
                            colorHex: meeting.colorHex ?? 0xF07A3A, taskID: nil)
            }
            guard !item.isDone else { return nil }
            let list = item.taskID.flatMap { env.store.block(id: $0) }.flatMap { library.list($0.listID) }
            return Line(id: item.id, title: item.title, start: item.start,
                        colorHex: list.map { $0.isSystemInbox ? ListAccent.graphite.hex : $0.accent.hex } ?? ListAccent.graphite.hex,
                        taskID: item.taskID)
        }
        let slotted = Set(schedule.items.compactMap(\.taskID))
        let isToday = isToday
        tasks = library.open.filter { task in
            // A tick dwelling keeps its row, drawn done under its countdown,
            // until it's written.
            guard !slotted.contains(task.id) else { return false }
            if let due = task.dueDate, calendar.isDate(due, inSameDayAs: day) { return true }
            return isToday && task.dueDate == nil && task.isPlanned(on: now, calendar: calendar)
        }
        .sorted { ($0.dueDate ?? .distantFuture, $0.createdAt) < ($1.dueDate ?? .distantFuture, $1.createdAt) }
    }
}
