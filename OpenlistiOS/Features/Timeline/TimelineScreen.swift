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
        let day = forWork ? today : env.navigator.selectedDay(now: now, calendar: calendar)
        let schedule = TimelineSchedule(env: env, library: library, day: day, now: now, meetings: meetings)
        if forWork, showsWorkspaceToolbar, padColumn == .full, viewport.width >= PadToday<EmptyView>.columnsWidth {
            padWork(schedule, calendar: calendar)
        } else {
            page(schedule, day: day, today: today, calendar: calendar)
        }
    }

    /// One column: the phone's, and a narrow iPad window's.
    private func page(_ schedule: TimelineSchedule, day: Date, today: Date, calendar: Calendar) -> some View {
        // Short windows and large text need a scrolling page so the header
        // leaves enough room to read and interact with the timeline. Work's
        // hours sit under its two cards, so its page scrolls and the hours'
        // card is as tall as the day's work (`TimelineCard.Height.window`).
        let height = viewport.height - dockRoom
        let fills = !forWork && !listsTheDay && height >= 500
        let showsWeek = !listsTheDay && viewport.width - 2 * OLMetrics.gutter >= OLWeekScale.minimumWidth
        let navigator = env.navigator
        return OLScreen(identifier: forWork ? PhoneRoute.work.screenIdentifier : PhoneRoute.timeline.screenIdentifier,
                        mode: .dashboard, scrolls: !fills) {
            OLTopBar {
                if showsWeek || forWork {
                    OLEyebrow(OLFormat.eyebrowDate(day, calendar: calendar))
                }
            } trailing: {
                if forWork {
                    settingsButton
                } else if padColumn != .companion {
                    OLViewToggle(selection: .calendar, from: navigator.todaySwitchedFrom == .list ? .list : nil,
                                 listIdentifier: "timeline.list", arrived: { _ = navigator.takeTodaySwitch() }) { _ in
                        navigator.showTodayList()
                    }
                    // Its capsule is drawn to its edge, where an icon's
                    // glyph sits inside its target: back out of the bar's
                    // reach into the gutter, so it lines up with the cards.
                    .padding(.trailing, 10)
                }
            }
        } content: {
            if forWork || padColumn != .companion {
                OLHeader(forWork ? "Work" : "Today")
            }
            if forWork {
                workCards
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
            scheduleGroup(schedule, day: day, today: today, plan: listsTheDay ? .list : .chips, fitsInHeader: true,
                          height: fills ? .fills : forWork ? .window : .fixed(min(560, max(240, height - 70))))
                .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
        }
    }

    /// Work on a wide iPad, composed as Today is beside its hours
    /// (`PadToday`): the minutes worked, the work in hand and the tasks
    /// still to plan down the left, the day's hours down the right, so a
    /// task lifts from one and drops on the other in one view.
    private func padWork(_ schedule: TimelineSchedule, calendar: Calendar) -> some View {
        let today = calendar.startOfDay(for: now)
        return HStack(spacing: 0) {
            OLScreen(mode: .dashboard) {
                OLTopBar {
                    OLEyebrow(OLFormat.eyebrowDate(today, calendar: calendar))
                } trailing: {
                    settingsButton
                }
            } content: {
                OLHeader("Work")
                workCards
                if !schedule.toPlan.isEmpty {
                    OLGroup("No time yet") {
                        OLGroupAction("Fit all") { env.actions.fit(schedule.toPlan) }
                            .accessibilityHint(schedule.toPlan.count == 1 ? "Finds it a free slot today"
                                : "Finds each a free slot today")
                            .accessibilityIdentifier("timeline.toPlan")
                    } content: {
                        PlanList(tasks: schedule.toPlan, planning: planning, canFit: true, draggable: !listsTheDay)
                    }
                }
            }
            .environment(\.olPadColumn, .primary)
            Rectangle()
                .fill(OL.line)
                .frame(width: 1)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            OLScreen(mode: .dashboard, scrolls: listsTheDay) {
                OLTopBar { EmptyView() }
            } content: {
                // Its card's top level with the Worked today card's.
                scheduleGroup(schedule, day: today, today: today, plan: nil, fitsInHeader: false,
                              height: listsTheDay ? .window : .fills, topSpacing: OLMetrics.headerGap + 20)
                    .frame(maxHeight: listsTheDay ? nil : .infinity, alignment: .top)
            }
            .frame(width: PadToday<EmptyView>.companionWidth)
            .environment(\.olPadColumn, .companion)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(PhoneRoute.work.screenIdentifier)
    }

    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @ViewBuilder private var settingsButton: some View {
        if !showsWorkspaceToolbar {
            OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { env.navigator.open(.settings) }
        }
    }

    /// The minutes worked today over the day's strip, then Today's Now card,
    /// its lines alone: the hours beside or under them plan the rest.
    @ViewBuilder private var workCards: some View {
        WorkTodayCard(now: now)
            .padding(.top, OLMetrics.headerGap)
        TodayScheduleCard(schedule: PhoneSchedule.make(env: env, now: now, meetings: meetings),
                          work: PhoneWork(env: env, now: now), now: now, showsNotes: false)
            .padding(.top, OLMetrics.cardGap)
    }

    private enum PlanStyle { case chips, list }

    /// The day's hours under their header, "N to plan" in it on today, with
    /// the tasks still to plan above them as `plan` draws them, if at all.
    private func scheduleGroup(_ schedule: TimelineSchedule, day: Date, today: Date, plan: PlanStyle?, fitsInHeader: Bool,
                               height: TimelineCard.Height, topSpacing: CGFloat = OLMetrics.groupGap) -> some View {
        OLGroup(schedule.title, topSpacing: topSpacing) {
            if fitsInHeader, day == today, !schedule.toPlan.isEmpty {
                OLGroupAction("\(schedule.toPlan.count) to plan") { env.actions.fit(schedule.toPlan) }
                    .accessibilityIdentifier("timeline.toPlan")
            }
        } content: {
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
                PlanList(tasks: schedule.toPlan, planning: planning, canFit: day == today, draggable: false,
                         label: "No time yet")
                    .padding(.top, OLMetrics.cardGap - 8)
            }
        }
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
        speed = Self.speed(at: y, viewport: viewport)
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
        let next = min(max(0, contentHeight - viewport), max(0, offset + speed))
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
/// timeline; a tap opens one.
private struct PlanRow: View {
    let tasks: [Block]
    let planning: TimelinePlanning
    /// "Find a slot" searches from now, so only today's row offers it.
    let canFit: Bool
    @Environment(PhoneEnvironment.self) private var env

    /// Room around the chips for their shadows, inside the rail's clip.
    private static let shadowRoom: CGFloat = 8
    /// How far the rail fades at an edge with chips past it.
    private static let fade: CGFloat = 28
    /// The rail's edges with chips scrolled past them.
    @State private var hidden = HiddenEdges()

    private struct HiddenEdges: Equatable {
        var leading = false
        var trailing = false
    }

    var body: some View {
        // Each chip's grip says it lifts: no line of instructions. The rail
        // keeps to the cards' edges, a step past them for the chips'
        // shadows, and fades only at an edge with chips beyond it, so it
        // never runs off a column or the screen, and the last chip ends
        // level with the cards once scrolled to.
        let room = Self.shadowRoom
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tasks) { task in chip(task) }
            }
            .padding(.vertical, room)
        }
        .contentMargins(.horizontal, room, for: .scrollContent)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: HiddenEdges.self) { geometry in
            HiddenEdges(leading: geometry.visibleRect.minX > 0.5,
                        trailing: geometry.visibleRect.maxX < geometry.contentSize.width - 0.5)
        } action: { _, edges in
            hidden = edges
        }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: hidden.leading ? Self.fade : 0)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: hidden.trailing ? Self.fade : 0)
            }
        }
        .padding(-room)
        .padding(.bottom, 4)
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

/// The tasks with no place on the day as rows, where a rail of chips won't
/// do: beside the hours on a wide iPad, a list to lift them from; at the
/// accessibility sizes, whole titles. Each row's minutes in the accent and
/// its list after them; a tap opens the task, and a held row lifts onto the
/// hours as a chip does.
private struct PlanList: View {
    let tasks: [Block]
    let planning: TimelinePlanning
    /// "Find a slot" searches from now, so only today's rows offer it.
    let canFit: Bool
    /// The hours beside or under it take a drop; drawn as a list, they don't,
    /// and the grip that says a row lifts goes.
    var draggable = true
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

    @ViewBuilder private func row(_ task: Block) -> some View {
        let minutes = env.actions.planMinutes(for: task)
        let list = library.list(task.listID)?.displayTitle
        let button = Button { env.navigator.open(.taskDetail(task.id)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if draggable {
                    Image(systemName: "line.3.horizontal")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(OL.muted)
                        .accessibilityHidden(true)
                }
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
            .contentShape(.dragPreview, .rect(cornerRadius: OLMetrics.cardRadius, style: .continuous))
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityLabel("\(task.displayTitle), \(minutes) min")
        .accessibilityActions {
            if canFit { Button("Find a slot") { env.actions.fit([task]) } }
        }
        .accessibilityIdentifier("plan.chip")
        if draggable {
            button
                .onDrag {
                    planning.lift(task, minutes: minutes)
                    return PlanDrag.provider(for: task.id)
                } preview: {
                    PlanChip(title: task.displayTitle, minutes: minutes)
                }
                .accessibilityHint("Drag onto the timeline to plan it at a time")
        } else {
            button
        }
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
        /// From the hour it opens on to the hour the day's last block ends,
        /// four hours at least and ten at most, so its foot is an hour's
        /// line, never a block or a label cut through; past ten, the hours
        /// below fade under that line.
        case window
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

    /// The most hours `.window` shows before the rest scroll.
    private static let windowHours = 10

    var body: some View {
        let calendar = env.settings.calendar
        switch height {
        case .fills:
            card(calendar: calendar).frame(maxHeight: .infinity)
        case let .fixed(points):
            card(calendar: calendar).frame(height: points)
        case .window:
            let hours = windowHours(calendar: calendar)
            card(calendar: calendar, fadesFoot: hours.more)
                .frame(height: CGFloat(hours.count) * hourHeight + 2 * OLTimeline.inset)
        }
    }

    /// The hours `.window` shows from `scrollHour`, and whether blocks run on
    /// past them.
    private func windowHours(calendar: Calendar) -> (count: Int, more: Bool) {
        let first = schedule.scrollHour
        let ends = schedule.items.map { item -> Int in
            // A due time is drawn as a 28 pt card: most of the hour after it.
            let end = item.kind == .due ? item.start.addingTimeInterval(40 * 60) : item.end
            guard calendar.isDate(end, inSameDayAs: day) else { return 24 }
            let parts = calendar.dateComponents([.hour, .minute], from: end)
            return (parts.hour ?? 0) + ((parts.minute ?? 0) > 0 ? 1 : 0)
        }
        let last = ends.max() ?? first
        let count = min(max(last - first, 4), Self.windowHours, 24 - first)
        return (count, last > first + count)
    }

    private func card(calendar: Calendar, fadesFoot: Bool = false) -> some View {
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
        .scrollPosition($planning.position)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
            planning.offset = geometry.contentOffset.y
            planning.viewport = geometry.containerSize.height
            planning.contentHeight = geometry.contentSize.height
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                if fadesFoot {
                    LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                }
            }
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
                if emphasis == .now { detail = "\(OLFormat.span(OLFormat.minutes(from: now, to: block.end))) left" }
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
