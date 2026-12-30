import SwiftUI

/// The agenda uses the same task rows as Today. A date opens its hours.
/// Empty dates stay reachable from the week and accept iPad drops.
struct CalendarScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @State private var meetings = WidgetSnapshotSources.MeetingCache()

    var body: some View {
        let clock = env.clock
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            let now = clock.now
            let calendar = env.settings.calendar
            let day = env.navigator.selectedDay(now: now, calendar: calendar)
            let agenda = CalendarAgenda(containing: day, now: now, calendar: calendar, library: library,
                                        coordinator: env.calendar, meetings: meetings, closing: env.actions.closing)
            CalendarDaysPage(agenda: agenda, selection: day, now: now)
        }
    }
}

private struct CalendarDaysPage: View {
    let agenda: CalendarAgenda
    let selection: Date
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.showsWorkspaceToolbar) private var workspace
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var type
    @State private var earlier = false
    @State private var jump: OLPageJump?
    @State private var page: CGFloat = 0

    private var calendar: Calendar { env.settings.calendar }
    private var scope: String { PhoneRoute.calendar.screenIdentifier }

    var body: some View {
        let sections = agenda.sections(selected: selection)
        let shown = sections.visible(earlier: earlier)
        let ids = shown.flatMap { $0.tasks.map(\.id) }
        let allowed = env.calendar.externalCalendars.access == .allowed
        OLScreen(identifier: scope, mode: .dashboard, jump: jump) {
            CalendarHeading(agenda: agenda, day: selection, now: now, mode: .agenda, canSelect: !ids.isEmpty)
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if !allowed && !agenda.isEmpty {
                    PhoneCalendarAllow(compact: true).padding(.bottom, 8)
                }
                if !sections.past.isEmpty {
                    OLQuietFold(type.isAccessibilitySize ? "Earlier" : "Earlier this week",
                                identifier: "calendar.earlier", isExpanded: $earlier) {
                        ForEach(sections.past) { day in section(day) }
                    }
                }
                ForEach(sections.main) { day in section(day) }
                if agenda.isEmpty {
                    empty(allowed: allowed)
                }
                if !agenda.isEmpty {
                    nextWeek
                }
            }
            .animation(style.animation(OLStyle.snappy), value: ids)
            .transaction(value: agenda.days.first?.day) { $0.animation = nil }
            .modifier(CalendarPageTurn(page))
        }
        .olSelectionScope(scope)
        .onAppear {
            if sections.past.contains(where: { $0.day == selection }) { earlier = true }
        }
        .onChange(of: selection) { _, day in
            if calendar.isDate(day, inSameDayAs: now) {
                earlier = false
                jump = OLPageJump(target: nil)
            }
        }
        .onChange(of: ids) { _, visible in
            if env.selection.isSelecting(in: scope) { env.selection.keep(Set(visible)) }
        }
        .onChange(of: agenda.days.first?.day) { from, to in
            guard let from, let to else { return }
            earlier = sections.past.contains { $0.day == selection }
            jump = OLPageJump(target: nil)
            withAnimation(CalendarPageTurn.animation) { page += from < to ? 1 : -1 }
        }
        .olPullToSearch { env.navigator.openSearch() }
        .accessibilityAction(named: "Show today’s hours") { env.navigator.openTimeline(on: nil) }
    }

    @ViewBuilder private func empty(allowed: Bool) -> some View {
        if env.awaitsFirstImport(library) {
            OLLoadingState("Getting your tasks from iCloud…").padding(.top, 24)
        } else if allowed {
            EmptyPage(scene: .calendar, title: "A clear week",
                      message: "Add a task with a date to see it alongside your events.",
                      action: .init(title: EmptyPage.addTask, id: "calendar.empty.add", addsItem: true) {
                          env.navigator.open(.capture(env.navigator.captureRequest))
                      })
        } else {
            PhoneCalendarAllow()
                .padding(.top, 16)
                .padding(.horizontal, OLMetrics.contentInset)
        }
    }

    private var nextWeek: some View {
        Button {
            if let date = calendar.date(byAdding: .day, value: 7, to: selection) {
                env.navigator.selectDay(date, now: now, calendar: calendar)
            }
        } label: {
            HStack(spacing: 6) {
                Text("Next week").font(OLFont.chip)
                Image(systemName: "arrow.forward").font(OLFont.meta)
            }
            .foregroundStyle(OL.muted)
            .padding(.horizontal, OLMetrics.contentInset)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityIdentifier("calendar.continue")
    }

    private func section(_ day: CalendarDay) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { env.navigator.openTimeline(on: day.isToday ? nil : day.day) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    CalendarDayTitle(day: day)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(OLFont.meta.weight(.semibold))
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
                ForEach(day.schedule.holds) { hold in
                    CalendarMeetingRow(meeting: hold, now: now, day: day.day, calendar: calendar)
                }
                ForEach(day.rows) { row in
                    switch row.content {
                    case let .meeting(meeting):
                        CalendarMeetingRow(meeting: meeting, now: now, day: day.day, calendar: calendar)
                    case let .task(task):
                        let current = day.schedule.current.contains { $0.taskID == task.id }
                        PhoneTaskRow(task: task, context: .calendar, slot: row.time, agendaDay: day.day,
                                     emphasizesTitle: current)
                            .transition(.olRow(reduceMotion: style.reduceMotion))
                    }
                }
                if day.isEmpty && !agenda.isEmpty {
                    Button {
                        env.navigator.open(.capture(CaptureRequest(dueDay: day.day)))
                    } label: {
                        Label("Add a task", systemImage: "plus")
                            .font(OLFont.rowTitle).foregroundStyle(OL.muted)
                            .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel("Add a task for \(day.title)")
                    .accessibilityIdentifier("calendar.add.\(day.offset)")
                }
            }
            .padding(.horizontal, OLMetrics.contentInset)
        }
        .padding(.bottom, agenda.isEmpty ? 0 : 14)
        .accessibilityElement(children: .contain)
        .modifier(PadRowDrop(target: workspace && day.offset >= 0 ? .day(day.day) : nil))
    }
}

struct CalendarDayTitle: View {
    let day: CalendarDay

    var body: some View {
        let title = Text(day.title)
            .font((day.isToday ? Font.title3 : .body).bold())
            .tracking(-0.25).foregroundStyle(OL.ink)
        let date = Text(day.subtitle).font(OLFont.meta).foregroundStyle(OL.muted)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { title; date }.fixedSize()
            VStack(alignment: .leading, spacing: 2) { title; date }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A meeting uses the checkbox column for its calendar rule. Its title
/// and time share both edges with the tasks around it.
struct CalendarMeetingRow: View {
    let meeting: FixedBusyTime
    let now: Date
    let day: Date
    let calendar: Calendar
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.openURL) private var openURL

    var body: some View {
        let title = meeting.isBusyOnly || meeting.title.isEmpty ? "Busy" : meeting.title
        let over = meeting.end <= now
        let current = calendar.isDate(day, inSameDayAs: now) && !meeting.isAllDayHold && meeting.start <= now && now < meeting.end
        let time = meeting.isAllDayHold ? "All day" : CompactText.clock(max(day, meeting.start), calendar: calendar)
        let color = meeting.colorHex.map { OLColorPair.color($0) } ?? OL.muted
        let item = OLTimelineItem(id: meeting.id, kind: .event, title: title, start: meeting.start, end: meeting.end,
                                  calendarColor: color, location: meeting.place, calendarTitle: meeting.calendarTitle,
                                  allDay: meeting.isAllDayHold, busyOnly: meeting.isBusyOnly)
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        HStack(spacing: 12) {
            Capsule()
                .fill(color.opacity(over ? 0.55 : 1))
                .frame(width: 3, height: 20)
                .frame(width: OLRowDensity.list.ring(at: type))
            layout {
                Text(title)
                    .font(OLFont.rowTitle.weight(current ? .semibold : .regular))
                    .foregroundStyle(over ? OL.muted : OL.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(time).font(OLFont.trailing).foregroundStyle(OL.muted).fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meeting.isAllDayHold ? "\(title), all day" : OLTimeline.spoken(item, calendar: calendar))
        .modifier(CalendarMeetingActions(item: item, now: now, calendar: calendar) {
            if let url = PhoneSchedule.calendarApp(at: meeting.start) { openURL(url) }
        })
    }
}
