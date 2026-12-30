//
//  TimelineScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Day and Agenda look at the same week. On a wide iPad the tasks
/// waiting for a time sit next to the hours and scroll independently.
struct TimelineScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @State private var meetings = WidgetSnapshotSources.MeetingCache()

    var body: some View {
        let clock = env.clock
        GeometryReader { viewport in
            TimelineView(.periodic(from: .now, by: 20)) { _ in
                let now = clock.now
                let calendar = env.settings.calendar
                let date = env.navigator.selectedDay(now: now, calendar: calendar)
                let agenda = CalendarAgenda(containing: date, now: now, calendar: calendar, library: library,
                                            coordinator: env.calendar, meetings: meetings, closing: env.actions.closing)
                if let day = agenda.days.first(where: { $0.day == date }) {
                    TimelinePage(now: now, viewport: viewport.size, agenda: agenda, day: day,
                                 schedule: TimelineSchedule(env: env, library: library, day: date, now: now,
                                                            source: day.schedule))
                }
            }
        }
    }
}

private struct TimelinePage: View {
    let now: Date
    let viewport: CGSize
    let agenda: CalendarAgenda
    let day: CalendarDay
    let schedule: TimelineSchedule
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.olDockRoom) private var dockRoom
    @Environment(\.showsWorkspaceToolbar) private var workspace
    @Environment(\.olPadPlusRoom) private var plusRoom
    @Environment(\.olStyle) private var style
    @State private var planning = TimelinePlanning()
    @State private var page: CGFloat = 0

    private var wide: Bool { workspace && viewport.width >= 700 && type <= .xxLarge }
    private var fits: Bool { day.isToday && !schedule.toPlan.isEmpty }

    var body: some View {
        let height = viewport.height - dockRoom
        let fills = !type.isAccessibilitySize && height >= (workspace ? 580 : 510)
        let beside = wide && fills && !schedule.toPlan.isEmpty
        OLScreen(identifier: PhoneRoute.timeline.screenIdentifier, mode: .dashboard, scrolls: !fills) {
            CalendarHeading(agenda: agenda, day: day.day, now: now, mode: .day)
        } content: {
            if type.isAccessibilitySize {
                accessibleDay
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    heading(beside: beside)
                    if !day.schedule.holds.isEmpty { holds }
                    if !beside && !schedule.toPlan.isEmpty {
                        PlanRow(tasks: schedule.toPlan, planning: day.offset < 0 ? nil : planning, canFit: day.isToday)
                            .padding(.bottom, 6)
                    }
                    HStack(alignment: .top, spacing: 24) {
                        TimelineCard(schedule: schedule, day: day.day, now: now, planning: planning,
                                     height: fills ? .fills : .fixed(min(560, max(280, height - 90)))) { open($0) }
                            // The floating + is under the planning list in
                            // this layout. Use that space for another hour.
                            .padding(.bottom, beside ? -max(0, plusRoom - PadLayout.margin) : 0)
                        if beside {
                            planningColumn
                                .frame(width: min(292, viewport.width * 0.32))
                        }
                    }
                    .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
                }
                .modifier(CalendarPageTurn(page))
            }
        }
        .onChange(of: day.day) { from, to in
            planning.end()
            withAnimation(CalendarPageTurn.animation) { page += from < to ? 1 : -1 }
        }
        .accessibilityAction(named: "Show agenda") { env.navigator.showCalendarDays() }
    }

    private func heading(beside: Bool) -> some View {
        HStack(spacing: 8) {
            CalendarDayTitle(day: day)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if fits && !beside {
                fitButton
            } else if day.isEmpty {
                add
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, OLMetrics.contentInset)
        .padding(.bottom, 4)
    }

    private var add: some View {
        Button {
            env.navigator.open(.capture(env.navigator.captureRequest))
        } label: {
            Label("Add a task", systemImage: "plus")
                .font(OLFont.chip).foregroundStyle(OL.muted)
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityIdentifier("timeline.empty.add")
    }

    private var holds: some View {
        // Keep a collection of all-day events from pushing the hours
        // out of reach, while retaining each one's details.
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(day.schedule.holds) { hold in
                    CalendarMeetingRow(meeting: hold, now: now, day: day.day, calendar: env.settings.calendar)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: day.schedule.holds.count > 1 ? 88 : 44)
        .padding(.horizontal, OLMetrics.contentInset)
    }

    private var planningColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("No time yet").font(OLFont.groupHeader).foregroundStyle(OL.ink)
                Text("\(schedule.toPlan.count)").font(OLFont.meta).foregroundStyle(OL.muted)
                    .rollingCount(schedule.toPlan.count)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                PlanList(tasks: schedule.toPlan, canFit: day.isToday, planning: day.offset < 0 ? nil : planning)
            }
            .scrollBounceBehavior(.basedOnSize)
            if fits { fitButton }
        }
        .padding(.vertical, 10)
    }

    private var accessibleDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(day.schedule.holds) { hold in
                CalendarMeetingRow(meeting: hold, now: now, day: day.day, calendar: env.settings.calendar)
            }
            TimelineAgendaCard(schedule: schedule, day: day.day, now: now, open: open)
            if day.isEmpty { add }
            if fits { fitButton }
            if !schedule.toPlan.isEmpty {
                PlanList(tasks: schedule.toPlan, canFit: day.isToday, label: "No time yet")
                    .padding(.top, 8)
            }
        }
    }

    private var fitButton: some View {
        Button { env.actions.fit(schedule.toPlan) } label: {
            Text("Fit into calendar")
                .font(OLFont.chipSmall.weight(.semibold))
                .foregroundStyle(OL.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(OL.sunken, in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityHint("Finds free time for the tasks waiting to be planned")
        .accessibilityIdentifier("timeline.toPlan")
    }

    private func open(_ item: OLTimelineItem) {
        guard let taskID = item.taskID else { return }
        env.navigator.open(item.kind == .working ? .working : .taskDetail(taskID))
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
                      calendar: Calendar, scale: OLTimelineScale = OLTimelineScale()) -> Date? {
        let latest = 24 * 60 - minutes
        guard latest >= 0 else { return nil }
        let raw = Double(scale.clock(max(0, y - OLTimeline.inset))) / Double(hourHeight) * 60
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

/// A single, horizontally scrolling row keeps all the hours below it
/// reachable even with dozens of tasks waiting for a time.
private struct PlanRow: View {
    let tasks: [Block]
    let planning: TimelinePlanning?
    let canFit: Bool
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tasks) { task in chip(task) }
            }
            .padding(.horizontal, OLMetrics.contentInset)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("No time yet")
    }

    @ViewBuilder private func chip(_ task: Block) -> some View {
        let minutes = env.actions.planMinutes(for: task)
        let button = Button { env.navigator.open(.taskDetail(task.id)) } label: {
            // The row's room above and below the 34 pt chip is its target
            // too. Only taps take that room: a drag lifted by it never lands.
            PlanChip(title: task.displayTitle, minutes: minutes, draggable: planning != nil)
                .contentShape(.hoverEffect, .capsule)
                .padding(.vertical, 5)
                .contentShape(.interaction, .rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("\(task.displayTitle), \(minutes) min")
        .accessibilityActions {
            if canFit { Button("Find a slot") { env.actions.fit([task]) } }
        }
        .accessibilityIdentifier("plan.chip")
        if let planning {
            button.onDrag {
                planning.lift(task, minutes: minutes)
                return PlanDrag.provider(for: task.id)
            } preview: { PlanChip(title: task.displayTitle, minutes: minutes) }
            .accessibilityHint("Drag onto the timeline to plan it at a time")
        } else {
            button
        }
    }
}

private struct PlanChip: View {
    let title: String
    let minutes: Int
    var draggable = true

    var body: some View {
        HStack(spacing: 6) {
            if draggable {
                Image(systemName: "line.3.horizontal")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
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

/// Large text uses full rows. The iPad's planning column uses the
/// same rows with a draggable grip beside the title.
private struct PlanList: View {
    let tasks: [Block]
    /// "Find a slot" searches from now, so only today's rows offer it.
    let canFit: Bool
    /// A module label over the rows, where no header of their own names them.
    var label: String?
    var planning: TimelinePlanning?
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
                Group {
                    if let planning {
                        row(task)
                            .onDrag {
                                planning.lift(task, minutes: env.actions.planMinutes(for: task))
                                return PlanDrag.provider(for: task.id)
                            } preview: { PlanChip(title: task.displayTitle, minutes: env.actions.planMinutes(for: task)) }
                            .accessibilityHint("Drag onto the timeline to plan it at a time")
                    } else { row(task) }
                }
                .overlay(alignment: .top) { OLSeparatorLine(separator: index == 0 ? .none : .plain) }
            }
        }
        .olCard()
    }

    private func row(_ task: Block) -> some View {
        let minutes = env.actions.planMinutes(for: task)
        let list = library.list(task.listID)?.displayTitle
        return Button { env.navigator.open(.taskDetail(task.id)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if planning != nil {
                    Image(systemName: "line.3.horizontal").font(OLFont.meta).foregroundStyle(OL.muted)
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
            .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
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

    /// The grid grows with text. Short adjacent sessions get the extra
    /// space they need from OLTimelineScale.
    @ScaledMetric(relativeTo: .footnote) private var hourHeight: CGFloat = 60
    @Environment(\.olDockRoom) private var dockRoom

    var body: some View {
        let calendar = env.settings.calendar
        let scale = OLTimelineScale(schedule.items) {
            OLDayTimeline.offset(of: $0, day: day, calendar: calendar, hours: schedule.hours, hourHeight: hourHeight)
        }
        switch height {
        case .fills where dockRoom > 0:
            // The phone's: on past the page's foot to the dock and under it,
            // where the dock's fade takes the hours, so none is cut off at
            // the card's edge and no empty band is left above the dock. The
            // scroll keeps the last hour clear of the fade.
            card(calendar: calendar, scale: scale, bottomMargin: OLMetrics.screenBottom)
                .frame(maxHeight: .infinity)
                // Through the page's foot to the safe area's edge, then on
                // through the dock's room to the screen's.
                .ignoresSafeArea(.container, edges: .bottom)
                .padding(.bottom, -OLMetrics.screenBottom)
        case .fills:
            GeometryReader { proxy in
                let fitted = scale.fittingHeight(in: proxy.size.height, from: schedule.scrollHour,
                                                 through: schedule.hours.upperBound, hourHeight: hourHeight)
                card(calendar: calendar, scale: scale).frame(height: fitted)
            }
            .frame(maxHeight: .infinity)
        case let .fixed(points):
            card(calendar: calendar, scale: scale).frame(height: points)
        }
    }

    private func card(calendar: Calendar, scale: OLTimelineScale, bottomMargin: CGFloat = 0) -> some View {
        @Bindable var planning = planning
        let today = calendar.startOfDay(for: now)
        let takesDrops = day >= today
        return ScrollView {
            OLDayTimeline(items: schedule.items, hours: schedule.hours, now: day == today ? now : nil,
                       hourHeight: hourHeight, scale: scale, calendar: calendar, day: day, moment: now,
                       ghost: ghost(calendar: calendar),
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
        .contentShape(.rect)
        .onDrop(of: [PlanDrag.type], delegate: TimelineDrop(
            takesDrops: takesDrops,
            hover: { point in
                guard let lifted = planning.lifted else { return false }
                let minutes = lifted.minutes
                return planning.hover(at: point.y) { y in
                    TimelinePlanning.start(atContentY: y, day: day, minutes: minutes, now: env.now,
                                           hourHeight: hourHeight, calendar: calendar, scale: scale)
                }
            },
            leave: { planning.leave() },
            drop: { drop(at: $0, providers: $1, scale: scale) }))
        .onAppear { openOnDay(scale) }
        .onChange(of: day) { openOnDay(scale) }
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
    private func openOnDay(_ scale: OLTimelineScale) {
        guard planning.scrolledDay != day else { return }
        planning.scrolledDay = day
        planning.position.scrollTo(y: scale.position(CGFloat(schedule.scrollHour) * hourHeight))
    }

    /// A block lifts as its slot, keeping its length; a timed plan as the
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
    private func drop(at point: CGPoint, providers: [NSItemProvider], scale: OLTimelineScale) -> Bool {
        let landing = planning.landing
        let lifted = planning.lifted
        planning.end()
        let env = env, day = day, hourHeight = hourHeight
        let y = point.y + planning.offset
        if let lifted {
            return Self.place(lifted.id, placementID: lifted.placementID, at: landing, contentY: y, day: day,
                              hourHeight: hourHeight, scale: scale, env: env)
        }
        guard let provider = providers.first else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: PlanDrag.type.identifier) { data, _ in
            guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
            Task { @MainActor in
                _ = Self.place(id, placementID: nil, at: nil, contentY: y, day: day, hourHeight: hourHeight, scale: scale, env: env)
            }
        }
        return true
    }

    private static func place(_ id: UUID, placementID: UUID?, at landing: Date?, contentY y: CGFloat, day: Date,
                              hourHeight: CGFloat, scale: OLTimelineScale, env: PhoneEnvironment) -> Bool {
        guard let task = env.store.block(id: id),
              let start = landing ?? TimelinePlanning.start(atContentY: y, day: day, minutes: env.actions.planMinutes(for: task),
                                                            now: env.now, hourHeight: hourHeight,
                                                            calendar: env.settings.calendar, scale: scale)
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
/// planned for a time with no slot.
@MainActor
struct TimelineSchedule {
    var items: [OLTimelineItem] = []
    /// The whole day.
    var hours: ClosedRange<Int> = 0...24
    /// The hour the card opens on: today, the first hour the Mac's Today
    /// draws (an hour before now, or the start of what's under way); else
    /// one before the day's first block, else 08:00.
    var scrollHour = 8
    /// The day's tasks with no place on it: no slot or planned time.
    var toPlan: [Block] = []

    init(env: PhoneEnvironment, library: NextLibrary, day: Date, now: Date,
         source: TodaySchedule? = nil) {
        let dates = env.settings.calendar
        let coordinator = env.calendar
        let isToday = dates.isDate(day, inSameDayAs: now)
        guard let next = dates.date(byAdding: .day, value: 1, to: day) else { return }
        let span = DateInterval(start: day, end: next)
        let work = PhoneWork(env: env, now: now)
        let schedule = source ?? PhoneSchedule.make(env: env, now: now, day: day)

        var slotted: Set<UUID> = []
        for item in schedule.items {
            // Something across midnight draws its part of this day.
            let start = max(item.start, span.start), end = min(item.end, span.end)
            let emphasis: OLTimelineItem.Emphasis = !isToday ? .none
                : item.isCurrent(at: now) ? .now : schedule.next?.id == item.id ? .next : .none
            if let meeting = item.meeting {
                items.append(OLTimelineItem(id: "event-\(meeting.id)", kind: .event, title: item.title, start: start, end: end,
                                            emphasis: emphasis, calendarColor: meeting.colorHex.map { OLColorPair.color($0) } ?? OL.muted,
                                            isPast: item.end <= now, location: meeting.place,
                                            calendarTitle: meeting.calendarTitle, busyOnly: meeting.isBusyOnly))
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
                                        movable: movable, emphasis: emphasis))
        }
        // Planned for a time that day, with no slot of its own.
        for task in library.open where task.includesTime && !slotted.contains(task.id) {
            guard let due = task.dueDate, due >= span.start, due < span.end, !env.actions.isClosing(task.id) else { continue }
            items.append(OLTimelineItem(id: "timed-\(task.id)", kind: .timed, title: task.displayTitle, start: due, end: due,
                                        taskID: task.id, movable: task.id != work.task?.id))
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
            // Past dates still show their open tasks. They can be
            // inspected and rescheduled, but never dragged into the past.
            toPlan = library.open.filter { task in
                guard let due = task.dueDate, due >= span.start, due < span.end else { return false }
                return !task.includesTime && !slotted.contains(task.id) && !env.actions.isClosing(task.id)
            }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            scrollHour = (items.map { dates.component(.hour, from: $0.start) }.min() ?? 9) - 1
        }
        scrollHour = min(16, max(0, scrollHour))
    }
}
