//
//  TodayScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Today as the 2030 canvas draws it (`PhoneToday`, `PhoneTodayDark`): the
/// View options menu, the title, the day's calendar events as lines with
/// their calendar's bar, "3 to file" when the Inbox has captures, Up next
/// with ▶ to start focus, the day's tasks straight on the page with a
/// hairline between them, a quiet Tonight, and Done today folded at the end.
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
    /// On an iPad, beside the sidebar, ⋯ is "More" (`Pad`).
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    /// The day's meetings, read again only when the calendars reload.
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var completionHistory = ActivityHeatmapCache()
    @State private var completionHistoryUnreadable = false
    @State private var showsDone = false
    @AppStorage("today.groupsByList", store: ReviewSession.defaults) private var groupsByList = false
    /// The morning prompt (`MorningCard`): the day it was last settled, its
    /// drop once Today shows, and One by one's walk.
    @AppStorage(MorningCard.settledKey, store: ReviewSession.defaults) private var morningSettled = ""
    /// The day the card was answered on this page: hides it inside the
    /// answer's animation, which the stored day can't (a defaults write
    /// carries no transaction), so it leaves rather than vanishing.
    @State private var morningAnswered: String?
    @State private var morningDropped = false
    /// The leftovers on their way from the morning card into the rows.
    @State private var movingFromMorning: Set<UUID> = []
    /// Move all's leftovers, held on the card for the beat their titles
    /// hand over to their rows.
    @State private var leavingCard: [Block]?
    /// Where each of the card's titles is on screen, for its row to come
    /// from (`MorningArrival`).
    @State private var titleYs: [UUID: CGFloat] = [:]
    @Environment(\.olStyle) private var style
    @State private var walk: [UUID] = []
    @State private var walkTotal = 0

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
        let leftovers = MorningCard.isOffered && morningSettled != dayKey && morningAnswered != dayKey
            ? TodayTasks.leftovers(in: outline.map(\.block), now: now, calendar: calendar).filter { !env.actions.isClosing($0.id) } : []
        let waiting = Set(leftovers.map(\.id))
        let open = Self.rows(agenda.overdue + agenda.due + agenda.planned, in: outline, excluding: next?.taskID)
            .filter { !waiting.contains($0.id) }
        let tonight = Self.rows(agenda.tonight, in: outline, excluding: next?.taskID)
        let events = schedule.items.filter { $0.kind == .meeting && $0.meeting?.isAllDayHold != true }
        let toFile = library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: now).count
        let historyDay = completionHistory.heatmap?.days.first { $0.id == day }
        let additional = agenda.additionalCompletions(in: historyDay)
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
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(events) { item in
                        OLEventLine(time: CompactText.clock(item.start, calendar: calendar), title: item.title,
                                    color: OLColorPair.color(item.meeting?.colorHex ?? Self.defaultEventHex))
                    }
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 10)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Today’s events")
                .accessibilityIdentifier("today.events")
            }
            if let titles = leavingCard ?? (morningDropped && !leftovers.isEmpty ? leftovers : nil) {
                MorningCard(leftovers: titles, now: now, handsOver: leavingCard != nil,
                            titleMoved: { id, y in titleYs[id] = y },
                            moveAll: { moveLeftovers(leftovers, dayKey: dayKey) },
                            oneByOne: {
                                walkTotal = leftovers.count
                                walk = leftovers.map(\.id)
                                withAnimation(style.fading(OLStyle.smooth)) { morningAnswered = dayKey }
                                morningSettled = dayKey
                            })
                    .padding(.top, 18)
                    // Drops in from the top; leaves collapsing into the rows
                    // its titles went to.
                    .transition(style.reduceMotion ? .opacity
                        : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                      removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity)))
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
            if !open.isEmpty {
                taskRows(open, slots: slots, day: day, lined: true)
                    .padding(.top, next == nil ? 18 : 16)
            } else if clear && !first && !loading {
                Text(completedCount > 0 ? "All done for today." : "Nothing planned for today.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, 20)
                    .accessibilityIdentifier("today.clear")
            }
            if !tonight.isEmpty {
                OLQuietHeader("Tonight", symbol: "moon")
                    .padding(.top, 14)
                    .accessibilityIdentifier("today.tonight")
                taskRows(tonight, slots: slots, day: day, lined: true, linesFirst: false)
                    .padding(.top, 2)
            }
            if completedCount > 0 {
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

    /// Move all to today: one step with Undo. The rows come in over the
    /// card's titles as the titles fade (`MorningArrival`), then travel down
    /// to their places as the card collapses. Reduce Motion cross-fades
    /// instead.
    private func moveLeftovers(_ leftovers: [Block], dayKey: String) {
        let store = env.store
        let now = now
        let count = leftovers.count
        // Not one just ticked off on its way out of the day.
        let closing = env.actions.closing
        let move = { [env] in
            env.actions.perform(count == 1 ? "Moved 1 task to today" : "Moved \(count) tasks to today", icon: "sun.max",
                                tone: .accent) { changes in
                store.moveLeftoversToToday(now: now, excluding: closing, undoManager: changes) > 0
            }
        }
        guard !style.reduceMotion else {
            withAnimation(style.fading(OLStyle.smooth)) {
                morningAnswered = dayKey
                move()
            }
            morningSettled = dayKey
            return
        }
        // The rows start where their titles are as they come in.
        movingFromMorning = Set(leftovers.map(\.id)).subtracting(closing)
        withAnimation(OLStyle.snappy) {
            leavingCard = leftovers
            morningAnswered = dayKey
            move()
        }
        morningSettled = dayKey
        // Then they go to their own places, and the card collapses.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(OLStyle.smooth) {
                movingFromMorning = []
                leavingCard = nil
            }
        }
    }

    /// An event whose calendar has no colour: the canvas's orange.
    static let defaultEventHex: UInt32 = 0xF07A3A

    /// The ⋯ menu: View options, then Activity and Settings.
    private var viewOptions: some View {
        let navigator = env.navigator
        return Menu {
            Section("View options") {
                Toggle("Group by list", systemImage: "square.stack", isOn: $groupsByList)
                Toggle("Show done", systemImage: "checkmark.circle", isOn: $showsDone)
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
    /// when grouped.
    @ViewBuilder private func taskRows(_ rows: [BlockRow], slots: [UUID: Date], day: Date, lined: Bool,
                                       linesFirst: Bool = true) -> some View {
        let visibleIDs = Set(rows.lazy.map(\.id))
        if groupsByList {
            let groups = Dictionary(grouping: rows) { $0.block.listID }
            let order = rows.map(\.block.listID).reduce(into: [UUID?]()) { if !$0.contains($1) { $0.append($1) } }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(order, id: \.self) { listID in
                    VStack(alignment: .leading, spacing: 2) {
                        OLQuietHeader(library.list(listID)?.displayTitle ?? "Inbox")
                        rowStack(groups[listID] ?? [], visibleIDs: visibleIDs, slots: slots, day: day, lined: lined,
                                 linesFirst: linesFirst)
                    }
                }
            }
        } else {
            rowStack(rows, visibleIDs: visibleIDs, slots: slots, day: day, lined: lined, linesFirst: linesFirst)
        }
    }

    private func rowStack(_ rows: [BlockRow], visibleIDs: Set<UUID>, slots: [UUID: Date], day: Date, lined: Bool,
                          linesFirst: Bool) -> some View {
        let firstID = rows.first?.id
        return OLPageRows(rows, lined: lined, depth: \.depth) { row, separator in
            let task = row.block
            PhoneTaskRow(task: task, context: .today, depth: row.depth,
                         subtitle: subtitle(for: task, visibleIDs: visibleIDs),
                         separator: !linesFirst && row.id == firstID ? .none : separator,
                         slot: slots[task.id], agendaDay: day)
                // A leftover moved from the morning card travels here from its title.
                .modifier(MorningArrival(from: titleYs[task.id], arriving: movingFromMorning.contains(task.id)))
        }
        // Moved as one when the page shifts, so the due menus drawn over
        // the rows move with them.
        .geometryGroup()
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

/// A leftover's row while it comes in from the morning card: laid out in
/// its place, it's drawn where its title is on the card (`from`), by the
/// distance it measures on arriving, until arriving ends and it travels to
/// its own place. Any other row is left alone.
private struct MorningArrival: ViewModifier {
    /// Its title's middle on the card, in the window.
    let from: CGFloat?
    let arriving: Bool
    @State private var lead: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).midY }) { y in
                guard arriving, lead == nil, let from else { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { lead = from - y }
            }
            .offset(y: arriving ? lead ?? 0 : 0)
            .opacity(arriving && lead == nil && from != nil ? 0 : 1)
            .onChange(of: arriving) { _, now in if !now { lead = nil } }
    }
}
