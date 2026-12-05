//
//  TimelineScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Today as a timeline (mockup 03), in Today's place, as a dashboard
/// (docs/design/ios-taste/A.md): the week as a scale, today larger and each
/// day's load in dots, and the picked day's schedule on the whole day's hour
/// grid, as the calendar draws it: done blocks, the work on now, planned
/// slots as long as they run, meetings (a bar down their edge, no checkbox),
/// and tasks due at a time with no slot. The grid scrolls in its card, from
/// an hour before now. "N to plan" fits the day's tasks that have no place on
/// it into free time; each of them is also a chip with a grip above the
/// card, to hold and drop at a time of its own, and a planned block drops at
/// another time the same way.
struct TimelineScreen: View {
    var forWork = false
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let clock = env.clock
        GeometryReader { viewport in
            TimelineView(.periodic(from: .now, by: 20)) { _ in
                TimelinePage(now: clock.now, forWork: forWork, viewport: viewport.size)
            }
        }
    }
}

private struct TimelinePage: View {
    let now: Date
    let forWork: Bool
    let viewport: CGSize
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.olDockRoom) private var dockRoom
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    /// Beside Today on a wide iPad, Today's column already has the title and
    /// the way back to the list.
    @Environment(\.olPadColumn) private var padColumn
    @State private var planning = TimelinePlanning()
    /// The day's meetings, read again only when the calendars reload.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    /// The week's, for its load, kept apart so the day's stays cached.
    @State private var weekMeetings = WidgetSnapshotSources.MeetingCache()

    /// At the accessibility sizes an hour grid's blocks can't hold their
    /// words, so the day is a list (`OLDayAgenda`), and so are the tasks to
    /// plan.
    private var listsTheDay: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: now)
        if forWork, showsWorkspaceToolbar, padColumn == .full, viewport.width >= PadToday<EmptyView>.columnsWidth {
            padWork(calendar: calendar)
        } else {
            let day = forWork ? today : env.navigator.selectedDay(now: now, calendar: calendar)
            // Work lists the day's work rather than drawing its hours.
            let schedule = forWork ? nil : TimelineSchedule(env: env, library: library, day: day, now: now, meetings: meetings)
            page(schedule, day: day, today: today, calendar: calendar)
        }
    }

    /// One column: the phone's, and a narrow iPad window's.
    private func page(_ schedule: TimelineSchedule?, day: Date, today: Date, calendar: Calendar) -> some View {
        // Short windows and large text need a scrolling page so the header
        // leaves enough room to read and interact with the timeline. Work's
        // lists scroll.
        let height = viewport.height - dockRoom
        let fills = !forWork && !listsTheDay && height >= 500
        let showsWeek = !listsTheDay && viewport.width - 2 * OLMetrics.gutter >= OLWeekScale.minimumWidth
        let navigator = env.navigator
        // The stepper at the accessibility sizes says the day itself.
        let date = showsWeek || forWork ? OLFormat.eyebrowDate(day, calendar: calendar) : nil
        return OLScreen(identifier: forWork ? PhoneRoute.work.screenIdentifier : PhoneRoute.timeline.screenIdentifier,
                        mode: .dashboard, scrolls: !fills) {
            if forWork {
                OLDayHeader("Work", date: date) { settingsButton }
            } else if padColumn == .companion {
                // Beside Today's list, whose header has the title and the
                // day: the bar's room only, so the week sits by the day.
                OLTopBar { EmptyView() }
            } else {
                // Today's header, the toggle where the list has it.
                OLDayHeader("Today", date: date) {
                    OLViewToggle(selection: .calendar, from: navigator.todaySwitchedFrom == .list ? .list : nil,
                                 listIdentifier: "timeline.list", arrived: { _ = navigator.takeTodaySwitch() }) { _ in
                        navigator.showTodayList()
                    }
                    // Its capsule is drawn to its edge, where an icon's
                    // glyph sits inside its target: back out of the bar's
                    // reach into the gutter where it ends the bar.
                    .padding(.trailing, showsWorkspaceToolbar ? 10 : 0)
                    settingsButton
                }
            }
        } content: {
            if forWork {
                workCards
                WorkDayLists(now: now, inHand: PhoneWork(env: env, now: now).task?.id)
            } else {
                let selection = Binding(get: { day }, set: { navigator.selectDay($0, now: now, calendar: calendar) })
                Group {
                    if showsWeek {
                        let week = OLWeekStrip.week(containing: day, calendar: calendar)
                        OLWeekScale(days: week, selection: selection, today: now, load: load(of: week, calendar: calendar),
                                    calendar: calendar)
                    } else {
                        OLDayStepper(selection: selection, today: now, calendar: calendar, identifierPrefix: "timeline")
                    }
                }
                .padding(.top, 14)
            }
            if let schedule {
                scheduleGroup(schedule, day: day, today: today, plan: listsTheDay ? .list : .chips,
                              height: fills ? .fills : .fixed(min(560, max(240, height - 70))))
                    .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
            }
        }
    }

    /// Work on a wide iPad: the work in hand down the left and, under it,
    /// the day's hours filling the column's height, the minutes worked over
    /// them and each session down a rail beside the slots (`OLDayColumn`);
    /// the rest of the day's planned work and what's recorded down the
    /// right, the two columns' headings on one baseline: "Planned today" on
    /// the line "Work" sits on. Too short a window, or the accessibility
    /// text sizes, keep the phone's strip under the work, and scroll.
    private func padWork(calendar: Calendar) -> some View {
        let today = calendar.startOfDay(for: now)
        let fills = !listsTheDay && viewport.height >= 640
        return HStack(spacing: 0) {
            OLScreen(mode: .dashboard, scrolls: !fills) {
                OLDayHeader("Work", date: OLFormat.eyebrowDate(today, calendar: calendar)) { settingsButton }
            } content: {
                if fills {
                    padWorkCards(today: today)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    workCards
                }
            }
            .environment(\.olPadColumn, .primary)
            Rectangle()
                .fill(OL.line)
                .frame(width: 1)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            OLScreen(mode: .dashboard) {
                EmptyView()
            } content: {
                // The left column's title, unseen and taking no width, sets
                // the line its first group's heading sits on: placed in a
                // bar's 44 pt as the title is in its top bar.
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    OLTitle("Work")
                        .fixedSize()
                        .frame(width: 0, alignment: .leading)
                        .frame(minHeight: 44)
                        .hidden()
                    WorkDayLists(now: now, inHand: PhoneWork(env: env, now: now).task?.id, leadSpacing: 0)
                }
            }
            // As Today's hours beside its list: an even split where the
            // window is narrower than both columns' full measures.
            .frame(width: PadToday<EmptyView>.companionWidth(in: viewport.width))
            .environment(\.olPadColumn, .companion)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(PhoneRoute.work.screenIdentifier)
    }

    /// The wide iPad's left column: the work in hand, if any, then the
    /// minutes worked over the day's hours, which take the height left.
    private func padWorkCards(today: Date) -> some View {
        let work = PhoneWork(env: env, now: now)
        // The day's slots as the timeline reads them, without its meetings
        // and due times: Work is the work.
        let slots = TimelineSchedule(env: env, library: library, day: today, now: now, meetings: meetings).items
            .filter { $0.kind != .event && $0.kind != .due }
        return VStack(alignment: .leading, spacing: OLMetrics.cardGap) {
            if work.task != nil {
                TodayScheduleCard(schedule: PhoneSchedule.make(env: env, now: now, meetings: meetings),
                                  work: work, now: now, showsNotes: false, showsOnlyWork: true)
            }
            WorkTodayCard(now: now, day: slots, isCompact: work.task != nil)
                .frame(maxHeight: .infinity)
        }
        .padding(.top, OLMetrics.headerGap)
    }

    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @ViewBuilder private var settingsButton: some View {
        if !showsWorkspaceToolbar {
            OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { env.navigator.open(.settings) }
        }
    }

    /// One hero card: the work in hand on top, Today's Now card down to its
    /// first line and its button, and the minutes worked today over the
    /// day's strip at its foot; with nothing in hand, the minutes alone.
    /// What's next is the queue's (`WorkDayLists`).
    @ViewBuilder private var workCards: some View {
        let work = PhoneWork(env: env, now: now)
        Group {
            if work.task == nil {
                WorkTodayCard(now: now)
            } else {
                TodayScheduleCard(schedule: PhoneSchedule.make(env: env, now: now, meetings: meetings),
                                  work: work, now: now, showsNotes: false, showsOnlyWork: true) {
                    WorkTodayCard(now: now, isFooter: true)
                }
            }
        }
        .padding(.top, OLMetrics.headerGap)
    }

    private enum PlanStyle { case chips, list }

    /// The day's hours under their header, with the tasks still to plan as
    /// `plan` draws them: chips above the hours, or a list under them.
    ///
    /// Fit into calendar shows once on a screen, as the pill Today's card
    /// draws: beside Today's list, whose card has it, the header counts what
    /// there is to plan instead; on its own, the header holds the pill, or
    /// at the accessibility sizes the line under it does.
    private func scheduleGroup(_ schedule: TimelineSchedule, day: Date, today: Date, plan: PlanStyle,
                               height: TimelineCard.Height) -> some View {
        let fits = day == today && !schedule.toPlan.isEmpty
        let beside = padColumn == .companion
        return OLGroup(schedule.title) {
            if fits, beside {
                let count = schedule.toPlan.count
                Text("\(count) to plan")
                    .font(OLFont.groupHeader.monospacedDigit())
                    .foregroundStyle(OL.muted)
                    .accessibilityLabel(count == 1 ? "1 task to plan" : "\(count) tasks to plan")
            } else if fits, !listsTheDay {
                fitButton(schedule.toPlan)
            }
        } content: {
            if fits, !beside, listsTheDay {
                fitButton(schedule.toPlan)
            }
            if plan == .chips, !schedule.toPlan.isEmpty {
                PlanRow(tasks: schedule.toPlan, planning: planning, canFit: day == today)
            }
            if listsTheDay {
                TimelineAgendaCard(schedule: schedule, day: day, now: now) { open($0) }
            } else {
                TimelineCard(schedule: schedule, day: day, now: now, planning: planning, height: height) { open($0) }
            }
            // As a list, the day comes first: whole titles make these long.
            if plan == .list, !schedule.toPlan.isEmpty {
                PlanList(tasks: schedule.toPlan, canFit: day == today, label: "No time yet")
                    .padding(.top, OLMetrics.cardGap - 8)
            }
        }
    }

    /// Today's Fit into calendar, the pill its card draws, and the Mac's, by
    /// the same name.
    private func fitButton(_ tasks: [Block]) -> some View {
        let count = tasks.count
        return Button("Fit into calendar") { env.actions.fit(tasks) }
            .buttonStyle(.ol(.neutral, size: .small))
            .accessibilityHint(count == 1 ? "Finds the task to plan a free slot today"
                               : "Finds each of the \(count) tasks to plan a free slot today")
            .accessibilityIdentifier("timeline.toPlan")
    }

    private func open(_ item: OLTimelineItem) {
        guard let taskID = item.taskID else { return }
        env.navigator.open(item.kind == .working ? .working : .taskDetail(taskID))
    }

    /// What's on each of `days`: its meetings, its planned slots, and the
    /// open tasks due that day with no slot on it, so one task counts once.
    private func load(of days: [Date], calendar: Calendar) -> [Date: Int] {
        guard let first = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [:] }
        let span = DateInterval(start: first, end: end)
        var load: [Date: Int] = [:]
        var slotted: Set<String> = []
        for block in env.calendar.visibleBlocks where span.contains(block.start) {
            let day = calendar.startOfDay(for: block.start)
            load[day, default: 0] += 1
            slotted.insert("\(block.taskID)|\(day.timeIntervalSinceReferenceDate)")
        }
        for meeting in weekMeetings.busyTimes(in: span, from: env.calendar.externalCalendars)
            where !meeting.isAllDayHold && span.contains(meeting.start) {
            load[calendar.startOfDay(for: meeting.start), default: 0] += 1
        }
        for task in library.open {
            guard let due = task.dueDate, span.contains(due) else { continue }
            let day = calendar.startOfDay(for: due)
            if !slotted.contains("\(task.id)|\(day.timeIntervalSinceReferenceDate)") { load[day, default: 0] += 1 }
        }
        return load
    }
}

// MARK: - Planning by drag

/// A task lifted to plan, carried on its own type inside the app only, so
/// no other app or text field reads it.
enum PlanDrag {
    static let type = UTType(exportedAs: "app.openlist.plan-drag")

    static func provider(for id: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { load in
            load(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }
}

/// The drag in hand over the timeline: what was lifted, where it would
/// land, and the card's scrolling, which runs on its own while the finger
/// rests near the card's top or bottom edge.
@MainActor @Observable
final class TimelinePlanning {
    struct Lifted: Equatable {
        var id: UUID
        var title: String
        var minutes: Int
        /// The slot being moved, when a block was lifted.
        var placementID: UUID?
    }

    var lifted: Lifted?
    /// Where the lifted task would start, while it is over the card and
    /// fits there.
    private(set) var landing: Date?
    var position = ScrollPosition(y: 0)
    @ObservationIgnored var offset: CGFloat = 0
    @ObservationIgnored var viewport: CGFloat = 0
    @ObservationIgnored var contentHeight: CGFloat = 0
    /// The grid's room under its last hour where the card runs on under
    /// the dock, which the finger can't reach and the grid scrolls past.
    @ObservationIgnored var bottomInset: CGFloat = 0
    /// The day the card last opened on, so coming back from a task keeps
    /// where it was scrolled.
    @ObservationIgnored var scrolledDay: Date?
    @ObservationIgnored private var fingerY: CGFloat?
    @ObservationIgnored private var landingAt: ((CGFloat) -> Date?)?
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var scroller: Task<Void, Never>?

    /// Within this of the card's top or bottom, the grid scrolls, faster
    /// nearer the edge.
    static let edge: CGFloat = 56
    static let fastest: CGFloat = 12

    func lift(_ task: Block, minutes: Int, placementID: UUID? = nil) {
        lifted = Lifted(id: task.id, title: task.displayTitle, minutes: minutes, placementID: placementID)
        land(nil)
    }

    /// The finger at `y` in the card; `start` maps a y in the grid's content
    /// to the start a drop there gives, nil where it can't go. Returns
    /// whether a drop there lands.
    @discardableResult
    func hover(at y: CGFloat, start: @escaping (CGFloat) -> Date?) -> Bool {
        fingerY = y
        landingAt = start
        land(start(y + offset))
        speed = Self.speed(at: y, viewport: viewport - bottomInset)
        if speed != 0, scroller == nil { scrollWhileNearAnEdge() }
        return landing != nil
    }

    func leave() {
        land(nil)
        fingerY = nil
        speed = 0
        scroller?.cancel()
        scroller = nil
    }

    func end() {
        leave()
        lifted = nil
    }

    func scroll(toHour hour: Int, hourHeight: CGFloat) {
        position.scrollTo(y: CGFloat(max(0, hour)) * hourHeight)
    }

    static func speed(at y: CGFloat, viewport: CGFloat) -> CGFloat {
        guard viewport > edge * 2 else { return 0 }
        if y < edge { return -fastest * (edge - max(0, y)) / edge }
        if y > viewport - edge { return fastest * (min(viewport, y) - (viewport - edge)) / edge }
        return 0
    }

    /// Only a change redraws the ghost.
    private func land(_ start: Date?) {
        if landing != start { landing = start }
    }

    private func scrollWhileNearAnEdge() {
        scroller = Task { [weak self] in
            // Held only for each frame's step, never across the wait.
            while !Task.isCancelled, self?.scrollStep() == true {
                try? await Task.sleep(for: .milliseconds(16))
            }
            if !Task.isCancelled { self?.scroller = nil }
        }
    }

    /// One frame's scroll; false once the finger leaves the edges or the
    /// drag ends.
    private func scrollStep() -> Bool {
        guard speed != 0, lifted != nil else { return false }
        let next = min(max(0, contentHeight + bottomInset - viewport), max(0, offset + speed))
        if next != offset {
            offset = next
            position.scrollTo(y: next)
            if let y = fingerY, let start = landingAt { land(start(y + next)) }
        }
        return true
    }

    /// The start a drop `y` points into the grid gives: the nearest quarter
    /// hour, early enough for `minutes` to end by midnight, and on today
    /// the next quarter hour from now at the earliest. Nil where that
    /// can't be: a day gone, or too late today for it to fit.
    static func start(atContentY y: CGFloat, day: Date, minutes: Int, now: Date, hourHeight: CGFloat,
                      calendar: Calendar) -> Date? {
        let latest = 24 * 60 - minutes
        guard latest >= 0 else { return nil }
        let raw = Double(max(0, y - OLTimeline.inset)) / Double(hourHeight) * 60
        let quarter = min(Int((raw / 15).rounded()) * 15, latest / 15 * 15)
        guard let start = calendar.date(bySettingHour: quarter / 60, minute: quarter % 60, second: 0, of: day) else { return nil }
        guard start < now else { return start }
        guard calendar.isDate(now, inSameDayAs: day) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let next = ((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 15 * 15 + 15
        guard next <= latest else { return nil }
        return calendar.date(bySettingHour: next / 60, minute: next % 60, second: 0, of: day)
    }
}

/// The picked day's tasks with no place on it, to hold and drop on the
/// timeline; a tap opens one. They wrap onto two rows at most, never off the
/// column's edge: past that, a "+2" chip ends the second row and shows the
/// rest, and "Less" folds them away again.
private struct PlanRow: View {
    let tasks: [Block]
    let planning: TimelinePlanning
    /// "Find a slot" searches from now, so only today's row offers it.
    let canFit: Bool
    @Environment(PhoneEnvironment.self) private var env
    /// Every chip, past the two rows.
    @State private var showsAll = false
    /// Each chip's width and the "+N" chip's, measured unseen, and the row's.
    @State private var widths: [UUID: CGFloat] = [:]
    @State private var moreWidth: CGFloat = 0
    @State private var width: CGFloat = 0

    private nonisolated static let rows = 2
    private nonisolated static let spacing: CGFloat = 8

    var body: some View {
        let fitting = Self.fitting(tasks.map { widths[$0.id] ?? 0 }, more: moreWidth, in: width)
        let shown = showsAll ? tasks.count : fitting
        // Each chip's own 5 pt above and below parts the rows.
        OLFlowLayout(spacing: Self.spacing, lineSpacing: 0) {
            ForEach(tasks.prefix(shown)) { task in chip(task) }
            if shown < tasks.count {
                fold("+\(tasks.count - shown)", label: "\(tasks.count - shown) more to plan", hint: "Shows them") {
                    showsAll = true
                }
            } else if showsAll, fitting < tasks.count {
                fold("Less", label: "Show fewer", hint: nil) { showsAll = false }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .background { measures }
        .padding(.bottom, 4)
    }

    /// How many chips fit in the rows with the "+N" chip after them: all of
    /// them if they fit without it, and all until they're measured.
    nonisolated static func fitting(_ widths: [CGFloat], more: CGFloat, in width: CGFloat) -> Int {
        guard width > 0, more > 0, !widths.contains(where: { $0 <= 0 }) else { return widths.count }
        func rows(_ items: [CGFloat]) -> Int {
            var rows = 0
            var used = CGFloat.infinity
            for item in items.map({ min($0, width) }) {
                if used + spacing + item > width {
                    rows += 1
                    used = item
                } else {
                    used += spacing + item
                }
            }
            return rows
        }
        guard rows(widths) > Self.rows else { return widths.count }
        var count = widths.count - 1
        while count > 1, rows(Array(widths.prefix(count)) + [more]) > Self.rows { count -= 1 }
        return count
    }

    /// The chips as they'd be drawn, unseen, for their widths.
    private var measures: some View {
        ZStack {
            ForEach(tasks) { task in
                PlanChip(title: task.displayTitle, minutes: env.actions.planMinutes(for: task))
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { widths[task.id] = $0 }
            }
            PlanFoldChip(title: "+\(max(10, tasks.count))")
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { moreWidth = $0 }
        }
        .fixedSize()
        .hidden()
        .accessibilityHidden(true)
    }

    private func fold(_ title: String, label: String, hint: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PlanFoldChip(title: title)
                .contentShape(.hoverEffect, .capsule)
                .padding(.vertical, 5)
                .contentShape(.interaction, .rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
        .accessibilityIdentifier("plan.more")
    }

    private func chip(_ task: Block) -> some View {
        let minutes = env.actions.planMinutes(for: task)
        return Button { env.navigator.open(.taskDetail(task.id)) } label: {
            // The row's room above and below the 34 pt chip is its target
            // too. Only taps take that room: a drag lifted by it never lands.
            PlanChip(title: task.displayTitle, minutes: minutes)
                .contentShape(.hoverEffect, .capsule)
                .padding(.vertical, 5)
                .contentShape(.interaction, .rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .onDrag {
            planning.lift(task, minutes: minutes)
            return PlanDrag.provider(for: task.id)
        } preview: {
            PlanChip(title: task.displayTitle, minutes: minutes)
        }
        .accessibilityLabel("\(task.displayTitle), \(minutes) min")
        .accessibilityHint("Drag onto the timeline to plan it at a time")
        .accessibilityActions {
            if canFit { Button("Find a slot") { env.actions.fit([task]) } }
        }
        .accessibilityIdentifier("plan.chip")
    }
}

private struct PlanChip: View {
    let title: String
    let minutes: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.caption2.weight(.bold))
                .foregroundStyle(OL.muted)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(OL.ink).lineLimit(1)
            Text("\(minutes)m").foregroundStyle(OL.accentText).monospacedDigit()
        }
        .font(OLFont.chipSmall)
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(maxWidth: 240, minHeight: 34)
        .fixedSize(horizontal: true, vertical: false)
        .background { Capsule(style: .continuous).fill(OL.surface).olShadow(.card) }
        .contentShape(.capsule)
    }
}

/// The plan row's "+2" and "Less": a chip's capsule with the count or word
/// alone, in the accent's words.
private struct PlanFoldChip: View {
    let title: String

    var body: some View {
        Text(title)
            .font(OLFont.chipSmall)
            .monospacedDigit()
            .foregroundStyle(OL.accentText)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 34)
            .fixedSize()
            .background { Capsule(style: .continuous).fill(OL.surface).olShadow(.card) }
            .contentShape(.capsule)
    }
}

/// The tasks with no place on the day as rows, where a row of chips won't
/// do: at the accessibility sizes, whole titles, under the day drawn as a
/// list, which takes no drop. Each row's minutes in the accent and its list
/// after them; a tap opens the task, and Find a slot fits it.
private struct PlanList: View {
    let tasks: [Block]
    /// "Find a slot" searches from now, so only today's rows offer it.
    let canFit: Bool
    /// A module label over the rows, where no header of their own names them.
    var label: String?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let label {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    OLModuleLabel(label, symbol: "clock.badge.questionmark", tint: OL.muted)
                    Text("\(tasks.count)")
                        .font(OLFont.unit.monospacedDigit())
                        .foregroundStyle(OL.muted)
                }
                .contentShape(.rect)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityValue("\(tasks.count)")
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 2)
            }
            ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                row(task)
                    .overlay(alignment: .top) { OLSeparatorLine(separator: index == 0 ? .none : .plain) }
            }
        }
        .olCard()
    }

    private func row(_ task: Block) -> some View {
        let minutes = env.actions.planMinutes(for: task)
        let list = library.list(task.listID)?.displayTitle
        return Button { env.navigator.open(.taskDetail(task.id)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.displayTitle)
                        .font(OLFont.rowTitle)
                        .foregroundStyle(OL.ink)
                    Text("\(Text("\(minutes) min").foregroundStyle(OL.accentText))\(list.map { " · \($0)" } ?? "")")
                        .font(OLFont.meta)
                        .monospacedDigit()
                        .foregroundStyle(OL.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel("\(task.displayTitle), \(minutes) min")
        .accessibilityActions {
            if canFit { Button("Find a slot") { env.actions.fit([task]) } }
        }
        .accessibilityIdentifier("plan.chip")
    }
}

/// The day's hour grid in its card, 00:00 to 24:00, scrolled to an hour
/// before now (or the day's first block), where a lifted task drops at the
/// quarter hour under the finger.
private struct TimelineCard: View {
    /// How tall the card is drawn.
    enum Height {
        /// The rest of the screen's height.
        case fills
        case fixed(CGFloat)
    }

    let schedule: TimelineSchedule
    let day: Date
    let now: Date
    let planning: TimelinePlanning
    var height: Height = .fills
    let open: (OLTimelineItem) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.openURL) private var openURL

    /// 44 pt an hour at the default text size, taller as the blocks' text
    /// grows, so a quarter hour's block still holds its line.
    @ScaledMetric(relativeTo: .caption) private var hourHeight: CGFloat = 44
    @Environment(\.olDockRoom) private var dockRoom

    var body: some View {
        let calendar = env.settings.calendar
        switch height {
        case .fills where dockRoom > 0:
            // The phone's: on past the page's foot to the dock and under it,
            // where the dock's fade takes the hours, so none is cut off at
            // the card's edge and no empty band is left above the dock. The
            // scroll keeps the last hour clear of the fade.
            card(calendar: calendar, bottomMargin: OLMetrics.screenBottom)
                .frame(maxHeight: .infinity)
                // Through the page's foot to the safe area's edge, then on
                // through the dock's room to the screen's.
                .ignoresSafeArea(.container, edges: .bottom)
                .padding(.bottom, -OLMetrics.screenBottom)
        case .fills:
            // With no dock (an iPad's), as many whole hours as the height
            // holds, so the hour at the top and the one at the foot show
            // whole, wherever it's scrolled to.
            GeometryReader { proxy in
                card(calendar: calendar).frame(height: wholeHours(in: proxy.size.height))
            }
            .frame(maxHeight: .infinity)
        case let .fixed(points):
            card(calendar: calendar).frame(height: points)
        }
    }

    /// The tallest card up to `height` that holds whole hours: its 10 pt
    /// insets and a whole number of hours, the whole day at most.
    private func wholeHours(in height: CGFloat) -> CGFloat {
        let hours = min(CGFloat(schedule.hours.count - 1), ((height - 2 * OLTimeline.inset) / hourHeight).rounded(.down))
        return max(hourHeight, hours * hourHeight) + 2 * OLTimeline.inset
    }

    private func card(calendar: Calendar, bottomMargin: CGFloat = 0) -> some View {
        @Bindable var planning = planning
        let today = calendar.startOfDay(for: now)
        let takesDrops = day >= today
        return ScrollView {
            OLDayTimeline(items: schedule.items, hours: schedule.hours, now: day == today ? now : nil,
                       hourHeight: hourHeight, calendar: calendar, day: day, moment: now, ghost: ghost(calendar: calendar),
                       dragging: planning.landing == nil ? nil : planning.lifted?.id,
                       drag: takesDrops ? { lift($0) } : nil, nudge: takesDrops ? { nudge($0, by: $1) } : nil,
                       unplace: takesDrops ? { unplace($0) } : nil, check: { complete($0) },
                       openMeeting: { item in PhoneSchedule.calendarApp(at: item.start).map { openURL($0) } }, open: open)
        }
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, bottomMargin, for: .scrollContent)
        .scrollPosition($planning.position)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
            planning.offset = geometry.contentOffset.y
            planning.viewport = geometry.containerSize.height
            planning.contentHeight = geometry.contentSize.height
            planning.bottomInset = geometry.contentInsets.bottom
        }
        .olCard()
        .onDrop(of: [PlanDrag.type], delegate: TimelineDrop(
            takesDrops: takesDrops,
            hover: { point in
                guard let lifted = planning.lifted else { return false }
                let minutes = lifted.minutes
                return planning.hover(at: point.y) { y in
                    TimelinePlanning.start(atContentY: y, day: day, minutes: minutes, now: env.now,
                                           hourHeight: hourHeight, calendar: calendar)
                }
            },
            leave: { planning.leave() },
            drop: { drop(at: $0, providers: $1) }))
        .onAppear { openOnDay() }
        .onChange(of: day) { openOnDay() }
        .onDisappear { planning.end() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline.card")
    }

    private func ghost(calendar: Calendar) -> OLTimelineItem? {
        guard let lifted = planning.lifted, let start = planning.landing else { return nil }
        return OLTimelineItem(id: "landing", kind: .planned, title: lifted.title, start: start,
                              end: start.addingTimeInterval(TimeInterval(lifted.minutes * 60)),
                              detail: CompactText.clock(start, calendar: calendar))
    }

    /// Opens a day an hour before now, or before its first block, once:
    /// coming back from a task keeps where it was scrolled.
    private func openOnDay() {
        guard planning.scrolledDay != day else { return }
        planning.scrolledDay = day
        planning.scroll(toHour: schedule.scrollHour, hourHeight: hourHeight)
    }

    /// A block lifts as its slot, keeping its length; a due time as the
    /// task, for its estimate.
    private func lift(_ item: OLTimelineItem) -> NSItemProvider {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return NSItemProvider() }
        let minutes = item.placementID != nil
            ? max(5, Int((item.end.timeIntervalSince(item.start) / 60).rounded())) : env.actions.planMinutes(for: task)
        planning.lift(task, minutes: minutes, placementID: item.placementID)
        return PlanDrag.provider(for: id)
    }

    private func nudge(_ item: OLTimelineItem, by minutes: Int) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.place(task, at: item.start.addingTimeInterval(TimeInterval(minutes * 60)), placementID: item.placementID)
    }

    private func unplace(_ item: OLTimelineItem) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.unplace(task)
    }

    /// A block's checkbox: ticks its task, with the tray's Undo, as a row's does.
    private func complete(_ item: OLTimelineItem) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.complete([task])
    }

    /// Places the lifted task where it was shown landing, else at the
    /// drop's point; a drag this card never saw lift carries its task's ID.
    private func drop(at point: CGPoint, providers: [NSItemProvider]) -> Bool {
        let landing = planning.landing
        let lifted = planning.lifted
        planning.end()
        let env = env, day = day, hourHeight = hourHeight, y = point.y + planning.offset
        if let lifted {
            return Self.place(lifted.id, placementID: lifted.placementID, at: landing, contentY: y, day: day,
                              hourHeight: hourHeight, env: env)
        }
        guard let provider = providers.first else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: PlanDrag.type.identifier) { data, _ in
            guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
            Task { @MainActor in
                _ = Self.place(id, placementID: nil, at: nil, contentY: y, day: day, hourHeight: hourHeight, env: env)
            }
        }
        return true
    }

    private static func place(_ id: UUID, placementID: UUID?, at landing: Date?, contentY y: CGFloat, day: Date,
                              hourHeight: CGFloat, env: PhoneEnvironment) -> Bool {
        guard let task = env.store.block(id: id),
              let start = landing ?? TimelinePlanning.start(atContentY: y, day: day, minutes: env.actions.planMinutes(for: task),
                                                            now: env.now, hourHeight: hourHeight,
                                                            calendar: env.settings.calendar)
        else { return false }
        return env.actions.place(task, at: start, placementID: placementID)
    }
}

/// The day as a list at the accessibility sizes (`OLDayAgenda`), in a card
/// of its own height in the scrolling page: its blocks open, tick and move
/// as the grid's do, by tap, menu and VoiceOver action.
private struct TimelineAgendaCard: View {
    let schedule: TimelineSchedule
    let day: Date
    let now: Date
    let open: (OLTimelineItem) -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.openURL) private var openURL

    var body: some View {
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: now)
        let editable = day >= today
        OLDayAgenda(items: schedule.items, now: day == today ? now : nil, calendar: calendar, moment: now,
                    nudge: editable ? { nudge($0, by: $1) } : nil, unplace: editable ? { unplace($0) } : nil,
                    check: { complete($0) },
                    openMeeting: { item in PhoneSchedule.calendarApp(at: item.start).map { openURL($0) } }, open: open)
            .olCard()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("timeline.card")
    }

    private func nudge(_ item: OLTimelineItem, by minutes: Int) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.place(task, at: item.start.addingTimeInterval(TimeInterval(minutes * 60)), placementID: item.placementID)
    }

    private func unplace(_ item: OLTimelineItem) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.unplace(task)
    }

    private func complete(_ item: OLTimelineItem) {
        guard let id = item.taskID, let task = env.store.block(id: id) else { return }
        env.actions.complete([task])
    }
}

@MainActor
private struct TimelineDrop: DropDelegate {
    let takesDrops: Bool
    /// Whether a drop at that point lands.
    let hover: (CGPoint) -> Bool
    let leave: () -> Void
    let drop: (CGPoint, [NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool { takesDrops && info.hasItemsConforming(to: [PlanDrag.type]) }
    func dropEntered(info: DropInfo) { _ = hover(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: hover(info.location) ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) { leave() }
    func performDrop(info: DropInfo) -> Bool { drop(info.location, info.itemProviders(for: [PlanDrag.type])) }
}

/// The picked day as the timeline draws it, from the Mac's model of the
/// day (`TodaySchedule`, through `PhoneSchedule`): its meetings and its
/// task sessions, today's under way and next a step heavier, and the tasks
/// due at a time with no slot.
@MainActor
struct TimelineSchedule {
    var items: [OLTimelineItem] = []
    /// The whole day.
    var hours: ClosedRange<Int> = 0...24
    /// The hour the card opens on: today, the first hour the Mac's Today
    /// draws (an hour before now, or the start of what's under way); else
    /// one before the day's first block, else 08:00.
    var scrollHour = 8
    /// The day's tasks with no place on it: no slot and no time to be due at.
    var toPlan: [Block] = []
    var title = "Schedule"

    init(env: PhoneEnvironment, library: NextLibrary, day: Date, now: Date,
         meetings: WidgetSnapshotSources.MeetingCache? = nil) {
        let dates = env.settings.calendar
        let coordinator = env.calendar
        let isToday = dates.isDate(day, inSameDayAs: now)
        guard let next = dates.date(byAdding: .day, value: 1, to: day) else { return }
        let span = DateInterval(start: day, end: next)
        if !isToday { title = CompactText.day(day, now: now, calendar: dates) }
        let work = PhoneWork(env: env, now: now)
        let schedule = PhoneSchedule.make(env: env, now: now, day: day, meetings: meetings)

        var slotted: Set<UUID> = []
        for item in schedule.items {
            // Something across midnight draws its part of this day.
            let start = max(item.start, span.start), end = min(item.end, span.end)
            let emphasis: OLTimelineItem.Emphasis = !isToday ? .none
                : item.isCurrent(at: now) ? .now : schedule.next?.id == item.id ? .next : .none
            if let meeting = item.meeting {
                items.append(OLTimelineItem(id: "event-\(meeting.id)", kind: .event, title: item.title, start: start, end: end,
                                            emphasis: emphasis, isPast: item.end <= now, location: meeting.place,
                                            calendarTitle: meeting.calendarTitle))
                continue
            }
            guard let block = item.block else { continue }
            let task = env.store.block(id: block.taskID)
            let kind: OLTimelineItem.Kind
            var detail: String?
            if item.isDone {
                kind = .done
            } else if block.isActive || block.id == coordinator.pausedBlockID {
                kind = .working
                detail = "\(work.state == .paused ? "Paused" : "Now") · \(work.leftText)"
            } else if block.end <= now {
                kind = .missed
            } else {
                kind = .planned
                if emphasis == .now { detail = "\(OLFormat.span(PhoneWork.clockMinutes(from: now, to: block.end))) left" }
            }
            if !item.isDone { slotted.insert(block.taskID) }
            // The work in hand's slots stay put while it runs or waits to resume.
            let movable = (kind == .planned || kind == .missed) && block.taskID != work.task?.id
                && task?.occurrenceID == block.occurrenceID
            items.append(OLTimelineItem(id: block.id, kind: kind, title: item.title, start: start, end: end,
                                        detail: detail, taskID: block.taskID, placementID: block.placementID,
                                        movable: movable, emphasis: emphasis,
                                        listColor: task.flatMap { library.list($0.listID) }?.accent.color))
        }
        // Due at a time that day, with no slot of its own.
        for task in library.open where task.includesTime && !slotted.contains(task.id) {
            guard let due = task.dueDate, span.contains(due), !env.actions.isClosing(task.id) else { continue }
            items.append(OLTimelineItem(id: "due-\(task.id)", kind: .due, title: task.displayTitle, start: due, end: due,
                                        taskID: task.id, movable: task.id != work.task?.id,
                                        listColor: library.list(task.listID)?.accent.color))
            slotted.insert(task.id)
        }
        items.sort { $0.start < $1.start }

        if isToday {
            // In Today's order, most late first, the same on every launch.
            let tasks = library.open.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            let agenda = TodayAgenda(tasks: tasks, closing: env.actions.closing, now: now, calendar: dates, order: .schedule)
            toPlan = PhoneSchedule.unplaced(agenda.scheduled, slotted: slotted.contains, workID: work.task?.id,
                                            closing: env.actions.closing)
            scrollHour = schedule.hours(showsEarlier: false).lowerBound
        } else {
            // A later day's: what falls due that day, with no slot yet.
            if day > now {
                toPlan = library.open.filter { task in
                    guard let due = task.dueDate, span.contains(due) else { return false }
                    return !task.includesTime && !slotted.contains(task.id) && !env.actions.isClosing(task.id)
                }
            }
            scrollHour = (items.map { dates.component(.hour, from: $0.start) }.min() ?? 9) - 1
        }
        scrollHour = min(16, max(0, scrollHour))
    }
}
