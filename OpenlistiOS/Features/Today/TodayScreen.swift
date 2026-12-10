//
//  TodayScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Today as the 2030 canvas draws it (`PhoneToday`, `PhoneTodayDark`): the
/// View options menu, the title, the day's calendar events as lines with
/// their calendar's bar (folded on a busy day, `TodayEvents`), "3 to file" when the Inbox has captures, Up next
/// with ▶ to start focus, the day's tasks straight on the page with a
/// hairline between them, a quiet Tonight, and Done today folded at the end.
/// Beside the iPad's sidebar (`Pad`), as the Mac's (`Main`), what's done
/// today stays struck through where it was instead, with no fold.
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

extension TodayScreen {
    /// The iPad's run (`Pad`, as the Mac's `Main`): the day's rows with
    /// those done today struck through where they were, each placed as if
    /// it were still open (its day, its time, Tonight's), and any done
    /// today that was never one of the day's after the run, in the order
    /// they were done.
    static func doneInPlace(outline: [BlockRow], agenda: TodayAgenda, day: Date, now: Date, calendar: Calendar,
                            closing: Set<UUID>, slots: [UUID: Date], excluding: UUID?,
                            waiting: Set<UUID>) -> (main: [BlockRow], tonight: [BlockRow]) {
        let done = agenda.doneToday.map(\.id)
        // A task kept in place reads as one still dwelling.
        let placed = TodayAgenda(tasks: outline.map(\.block), on: day, now: now, calendar: calendar,
                                 closing: closing.union(done), order: .schedule, time: { slots[$0.id] })
        let ofTheDay = placed.overdue + placed.due + placed.planned
        let onDay = Set((ofTheDay + placed.tonight).map(\.id))
        let after = agenda.doneToday.filter { !onDay.contains($0.id) }.reversed()
        let main = TodayPage.rows(ofTheDay + after, in: outline, excluding: excluding).filter { !waiting.contains($0.id) }
        return (main, TodayPage.rows(placed.tonight, in: outline, excluding: excluding))
    }

    /// The page's rows under their lists, as Group by list shows them: each
    /// list once, where its first row comes, its rows in their order; a
    /// repeat finished today (`saved`, kept in place beside the iPad's
    /// sidebar) under the list it was done in, after that list's rows, or
    /// under its own after them all.
    static func listGroups(_ rows: [BlockRow], saved: [ActivityCompletion] = []) -> [TodayListGroup] {
        let items = rows.map(TodayPageRow.task) + saved.map(TodayPageRow.saved)
        var groups: [TodayListGroup] = []
        var index: [UUID?: Int] = [:]
        for item in items {
            if let at = index[item.listID] {
                groups[at].rows.append(item)
            } else {
                index[item.listID] = groups.count
                groups.append(TodayListGroup(listID: item.listID, rows: [item]))
            }
        }
        return groups
    }
}

/// A row of Today: a task's, or a repeat finished today and gone on to its
/// next day, kept on the page beside the iPad's sidebar (`Pad`).
enum TodayPageRow: Identifiable {
    case task(BlockRow)
    case saved(ActivityCompletion)

    enum ID: Hashable {
        case task(UUID)
        case saved(UUID)
    }

    var id: ID {
        switch self {
        case let .task(row): .task(row.id)
        case let .saved(completion): .saved(completion.id)
        }
    }

    var depth: Int {
        switch self {
        case let .task(row): row.depth
        case .saved: 0
        }
    }

    /// The list it's in, or was done in.
    var listID: UUID? {
        switch self {
        case let .task(row): row.block.listID
        case let .saved(completion): completion.listID
        }
    }
}

/// One list's rows on Today grouped by list.
struct TodayListGroup: Identifiable {
    let listID: UUID?
    var rows: [TodayPageRow]
    var id: UUID? { listID }
}

private struct TodayPage: View {
    let outline: [BlockRow]
    let parents: [UUID: Block]
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// On an iPad, beside the sidebar, ⋯ is "More" (`Pad`).
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    /// The day's meetings, read again only when the calendars reload.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var completionHistory = ActivityHeatmapCache()
    @State private var completionHistoryUnreadable = false
    @State private var showsDone = false
    /// Beside the iPad's sidebar, whether what's done today stays on show
    /// where it was, struck through (`Pad`); View options' Show done.
    @AppStorage("today.pad.showsDone", store: ReviewSession.defaults) private var padShowsDone = true
    @AppStorage("today.groupsByList", store: ReviewSession.defaults) private var groupsByList = false
    @AppStorage(TodayEvents.showsKey, store: ReviewSession.defaults) private var showsEvents = true
    /// The morning prompt (`MorningCard`): the day it was last settled, its
    /// drop once Today shows, and One by one's walk.
    @AppStorage(MorningCard.settledKey, store: ReviewSession.defaults) private var morningSettled = ""
    @State private var morningDropped = false
    /// The leftovers on their way from the morning card into the rows.
    @State private var movingFromMorning: Set<UUID> = []
    @Environment(\.olStyle) private var style
    @State private var walk: [UUID] = []
    @State private var walkTotal = 0
    @Namespace private var morningTitles

    var body: some View {
        let navigator = env.navigator
        let calendar = env.settings.calendar
        // Today is always today: other days are Calendar's.
        let day = calendar.startOfDay(for: now)
        let work = PhoneWork(env: env, now: now)
        let schedule = PhoneSchedule.make(env: env, now: now, meetings: meetings)
        let slots = PhoneWork.slots(env.calendar, on: day, calendar: calendar)
        let agenda = TodayAgenda(tasks: outline.map(\.block), on: day, now: now, calendar: calendar,
                                 closing: env.actions.closing, order: .schedule, time: { slots[$0.id] })
        let next = TodayUpNext(schedule: schedule, work: work, now: now, calendar: calendar, store: env.store)
        let rows = agenda.nestedRows(in: outline, excluding: next?.taskID, separateCompleted: true)
        // Planned for today or earlier, or picked for today (`TodayTasks`):
        // a flag alone doesn't put a task on Today. In the day's order, each
        // on its own line; a subtask whose task isn't here says whose it is.
        let dayKey = MorningCard.dayKey(day, calendar: calendar)
        let leftovers = MorningCard.isOffered && morningSettled != dayKey
            ? TodayTasks.leftovers(in: outline.map(\.block), now: now, calendar: calendar).filter { !env.actions.isClosing($0.id) } : []
        let waiting = Set(leftovers.map(\.id))
        let open = Self.rows(agenda.overdue + agenda.due + agenda.planned, in: outline, excluding: next?.taskID)
            .filter { !waiting.contains($0.id) }
        let tonight = Self.rows(agenda.tonight, in: outline, excluding: next?.taskID)
        // What the page draws: the open rows; beside the iPad's sidebar,
        // with what's done today among them (`Pad`).
        let inPlace = showsWorkspaceToolbar
        let run = inPlace && padShowsDone
            ? TodayScreen.doneInPlace(outline: outline, agenda: agenda, day: day, now: now, calendar: calendar,
                               closing: env.actions.closing, slots: slots, excluding: next?.taskID, waiting: waiting)
            : (main: open, tonight: tonight)
        // Hidden from ⋯ or Settings, none show.
        let events = showsEvents ? schedule.items.filter { $0.kind == .meeting && $0.meeting?.isAllDayHold != true } : []
        let toFile = library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: now).count
        let historyDay = completionHistory.heatmap?.days.first { $0.id == day }
        let additional = agenda.additionalCompletions(in: historyDay)
        // Beside the sidebar, a repeat finished today (gone on to its next
        // day) stays on the page too, after the run, drawn as its done rows
        // are and, grouped, under its list.
        let saved = inPlace && padShowsDone ? additional : []
        let completedCount = rows.doneToday.count + additional.count
        let historyWindow = HistoryWindow(today: day, calendar: calendar, weeks: 12)
        // Nothing left on the page: no rows, no Tonight, nothing up next, and
        // no leftovers waiting on the morning card.
        let clear = open.isEmpty && waiting.isEmpty && tonight.isEmpty && next == nil && work.task == nil
        let first = library.tasks.isEmpty
        let loading = clear && env.awaitsFirstImport(library)
        OLScreen(identifier: PhoneRoute.today.screenIdentifier, mode: .dashboard, scrolls: !loading) {
            OLPageBar { viewOptions }
            OLPageTitle("Today")
        } content: {
            if loading {
                OLLoadingState("Getting your lists from iCloud…")
                    .frame(maxHeight: .infinity)
            } else if clear && first && events.isEmpty {
                TodaySkeleton { navigator.open(.capture(CaptureRequest(dueToday: true))) }
                    .padding(.top, 20)
            }
            if !events.isEmpty {
                TodayEvents(events: events, now: now, calendar: calendar)
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 10)
                    // Hidden, they fade before the page rising under them
                    // reaches them.
                    .transition(.asymmetric(insertion: .opacity,
                                            removal: .opacity.animation(style.fading(.smooth(duration: 0.15)))))
            }
            if !leftovers.isEmpty, morningDropped {
                MorningCard(leftovers: leftovers, now: now, namespace: morningTitles,
                            moveAll: { moveLeftovers(leftovers.count, dayKey: dayKey) },
                            oneByOne: {
                                walkTotal = leftovers.count
                                walk = leftovers.map(\.id)
                                morningSettled = dayKey
                            })
                    .padding(.top, 18)
                    .transition(style.reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            if toFile > 0 {
                // Files them one by one (`PhoneInbox`), as the Inbox's File N tasks does.
                OLFilePill(count: toFile) { navigator.open(.triage(.inbox)) }
                    .padding(.top, 14)
            }
            if let next {
                OLUpNext(eyebrow: next.eyebrow, title: next.title, playLabel: next.playLabel,
                         open: { navigator.open(.taskDetail(next.taskID)) }) {
                    if next.isWorking || (env.store.block(id: next.taskID).map(env.actions.startWork) ?? false) {
                        navigator.focusSource = "upnext"
                        navigator.open(.working)
                    }
                }
                .padding(.top, 20)
            }
            // The run's own gap under what's above it.
            let runGap: CGFloat = next == nil ? 18 : 16
            if !run.main.isEmpty {
                taskRows(run.main, saved: saved, slots: slots, day: day, lined: true)
                    .padding(.top, runGap)
            }
            let saysClear = run.main.isEmpty && clear && !first && !loading
            if saysClear {
                Text(completedCount > 0 ? "All done for today." : "Nothing planned for today.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 20)
                    .accessibilityIdentifier("today.clear")
            }
            // With no run, the finished repeats are the run: under the
            // day's message, or where the run would start.
            if run.main.isEmpty, !saved.isEmpty {
                taskRows([], saved: saved, slots: slots, day: day, lined: true)
                    .padding(.top, saysClear ? 12 : runGap)
            }
            if !run.tonight.isEmpty {
                OLQuietHeader("Tonight", symbol: "moon")
                    .padding(.top, 14)
                    .accessibilityIdentifier("today.tonight")
                taskRows(run.tonight, slots: slots, day: day, lined: true, linesFirst: false)
                    .padding(.top, 2)
            }
            if completedCount > 0, !inPlace {
                TodayCompletedSection(rows: rows.doneToday, additional: additional, day: day,
                                      isExpanded: $showsDone, subtitle: subtitle(for:visibleIDs:))
                    .padding(.top, 2)
                    .id(day)
            }
            if completionHistoryUnreadable {
                OLLoadFailure("Couldn’t read saved activity.") { reloadHistory(historyWindow) }
                    .padding(.top, OLMetrics.groupGap)
            }
        }
        .environment(\.olRowDensity, .today)
        // A row coming or going moves the whole page in one animation: the
        // sections under its run (Tonight, Done today) close up in step
        // with the rows inside it, never ahead of them, so nothing is drawn
        // over anything (PLAN.md, "Lists never jump").
        .animation(style.fading(OLStyle.snappy),
                   value: (run.main + run.tonight + rows.doneToday).map(\.id) + additional.map(\.id))
        // Beside the sidebar a row done stays where it was (`Pad`).
        .environment(\.olDoneStaysInPlace, inPlace && padShowsDone)
        .olSelectionScope(PhoneRoute.today.screenIdentifier)
        .olPullToSearch { navigator.openSearch() }
        // Rows ticked, moved or trashed while selected leave the selection.
        .onChange(of: (open + tonight).map(\.id)) { _, ids in env.selection.keep(Set(ids)) }
        .modifier(MorningWalk(queue: $walk, total: $walkTotal))
        // The card drops in once Today is on show; leaving Today settles it
        // for the day.
        .task {
            // Once the page has drawn as it is, so only the card moves.
            guard !leftovers.isEmpty, !morningDropped else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            withAnimation(style.fading(OLStyle.smooth)) { morningDropped = true }
        }
        .onDisappear { if !leftovers.isEmpty, morningDropped { morningSettled = dayKey } }
        // The day cleared: a moment worth feeling, once.
        .olFeedback(.success, trigger: clear) { old, new in !old && new }
        .task(id: historyWindow) { reloadHistory(historyWindow) }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reloadHistory(historyWindow) }
        .onChange(of: env.remoteChangeCount) { reloadHistory(historyWindow) }
        .onChange(of: completionHistory.heatmap?.nextCompletionAt.map { now >= $0 } == true) { _, available in
            if available { reloadHistory(historyWindow) }
        }
    }

    /// Move all to today: one step with Undo, the titles moving out of the
    /// card into Today's rows.
    private func moveLeftovers(_ count: Int, dayKey: String) {
        let store = env.store
        let now = now
        // Not one just ticked off on its way out of the day.
        let closing = env.actions.closing
        movingFromMorning = Set(store.leftoverTasks(now: now, calendar: env.settings.calendar).map(\.id)).subtracting(closing)
        Task {
            try? await Task.sleep(for: .seconds(1))
            movingFromMorning = []
        }
        withAnimation(style.fading(OLStyle.smooth)) {
            morningSettled = dayKey
            env.actions.perform(count == 1 ? "Moved 1 task to today" : "Moved \(count) tasks to today", icon: "sun.max",
                                tone: .accent) { changes in
                store.moveLeftoversToToday(now: now, excluding: closing, undoManager: changes) > 0
            }
        }
    }

    /// The ⋯ menu: View options, then Activity and Settings.
    private var viewOptions: some View {
        let navigator = env.navigator
        return Menu {
            Section("View options") {
                Toggle("Group by list", systemImage: "square.stack", isOn: $groupsByList)
                Toggle("Show done", systemImage: "checkmark.circle", isOn: showsWorkspaceToolbar ? $padShowsDone : $showsDone)
                // The page closes or opens round them as the menu goes.
                Toggle("Show events", systemImage: "calendar",
                       isOn: $showsEvents.animation(style.fading(OLStyle.smooth)))
            }
            Section {
                // Pulling the page down searches; this is the same, for
                // VoiceOver and anyone who'd rather tap.
                Button("Search", systemImage: "magnifyingglass") { navigator.openSearch() }
                    .accessibilityIdentifier("today.search")
                Button("Select tasks", systemImage: "checkmark.circle") {
                    env.selection.begin(in: PhoneRoute.today.screenIdentifier)
                }
                .accessibilityIdentifier("today.select")
            }
            Section {
                Button("Activity", systemImage: "chart.bar") { navigator.open(.activity) }
                Button("Settings", systemImage: "gearshape") { navigator.open(.settings) }
            }
        } label: {
            OLRoundGlyph(symbol: "ellipsis")
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(showsWorkspaceToolbar ? "More" : "View options")
        .accessibilityIdentifier("today.options")
    }

    /// The day's rows, straight on the page, or under their lists' names
    /// when grouped; then `saved`, the repeats finished today kept in place
    /// beside the iPad's sidebar, each drawn as a done row and, grouped,
    /// under the list it was done in.
    @ViewBuilder private func taskRows(_ rows: [BlockRow], saved: [ActivityCompletion] = [], slots: [UUID: Date],
                                       day: Date, lined: Bool, linesFirst: Bool = true) -> some View {
        let visibleIDs = Set(rows.lazy.map(\.id))
        if groupsByList {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(TodayScreen.listGroups(rows, saved: saved)) { group in
                    VStack(alignment: .leading, spacing: 2) {
                        OLQuietHeader(groupTitle(group))
                        rowStack(group.rows, visibleIDs: visibleIDs, slots: slots, day: day, lined: lined,
                                 linesFirst: linesFirst)
                    }
                }
            }
        } else {
            rowStack(rows.map(TodayPageRow.task) + saved.map(TodayPageRow.saved), visibleIDs: visibleIDs, slots: slots,
                     day: day, lined: lined, linesFirst: linesFirst)
        }
    }

    /// A group's list, by name; one gone since a repeat was done in it, by
    /// the name it had then.
    private func groupTitle(_ group: TodayListGroup) -> String {
        if let list = library.list(group.listID) { return list.displayTitle }
        for case let .saved(completion) in group.rows where !completion.listTitle.isEmpty { return completion.listTitle }
        return "Inbox"
    }

    private func rowStack(_ rows: [TodayPageRow], visibleIDs: Set<UUID>, slots: [UUID: Date], day: Date, lined: Bool,
                          linesFirst: Bool) -> some View {
        let firstID = rows.first?.id
        return OLPageRows(rows, lined: lined, depth: \.depth) { item, separator in
            let separator = !linesFirst && item.id == firstID ? OLSeparator.none : separator
            switch item {
            case let .task(row):
                let task = row.block
                // One done where it was says nothing of when (`Pad`).
                PhoneTaskRow(task: task, context: .today, depth: row.depth,
                             subtitle: subtitle(for: task, visibleIDs: visibleIDs), separator: separator,
                             slot: slots[task.id], agendaDay: day, showsCompletion: false)
                    // A leftover moved from the morning card travels here from its title.
                    .modifier(MorningTravel(id: task.id, namespace: morningTitles,
                                            isOn: movingFromMorning.contains(task.id)))
            case let .saved(completion):
                // As the done rows around it: its title alone, struck through.
                TodaySavedCompletionRow(completion: completion, separator: separator, showsDetail: false)
            }
        }
    }

    /// `tasks`' rows from the outline, once each and in `tasks`' order, all
    /// at the page's edge, less the one Up next has.
    static func rows(_ tasks: [Block], in outline: [BlockRow], excluding: UUID?) -> [BlockRow] {
        let byID = Dictionary(outline.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<UUID> = excluding.map { [$0] } ?? []
        return tasks.compactMap { task in
            guard seen.insert(task.id).inserted, var row = byID[task.id] else { return nil }
            row.depth = 0
            return row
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

    /// A subtask on its own says whose it is; the canvas's rows otherwise
    /// carry no line under the title.
    private func subtitle(for task: Block, visibleIDs: Set<UUID>) -> String? {
        guard let parent = parents[task.id], !visibleIDs.contains(parent.id) else { return nil }
        return "Subtask of \(parent.displayTitle)"
    }
}

/// Up next on Today: the work in hand, else the day's next planned session.
@MainActor
struct TodayUpNext {
    let taskID: UUID
    let title: String
    /// "Next · 14:00 · 90 min", "Now · 50 min left", "Paused · 50 min left".
    let eyebrow: String
    let playLabel: String
    /// It's running or paused: ▶ goes back to it.
    let isWorking: Bool

    init?(schedule: TodaySchedule, work: PhoneWork, now: Date, calendar: Calendar, store: Store) {
        if let task = work.task {
            taskID = task.id
            title = task.displayTitle
            switch work.state {
            case .working:
                eyebrow = "Now · \(work.leftText)"
                playLabel = "Back to focus"
                isWorking = true
            case .paused:
                eyebrow = "Paused · \(work.leftText)"
                playLabel = "Resume focus"
                isWorking = true
            case .planned:
                eyebrow = ["Now", work.end.map { "until \(CompactText.clock($0, calendar: calendar))" }]
                    .compactMap(\.self).joined(separator: " · ")
                playLabel = "Start focus"
                isWorking = false
            }
            return
        }
        guard let item = schedule.items.first(where: { $0.kind == .session && !$0.isDone && $0.start > now }),
              let id = item.taskID, let task = store.block(id: id), !task.isCompleted else { return nil }
        let minutes = Int((item.end.timeIntervalSince(item.start) / 60).rounded())
        taskID = id
        title = task.displayTitle
        eyebrow = "Next · \(CompactText.clock(item.start, calendar: calendar)) · \(minutes) min"
        playLabel = "Start focus, \(minutes) minutes"
        isWorking = false
    }
}

/// A leftover's row while it travels in from the morning card: matched to
/// its title there, so it moves from it; any other row is left alone.
private struct MorningTravel: ViewModifier {
    let id: UUID
    let namespace: Namespace.ID
    let isOn: Bool

    /// Always a source: off its travel, under an ID of its own, which no
    /// other view takes geometry from, so it's laid out freely. (As a
    /// geometry-taking view with nothing to match, it stayed where it had
    /// been: a gap the dragged + opened didn't push the rows under it.)
    func body(content: Content) -> some View {
        content.matchedGeometryEffect(id: isOn ? AnyHashable(id) : AnyHashable("row-\(id)"), in: namespace,
                                      properties: .position, anchor: .leading, isSource: true)
    }
}
