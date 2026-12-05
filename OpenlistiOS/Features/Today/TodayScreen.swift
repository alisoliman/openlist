//
//  TodayScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// The day as a dashboard (docs/design/ios-taste/A.md): the hero ring of
/// what's done, the Now card with what to do now or next set heaviest
/// (meetings and planned work alike, with Fit for the tasks that have no time
/// yet), then a card for each of overdue, due, tonight's, planned and starred
/// tasks. A clear day becomes its own screen; an empty library shows the
/// day's shape.
struct TodayScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    var body: some View {
        // Ordered outside the clock, so its ticks don't walk every outline again.
        let outline = library.taskRowsInOutlineOrder(blocks: blocks)
        let parents = parentTasks(in: outline)
        // Read the environment while this view is installed. The timeline's
        // callback can run later, including during a navigation transition.
        let clock = env.clock
        TimelineView(.periodic(from: .now, by: 20)) { _ in
            TodayPage(outline: outline, parents: parents, now: clock.now)
        }
    }

    /// Task depth already accounts for intervening prose or headings.
    private func parentTasks(in outline: [BlockRow]) -> [UUID: Block] {
        var parents: [UUID: Block] = [:]
        var path: [BlockRow] = []
        for row in outline {
            while let ancestor = path.last, ancestor.depth >= row.depth { path.removeLast() }
            parents[row.id] = path.last?.block
            path.append(row)
        }
        return parents
    }
}

private struct TodayPage: View {
    let outline: [BlockRow]
    let parents: [UUID: Block]
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    /// Beside the day's hours on a wide iPad (`PadToday`), which already
    /// are the Timeline: a button to open it would show them twice.
    @Environment(\.olPadColumn) private var padColumn
    /// The day's meetings, read again only when the calendars reload.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var completionHistory = ActivityHeatmapCache()
    @State private var completionHistoryUnreadable = false

    var body: some View {
        let navigator = env.navigator
        let calendar = env.settings.calendar
        // Today is always today: other days are the Timeline's.
        let day = calendar.startOfDay(for: now)
        let work = PhoneWork(env: env, now: now)
        let schedule = PhoneSchedule.make(env: env, now: now, meetings: meetings)
        let slots = PhoneWork.slots(env.calendar, on: day, calendar: calendar)
        let agenda = TodayAgenda(tasks: outline.map(\.block), on: day, now: now, calendar: calendar,
                                 closing: env.actions.closing, order: .schedule, time: { slots[$0.id] })
        let rows = agenda.nestedRows(in: outline, excluding: work.task?.id, separateCompleted: true)
        // A tick still dwelling keeps its row, drawn done, so Undo finds it
        // where it was; the ring, the overdue line and each card's count
        // read it as done at once, not when it's written.
        let settling = env.actions.closing
        let agendaIDs = Set((agenda.scheduled + agenda.starred).map(\.id))
        let counted = agendaIDs.subtracting(settling)
        let ticked = agendaIDs.count - counted.count
        let clear = agenda.isClear && work.task == nil
        let historyDay = completionHistory.heatmap?.days.first { $0.id == day }
        let additional = agenda.additionalCompletions(in: historyDay)
        let completedCount = rows.doneToday.count + additional.count
        let historyWindow = HistoryWindow(today: day, calendar: calendar, weeks: 12)
        let first = library.tasks.isEmpty
        let loading = clear && env.awaitsFirstImport(library)
        // Only the loading state, centred on the page, stands still.
        let scrolls = !loading
        let identity = PhoneTab.today.identity
        OLScreen(identifier: PhoneRoute.today.screenIdentifier, mode: .dashboard, scrolls: scrolls) {
            // The header the Timeline draws too, with the toggle that
            // switches between them in the same place.
            OLDayHeader("Today", date: OLFormat.eyebrowDate(day, calendar: calendar)) {
                if padColumn != .primary {
                    OLViewToggle(selection: .list, from: navigator.todaySwitchedFrom == .timeline ? .calendar : nil,
                                 listIdentifier: "today.list", calendarIdentifier: "today.timeline",
                                 arrived: { _ = navigator.takeTodaySwitch() }) { _ in
                        navigator.openTimeline(on: nil)
                    }
                    // Its capsule is drawn to its edge, where an icon's
                    // glyph sits inside its target: back out of the bar's
                    // reach into the gutter where it ends the bar.
                    .padding(.trailing, showsWorkspaceToolbar ? 10 : 0)
                }
                if !showsWorkspaceToolbar {
                    OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { navigator.open(.settings) }
                        .accessibilityIdentifier("today.settings")
                }
            }
        } content: {
            if loading {
                OLLoadingState("Getting your lists from iCloud…")
                    .frame(maxHeight: .infinity)
            } else if clear && first {
                TodaySkeleton { navigator.open(.capture(CaptureRequest(dueToday: true))) }
                    .padding(.top, 8)
            } else if clear {
                TodayClear(done: completedCount, streak: completionHistory.heatmap?.streak ?? 0,
                           focused: focusedMinutes(on: day)) {
                    if let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) { navigator.openTimeline(on: tomorrow) }
                }
            } else {
                TodayHero(done: agenda.progress.done + additional.count + ticked,
                          total: agenda.progress.total + additional.count,
                          overdue: rows.overdue.count { counted.contains($0.id) })
                    .padding(.top, 8)
            }
            // Today's meetings can still be shown on a clear day.
            if !clear || schedule.hasRest {
                TodayScheduleCard(schedule: schedule, work: work, now: now,
                                  toPlan: PhoneSchedule.unplaced(agenda.scheduled, slotted: { slots[$0] != nil },
                                                                 workID: work.task?.id, closing: env.actions.closing),
                                  showsNotes: !clear, folds: true)
                    .padding(.top, OLMetrics.headerGap)
            }
            VStack(alignment: .leading, spacing: OLMetrics.cardGap) {
                // Late in its symbol alone; the rows' chips say how late.
                taskGroup("Overdue", symbol: "exclamationmark.circle.fill", tint: identity.text, symbolTint: OL.danger,
                          rows: rows.overdue, agendaIDs: counted, slots: slots, day: day)
                taskGroup("Due today", symbol: "calendar", tint: identity.text, rows: rows.due, agendaIDs: counted,
                          slots: slots, day: day, showsDueToday: false)
                taskGroup("Planned", symbol: "sun.max", tint: identity.text, rows: rows.planned, agendaIDs: counted,
                          slots: slots, day: day)
                taskGroup("Tonight", symbol: "moon.stars", tint: identity.text, rows: rows.tonight, agendaIDs: counted,
                          slots: slots, day: day)
                taskGroup("Starred", symbol: "star.fill", tint: OL.starText, rows: rows.starred, agendaIDs: counted,
                          slots: slots, day: day)
            }
            .padding(.top, clear ? 0 : OLMetrics.cardGap)
            if completedCount > 0 {
                TodayCompletedSection(rows: rows.doneToday, additional: additional, day: day,
                                      subtitle: subtitle(for:visibleIDs:))
                    .id(day)
            }
            if completionHistoryUnreadable {
                OLLoadFailure("Couldn’t read saved activity.") { reloadHistory(historyWindow) }
                    .padding(.top, OLMetrics.groupGap)
            }
            if !clear {
                Button { navigator.open(.capture(CaptureRequest(dueToday: true))) } label: {
                    Label("Add task", systemImage: "plus")
                        .font(OLFont.rowTitle)
                        .foregroundStyle(OL.muted)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(OLRowPressStyle())
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .accessibilityIdentifier("today.add")
            }
        }
        // The day cleared: a moment worth feeling, once.
        .olFeedback(.success, trigger: clear) { old, new in !old && new }
        .task(id: historyWindow) { reloadHistory(historyWindow) }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reloadHistory(historyWindow) }
        .onChange(of: env.remoteChangeCount) { reloadHistory(historyWindow) }
        .onChange(of: completionHistory.heatmap?.nextCompletionAt.map { now >= $0 } == true) { _, available in
            if available { reloadHistory(historyWindow) }
        }
    }

    private struct HistoryWindow: Equatable {
        let today: Date
        let calendar: Calendar
        let weeks: Int
    }

    private func reloadHistory(_ window: HistoryWindow) {
        do {
            _ = try completionHistory.refresh(store: env.store, now: now, calendar: window.calendar, weeks: window.weeks)
            completionHistoryUnreadable = false
        } catch {
            completionHistory = ActivityHeatmapCache()
            completionHistoryUnreadable = true
        }
    }

    @ViewBuilder private func taskGroup(_ title: String, symbol: String, tint: Color, symbolTint: Color? = nil,
                                        rows: [BlockRow], agendaIDs: Set<UUID>,
                                        slots: [UUID: Date], day: Date, showsDueToday: Bool = true) -> some View {
        if !rows.isEmpty {
            let visibleIDs = Set(rows.lazy.map(\.id))
            OLSectionCard(title, symbol: symbol, tint: tint, symbolTint: symbolTint,
                          count: rows.count { agendaIDs.contains($0.id) }, items: rows,
                          depth: \.depth) { row, separator in
                let task = row.block
                PhoneTaskRow(task: task, context: .today, depth: row.depth,
                             subtitle: subtitle(for: task, visibleIDs: visibleIDs),
                             separator: separator, slot: slots[task.id], agendaDay: day,
                             showsDueToday: showsDueToday,
                             subtasks: task.isStarred ? progress(of: task) : nil)
            }
            // Moved as one when the page shifts, as the schedule folding
            // does, so the due menus drawn over the rows move with them.
            .geometryGroup()
        }
    }

    /// Minutes of work recorded today, for the clear day's figures.
    private func focusedMinutes(on day: Date) -> Int {
        let calendar = env.settings.calendar
        let minutes = env.store.workSessions()
            .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
            .reduce(0) { $0 + env.calendar.recordedMinutes(for: $1, now: now) }
        return Int(minutes.rounded())
    }

    private func subtitle(for task: Block, visibleIDs: Set<UUID>) -> String? {
        if let parent = parents[task.id], !visibleIDs.contains(parent.id) {
            return "Subtask of \(parent.displayTitle)"
        }
        return library.list(task.listID)?.displayTitle
    }

    private func progress(of task: Block) -> (done: Int, total: Int)? {
        let subtasks = library.subtasks(of: task)
        guard !subtasks.isEmpty else { return nil }
        return (subtasks.count(where: \.isCompleted), subtasks.count)
    }
}
