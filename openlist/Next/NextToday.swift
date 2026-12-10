//
//  NextToday.swift
//  openlist
//
//  Today, as the 2030 artboard Main draws it: a 40pt title with a quiet
//  glass toolbar floating at its right; the day's meetings as lines with
//  their calendar's bar; "3 to file", which opens the Inbox; Up next with
//  its ▶; the day's tasks as one run, done ones struck through where they
//  were; a quiet Tonight at the end; and the composer at the foot.
//

import SwiftData
import SwiftUI

// MARK: - Model

/// A row on Today: a task, and how deep under a task Today holds it sits.
struct NXTodayLine: Identifiable {
    let task: Block
    let depth: Int
    var id: UUID { task.id }
}

/// Today's rows, under their list, when grouped by list.
struct NXTodayListGroup: Identifiable {
    let list: TaskList?
    let lines: [NXTodayLine]
    var id: String { list?.id.uuidString ?? "none" }
}

struct NXTodayModel {
    /// The day's tasks in one run, in their lists' order, with what's done
    /// today struck through in place.
    var lines: [NXTodayLine] = []
    /// Tonight's, at the end.
    var tonight: [NXTodayLine] = []
    var progress: (done: Int, total: Int) = (0, 0)
    /// Today's open tasks with no time, which the schedule offers to fit.
    var toPlan: [UUID] = []
    /// Ids of late tasks still open, which ⋯ moves to today.
    var late: [UUID] = []

    var rowIDs: [UUID] { (lines + tonight).map(\.id) }

    /// Today from the model (`TodayTasks`): every open task planned for
    /// today or an earlier day, selected for today, or with a deadline today
    /// or earlier, in the lists' order;
    /// Tonight's apart; what's done today struck through where it was (a task
    /// never on Today, done elsewhere, after the run). A subtask sits under
    /// a task of the same section above it.
    @MainActor
    static func make(outline: [BlockRow], workbench: Workbench, now: Date, hidesDone: Bool, flaggedOnly: Bool) -> NXTodayModel {
        let calendar = Calendar.current
        let tasks = outline.map(\.block)
        let today = TodayTasks(tasks: tasks, now: now, calendar: calendar)
        let position = Dictionary(outline.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let start = calendar.startOfDay(for: now)
        func wasOnToday(_ task: Block) -> Bool {
            TodayTasks.belongsOnToday(task, today: start, now: now, calendar: calendar)
        }
        var main = today.main, tonight = today.tonight, after: [Block] = []
        if !hidesDone {
            for task in today.doneToday {
                if task.isEvening, let due = task.dueDate, calendar.isDate(due, inSameDayAs: now) {
                    tonight.append(task)
                } else if wasOnToday(task) {
                    main.append(task)
                } else {
                    after.append(task)
                }
            }
        }
        func ordered(_ tasks: [Block]) -> [Block] {
            tasks.sorted { (position[$0.id] ?? .max) < (position[$1.id] ?? .max) }
        }
        main = ordered(main)
        tonight = ordered(tonight)
        after.sort { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
        if flaggedOnly {
            main = main.filter(\.isFlagged)
            tonight = tonight.filter(\.isFlagged)
            after = after.filter(\.isFlagged)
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
        let placed = workbench.placedTaskIDs(now: now)
        let working = workbench.workTask?.id
        let open = today.main + today.tonight
        let toPlan = open.filter { task in
            !task.includesTime && !placed.contains(task.id) && task.id != working && workbench.closing[task.id] == nil
        }.map(\.id)
        let late = today.main.filter { $0.dueDate.map { calendar.startOfDay(for: $0) < start } ?? false }.map(\.id)
        return NXTodayModel(lines: lines(main + after), tonight: lines(tonight), progress: progress,
                            toPlan: toPlan, late: late)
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
        of(TodayTasks(tasks: tasks, now: now))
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
    let outline: [BlockRow]
    @State private var meetings = WidgetSnapshotSources.MeetingCache()
    /// The page's width beside the schedule, so the toolbar and composer
    /// end where the rows do once the column stops widening.
    @State private var pageWidth: CGFloat = 0
    /// The widest the run of rows gets.
    static let measure: CGFloat = 1120

    var body: some View {
        // A 20s clock: the day, Up next and the lines move on with it, midnight included.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let now = context.now
            let workbench = env.workbench
            let model = NXTodayModel.make(outline: outline, workbench: workbench, now: now,
                                          hidesDone: workbench.todayHidesDone, flaggedOnly: workbench.todayFlaggedOnly)
            let schedule = makeSchedule(now: now)
            page(model: model, schedule: schedule, now: now)
        }
    }

    private func page(model all: NXTodayModel, schedule: TodaySchedule, now: Date) -> some View {
        let workbench = env.workbench
        // An agent's changes to review (MacAgentReview): its tasks go first,
        // with their badges, and leave the run below until it's done.
        let review = env.mcp.agentChanges.review
        let reviewed = Set(review?.changes.map(\.taskID) ?? [])
        var model = all
        model.lines = all.lines.filter { !reviewed.contains($0.id) }
        model.tonight = all.tonight.filter { !reviewed.contains($0.id) }
        let showsSchedule = workbench.showsTodaySchedule
        let margin: CGFloat = showsSchedule ? NXShellMetrics.pageSide : NXShellMetrics.inset + NXShellMetrics.pageSide
        // Past the measure, the room left over goes on the right, for the rows,
        // the toolbar and the composer alike.
        let trailing = margin + max(0, pageWidth - NXShellMetrics.pageSide - margin - Self.measure)
        return HStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                NXPageScroll(rowIDs: model.rowIDs) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                        NXTodayTitle()
                        if let review {
                            NXAgentBanner(review: review, now: now)
                                .padding(.top, 22 - 4)
                                .transition(NXMotion.transition(.opacity.combined(with: .offset(y: -8)), style))
                            VStack(spacing: 2) {
                                ForEach(review.changes) { change in
                                    NXAgentRow(change: change, now: now).transition(NXMotion.row(style))
                                }
                            }
                            .padding(.top, 20)
                        }
                        // While a review is open, Today is as MacAgentReview
                        // draws it: the changes, then the rows, without the
                        // day's events, the Inbox's pill or Up next.
                        if review == nil {
                            Group {
                                NXTodayEvents(schedule: schedule, now: now)
                                NXTodayFilePill(count: library.inboxQueue(workbench).count + env.store.meetingsWaitingInInbox().count)
                                NXTodayUpNext(schedule: schedule, now: now)
                            }
                            .transition(.opacity)
                        }
                        NXTodayRuns(model: model, now: now)
                        if review != nil {
                            NXAgentFootnote()
                                .padding(.top, 28)
                                .padding(.horizontal, 14)
                                .transition(.opacity)
                        }
                    }
                    .animation(NXMotion.state(style), value: review?.changes.map(\.id))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.top, NXShellMetrics.pageTop + NXTodayTitle.offset)
                    .padding(.leading, NXShellMetrics.pageSide)
                    .padding(.trailing, trailing)
                    // Room for the last rows above the composer.
                    .padding(.bottom, 140)
                }
                NXTodayToolbar(model: model)
                    .padding(.top, NXShellMetrics.pageTop + 4)
                    .padding(.trailing, trailing)
                    .modifier(NXHiddenBesideDetails())
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { pageWidth = $0 }
            // Rows scrolled under the composer fade into the ground rather
            // than peeking out below it.
            .overlay(alignment: .bottom) {
                LinearGradient(stops: [.init(color: NX.ground.opacity(0), location: 0),
                                       .init(color: NX.ground, location: 0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 120)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                NXTodayComposer()
                    .padding(.leading, NXShellMetrics.pageSide)
                    .padding(.trailing, trailing)
                    .padding(.bottom, NXShellMetrics.inset + 20)
            }
            if showsSchedule {
                NXTodayScheduleColumn(now: now, toPlan: model.toPlan)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.vertical, NXShellMetrics.inset)
                    .padding(.trailing, NXShellMetrics.inset)
                    .transition(NXMotion.transition(.move(edge: .trailing).combined(with: .opacity), style))
            }
        }
        // The schedule rail slides in from the trailing edge.
        .animation(NXMotion.panel(style), value: showsSchedule)
        .modifier(NXPageEntrance())
    }

    private func makeSchedule(now: Date) -> TodaySchedule {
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
}

/// "Today", 700 40/1.05 with −0.025em, in a header as tall as the toolbar
/// beside it (4pt down, 42pt tall).
private struct NXTodayTitle: View {
    /// SwiftUI's line over the design's 42pt box: half the difference, which
    /// the page's top margin takes up.
    static let offset = (NXType.pageTitle * 1.05 - NX.lineHeight(NXType.pageTitle)) / 2

    var body: some View {
        Text("Today")
            .font(.system(size: NXType.pageTitle, weight: .bold))
            .kerning(-NXType.pageTitle * 0.025)
            .foregroundStyle(NX.ink)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, Self.offset + 4)
    }
}

// MARK: - Toolbar

/// The quiet glass toolbar at Today's top right: Filter, Group by list,
/// Show schedule (⌥⌘S) and More.
private struct NXTodayToolbar: View {
    @Environment(AppEnvironment.self) private var env
    let model: NXTodayModel

    var body: some View {
        @Bindable var workbench = env.workbench
        HStack(spacing: 2) {
            Menu {
                Toggle("Flagged Only", isOn: $workbench.todayFlaggedOnly)
                Toggle("Show Done Today", isOn: Binding(get: { !workbench.todayHidesDone },
                                                         set: { workbench.todayHidesDone = !$0 }))
            } label: {
                Image(systemName: "line.3.horizontal.decrease").font(.system(size: NXGlyph.bar))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle(on: workbench.todayFlaggedOnly || workbench.todayHidesDone))
            .fixedSize()
            .help("Filter")
            .accessibilityLabel("Filter")

            Button { workbench.groupsTodayByList.toggle() } label: {
                Image(systemName: "square.grid.2x2").font(.system(size: NXGlyph.bar))
            }
            .buttonStyle(NXIconButtonStyle(on: workbench.groupsTodayByList))
            .help("Group by list")
            .accessibilityLabel("Group by list")
            .accessibilityAddTraits(workbench.groupsTodayByList ? .isSelected : [])

            Button { workbench.showsTodaySchedule.toggle() } label: {
                Image(systemName: "sidebar.right").font(.system(size: NXGlyph.bar))
            }
            .buttonStyle(NXIconButtonStyle(on: workbench.showsTodaySchedule))
            .help(workbench.showsTodaySchedule ? "Hide schedule  ⌥⌘S" : "Show schedule  ⌥⌘S")
            .accessibilityLabel(workbench.showsTodaySchedule ? "Hide schedule" : "Show schedule")

            Menu {
                Button("Fit into Calendar") { workbench.fit(model.toPlan.filter { !workbench.placedTaskIDs().contains($0) }) }
                    .disabled(model.toPlan.isEmpty)
                Button("Move Late Tasks to Today") { workbench.schedule(model.late, offset: 0) }
                    .disabled(model.late.isEmpty)
                Divider()
                Button("Activity") { workbench.go(.activity) }
                Button("Settings…") { workbench.go(.settings) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: NXGlyph.bar))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle())
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
        .padding(4)
        .nxGlass(radius: 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }
}

// MARK: - The day's meetings

/// Each meeting still to come today, or under way: its time and title after
/// its calendar's 3pt bar.
private struct NXTodayEvents: View {
    let schedule: TodaySchedule
    let now: Date

    var body: some View {
        let meetings = schedule.items.filter { $0.kind == .meeting && $0.end > now }.prefix(3)
        if !meetings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(meetings)) { item in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(item.meeting?.colorHex.map { Color(hex: $0) } ?? NX.textTertiary)
                            .frame(width: 3, height: 16)
                        Text(NXFormat.clock(item.start))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                        Text(item.title).foregroundStyle(NX.ink).lineLimit(1)
                    }
                    .font(.system(size: NXType.subhead))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(item.title), \(NXFormat.clock(item.start))")
                    .help([item.meeting?.calendarTitle, item.place].compactMap { $0 }.joined(separator: " · "))
                }
            }
            .padding(.top, 14)
        }
    }
}

// MARK: - To file

/// "3 to file": what waits in the Inbox, which it opens. Gone when there's
/// nothing to file.
private struct NXTodayFilePill: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let count: Int

    var body: some View {
        if count > 0 {
            Button { env.workbench.go(.inbox) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack").font(.system(size: NXGlyph.row, weight: .medium))
                        .foregroundStyle(NX.ink)
                    Text("\(count) to file")
                        .font(.system(size: NXType.subhead, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .monospacedDigit()
                        .contentTransition(NXMotion.number(style))
                        .animation(NXMotion.state(style), value: count)
                    Image(systemName: "chevron.right").font(.system(size: NXGlyph.chip, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                }
                .frame(height: 40)
                .padding(.leading, 12)
                .padding(.trailing, 14)
                .background(NX.filePill, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.dim))
            .help("File what's in the Inbox (G then I)")
            .accessibilityLabel("\(count) to file")
            .accessibilityHint("Opens the Inbox")
            .padding(.top, 22)
        }
    }
}

extension NX {
    /// The "to file" pill: white at 60% on the ground.
    static let filePill = dynamicAlpha(light: (0xFFFFFF, 0.6), dark: (0xFFFFFF, 0.08),
                                       increasedLight: (0xFFFFFF, 1), increasedDark: (0xFFFFFF, 0.16))
}

// MARK: - Up next

/// What's next on the calendar: "Next · 14:00", its title and how long, and
/// ▶ to start working on it. Work under way shows as Now, with Pause.
private struct NXTodayUpNext: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let schedule: TodaySchedule
    let now: Date

    private struct Item {
        var eyebrow: String
        var title: String
        var minutes: Int?
        var taskID: UUID?
        var working = false
    }

    private var item: Item? {
        let workbench = env.workbench
        if let task = workbench.workTask {
            let session = schedule.current.first(where: \.isActive)
            return Item(eyebrow: session.map { "Now · until \(NXFormat.clock($0.end))" } ?? "Now",
                        title: task.displayTitle, minutes: session.map { Int($0.end.timeIntervalSince($0.start) / 60) },
                        taskID: task.id, working: true)
        }
        if let session = schedule.items.first(where: { $0.kind == .session && !$0.isDone && $0.end > now }) {
            let started = session.start <= now
            return Item(eyebrow: started ? "Now · until \(NXFormat.clock(session.end))" : "Next · \(NXFormat.clock(session.start))",
                        title: session.title, minutes: Int(session.end.timeIntervalSince(session.start) / 60),
                        taskID: session.taskID)
        }
        // With nothing planned, the next task with a time today.
        let calendar = Calendar.current
        let next = library.tasks.filter { task in
            guard !task.isCompleted, task.trashID == nil, task.includesTime, let due = task.dueDate else { return false }
            return calendar.isDate(due, inSameDayAs: now) && due > now && workbench.closing[task.id] == nil
        }.min { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
        guard let next, let due = next.dueDate else { return nil }
        let estimate = next.schedulingEstimateMinutes
        return Item(eyebrow: "Next · \(NXFormat.clock(due))", title: next.displayTitle, minutes: estimate > 0 ? estimate : nil,
                    taskID: next.id)
    }

    var body: some View {
        if let item {
            let workbench = env.workbench
            let task = item.taskID.flatMap { env.store.block(id: $0) }
            let startable = !item.working && task.flatMap { env.calendar.validWorkTask(WorkTaskReference($0)) } != nil
            HStack(spacing: 14) {
                Circle().fill(NX.ink).frame(width: 8, height: 8).padding(.horizontal, 6)
                    .accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(item.eyebrow)
                        .font(.system(size: NXType.body, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                    Text(item.title)
                        .font(.system(size: NXType.row, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let minutes = item.minutes, minutes > 0 {
                        Text(NXTodayUpNext.duration(minutes))
                            .font(.system(size: NXType.body))
                            .foregroundStyle(NX.textSecondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .foregroundStyle(NX.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    if let id = item.taskID { workbench.click(id, command: NXModifiers.command, shift: NXModifiers.shift) }
                }
                if item.working {
                    Button { workbench.toggleWorkPause() } label: {
                        Image(systemName: env.calendar.activeSession == nil ? "play.fill" : "pause.fill")
                            .font(.system(size: NXGlyph.chip))
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffectsRemoved(!style.slides)
                    }
                    .buttonStyle(NXIconButtonStyle(foreground: NX.ink))
                    .help(env.calendar.activeSession == nil ? "Resume" : "Pause")
                    .accessibilityLabel(env.calendar.activeSession == nil ? "Resume" : "Pause")
                } else if let id = item.taskID {
                    // Focus zooms open from here.
                    Button { workbench.openFocus(on: id) } label: {
                        Image(systemName: "play.fill").font(.system(size: NXGlyph.chip))
                    }
                    .buttonStyle(NXIconButtonStyle(foreground: NX.ink))
                    .disabled(!startable)
                    .help("Start focus")
                    .accessibilityLabel(item.minutes.map { "Start focus, \($0) minutes" } ?? "Start focus")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.top, 22)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Up next")
        }
    }

    /// "90 min", "2 h", "2 h 30 min".
    static func duration(_ minutes: Int) -> String {
        guard minutes >= 120 else { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

// MARK: - Rows

/// The run of rows, or the rows under each list, then Tonight.
private struct NXTodayRuns: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let model: NXTodayModel
    let now: Date

    var body: some View {
        let workbench = env.workbench
        VStack(alignment: .leading, spacing: 0) {
            if model.lines.isEmpty && model.tonight.isEmpty {
                Text(workbench.todayFlaggedOnly ? "Nothing flagged for today." : "Nothing for today.")
                    .font(.system(size: NXType.row))
                    .foregroundStyle(NX.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
            } else if workbench.groupsTodayByList {
                ForEach(model.byList(library)) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            if let list = group.list { NXListIcon(list: list, size: 14) }
                            Text(group.list?.displayTitle ?? "Other")
                                .font(.system(size: NXType.body, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                        rows(group.lines)
                    }
                    .padding(.top, 18)
                }
            } else {
                rows(model.lines).padding(.top, 18)
            }
            if !model.tonight.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "moon").font(.system(size: NXGlyph.chip, weight: .medium))
                    Text("Tonight").font(.system(size: NXType.body, weight: .semibold))
                }
                .foregroundStyle(NX.textSecondary)
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                rows(model.tonight)
                    .padding(.top, 2)
            }
        }
        // Lists never jump: rows coming, going, re-dated, filtered or
        // grouped move and fade into place.
        .animation(NXMotion.state(style), value: model.rowIDs)
        .animation(NXMotion.state(style), value: workbench.groupsTodayByList)
    }

    private func rows(_ lines: [NXTodayLine]) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                NXTodayRow(task: line.task, depth: line.depth, now: now)
                    .transition(NXMotion.row(style))
            }
        }
    }
}

/// A Today row: the open ring and the 15pt title; when it is, its time or
/// day, red deadline and flag after. Under the pointer, or focused, it's
/// lifted to white with Change date (D), Flag and More; with its date panel
/// open, it's white with the date in an ink chip.
struct NXTodayRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    var depth = 0
    let now: Date
    @State private var hovering = false
    @State private var entered = false

    /// The title's 15/1.45 line.
    static let line = NXType.row * 1.45

    /// Under the pointer, or a review script's.
    private var isHovered: Bool {
        #if DEBUG
        if env.workbench.reviewHoverID == task.id { return true }
        #endif
        return hovering
    }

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
        let hovered = isHovered
        let tools = (hovered || (focused && workbench.selection.isEmpty && !opened)) && !open
        HStack(alignment: .top, spacing: 14) {
            // No priority levels in the 2030 design: the box says only done or open.
            NXCheckbox(filled: done || closing != nil, closing: closing, priority: .none, title: task.displayTitle,
                       size: 20) {
                workbench.toggle(id)
            }
            .help(done || closing != nil ? "Reopen (⌘D)" : "Mark as done (E)")
            .padding(.top, (Self.line - 20) / 2)
            NXStrikeText(text: task.displayTitle, struck: closing ?? done, closing: closing != nil,
                         dimmed: done && closing == nil, size: NXType.row,
                         dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary,
                         weight: opened ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing(open: open, tools: tools, selected: selected)
                .frame(height: Self.line)
                // Under the pointer the date, flag and More fade in, over 120 ms.
                .animation(NXMotion.hover, value: tools)
                .animation(NXMotion.state(style), value: open)
        }
        .padding(.vertical, (46 - Self.line) / 2)
        .padding(.leading, 14 + CGFloat(min(depth, 4)) * 26 + (opened ? NXListRowMetrics.openInset : 0))
        .padding(.trailing, 8)
        .background {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            let lifted = open || ((hovered || focused) && !selected && !opened)
            ZStack {
                shape.fill(!lifted && (fresh || restored) ? NX.highlightFill : .clear)
                    .animation(NX.ease(700), value: fresh || restored)
                shape.fill(selected ? NX.selectedFill : .clear)
                shape.fill(open ? NX.rowRaised : lifted ? NX.rowHover : .clear)
                    .shadow(color: open ? NX.edgeShadow : .clear, radius: 1, y: 1)
                    .animation(NXMotion.hover, value: lifted)
                NXOpenRowBackground(radius: 12, shown: opened && !selected && !open)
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
        .contextMenu { NXTaskMenu(ids: workbench.selection.contains(id) ? Array(workbench.selection) : [id]) }
        .modifier(NXRowDrag(id: id, isEnabled: true))
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
        .onChange(of: open) { _, isOpen in if !isOpen { hovering = false } }
        .accessibilityElement(children: .contain)
        .id(id)
    }

    @ViewBuilder
    private func trailing(open: Bool, tools: Bool, selected: Bool) -> some View {
        let workbench = env.workbench
        HStack(spacing: 4) {
            if open {
                // The open row's date in an ink chip (Main); under the
                // pointer the row keeps its words and shows Change date,
                // Flag and More, as Main's hovered row does.
                NXDateChip(label: chipLabel, open: true) { workbench.closeDatePanel() }
                    .transition(.opacity)
            } else {
                meta(tools: tools)
                if selected { NXSelectionMark() }
                if tools {
                    Group {
                    // A done task's date stays as it was done.
                    if !task.isCompleted {
                        Button { openDatePanel() } label: {
                            Image(systemName: "calendar").font(.system(size: NXGlyph.row))
                        }
                        .buttonStyle(NXIconButtonStyle())
                        .help("Change date  D")
                        .accessibilityLabel("Change date")
                    }
                    Button { workbench.star([task.id]) } label: {
                        Image(systemName: task.isFlagged ? "flag.fill" : "flag").font(.system(size: NXGlyph.row))
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(.bounce, value: task.isFlagged)
                            // With Reduce Motion the flag changes in place.
                            .symbolEffectsRemoved(!style.slides)
                    }
                    .buttonStyle(NXIconButtonStyle(foreground: task.isFlagged ? NX.deadline : NX.icon))
                    .help(task.isFlagged ? "Unflag  F" : "Flag  F")
                    .accessibilityLabel(task.isFlagged ? "Unflag" : "Flag")
                    Menu {
                        NXTaskMenu(ids: workbench.selection.contains(task.id) ? Array(workbench.selection) : [task.id])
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
        if !when.hasDay, !when.isSomeday, task.isPlanned(on: now) { return "Today" }
        return when.label(now: now)
    }

    /// What a row says at rest: a red deadline, the time, a late or later
    /// day in the secondary ink (a when-date is never red), and the flag.
    /// With the tools up, their Flag button says it; the glyph steps aside.
    @ViewBuilder private func meta(tools: Bool) -> some View {
        let done = task.isCompleted
        if !done, let deadline = task.deadline {
            // The deadline: red, however far off, the only red in a row.
            HStack(spacing: 4) {
                Image(systemName: "flag").font(.system(size: NXGlyph.chip, weight: .medium))
                Text(TaskDeadline.label(deadline, now: now)).contentTransition(NXMotion.number(style))
            }
            .font(.system(size: NXType.body))
            .foregroundStyle(NX.deadline)
            .padding(.trailing, 4)
            .accessibilityElement(children: .combine)
        }
        if !done, let due = task.dueDate {
            let offset = NXFormat.dayOffset(due, now: now)
            // Today's time alone; a late or later day as its chip says it.
            let words = offset == 0 ? (task.includesTime ? NXFormat.clock(due) : nil) : task.when.label(now: now)
            if let words {
                Text(words)
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .monospacedDigit()
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: words)
                    .padding(.trailing, 4)
                    .accessibilityLabel(offset == 0 ? "At \(words)" : words)
            }
        }
        if !done, task.isFlagged, !tools {
            Image(systemName: "flag.fill")
                .font(.system(size: NXGlyph.chip))
                .foregroundStyle(NX.deadline)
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

// MARK: - Composer

/// "New task, or ask Openlist…": typed and Return adds a task for today,
/// reading its date, list and labels as capture does. The mic dictates
/// (voice capture); the ink + (⌘N) adds what's typed or takes the keyboard.
/// A question asked in Today's composer, and Openlist's answer: asked of
/// the on-device model (`AskOpenlist`) once Return is pressed, cancelled
/// when the person types on, asks another or presses Esc.
@Observable @MainActor
final class NXComposerAsk {
    struct Asked: Equatable {
        let question: String
        var answer: String?
        var failed = false
    }

    /// What Return does with what's typed.
    enum Route: Equatable { case ask, add, nothing }

    private(set) var asked: Asked?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// How a question is answered: the on-device model, or a stand-in in the checks.
    @ObservationIgnored var answerer: @MainActor (String, [AskableTask]) async -> String? = { question, tasks in
        await AskOpenlist().answer(question, tasks: tasks)
    }

    var isShown: Bool { asked != nil }

    /// A question where Apple Intelligence can answer it; anything else is a task.
    static func route(_ text: String, available: Bool) -> Route {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return .nothing }
        return available && AskOpenlist.isQuestion(typed) ? .ask : .add
    }

    func ask(_ question: String, tasks: [AskableTask]) {
        asking?.cancel()
        asked = Asked(question: question)
        let answerer = answerer
        asking = Task { @MainActor [weak self] in
            let answer = await answerer(question, tasks)
            guard let self, !Task.isCancelled, self.asked?.question == question else { return }
            self.asked?.answer = answer ?? "Openlist couldn’t answer that just now. Try asking another way."
            self.asked?.failed = answer == nil
            self.asking = nil
        }
    }

    /// Puts the answer away, and stops the model if it's still thinking.
    func dismiss() {
        asking?.cancel()
        asking = nil
        asked = nil
    }
}

private struct NXTodayComposer: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    @State private var text = ""
    /// The field exists only once asked for, so it never takes the window's
    /// first keys from the rows (J, K, D…) as the window opens.
    @State private var editing = false
    @FocusState private var focused: Bool

    var body: some View {
        let workbench = env.workbench
        let ask = workbench.composerAsk
        VStack(spacing: 10) {
            if let asked = ask.asked {
                NXAnswerCard(asked: asked, addInstead: { addInstead(asked.question) }, dismiss: ask.dismiss)
                    .transition(NXMotion.transition(.offset(y: 8).combined(with: .opacity), style))
            }
            field(workbench)
        }
        .animation(NXMotion.state(style), value: ask.asked)
    }

    private func field(_ workbench: Workbench) -> some View {
        // Without Apple Intelligence, nothing is asked: the field says only what it does.
        let placeholder = AskOpenlist.isAvailable() ? "New task, or ask Openlist…" : "New task…"
        let ask = workbench.composerAsk
        return HStack(spacing: 6) {
            Group {
                if editing || !text.isEmpty {
                    TextField(placeholder, text: $text)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(submit)
                        .onExitCommand { if ask.isShown { ask.dismiss() } else { focused = false } }
                        .onAppear { DispatchQueue.main.async { focused = true } }
                        .onChange(of: focused) { _, isFocused in if !isFocused, text.isEmpty { editing = false } }
                } else {
                    Text(placeholder)
                        .foregroundStyle(NX.textQuaternary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { editing = true }
                        .pointerStyle(.horizontalText)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { editing = true }
                }
            }
            .font(.system(size: NXType.row))
            .foregroundStyle(NX.ink)
            .accessibilityLabel(placeholder.replacingOccurrences(of: "…", with: ""))
            Button { workbench.openCapture(forToday: true, listens: true) } label: {
                Image(systemName: "mic").font(.system(size: NXGlyph.bar))
            }
            .buttonStyle(NXIconButtonStyle(size: 40, radius: 20))
            .help("Dictate  ⌃⇧⌥Space")
            .accessibilityLabel("Dictate")
            Button { text.isEmpty ? begin() : submit() } label: {
                Image(systemName: "plus")
                    .font(.system(size: NXGlyph.row, weight: .bold))
                    .foregroundStyle(NX.onPrimary)
                    .frame(width: 40, height: 40)
                    .background(NX.ink, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(NXPressable(.lift))
            .help("Add task  ⌘N")
            .accessibilityLabel("Add task")
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(height: 52)
        .nxGlass(radius: 26)
        .onChange(of: workbench.composerFocusRequest) { begin() }
        // Typing on moves on from the question: its answer, or the wait, goes.
        .onChange(of: text) { _, typed in
            if let asked = ask.asked, typed != asked.question { ask.dismiss() }
        }
        .onDisappear { ask.dismiss() }
    }

    private func begin() {
        if editing { focused = true } else { editing = true }
    }

    /// Return: a question is asked of Openlist, on this Mac, where Apple
    /// Intelligence can answer; anything else is a task for today.
    private func submit() {
        switch NXComposerAsk.route(text, available: AskOpenlist.isAvailable()) {
        case .ask: env.workbench.composerAsk.ask(text.trimmingCharacters(in: .whitespacesAndNewlines), tasks: askable())
        case .add: if env.workbench.addFromComposer(text) { text = "" }
        case .nothing: break
        }
    }

    /// The question's words, added as a task after all.
    private func addInstead(_ question: String) {
        env.workbench.composerAsk.dismiss()
        if env.workbench.addFromComposer(question) { text = "" }
    }

    /// What the model may read: a copy of every open task and those done in
    /// the last four weeks, with their lists, days, deadlines and flags.
    private func askable() -> [AskableTask] {
        let cutoff = Date.now.addingTimeInterval(-28 * 86_400)
        return library.tasks.filter { !$0.isCompleted || ($0.completedAt ?? .distantPast) > cutoff }.map { task in
            AskableTask(title: task.displayTitle, list: library.list(task.listID)?.displayTitle ?? "Inbox",
                        when: task.dueDate, includesTime: task.includesTime, deadline: task.deadline,
                        isEvening: task.isEvening, isSomeday: task.isSomeday, isFlagged: task.isFlagged,
                        completedAt: task.isCompleted ? task.completedAt : nil, note: task.note)
        }
    }
}

/// The answer, in a quiet card over the composer: ✦ Openlist, the answer
/// (a quiet wait until it comes, then cross-faded in), "Add as task
/// instead", and esc to put it away. Everything stays on this Mac.
struct NXAnswerCard: View {
    let asked: NXComposerAsk.Asked
    let addInstead: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                Text("Openlist").font(.system(size: NXType.callout, weight: .semibold))
                Spacer(minLength: 8)
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.chip, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 26, radius: 8))
                .help("Put the answer away (esc)")
                .accessibilityLabel("Close")
            }
            .foregroundStyle(NX.textSecondary)
            ZStack(alignment: .topLeading) {
                if let answer = asked.answer {
                    Text(answer)
                        .font(.system(size: NXType.row))
                        .foregroundStyle(asked.failed ? NX.textSecondary : NX.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Looking through your tasks on this Mac…")
                            .font(.system(size: NXType.row))
                            .foregroundStyle(NX.textSecondary)
                    }
                    .transition(.opacity)
                }
            }
            .animation(NXMotion.fade, value: asked.answer)
            HStack {
                Button("Add as task instead", action: addInstead)
                    .font(.system(size: NXType.body, weight: .medium))
                    .buttonStyle(NXHoverButtonStyle(hover: NX.hoverWell, rest: NX.well, radius: 8,
                                                    padding: EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10),
                                                    foreground: NX.ink, hoverForeground: NX.ink))
                Spacer()
                Text("esc").font(.system(size: NXType.caption)).foregroundStyle(NX.textTertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nxGlass(radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Openlist's answer to \(asked.question)")
    }
}
