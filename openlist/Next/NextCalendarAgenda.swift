import SwiftUI

// MARK: - Dates

/// The date buttons are also drop targets. Even a completely empty day
/// can receive a task and open straight to its hours.
struct NXCalendarDates: View {
    @Environment(AppEnvironment.self) private var env
    @Namespace private var selection
    let agenda: CalendarAgenda
    let now: Date
    let selected: Date
    var gutter: CGFloat = 0

    var body: some View {
        let calendar = env.settings.calendar
        let extras = env.workbench.calendarDisplay == .week && agenda.days.contains {
            !$0.schedule.holds.isEmpty || !$0.untimed.isEmpty
        }
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(agenda.days) { day in
                    let chosen = day.day == selected
                    Button {
                        env.workbench.openCalendarDay(day.day, now: now)
                    } label: {
                        CalendarDayMark(day: day.day, calendar: calendar, today: now, selected: chosen,
                                        count: day.count, namespace: selection)
                    }
                    .buttonStyle(NXPressable(.well(10)))
                    .help("Show \(day.title), \(day.subtitle)")
                    .accessibilityLabel(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .accessibilityValue(day.count == 1 ? "1 item" : "\(day.count) items")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .accessibilityHint("Shows this day’s hours")
                    .modifier(NXCalendarDateDrop(date: day.day))
                }
            }
            .animation(NXMotion.state(env.workbench.style), value: selected)
            .transaction(value: agenda.days.first?.day) { $0.animation = nil }
            // Keep the all-day lane with its dates while the hours
            // scroll. An early appointment can't push it out of view.
            if extras {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(agenda.days) { day in
                        NXWeekExtras(day: day, now: now)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.leading, gutter)
    }
}

extension CalendarDay {
    var events: [FixedBusyTime] { schedule.items.compactMap(\.meeting) }
    var blocks: [PlannedBlock] { schedule.items.compactMap(\.block) }
    var summaryTask: Block? { schedule.holds.isEmpty ? untimed.first?.task : nil }
    var untimed: [Row] { rows.filter { $0.task != nil && $0.time == nil } }

    /// A time typed on the task isn't a reserved interval.
    var timed: [NXCalendarTime] {
        rows.compactMap { row in
            guard !row.fromSlot, let task = row.task, let time = row.time else { return nil }
            return NXCalendarTime(task: task, time: time)
        }
    }
}

struct NXCalendarTime: Identifiable {
    let task: Block
    let time: Date
    var id: String { "time-\(task.id)" }
}

/// A task at a point in time has a clock and no block fill. Dragging
/// onto the hours is an explicit choice to reserve its estimate.
struct NXTimedTask: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let entry: NXCalendarTime
    let width: CGFloat
    let now: Date
    var inSchedule = false
    @State private var hovering = false

    var body: some View {
        let task = entry.task
        let workbench = env.workbench
        if inSchedule {
            // The Schedule follows Today’s single-click selection and
            // double-click inspection. Dragging belongs to Calendar.
            label
                .onTapGesture { workbench.click(task.id, command: NXModifiers.command, shift: NXModifiers.shift) }
                .simultaneousGesture(TapGesture(count: 2).onEnded { workbench.inspect(task.id) })
                .accessibilityAction { workbench.click(task.id, command: false, shift: false) }
                .accessibilityAction(named: "Open details") { workbench.inspect(task.id) }
                .contextMenu {
                    Button("Show in Calendar", systemImage: "calendar") { workbench.showCalendarTime(entry.time) }
                    Divider()
                    NXTaskMenu(ids: [task.id], surface: .calendar)
                }
        } else {
            label
                .onTapGesture { workbench.inspect(task.id) }
                .accessibilityAction { workbench.inspect(task.id) }
                .modifier(NXCalendarTaskActions(task: task, now: now))
        }
    }

    private var label: some View {
        let task = entry.task
        let color = library.list(task.listID)?.nxColor ?? NX.textSecondary
        let focused = env.workbench.focusID == task.id || env.navigator.openTaskID == task.id
        return HStack(spacing: 5) {
            if width > 86 {
                Circle().strokeBorder(color, lineWidth: 1.3)
                    .frame(width: 12, height: 12)
                    .contentShape(Circle().inset(by: -5))
                    .onTapGesture { env.workbench.toggle(task.id) }
                    .help("Mark as done")
            }
            Text(task.displayTitle)
                .font(.system(size: inSchedule ? NXType.caption : width > 176 ? NXType.body : NXType.callout, weight: .medium))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if width > 176 {
                Text(NXFormat.clock(entry.time))
                    .font(.system(size: NXType.caption).monospacedDigit())
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize()
            }
        }
        .padding(.horizontal, width > 86 ? 7 : 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(NX.ink)
        .background(focused ? NX.chosenFill : hovering ? NX.rowHover : NX.ground, in: .rect(cornerRadius: 7))
        .animation(NXMotion.hover, value: hovering)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .focusable()
        .onKeyPress(.return) { env.workbench.inspect(task.id); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(task.displayTitle)
        .accessibilityValue(NXFormat.clock(entry.time))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Complete") { env.workbench.toggle(task.id) }
        .help("\(task.displayTitle) · \(NXFormat.clock(entry.time))")
    }
}

// MARK: - Agenda

struct NXCalendarAgenda: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let sections: CalendarAgenda.Sections
    let now: Date
    let earlier: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !sections.past.isEmpty {
                Button {
                    withAnimation(NXMotion.state(style)) { env.workbench.showsEarlierCalendarDays.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: NXType.caption, weight: .semibold))
                            .rotationEffect(.degrees(earlier ? 90 : 0))
                            .animation(NXMotion.layout(style), value: earlier)
                        Text("Earlier this week").font(.system(size: NXType.body, weight: .medium))
                    }
                    .foregroundStyle(NX.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(NXPressable(.well(8)))
                .accessibilityValue(earlier ? "Expanded" : "Collapsed")
            }
            ForEach(sections.visible(earlier: earlier)) { day in
                VStack(alignment: .leading, spacing: 0) {
                    Button { env.workbench.openCalendarDay(day.day, now: now) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            NXCalendarDayTitle(day: day)
                            Image(systemName: "chevron.forward")
                                .font(.system(size: NXType.caption, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 38)
                        .contentShape(.rect)
                    }
                    .buttonStyle(NXPressable(.well(9)))
                    .accessibilityHint("Shows this day’s hours")
                    .accessibilityAddTraits(.isHeader)
                    NXCalendarRows(day: day, rows: day.rows, now: now)
                    if day.isEmpty {
                        Button {
                            env.workbench.selectCalendarDate(day.day, now: now)
                            env.workbench.newTask()
                        } label: {
                            Label("Add a task", systemImage: "plus")
                                .font(.system(size: NXType.row))
                                .foregroundStyle(NX.textSecondary)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                        }
                        .buttonStyle(NXPressable(.well(9)))
                        .accessibilityLabel("Add a task for \(day.title)")
                    }
                }
                .modifier(NXCalendarDateDrop(date: day.day))
                .padding(.bottom, 16)
                .transition(NXMotion.appearing(.opacity.combined(with: .offset(y: -5)), style))
            }
        }
        .padding(.top, 4)
    }
}

private struct NXCalendarDayTitle: View {
    let day: CalendarDay

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(day.title)
                .font(.system(size: NXType.headline, weight: .semibold))
                .foregroundStyle(NX.ink)
            Text(day.subtitle)
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.textSecondary)
        }
        .lineLimit(1)
    }
}

/// Day shows items without a slot above its hours. Agenda uses the
/// same rows for the whole day, including tasks already on the grid.
private struct NXCalendarRows: View {
    let day: CalendarDay
    let rows: [CalendarDay.Row]
    let now: Date

    var body: some View {
        ForEach(day.schedule.holds) { hold in
            NXAgendaMeeting(meeting: hold, time: nil, now: now)
        }
        ForEach(rows) { row in
            switch row.content {
            case let .meeting(meeting):
                NXAgendaMeeting(meeting: meeting, time: row.time, now: now)
            case let .task(task):
                NXTodayRow(task: task, day: now, agendaRow: row,
                           emphasizesTitle: day.schedule.current.contains { $0.taskID == task.id })
                    .id(task.id)
            }
        }
    }
}

private struct NXAgendaMeeting: View {
    let meeting: FixedBusyTime
    let time: Date?
    let now: Date
    @State private var showsDetails = false

    var body: some View {
        let title = meeting.isBusyOnly || meeting.title.isEmpty ? "Busy" : meeting.title
        let live = meeting.start <= now && now < meeting.end && time != nil
        Button { showsDetails = true } label: {
            HStack(spacing: 10) {
                Capsule().fill(meeting.nxRule)
                    .frame(width: 3, height: 17)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: NXType.row, weight: live ? .semibold : .regular))
                    .foregroundStyle(meeting.end <= now ? NX.textSecondary : NX.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(time.map { NXFormat.clock($0) } ?? "All day")
                    .font(.system(size: NXType.body))
                    .monospacedDigit()
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize()
                    .padding(.trailing, 4)
            }
            .padding(.horizontal, 10)
            .frame(height: NXTodayRow.height)
            .contentShape(.rect)
        }
        .buttonStyle(NXPressable(.well(9)))
        .help(title + " · " + NXMeetingDetails.spoken(meeting))
        .accessibilityLabel(title)
        .accessibilityValue(NXMeetingDetails.spoken(meeting))
        .popover(isPresented: $showsDetails) {
            NXMeetingDetails(meeting: meeting, now: now)
                .frame(width: 276)
        }
    }
}

/// A short task name gets a second line before it truncates. Its
/// leading mark indicates the list, as in Agenda. Drag the task to
/// reserve time, or open the day for the rest of the list.
private struct NXWeekExtras: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let day: CalendarDay
    let now: Date

    var body: some View {
        let tasks = day.untimed.compactMap(\.task)
        let holds = day.schedule.holds
        let titles = holds.map { $0.title.isEmpty ? "Busy" : $0.title } + tasks.map(\.displayTitle)
        let more = max(0, titles.count - 1)
        HStack(alignment: .top, spacing: 0) {
            if let hold = holds.first {
                Button { env.workbench.openCalendarDay(day.day, now: now) } label: {
                    label(hold.title.isEmpty ? "Busy" : hold.title, color: hold.nxRule, event: true)
                }
                .buttonStyle(NXPressable(.well(8)))
                .help("All day · " + hold.title)
            } else if let task = tasks.first {
                let focused = env.workbench.focusID == task.id || env.navigator.openTaskID == task.id
                Button { env.workbench.inspect(task.id) } label: {
                    label(task.displayTitle, color: library.list(task.listID)?.nxColor ?? NX.textSecondary, event: false)
                }
                .buttonStyle(NXPressable(.well(8)))
                .background(focused ? NX.chosenFill : .clear, in: .rect(cornerRadius: 8))
                .modifier(NXCalendarTaskActions(task: task, now: now))
                .help(task.displayTitle)
                .id(task.id)
            } else {
                Color.clear.accessibilityHidden(true)
            }
            if more > 0 {
                Button { env.workbench.openCalendarDay(day.day, now: now) } label: {
                    Text("+\(more)")
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(NX.textSecondary)
                        .frame(minWidth: 22, minHeight: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(NXPressable(.well(7)))
                .fixedSize()
                .accessibilityLabel("Show \(more) more on \(day.title)")
                .help(titles.dropFirst().joined(separator: "\n"))
            }
        }
        .frame(height: 40, alignment: .top)
        .padding(.horizontal, 2)
    }

    private func label(_ title: String, color: Color, event: Bool) -> some View {
        HStack(alignment: .top, spacing: 5) {
            if event {
                Capsule().fill(color).frame(width: 3, height: 13)
            } else {
                Circle().fill(color).frame(width: 6, height: 6).padding(.top, 5)
            }
            Text(title)
                .font(.system(size: NXType.callout, weight: .medium))
                .foregroundStyle(NX.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 5)
        .padding(.top, 5)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
        .contentShape(.rect)
    }
}

struct NXDayExtras: View {
    let day: CalendarDay
    let rows: [CalendarDay.Row]
    let now: Date

    private static let heading: CGFloat = 36
    private static let gap: CGFloat = 4

    /// A slot link scrolls past these rows as well as the earlier hours.
    static func height(rows: Int) -> CGFloat {
        heading + CGFloat(rows) * NXTodayRow.height + gap
    }

    var body: some View {
        let count = day.schedule.holds.count + rows.count
        VStack(alignment: .leading, spacing: 0) {
            NXCalendarDayTitle(day: day)
                .accessibilityAddTraits(.isHeader)
                .frame(height: Self.heading)
            if count > 0 {
                NXCalendarRows(day: day, rows: rows, now: now)
            }
        }
        .padding(.bottom, Self.gap)
    }
}
