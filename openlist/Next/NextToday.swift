//
//  NextToday.swift
//  openlist
//
//  Today, as the artboards MacTodayDark and MacNewTask draw it: a 40pt
//  title with the + (⌘N) at its right, then the day’s
//  meetings as lines with their calendar's bar; "3 to file", a
//  full-width row that opens the Inbox; Up next as a plain row with its ink
//  ▶; the day's tasks as one run, each with its deadline, time or list; a
//  quiet Tonight; the "Done today" fold the finished ones go into; and, at
//  the foot, the quiet line saying how new tasks open in place (MacNewTask).
//

import SwiftData
import SwiftUI

// MARK: - Model

/// A row on Today: a task, and how deep under a task Today holds it sits.
struct NXTodayLine: Identifiable {
    let task: Block
    let depth: Int
    /// "Subtask of Book the ryokan": in the flat run, whose task it's under
    /// when that task isn't on the page, as the iPhone's Today says.
    var parent: String?
    var id: UUID { task.id }
}

/// Today's rows, under their list, when grouped by list.
struct NXTodayListGroup: Identifiable {
    let list: TaskList?
    let lines: [NXTodayLine]
    var id: String { list?.id.uuidString ?? "none" }
}

struct NXTodayModel {
    /// The day's tasks still to do, in the day's order; a
    /// finished one stays, dimmed, through its dwell.
    var lines: [NXTodayLine] = []
    /// Tonight's, after the run.
    var tonight: [NXTodayLine] = []
    /// The "Done today" fold at the end (MacTodayDark): what's done today,
    /// unless View ▸ Show Done Today is off; only the flagged under Flagged Only.
    var fold: [NXTodayLine] = []
    /// Everything done today that was Today's, Tonight's included, whatever
    /// View ▸ Show Done Today or the flagged filter leave in the run: All
    /// done's "Done today · N" (PhoneAllDone), as `progress.done` counts it.
    var doneToday: [NXTodayLine] = []
    var progress: (done: Int, total: Int) = (0, 0)
    /// Today's open tasks with no time, which the schedule offers to fit.
    var toPlan: [UUID] = []
    /// Ids of late tasks still open, which Task ▸ Move Late Tasks to Today moves.
    var late: [UUID] = []

    /// Up next's task, drawn above the run and left out of it.
    var next: UUID?

    /// What agents brought back, drawn between the two and left out of the run.
    var back: [UUID] = []

    /// The run and Tonight, which the rows move and fade by.
    var runIDs: [UUID] { (lines + tonight).map(\.id) }

    /// The rows in the order Today draws them, for J/K, ⌘A, ⇧-click and the
    /// select bar: Up next, what's back from agents, the run (under each list
    /// when it's given `groups`), Tonight, then the Done today fold while it's
    /// open; with everything done, only the fold.
    func drawnIDs(groups: [NXTodayListGroup]? = nil, foldOpen: Bool, allDone: Bool) -> [UUID] {
        if allDone { return foldOpen ? doneToday.map(\.id) : [] }
        let run = groups?.flatMap(\.lines) ?? lines
        return (next.map { [$0] } ?? []) + back + (run + tonight + (foldOpen ? fold : [])).map(\.id)
    }
    /// Everything on the day done (PhoneAllDone): its rows fold away under
    /// All done.
    var isAllDone: Bool { progress.total > 0 && progress.done == progress.total }

    /// The scheduled run is flat, like the phone's. Only list order keeps
    /// children beside their parents. Up next's task, and one that was Up
    /// next until it was finished (`leaving`, through its dwell), stay out of
    /// the run, though they still count towards progress.
    @MainActor
    static func make(outline: [BlockRow], workbench: Workbench, now: Date, hidesDone: Bool, flaggedOnly: Bool,
                     next: UUID? = nil, leaving: UUID? = nil) -> NXTodayModel {
        let calendar = Calendar.current
        let tasks = outline.map(\.block)
        let today = TodayTasks(tasks: tasks, now: now, calendar: calendar)
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var main = today.main
        if !workbench.groupsTodayByList {
            var slots: [UUID: Date] = [:]
            for block in workbench.calendar.visibleBlocks where !block.isCompleted && calendar.isDate(block.start, inSameDayAs: now) {
                slots[block.taskID] = min(slots[block.taskID] ?? block.start, block.start)
            }
            let agenda = TodayAgenda(tasks: main, now: now, calendar: calendar, order: .schedule, time: { slots[$0.id] })
            main = agenda.overdue + agenda.due + agenda.planned
        }
        let apart = Set([next, leaving.flatMap { workbench.closing[$0] != nil ? $0 : nil }].compactMap(\.self))
        main.removeAll { apart.contains($0.id) }
        var tonight = today.tonight.filter { !apart.contains($0.id) }
        let doneIDs = Set(today.doneToday.map(\.id))
        let done = tasks.filter { doneIDs.contains($0.id) }
        var fold = hidesDone ? [] : done
        if flaggedOnly {
            main = main.filter(\.isFlagged)
            tonight = tonight.filter(\.isFlagged)
            fold = fold.filter(\.isFlagged)
        }
        /// Each task, as deep as its ancestors in the same section.
        func lines(_ tasks: [Block]) -> [NXTodayLine] {
            let ids = Set(tasks.map(\.id))
            return tasks.map { task in
                var depth = 0, parent = task.parentID
                while let id = parent, let above = byID[id] {
                    if ids.contains(id) { depth += 1 }
                    parent = above.parentID
                }
                return NXTodayLine(task: task, depth: depth)
            }
        }
        let progress = NXTodayProgress.of(today)
        let run: [NXTodayLine]
        if workbench.groupsTodayByList {
            run = lines(main)
        } else {
            let shown = Set((main + tonight).map(\.id) + [next].compactMap(\.self))
            run = main.map { task in
                let parent = task.parentID.flatMap { byID[$0] ?? workbench.store.block(id: $0) }
                let words = parent.flatMap { $0.isTask && !shown.contains($0.id) ? "Subtask of \($0.displayTitle)" : nil }
                return NXTodayLine(task: task, depth: 0, parent: words)
            }
        }
        return NXTodayModel(lines: run, tonight: lines(tonight), fold: lines(fold), doneToday: lines(done), progress: progress,
                            toPlan: toPlan(today, workbench: workbench, now: now), late: late(today, now: now),
                            // Under Show Only Flagged, an unflagged Up next stays a
                            // timer: J/K, ⌘A and the select bar don't take it.
                            next: next.flatMap { id in
                                workbench.store.block(id: id).flatMap { $0.isTask && (!flaggedOnly || $0.isFlagged) ? id : nil }
                            })
    }

    /// Today's open tasks with no time, no block and no work under way,
    /// which Fit into Calendar places.
    @MainActor
    static func toPlan(_ today: TodayTasks, workbench: Workbench, now: Date) -> [UUID] {
        let placed = workbench.placedTaskIDs(now: now)
        let working = workbench.workTask?.id
        return (today.main + today.tonight).filter { task in
            !task.includesTime && !placed.contains(task.id) && task.id != working && workbench.closing[task.id] == nil
        }.map(\.id)
    }

    /// Today's open tasks planned for an earlier day, which Move Late Tasks
    /// to Today moves.
    static func late(_ today: TodayTasks, now: Date, calendar: Calendar = .current) -> [UUID] {
        let start = calendar.startOfDay(for: now)
        return today.main.filter { $0.dueDate.map { calendar.startOfDay(for: $0) < start } ?? false }.map(\.id)
    }

    /// The run under each root's list, lists in the sidebar's order.
    @MainActor
    func byList(_ library: NextLibrary) -> [NXTodayListGroup] {
        var order: [UUID?] = []
        var byList: [UUID?: [NXTodayLine]] = [:]
        var current: UUID?
        for line in lines {
            if line.depth == 0 { current = line.task.listID }
            if byList[current] == nil { order.append(current) }
            byList[current, default: []].append(line)
        }
        var rank: [UUID: Int] = [:]
        for (index, list) in library.lists.enumerated() where rank[list.id] == nil { rank[list.id] = index }
        func place(_ id: UUID?) -> Int {
            guard let id, let index = rank[id] else { return .max }
            return index
        }
        let sorted: [UUID?] = order.sorted { place($0) < place($1) }
        return sorted.map { id in NXTodayListGroup(list: library.list(id), lines: byList[id] ?? []) }
    }
}

/// Today's progress, the sidebar ring's and Today's: what's done today of
/// everything Today holds, its open tasks (Tonight's too) and those done today.
enum NXTodayProgress {
    @MainActor
    static func of(_ tasks: [Block], workbench: Workbench, now: Date) -> (done: Int, total: Int) {
        let today = TodayTasks(tasks: tasks, now: now)
        let progress = of(today)
        guard let handoffs = workbench.handoffs, handoffs.hasAssignments else { return progress }
        return handoffs.own(progress, day: (today.main + today.tonight).map(\.id), all: tasks)
    }

    static func of(_ today: TodayTasks) -> (done: Int, total: Int) {
        (today.doneToday.count, today.doneToday.count + today.openCount)
    }
}

// MARK: - Page

struct NXTodayView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.nxMeetingsToFile) private var meetingsToFile
    let outline: [BlockRow]
    static let showsEventsKey = "today.showsEvents"
    @AppStorage(Self.showsEventsKey, store: ReviewSession.defaults) private var showsEvents = true
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    @State private var canDockSchedule: Bool?
    /// Reviewing is opt-in. Returning to Today starts with the day in view.
    @State private var reviewing = ReviewSession.identifier != nil
        && ProcessInfo.processInfo.environment["OpenlistOpenRoute"] == "agent-review:expanded"

    /// The task Up next showed before, which stays out of the run while
    /// its completion dwells rather than flash into it. Read and kept in the
    /// same pass that draws the new Up next, so no frame shows it in the run.
    @State private var nextMemo = NXUpNextMemo()

    var body: some View {
        // The day, Up next and the lines move on with the page's clock, midnight included.
        NXPageClock { minute in
            // A change between two minutes is drawn for its own time: work
            // just started has all its minutes left.
            let now = max(minute, .now)
            let workbench = env.workbench
            let schedule = NXUpNext.schedule(env: env, meetings: meetings, now: now)
            let next = !reviewing || env.mcp.agentChanges.review == nil
                ? NXUpNext.make(schedule: schedule, tasks: library.tasks, workbench: workbench, now: now) : nil
            let leaving = nextMemo.leaving(showing: next?.taskID)
            let model = NXTodayModel.make(outline: outline, workbench: workbench, now: now,
                                          hidesDone: workbench.todayHidesDone, flaggedOnly: workbench.todayFlaggedOnly,
                                          next: next?.taskID, leaving: leaving)
            page(model: model, schedule: schedule, next: next, now: now)
        }
    }

    private func page(model all: NXTodayModel, schedule: TodaySchedule, next: NXUpNext?, now: Date) -> some View {
        let workbench = env.workbench
        let review = env.mcp.agentChanges.review
        let expanded = reviewing && review != nil
        var model = all
        // Up next is a row unless Show Only Flagged leaves its task out; then
        // only work under way stays, as a timer.
        let nextIsRow = next?.taskID == nil || all.next != nil
        let showsNext = next.map { _ in nextIsRow || next?.work != nil } ?? false
        if expanded, let review {
            // During a review, draw a changed task only once. The normal day
            // is untouched, including its totals and the schedule column.
            let reviewed = Set(review.changes.map(\.taskID))
            model.lines.removeAll { reviewed.contains($0.id) }
            model.tonight.removeAll { reviewed.contains($0.id) }
            model.fold.removeAll { reviewed.contains($0.id) }
            model.doneToday.removeAll { reviewed.contains($0.id) }
        }
        // What agents have waits at the sidebar's foot. What's back comes
        // after what's on now, which it never moves, whatever day it's planned for.
        let handoffs = env.handoffs
        let away = Set(handoffs.away)
        let back = handoffs.back(among: library.tasks).filter { $0.id != model.next }
        if !away.isEmpty || !back.isEmpty {
            model.progress = handoffs.own(model.progress, day: model.lines.map(\.id) + model.tonight.map(\.id), all: library.tasks)
            model.back = back.map(\.id)
            let apart = away.union(model.back)
            model.lines.removeAll { apart.contains($0.id) }
            model.tonight.removeAll { apart.contains($0.id) }
        }
        let showsSchedule = workbench.showsTodaySchedule && canDockSchedule == true
        // The title, +, meetings, review and tasks share both edges.
        let trailing = NXShellMetrics.pageSide + (showsSchedule ? 0 : NXShellMetrics.inset)
        return HStack(spacing: 0) {
            GeometryReader { room in
                // The rows as drawn: grouped under their lists, then Tonight,
                // then the fold while it's open. All done, the rows are
                // folded away and the keys leave them be until it opens.
                let allDone = model.isAllDone && workbench.shownNewTask == nil
                NXPageScroll(rowIDs: model.drawnIDs(groups: workbench.groupsTodayByList ? model.byList(library) : nil,
                                                    foldOpen: workbench.todayShowsDone, allDone: allDone),
                             footerRoom: NXNewTaskHints.fadeHeight, fillHeight: room.size.height) {
                    VStack(alignment: .leading, spacing: 0) {
                        // The + (⌘N) on the title's line at the right (MacNewTask).
                        HStack(alignment: .top, spacing: 12) {
                            NXTodayTitle()
                            Spacer(minLength: 12)
                            HStack(spacing: 8) {
                                NXTodayScheduleButton(now: now, toPlan: model.toPlan, floats: canDockSchedule == false)
                                NXNewTaskButton()
                            }
                            .padding(.top, (NX.lineHeight(NXType.pageTitle) - 36) / 2)
                        }
                        NXTodayDate(now: now, progress: model.progress,
                                    // Said in words only while there's no sidebar to show them.
                                    away: workbench.showsSidebar ? 0 : away.count)
                        VStack(alignment: .leading, spacing: 0) {
                            if let review {
                                NXAgentBanner(review: review, now: now, expanded: $reviewing)
                                    .padding(.top, 14)
                                    .transition(.opacity)
                                if expanded {
                                    VStack(spacing: 2) {
                                        ForEach(review.changes) { change in
                                            NXAgentRow(change: change, now: now).transition(NXMotion.row(style))
                                        }
                                    }
                                    .padding(.top, 6)
                                    .transition(.opacity)
                                }
                            }
                            if !expanded {
                                Group {
                                    if showsEvents { NXTodayEvents(schedule: schedule, now: now) }
                                    NXTodayInboxRow(count: library.inboxQueue(workbench).count + meetingsToFile)
                                    NXTodayUpNext(item: next, now: now, isRow: nextIsRow)
                                    NXHandoffBackRows(tasks: back, day: env.day.date(for: now))
                                }
                                .transition(.opacity)
                            }
                            NXTodayRuns(model: model, now: now, hasNext: showsNext, showsDone: Bindable(workbench).todayShowsDone)
                            NXOfflineLine()
                        }
                    }
                    .onChange(of: review == nil) { _, empty in if empty { reviewing = false } }
                    .animation(NXMotion.layout(style), value: review?.changes.map(\.id))
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                    .nxTaskPageWidth()
                    .padding(.leading, NXShellMetrics.pageSide)
                    .padding(.trailing, trailing)
                }
            }
            .nxNewTaskHints(leading: NXShellMetrics.pageSide, trailing: trailing)
            if showsSchedule {
                NXTodayScheduleColumn(now: now, toPlan: model.toPlan)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.vertical, NXShellMetrics.inset)
                    .padding(.trailing, NXShellMetrics.inset)
                    .transition(NXMotion.appearing(.move(edge: .trailing).combined(with: .opacity), style))
            }
        }
        // Allow for the 368pt schedule column plus readable task titles.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: Bool.self, of: { $0.size.width >= 820 }) { canDockSchedule = $0 }
        // The schedule rail slides in from the trailing edge.
        .animation(NXMotion.layout(style, NXMotion.smooth), value: showsSchedule)
        .modifier(NXPageEntrance())
    }

}

/// "Today", 700 40/1.05 with −0.025em, in a header 42pt tall, 4pt down,
/// with the + (⌘N) at its right.
private struct NXTodayTitle: View {
    var body: some View {
        Text("Today")
            .font(.system(size: NXType.pageTitle, weight: .bold))
            .kerning(-NXType.pageTitle * 0.025)
            .foregroundStyle(NX.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, NXShellMetrics.titleOffset + 4)
    }
}

/// In a smaller window the same schedule opens above the day instead of
/// taking space from the task titles. The View command uses this state too.
private struct NXTodayScheduleButton: View {
    @Environment(AppEnvironment.self) private var env
    let now: Date
    let toPlan: [UUID]
    let floats: Bool

    var body: some View {
        let workbench = env.workbench
        let shown = workbench.showsTodaySchedule
        let title = shown ? "Hide schedule" : "Show schedule"
        Button { workbench.showsTodaySchedule.toggle() } label: {
            Image(systemName: "calendar.day.timeline.left")
                .font(.system(size: NXGlyph.bar, weight: .medium))
                .foregroundStyle(shown ? NX.onPrimary : NX.icon)
                .frame(width: 36, height: 36)
                .background(shown ? NX.ink : NX.newTaskWell, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NXPressable(.dim))
        .accessibilityLabel(title)
        .help(title)
        .popover(isPresented: Binding(get: { floats && workbench.showsTodaySchedule }, set: { presented in
            if floats { workbench.showsTodaySchedule = presented }
        })) {
            NXTodayScheduleColumn(now: now, toPlan: toPlan)
                .padding(.horizontal, 16)
                .frame(width: 352, height: 510, alignment: .top)
        }
    }
}

/// The calendar date and today's progress are also the way to look ahead.
private struct NXTodayDate: View {
    @Environment(AppEnvironment.self) private var env
    let now: Date
    let progress: (done: Int, total: Int)
    var away = 0

    var body: some View {
        let date = now.formatted(.dateTime.weekday(.wide).month(.wide).day())
        let open = progress.total - progress.done
        Button { env.workbench.openUpcoming(.week) } label: {
            HStack(spacing: 7) {
                let counts = progress.total > 0 ? " · \(open) open\(away > 0 ? " · \(away) with agents" : "") · \(progress.done) done" : ""
                ViewThatFits(in: .horizontal) {
                    Text(date + counts).fixedSize()
                    Text(now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + counts).fixedSize()
                    Text(now.formatted(.dateTime.month(.abbreviated).day())).fixedSize()
                }
                .monospacedDigit()
                .accessibilityLabel(date + counts)
                Image(systemName: "chevron.forward")
                    .font(.system(size: NXType.caption, weight: .semibold))
            }
            .font(.system(size: NXType.subhead, weight: .medium))
            .foregroundStyle(NX.textSecondary)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(NXPressable(.dim))
        .help("Show upcoming tasks this week")
        .accessibilityHint("Shows upcoming tasks this week")
    }
}

// MARK: - The day's meetings

/// Each meeting still to come today, or under way: its time and title after
/// its calendar's 3pt bar.
private struct NXTodayEvents: View {
    @Environment(\.nextStyle) private var style
    @State private var expanded = false
    let schedule: TodaySchedule
    let now: Date

    var body: some View {
        let meetings = schedule.items.filter { $0.kind == .meeting && $0.end > now }
        if !meetings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(expanded ? meetings : Array(meetings.prefix(3))) { item in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(item.meeting?.colorHex.map { Color(hex: $0) } ?? NX.textTertiary)
                            .frame(width: 3, height: 16)
                        Text(NXFormat.clock(item.start))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                            .frame(minWidth: 40, alignment: .leading)
                        Text(item.title).foregroundStyle(NX.ink).lineLimit(1)
                    }
                    .font(.system(size: NXType.subhead))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.title), \(NXFormat.clock(item.start))")
                    .help([item.meeting?.calendarTitle, item.place].compactMap { $0 }.joined(separator: " · "))
                }
                if meetings.count > 3 {
                    Button {
                        withAnimation(NXMotion.state(style)) { expanded.toggle() }
                    } label: {
                        Text(expanded ? "Show less" : "\(meetings.count - 3) more")
                            .font(.system(size: NXType.subhead))
                            .foregroundStyle(NX.textSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NXPressable(.well(7)))
                    .padding(.leading, 5)
                }
            }
            .padding(.top, 14)
            .onChange(of: schedule.day) { expanded = false }
            .onChange(of: meetings.count > 3) { expanded = false }
        }
    }
}

// MARK: - To file

/// "3 to file" (MacTodayDark): a full-width row, 40 tall, with the
/// tray and a chevron, that opens the Inbox. Gone when there's nothing to file.
private struct NXTodayInboxRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let count: Int

    var body: some View {
        if let summary = NextInboxScreen.countText(count) {
            Button { env.workbench.go(.inbox) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "tray").font(.system(size: NXGlyph.row))
                        .foregroundStyle(NX.textSecondary)
                    Text(summary)
                        .font(.system(size: NXType.subhead))
                        .foregroundStyle(NX.ink)
                        .monospacedDigit()
                        .contentTransition(NXMotion.number(style))
                        .animation(NXMotion.state(style), value: count)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.system(size: NXGlyph.chip, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                }
                .frame(height: 40)
                .padding(.horizontal, 14)
                .background(NX.inboxRow, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(NXPressable(.dim))
            .help("File what's in the Inbox (G then I)")
            .accessibilityLabel("Inbox, \(summary)")
            .accessibilityHint("Opens the Inbox")
            .padding(.top, 16)
        }
    }
}

extension NX {
    /// The Inbox's row on Today: white at 60% on the ground, at 6% on dark's black.
    static let inboxRow = dynamicAlpha(light: (0xFFFFFF, 0.6), dark: (0xFFFFFF, 0.06),
                                       increasedLight: (0xFFFFFF, 1), increasedDark: (0xFFFFFF, 0.14))
}

// MARK: - Up next

/// Up next, as Today and the menu bar's panel say it, in the iPhone's words:
/// the work in hand ("Now · 50 min left", "Paused · 50 min left"), the
/// session on now ("Now · until 11:30"), what's next on the calendar
/// ("Next · 14:00 · 90 min"), or with nothing planned the next task with a
/// time today.
struct NXUpNext {
    enum Work { case recording, paused }

    var eyebrow: String
    var title: String
    /// The planned length, which Start focus names.
    var minutes: Int?
    var taskID: UUID?
    /// The work in hand: recording, or paused and able to resume.
    var work: Work?

    var working: Bool { work != nil }

    @MainActor
    static func make(schedule: TodaySchedule, tasks: [Block], workbench: Workbench, now: Date) -> NXUpNext? {
        if let task = workbench.workTask {
            let recording = workbench.calendar.activeSession != nil
            let left = workbench.calendar.remainingMinutes(for: task, now: now)
            let minutes = left <= 0 ? 0 : Int(left.rounded(.up))
            return NXUpNext(eyebrow: "\(recording ? "Now" : "Paused") · \(minutes) min left", title: task.displayTitle,
                            taskID: task.id, work: recording ? .recording : .paused)
        }
        if let session = schedule.items.first(where: { item in
            item.kind == .session && !item.isDone && item.end > now && item.taskID.map { workbench.handoffs?.isAway($0) } != true
        }) {
            let minutes = Int((session.end.timeIntervalSince(session.start) / 60).rounded())
            let eyebrow = session.start <= now ? "Now · until \(NXFormat.clock(session.end))"
                : "Next · \(NXFormat.clock(session.start)) · \(duration(minutes))"
            return NXUpNext(eyebrow: eyebrow, title: session.title, minutes: minutes, taskID: session.taskID)
        }
        // With nothing planned, the next task with a time today.
        let calendar = Calendar.current
        let next = tasks.filter { task in
            guard !task.isCompleted, task.trashID == nil, task.includesTime, let due = task.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: now) && due > now && workbench.closing[task.id] == nil
                && workbench.handoffs?.isAway(task.id) != true
        }.min { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        guard let next, let due = next.dueDate else { return nil }
        let estimate = next.schedulingEstimateMinutes
        return NXUpNext(eyebrow: (["Next", NXFormat.clock(due)] + (estimate > 0 ? [duration(estimate)] : [])).joined(separator: " · "),
                        title: next.displayTitle, minutes: estimate > 0 ? estimate : nil, taskID: next.id)
    }

    /// Today's schedule as Up next reads it: the plan's blocks and the
    /// day's busy time from `meetings`.
    @MainActor
    static func schedule(env: AppEnvironment, meetings: WidgetSnapshotSources.MeetingCache, now: Date) -> TodaySchedule {
        let cal = Calendar.current
        let day = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        let coordinator = env.calendar
        let store = env.store
        let closing = env.workbench.closing
        return TodaySchedule(blocks: coordinator.visibleBlocks,
                             busy: meetings.busyTimes(in: DateInterval(start: day, end: end), from: coordinator.externalCalendars),
                             now: now, calendar: cal,
                             title: { store.block(id: $0.taskID)?.displayTitle ?? $0.titleSnapshot ?? "Task" },
                             isDone: { block in
                                 block.isCompleted || store.block(id: block.taskID)?.isCompleted == true || closing[block.taskID] != nil
                             })
    }

    /// "90 min", "2 h", "2 h 30 min".
    static func duration(_ minutes: Int) -> String {
        guard minutes >= 120 else { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

/// The task Up next showed until it changed, kept outside SwiftUI's
/// observation so reading it while drawing never redraws.
final class NXUpNextMemo {
    private var shown: UUID?
    private var left: UUID?

    /// The task Up next showed before `next`, once it changes.
    func leaving(showing next: UUID?) -> UUID? {
        if next != shown {
            left = shown
            shown = next
        }
        return left
    }
}

/// Up next on Today, as a plain row (MacTodayDark): "Next · 14:00 · 90 min"
/// over its 16/600 title, and the ink ▶ that opens Focus on it. Work being
/// recorded shows Pause, with Focus beside it to go back to the timer.
/// It's a row like the others, though it stays out of the run: first for
/// J/K, focused and selected as they are, with their menu, drag and actions.
private struct NXTodayUpNext: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let item: NXUpNext?
    let now: Date
    /// False when Show Only Flagged leaves its task out: work under way keeps
    /// its timer, but it's no row to select, open or drag; a task still to
    /// come isn't shown.
    var isRow = true
    @State private var hovering = false

    var body: some View {
        if let item, isRow || item.work != nil {
            let workbench = env.workbench
            let task = item.taskID.flatMap { env.store.block(id: $0) }.flatMap { $0.isTask ? $0 : nil }
            let startable = task.flatMap { env.calendar.validWorkTask(WorkTaskReference($0)) } != nil
            let id = task?.id
            // What selecting, opening and the row's menu act on: none for a
            // timer whose task the filter leaves out.
            let rowID = isRow ? id : nil
            let selected = rowID.map(workbench.selection.contains) ?? false
            let focused = rowID != nil && (workbench.focusID == rowID || env.navigator.openTaskID == rowID)
            let lifted = (hovering || focused) && !selected && rowID != nil
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.eyebrow)
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                        .contentTransition(NXMotion.number(style))
                        .animation(NXMotion.state(style), value: item.eyebrow)
                        .lineLimit(1)
                    Text(item.title)
                        .font(.system(size: NXType.lead, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isRow, let task { NXRowDeadline(task: task, now: now) }
                if let id, item.work == .recording {
                    Button { workbench.openFocus(on: id) } label: {
                        Text("Focus")
                            .font(.system(size: NXType.subhead, weight: .medium))
                            .foregroundStyle(NX.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(NX.well, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(NXPressable(.dim))
                    .help("Back to Focus")
                    .transition(.opacity)
                    playButton("pause.fill") { workbench.toggleWorkPause() }
                        .help("Pause")
                } else if let id {
                    // Focus zooms open from here; paused work resumes in it.
                    playButton("play.fill") { workbench.openFocus(on: id) }
                        .disabled(!startable)
                        .help(item.work == .paused ? "Resume focus" : "Start focus")
                }
            }
            .animation(NXMotion.state(style), value: item.work == .recording)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: NXRowWell.radius, style: .continuous)
                        .fill(selected ? NX.selectedRow : .clear)
                        .animation(NXMotion.hover, value: selected)
                    RoundedRectangle(cornerRadius: NXTodayRow.radius, style: .continuous)
                        .fill(lifted ? NX.rowHover : .clear)
                        .animation(NXMotion.hover, value: lifted)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                if let rowID { workbench.click(rowID, command: NXModifiers.command, shift: NXModifiers.shift) }
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let rowID { workbench.inspect(rowID) } })
            .modifier(NXUpNextRow(task: isRow ? task : nil, item: item, selected: selected, startable: startable, now: now))
            .padding(.top, 22 - 8)
        }
    }
    /// The 36pt ink ▶ (MacTodayDark's `#F4F4F6` in dark), or Pause while
    /// the work is under way, the two replacing each other.
    private func playButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: NXGlyph.chip))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffectsRemoved(!style.slides)
                .foregroundStyle(NX.onPrimary)
                .frame(width: 36, height: 36)
                .background(NX.ink, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(NXPressable(.lift))
    }
}

/// What makes Up next a row: the task menu, the drag, the date panel's
/// anchor, and one VoiceOver element saying it once, with the row's actions
/// and Focus's.
private struct NXUpNextRow: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    let task: Block?
    let item: NXUpNext
    let selected: Bool
    let startable: Bool
    let now: Date

    func body(content: Content) -> some View {
        if let task {
            let workbench = env.workbench
            let id = task.id
            let deadline = task.deadline.map { TaskDeadline.label($0, now: now) }
            content
                .contextMenu { NXTaskMenu(ids: workbench.menuTargets(for: id), surface: .upNext) }
                .modifier(NXRowDrag(id: id, isEnabled: true))
                .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Up next, \(task.displayTitle)")
                .accessibilityValue(([item.eyebrow] + (deadline.map { [$0] } ?? [])).joined(separator: ", "))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityActions {
                    if item.work == .recording {
                        Button("Back to focus") { workbench.openFocus(on: id) }
                        Button("Pause") { workbench.toggleWorkPause() }
                    } else if startable {
                        Button(item.work == .paused ? "Resume focus"
                               : item.minutes.map { "Start focus, \($0) minutes" } ?? "Start focus") {
                            workbench.openFocus(on: id)
                        }
                    }
                }
                .modifier(NXTaskRowActions(task: task))
                .id(id)
        } else {
            content
                .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Rows

/// The run of rows, or the rows under each list, then Tonight; the
/// new-task row (MacNewTask) under the row it was opened on, or at the top.
private struct NXTodayRuns: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let model: NXTodayModel
    let now: Date
    let hasNext: Bool
    /// The Done today fold, opened, after Tonight or under All done.
    @Binding var showsDone: Bool

    /// A row, or the new-task card among them.
    private enum Item: Identifiable {
        case line(NXTodayLine)
        case card(NXNewTaskRow, depth: Int)
        var id: String {
            switch self {
            case let .line(line): line.id.uuidString
            case let .card(row, _): "new-\(row.id)"
            }
        }
    }

    var body: some View {
        let workbench = env.workbench
        let card = workbench.shownNewTask
        // Under its row, past the rows under that one; at the top when the
        // row isn't on Today (any more).
        let anchored = card?.place.after.map { id in (model.lines + model.tonight).contains { $0.id == id } } ?? false
        let atTop = card != nil && !anchored
        // Everything on the day done (PhoneAllDone, in the Mac's layout): the
        // full ring in the run's place, and the done rows folded under it.
        let allDone = card == nil && model.isAllDone
        let afterRows = style.slides ? NXMotion.snappy.delay(0.2) : NXMotion.fade
        VStack(alignment: .leading, spacing: 0) {
            if allDone {
                NXTodayAllDone(done: model.progress.done,
                               tomorrow: TodayTasks.tomorrowCount(in: library.tasks, now: now),
                               // Just finished, its ring fills; a day opened
                               // already done shows it full.
                               fills: TodayTasks.finishedJustNow(model.doneToday.compactMap(\.task.completedAt), now: now),
                               agents: env.handoffs.stillOn)
                    .padding(.top, 72)
                    // Once the rows have folded away, so nothing's drawn over them.
                    .transition(.asymmetric(insertion: .opacity.animation(afterRows),
                                            removal: .opacity))
            } else if model.lines.isEmpty && model.tonight.isEmpty && card == nil && !hasNext {
                if workbench.todayFlaggedOnly {
                    EmptyPage(scene: .search, title: "No flagged tasks for today",
                              action: .init(title: "Show All Tasks") { workbench.todayFlaggedOnly = false }, compact: true)
                        .padding(.top, 14)
                } else if model.back.isEmpty {
                    EmptyPage.today(first: library.tasks.isEmpty) { workbench.newTask() }
                        .modifier(NXWaitForFirstImport())
                        .padding(.top, 18)
                }
            } else if workbench.groupsTodayByList {
                if atTop, let card { rows([], card: card, atTop: true).padding(.top, 18) }
                ForEach(model.byList(library)) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            if let list = group.list { NXListIcon(list: list, size: 14) }
                            Text(group.list?.displayTitle ?? "Other")
                                .font(.system(size: NXType.body, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                        rows(group.lines, card: anchored ? card : nil, atTop: false)
                    }
                    .padding(.top, 18)
                }
            } else {
                rows(model.lines, card: card, atTop: atTop).padding(.top, 14)
            }
            if !model.tonight.isEmpty, !allDone {
                HStack(spacing: 8) {
                    Image(systemName: "moon").font(.system(size: NXGlyph.chip, weight: .medium))
                    Text("Tonight").font(.system(size: NXType.body, weight: .semibold))
                }
                .foregroundStyle(NX.textSecondary)
                .padding(.horizontal, 10)
                .padding(.top, 20)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                rows(model.tonight, card: anchored ? card : nil, atTop: false)
                    .padding(.top, 2)
            }
            // All done includes every completion, even with a filter on.
            // Use spare room above the fold so its rows can expand and scroll.
            let completed = allDone ? model.doneToday : model.fold
            if !completed.isEmpty {
                Spacer(minLength: allDone ? 56 : 10)
                NXTodayDoneFold(count: completed.count, open: $showsDone) {
                    rows(completed, card: nil, atTop: false)
                }
                .transition(allDone ? .asymmetric(insertion: .opacity.animation(afterRows),
                                                  removal: .opacity) : .opacity)
            }
        }
        // Lists never jump: rows coming, going, re-dated, filtered or
        // grouped move and fade into place; the new-task row parts them.
        .animation(NXMotion.layout(style), value: model.runIDs)
        .animation(NXMotion.layout(style), value: model.fold.map(\.id))
        .animation(NXMotion.layout(style), value: workbench.groupsTodayByList)
        .animation(NXMotion.layout(style), value: card?.id)
        .animation(NXMotion.layout(style), value: card?.place.after)
        .animation(NXMotion.layout(style), value: allDone)
        .onChange(of: allDone) { _, done in if !done { showsDone = false } }
        // A new day's Done today starts folded.
        .onChange(of: Calendar.current.startOfDay(for: now)) { _, _ in showsDone = false }
    }

    /// Rows come down into place and leave sliding right as they fade, as
    /// a finished one goes into Done today (`PhoneComplete`); with Reduce
    /// Motion they only fade.
    private var rowTransition: AnyTransition {
        NXMotion.appearing(.asymmetric(insertion: .opacity.combined(with: .offset(y: -8)),
                                        removal: .opacity.combined(with: .offset(x: 70))), style)
    }

    private func rows(_ lines: [NXTodayLine], card: NXNewTaskRow?, atTop: Bool) -> some View {
        // The day, not the time, so a tick of the page's clock leaves the rows be.
        let day = env.day.date(for: now)
        return LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(Self.items(lines, card: card, atTop: atTop)) { item in
                switch item {
                case let .line(line):
                    NXTodayRow(task: line.task, depth: line.depth, parent: line.parent, day: day)
                        .transition(rowTransition)
                case let .card(_, depth):
                    // Its ring over the rows' rings: 10 in, 18 across, 12 to the title.
                    NXNewTaskCard(inset: 10 + CGFloat(min(depth, 4)) * 26, ring: 18, gap: 12)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
        }
    }

    /// `lines` with the card after its row and the rows under that one, or first.
    private static func items(_ lines: [NXTodayLine], card: NXNewTaskRow?, atTop: Bool) -> [Item] {
        var items = lines.map(Item.line)
        guard let card else { return items }
        if atTop {
            items.insert(.card(card, depth: 0), at: 0)
        } else if let after = card.place.after, let index = lines.firstIndex(where: { $0.id == after }) {
            let depth = lines[index].depth
            var end = index + 1
            while end < lines.count, lines[end].depth > depth { end += 1 }
            items.insert(.card(card, depth: depth), at: end)
        }
        return items
    }
}

/// Today with everything on it done, as PhoneAllDone draws it in the Mac's
/// column: the full ink ring, "All done", what tomorrow holds ("Tomorrow has
/// 4 tasks.", no line when nothing) and Look at tomorrow, which opens the
/// Calendar on it. Arriving as the last task finishes, the ring fills from
/// where the day stood and the words rise in; Reduce Motion fades.
struct NXTodayAllDone: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let done: Int
    let tomorrow: Int
    let fills: Bool
    var agents: String?
    @State private var shown = false

    var body: some View {
        let fillsIn = fills && done > 0 && style.slides
        let waiting = fillsIn && !shown
        let share = waiting ? Double(done - 1) / Double(done) : 1
        VStack(spacing: 0) {
            // The artboard's ring: 4 of 96, the pie 3 inside it.
            ZStack {
                Circle().stroke(NX.ink, lineWidth: 4).frame(width: 88, height: 88)
                NXPie(fraction: share).fill(NX.ink).frame(width: 78, height: 78)
                    .animation(fillsIn ? .smooth(duration: 0.5) : nil, value: shown)
            }
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                Text("All done")
                    .font(.system(size: NXType.largeTitle, weight: .bold))
                    .kerning(-0.22)
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 22)
                if let agents {
                    Text(agents).font(.system(size: NXType.row)).foregroundStyle(NX.textSecondary).padding(.top, 6)
                }
                if let line = Self.tomorrowLine(tomorrow) {
                    Text(line)
                        .font(.system(size: NXType.row))
                        .foregroundStyle(NX.textSecondary)
                        .rollingCount(tomorrow)
                        .padding(.top, 6)
                }
                Button {
                    let calendar = env.settings.calendar
                    let day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
                    env.workbench.showOnCalendar(day)
                } label: {
                    Text("Look at tomorrow")
                        .font(.system(size: NXType.subhead, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(NX.well, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(NXPressable(.dim))
                .help("Open the Calendar on tomorrow")
                .padding(.top, 18)
            }
            .opacity(waiting ? 0 : 1)
            .offset(y: waiting ? 6 : 0)
            .animation(fillsIn ? NXMotion.smooth.delay(0.25) : nil, value: shown)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .onAppear { shown = true }
    }

    /// "Tomorrow has 4 tasks.", "Tomorrow has 1 task.", or no line.
    static func tomorrowLine(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "Tomorrow has 1 task." : "Tomorrow has \(count) tasks."
    }
}

/// "› Done today · 7" under All done: the day's done rows, struck through,
/// once opened.
private struct NXTodayDoneFold<Content: View>: View {
    @Environment(\.nextStyle) private var style
    let count: Int
    @Binding var open: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(NXMotion.layout(style)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    DisclosureChevron(expanded: open)
                        .font(.system(size: NXGlyph.chip, weight: .semibold))
                    Text("Done today · \(count)")
                        .font(.system(size: NXType.subhead))
                        .rollingCount(count)
                }
                .foregroundStyle(NX.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable(.well(9)))
            .accessibilityLabel("Done today, \(count)")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                content
                    .transition(NXMotion.appearing(.opacity.combined(with: .offset(y: -6)), style))
            }
        }
    }
}

/// A Today row (MacTodayDark): 42pt, the 18pt open ring and the 15pt title;
/// after it its red deadline, its time or late day, or else its list, and
/// the flag. Under the pointer, or focused, it's lifted to white with Change
/// date (D), Flag and More; with its date panel open, it's white with the
/// date in an ink chip; selected, it sits in the grey well.
struct NXTodayRow: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let task: Block
    var depth = 0
    var parent: String?
    /// The day it's drawn for. Its words change only with the day.
    let day: Date
    /// In Calendar's agenda the heading supplies the day. A saved slot
    /// can carry a different time from the task's own date.
    var agendaRow: CalendarDay.Row?
    var emphasizesTitle = false
    @State private var hovering = false
    @State private var entered = false

    /// The title's 15/1.45 line.
    static let line = NXType.row * 1.45
    /// The row's height on one line, its ring and its corners.
    static let height: CGFloat = 42
    static let ring: CGFloat = 18
    static let radius: CGFloat = 11

    var body: some View {
        // A row's own update can come after its task is deleted.
        if task.modelContext != nil, !task.isDeleted { row }
    }

    @ViewBuilder private var row: some View {
        let workbench = env.workbench
        let id = task.id
        let closing = workbench.closing[id]
        let flying = workbench.flying.contains(id)
        // Its details are on show beside the page (MacTask): white, ringed
        // in the ink, 600 and set in 28pt.
        let opened = env.navigator.openTaskID == id
        let focused = workbench.focusID == id || opened
        let selected = workbench.selection.contains(id)
        let open = workbench.datePanel?.anchor == NXDatePanelAnchor.row(id)
        let fresh = workbench.fresh.contains(id)
        let entering = fresh && !entered
        let restored = workbench.restored.contains(id)
        let done = task.isCompleted
        let hovered = hovering
        let outlined = opened && !selected && !open
        let tools = (hovered || (focused && workbench.selection.isEmpty && !opened)) && !open
        let handoff = env.handoffs.item(of: task)
        let draft = env.handoffs.draft(of: task)
        HStack(alignment: .top, spacing: 12) {
            // No priority levels in the design: the box says only done or open.
            NXCheckbox(filled: done || closing != nil, closing: closing, title: task.displayTitle,
                       size: Self.ring, agent: handoff, draft: draft) {
                if env.handoffs.isAway(id) { workbench.inspect(id) } else { workbench.toggle(id) }
            }
            .help(done || closing != nil ? "Reopen (⌘D)" : "Mark as done (E)")
            // E's key on the ring's corner, inside the row.
            .nxToolKey("E", shown: tools && !task.isCompleted, x: 6)
            .padding(.top, (Self.line - Self.ring) / 2)
            let columns = narrow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            columns {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        NXStrikeText(text: task.displayTitle, struck: closing ?? done, closing: closing != nil,
                                     dimmed: done && closing == nil || handoff.map { !$0.isYours } == true, size: NXType.row,
                                     dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary,
                                     weight: opened || emphasizesTitle ? .semibold : .regular)
                        if closing == nil, env.handoffs.suggests(task) { NXHandoffMark(task: task) }
                    }
                    if let handoff { NXHandoffSaid(handoff: handoff) }
                    else if let draft { NXDraftSaid(job: draft) }
                    if let parent {
                        Text(parent)
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !(narrow && handoff?.isYours == true) {
                    trailing(open: open, tools: tools, selected: selected, handoff: handoff)
                        .frame(height: Self.line)
                        // Place the tools in one layout pass so they never cross
                        // the date or the name of the list during a hover.
                        .animation(nil, value: tools)
                        .animation(NXMotion.state(style), value: open)
                }
            }
        }
        .padding(.vertical, (Self.height - Self.line) / 2)
        .padding(.leading, 10 + CGFloat(min(depth, 4)) * 26 + (outlined ? NXListRowMetrics.openInset : 0))
        .padding(.trailing, 10)
        .background {
            let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            let lifted = open || ((hovered || focused) && !selected && !opened)
            ZStack {
                shape.fill(!lifted && (fresh || restored) ? NX.highlightFill : .clear)
                    .animation(NX.ease(700), value: fresh || restored)
                RoundedRectangle(cornerRadius: NXRowWell.radius, style: .continuous)
                    .fill(selected ? NX.selectedRow : .clear)
                    .animation(NXMotion.hover, value: selected)
                shape.fill(open ? NX.rowRaised : lifted ? NX.rowHover : .clear)
                    .shadow(color: open ? NX.edgeShadow : .clear, radius: 1, y: 1)
                    .animation(NXMotion.hover, value: lifted)
                NXOpenRowBackground(radius: Self.radius, shown: outlined)
            }
        }
        .animation(NXMotion.layout(style), value: opened)
        .contentShape(Rectangle())
        // A new row comes down into place, and a moved one flies off to the
        // left; with Reduce Motion both only fade.
        .opacity(entering ? 0 : 1)
        .offset(y: entering && style.slides ? -8 : 0)
        .onAppear { if fresh { withAnimation(NXMotion.state(style)) { entered = true } } }
        .animation(NXMotion.state(style)) { $0.opacity(flying ? 0 : closing != nil ? 0.62 : 1) }
        .animation(NXMotion.state(style)) { $0.offset(x: flying && style.slides ? -56 : 0) }
        .zIndex(open ? 4 : focused ? 3 : 0)
        .onHover { hovering = $0 }
        .onTapGesture { workbench.click(id, command: NXModifiers.command, shift: NXModifiers.shift) }
        .simultaneousGesture(TapGesture(count: 2).onEnded { workbench.inspect(id) })
        .contextMenu { NXTaskMenu(ids: workbench.menuTargets(for: id), surface: narrow ? .compact : .row) }
        .modifier(NXRowDrag(id: id, isEnabled: true))
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
        .modifier(NXHandoffAnchor(id: id))
        .onChange(of: open) { _, isOpen in if !isOpen { hovering = false } }
        .accessibilityElement(children: .contain)
        // VoiceOver says a row in the multi-selection is selected, as the grey well shows it.
        .accessibilityAddTraits(selected ? .isSelected : [])
        .modifier(NXTaskRowActions(task: task))
        .id(id)
    }

    @ViewBuilder
    private func trailing(open: Bool, tools: Bool, selected: Bool, handoff: Handoff?) -> some View {
        let workbench = env.workbench
        HStack(spacing: 4) {
            if let handoff { NXHandoffRowEnd(handoff: handoff, tools: tools) }
            NXRowDeadline(task: task, now: day)
            if open {
                // The open row's date in an ink chip (Main); under the
                // pointer the row keeps its words and shows Change date,
                // Flag and More, as Main's hovered row does.
                NXDateChip(label: chipLabel, open: true) { workbench.closeDatePanel() }
                    .transition(.opacity)
            } else {
                meta(tools: tools && !narrow)
                if narrow { Spacer(minLength: 0) }
                if tools {
                    Group {
                        if !narrow, handoff == nil {
                            NXHandoffRowTool(task: task)
                            // A done task's date stays as it was done.
                            if !task.isCompleted {
                                Button { openDatePanel() } label: {
                                    Image(systemName: "calendar").font(.system(size: NXGlyph.row))
                                }
                                .buttonStyle(NXIconButtonStyle())
                                .help("Change date  D")
                                .accessibilityLabel("Change date")
                                .nxToolKey("D")
                            }
                            Button { workbench.star([task.id]) } label: {
                                Image(systemName: task.isFlagged ? "flag.fill" : "flag").font(.system(size: NXGlyph.row))
                                    .contentTransition(.symbolEffect(.replace))
                                    // With Reduce Motion the flag changes in place.
                                    .symbolEffectsRemoved(!style.slides)
                            }
                            // The ink, not red: a deadline is the only red in a row.
                            .buttonStyle(NXIconButtonStyle(foreground: task.isFlagged ? NX.ink : NX.icon, on: task.isFlagged))
                            .help(task.isFlagged ? "Unflag  F" : "Flag  F")
                            .accessibilityLabel(task.isFlagged ? "Unflag" : "Flag")
                            .nxToolKey("F")
                        }
                        Menu {
                            NXTaskMenu(ids: workbench.menuTargets(for: task.id), surface: narrow ? .compact : .row)
                        } label: {
                            Image(systemName: "ellipsis").font(.system(size: NXGlyph.row))
                        }
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                        .buttonStyle(NXIconButtonStyle())
                        .fixedSize()
                        .help("More")
                        .accessibilityLabel("More")
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    /// The open chip's words: the task's day, or Today for a task planned
    /// for today without a day of its own.
    private var chipLabel: String {
        let when = task.when
        if !when.hasDay, !when.isSomeday, task.isPlanned(on: day) { return "Today" }
        return when.label(now: day)
    }

    private var timeLabel: (String?, String?) {
        guard !task.isCompleted else { return (nil, nil) }
        if let agendaRow {
            let time = agendaRow.time.map { NXFormat.clock($0) }
            return (time, time.map { "At \($0)" })
        }
        guard let due = task.dueDate else { return (nil, nil) }
        let today = NXFormat.dayOffset(due, now: day) == 0
        let words = today ? (task.includesTime ? NXFormat.clock(due) : nil) : task.when.label(now: day)
        return (words, words.map { today ? "At \($0)" : $0 })
    }

    /// The flag steps aside while the tools show their Flag button. The
    /// column says one kind of thing, when: in the run's
    /// own order a row's list is a dot in its colour before it, named by the
    /// tooltip and VoiceOver; grouped by list, the heading names it.
    @ViewBuilder private func meta(tools: Bool) -> some View {
        let done = task.isCompleted
        let (words, at) = timeLabel
        let grouped = agendaRow == nil && env.workbench.groupsTodayByList
        let list = done || grouped ? nil : library.list(task.listID).flatMap { $0.isSystemInbox ? nil : $0 }
        if list != nil || words != nil {
            HStack(spacing: 7) {
                if let list {
                    Circle()
                        .fill(list.nxColor)
                        .frame(width: 6, height: 6)
                    if tools || (narrow && task.deadline == nil) {
                        Text(list.displayTitle)
                            .font(.system(size: NXType.callout, weight: .medium))
                            .foregroundStyle(NX.textSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: 120, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let words {
                    Text(words)
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                        .contentTransition(NXMotion.number(style))
                        .animation(NXMotion.state(style), value: words)
                }
            }
            .fixedSize(horizontal: !narrow, vertical: false)
            .padding(.trailing, 4)
            .help(list?.displayTitle ?? "")
            // One stop for VoiceOver, the list the dot stands for named:
            // "In Home, At 11:30".
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([list.map { "In \($0.displayTitle)" }, at].compactMap(\.self).joined(separator: ", "))
        }
        if !done, task.isFlagged, !tools {
            // In the secondary ink: no artboard draws a flag without a
            // deadline in a row, and a deadline is the only red in one.
            Image(systemName: "flag.fill")
                .font(.system(size: NXGlyph.chip))
                .foregroundStyle(NX.textSecondary)
                .padding(.trailing, 4)
                .accessibilityLabel("Flagged")
        }
    }

    private func openDatePanel() {
        let workbench = env.workbench
        let ids = workbench.selection.contains(task.id) ? workbench.selectedVisibleIDs : [task.id]
        workbench.openDatePanel(ids, anchor: NXDatePanelAnchor.row(task.id))
    }
}

/// A task's date as a chip: 30pt, the calendar and its day, in the ink
/// while its panel is open.
struct NXDateChip: View {
    @Environment(\.nextStyle) private var style
    let label: String
    var open = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: NXGlyph.chip, weight: .semibold))
                Text(label).font(.system(size: NXType.body, weight: .semibold)).monospacedDigit().lineLimit(1)
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: label)
            }
            .foregroundStyle(open ? NX.onPrimary : NX.ink)
            .frame(height: 30)
            .padding(.horizontal, 10)
            .background(open ? NX.ink : NX.well, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(open ? .lift : .dim))
        .fixedSize()
        .help("Change date  D")
        .accessibilityLabel("Date: \(label)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }
}

extension Workbench {
    /// Today's open tasks with no time yet, for Task ▸ Fit Today into Calendar.
    func todayToPlan(now: Date = .now) -> [UUID] {
        NXTodayModel.toPlan(TodayTasks(tasks: drawnLibrary.tasks, now: now), workbench: self, now: now)
    }

    /// Today's tasks planned for an earlier day, for Task ▸ Move Late Tasks to Today.
    func todayLate(now: Date = .now) -> [UUID] {
        NXTodayModel.late(TodayTasks(tasks: drawnLibrary.tasks, now: now), now: now)
    }

    /// Task ▸ Fit Today into Calendar: Today's tasks with no time, placed
    /// in free time, or a word that there are none.
    func fitToday(now: Date = .now) {
        let ids = todayToPlan(now: now)
        guard !ids.isEmpty else { return showTray("Everything on Today has a time", icon: "calendar") }
        fit(ids)
    }

    /// Task ▸ Move Late Tasks to Today, or a word that there are none.
    func moveLateToToday(now: Date = .now) {
        let ids = todayLate(now: now)
        guard !ids.isEmpty else { return showTray("Nothing on Today is late", icon: "calendar") }
        schedule(ids, offset: 0)
    }
}
