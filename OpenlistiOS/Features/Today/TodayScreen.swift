//
//  TodayScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// The paper companion's day: progress, the Now card (what's on now and
/// next, meetings and planned work alike, with Fit for the tasks that have no
/// time yet), and quiet cards separating overdue, due, planned, tonight's
/// and starred tasks.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
        let agendaIDs = Set((agenda.scheduled + agenda.starred).map(\.id))
        let clear = agenda.isClear && work.task == nil
        let historyDay = completionHistory.heatmap?.days.first { $0.id == day }
        let additional = agenda.additionalCompletions(in: historyDay)
        let completedCount = rows.doneToday.count + additional.count
        let historyWindow = HistoryWindow(today: day, calendar: calendar, weeks: 12)
        let scrolls = dynamicTypeSize.isAccessibilitySize || !clear || schedule.hasRest
            || completedCount > 0 || completionHistoryUnreadable
        OLScreen(identifier: PhoneRoute.today.screenIdentifier, scrolls: scrolls) {
            TodayProgressHeader(title: "Today",
                                done: agenda.progress.done + additional.count, total: agenda.progress.total + additional.count) {
                OLIconButton("calendar", label: "Timeline", kind: .bare) { navigator.openTimeline(on: nil) }
                    .accessibilityIdentifier("today.timeline")
                OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { navigator.open(.settings) }
                    .accessibilityIdentifier("today.settings")
            }
            // Today's meetings can still be shown on a clear day.
            if !clear || schedule.hasRest {
                TodayScheduleCard(schedule: schedule, work: work, now: now,
                                  toPlan: PhoneSchedule.unplaced(agenda.scheduled, slotted: { slots[$0] != nil },
                                                                 workID: work.task?.id, closing: env.actions.closing),
                                  showsNotes: !clear, folds: true, cardShadow: .softCard)
                    .padding(.top, OLMetrics.headerGap)
            }
            if clear {
                if env.awaitsFirstImport(library) {
                    OLLoadingState("Getting your lists from iCloud…")
                        .frame(maxHeight: .infinity)
                } else {
                    let first = library.tasks.isEmpty
                    OLEmptyState(symbol: "sun.max", title: "Today is clear", message: "Nothing is overdue, due, planned or starred.",
                                 actionTitle: first ? "Add a task" : "Look at tomorrow") {
                        if first { navigator.open(.capture(CaptureRequest(dueToday: true))) }
                        else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: day) { navigator.openTimeline(on: tomorrow) }
                    }
                    .padding(.top, scrolls ? OLMetrics.headerGap : 0)
                    .frame(maxHeight: .infinity)
                }
            }
            taskGroup("Overdue", rows: rows.overdue, agendaIDs: agendaIDs, slots: slots, day: day)
            taskGroup("Due today", rows: rows.due, agendaIDs: agendaIDs, slots: slots, day: day, showsDueToday: false)
            taskGroup("Planned", rows: rows.planned, agendaIDs: agendaIDs, slots: slots, day: day)
            taskGroup("Tonight", rows: rows.tonight, agendaIDs: agendaIDs, slots: slots, day: day)
            taskGroup("Starred", rows: rows.starred, agendaIDs: agendaIDs, slots: slots, day: day)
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

    @ViewBuilder private func taskGroup(_ title: String, rows: [BlockRow], agendaIDs: Set<UUID>, slots: [UUID: Date],
                                        day: Date, showsDueToday: Bool = true) -> some View {
        if !rows.isEmpty {
            let visibleIDs = Set(rows.lazy.map(\.id))
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Text(title).font(OLFont.groupHeader).accessibilityAddTraits(.isHeader)
                    Text("\(rows.count { agendaIDs.contains($0.id) })").font(.caption.monospacedDigit())
                }
                .foregroundStyle(OL.muted)
                .padding(.horizontal, 4)
                OLCardRows(rows, depth: \.depth, shadow: .softCard) { row, separator in
                    let task = row.block
                    PhoneTaskRow(task: task, context: .today, depth: row.depth,
                                 subtitle: subtitle(for: task, visibleIDs: visibleIDs),
                                 separator: separator, slot: slots[task.id], agendaDay: day,
                                 showsDueToday: showsDueToday,
                                 subtasks: task.isStarred ? progress(of: task) : nil)
                }
            }
            .padding(.top, OLMetrics.groupGap)
            // Moved as one when the page shifts, as the schedule folding
            // does, so the due menus drawn over the rows move with them.
            .geometryGroup()
        }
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
