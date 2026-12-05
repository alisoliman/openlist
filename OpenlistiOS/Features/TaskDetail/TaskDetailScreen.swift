//
//  TaskDetailScreen.swift
//  OpenlistiOS
//

import SwiftUI
import SwiftData
import UIKit

/// Task detail (mockup 12), pushed. The screen becomes the task (ios-taste,
/// "The Screen Becomes the Content"): its list's colour washes the top
/// behind the list's glyph in glass, the list's name (a menu that moves the
/// task) and the title, large, beside its checkbox. Under it the note, the
/// task's facts as module cards (When; Priority and Labels side by side),
/// Plan for today with its estimate, its subtasks with a ring of how many
/// are done, and its History, which opens the task's timeline. Trash and
/// Start working sit where the dock would be. Every change but typing is
/// one step with Undo in the tray.
struct TaskDetailScreen: View {
    let taskID: UUID
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        if let task = env.store.block(id: taskID), task.isTask, task.trashID == nil {
            TaskDetailPage(task: task)
        } else {
            OLScreen(identifier: PhoneRoute.taskDetail(taskID).screenIdentifier) {
                OLTopBar { OLBackButton(env.backTitle(for: .taskDetail(taskID))) { env.navigator.pop() } }
            } content: {
                OLEmptyState(symbol: "questionmark", tint: OL.muted, title: "This task is gone",
                             message: "It was moved to Trash or deleted on another device.",
                             actionTitle: "Open Trash") { env.navigator.open(.trash) }
                    .padding(.top, 80)
            }
        }
    }
}

private struct TaskDetailPage: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.olStyle) private var style
    @Environment(\.olSidebarTopBar) private var sidebarTopBar
    @Environment(\.olDockDrop) private var dockDrop
    /// ⋯'s dots grow with the words in the bar beside them, as the star does.
    @ScaledMetric(relativeTo: .body) private var moreGlyph: CGFloat = 22
    @State private var title = SyncedTextDraft()
    @State private var note = SyncedTextDraft()
    @State private var newSubtask = ""
    /// The subtask field is up, from Add subtask.
    @State private var addsSubtask = false
    @State private var sheet: DetailSheet?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, note, subtask }

    private enum DetailSheet: String, Identifiable {
        case due, labels, planAt
        var id: String { rawValue }
    }

    var body: some View {
        let navigator = env.navigator
        let actions = env.actions
        let now = env.now
        let closing = actions.isClosing(task.id)
        let done = task.isCompleted || closing
        // Trash and Start working stand in the dock's place, on a band of
        // the page's ground (`DetailBarGround`) that the page scrolls under:
        // nothing shows under or between them, at rest or scrolled. The
        // bar is the scroll's bottom inset, so its last card comes to rest
        // 56 pt above the bar, as a tab's does above the dock, at every
        // text size and in the iPad's task column. Out of the way while
        // typing, as the tab dock goes behind the keyboard: the field
        // being edited keeps the room above it.
        OLScreen(identifier: PhoneRoute.taskDetail(task.id).screenIdentifier) {
            header(done: done, closing: closing)
            // The note in ink, as what's written; the prompt for one in
            // the secondary words' grey (4.5:1, 7:1), as plain as the
            // system's, so an empty note reads as a place to write.
            TextField("Note", text: $note.value, prompt: Text("Add a note").foregroundStyle(OL.muted), axis: .vertical)
                .font(OLFont.note)
                .foregroundStyle(OL.ink)
                .focused($focus, equals: .note)
                .accessibilityIdentifier("detail.note")
                // The empty note is one short line: the room around it, to the
                // cards below, takes the tap too.
                .padding(.horizontal, 4)
                .padding(.vertical, 10)
                .contentShape(.rect)
                .onTapGesture { focus = .note }
            properties(now: now)
                .padding(.top, 14)
            plan
                .padding(.top, OLMetrics.cardGap)
            subtasks
            history(now: now)
                .padding(.top, OLMetrics.groupGap)
        }
        // The bar's room is the inset below, not the tab dock's.
        .environment(\.olDockRoom, 0)
        // 16 pt over the bar's top (which drops with the dock's, `olDockDrop`),
        // and the 40 pt under the page's last card: 56 pt clear of it.
        .safeAreaInset(edge: .bottom, spacing: max(0, 16 - dockDrop)) {
            if focus == nil {
                dock(done: done)
                    .background(alignment: .top) { DetailBarGround(drop: dockDrop) }
                    .transition(.opacity)
            }
        }
        .background(OLSurfaceMode.utility.page.ignoresSafeArea())
        .animation(style.fading(.snappy(duration: 0.2)), value: focus == nil)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .due:
                DuePickerSheet(date: task.dueDate, includesTime: task.includesTime, now: env.now) { date, timed in
                    actions.schedule([task], on: date, includesTime: timed)
                }
            case .labels: LabelPickerSheet(task: task)
            case .planAt: PlanAtSheet(task: task)
            }
        }
        // Somewhere else taking the screen takes this page's sheet with it.
        .onChange(of: navigator.arrivals) { sheet = nil }
        .onAppear {
            title.reset(to: task.text)
            note.reset(to: task.note)
        }
        .onChange(of: task.text) { _, text in title.receive(text) }
        .onChange(of: task.note) { _, text in note.receive(text) }
        .onChange(of: focus) { old, new in
            if old == .title { commitTitle() }
            if old == .note { commitNote() }
            // Leaving the subtask field adds what's typed there, and ends adding.
            if old == .subtask, new != .subtask {
                addSubtask()
                addsSubtask = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .commitPendingEditorDrafts)) { _ in commitDrafts() }
        .onDisappear { commitDrafts() }
    }

    // MARK: Header

    /// The top of the page: on the page's own ground, the list's colour only
    /// as `OLListWash` at the very top; the task's title in the serif after
    /// its checkbox, the one glyph that leads it; under the title, its
    /// metadata line, as the Mac's inspector has: the list's emoji and name,
    /// which move the task. In the iPad's task column the star sits at the
    /// title's end.
    private func header(done: Bool, closing: Bool) -> some View {
        let list = library.list(task.listID)
        let hex = list.map { $0.isSystemInbox ? ListAccent.inboxHex : $0.accent.hex } ?? ListAccent.graphite.hex
        return VStack(alignment: .leading, spacing: 0) {
            topBar
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // Ringed as the task's row is: red when it's late; its priority is the card below.
                OLCheckbox(PhoneTaskRow.check(for: task, closing: closing, now: env.now, calendar: env.settings.calendar),
                           size: 26, title: task.displayTitle) { env.actions.toggle(task) }
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                titleField(done: done)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // In the column, on the title's first line, out of the
                // corner where it crowded the × and the ⋯.
                if inColumn {
                    star.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 12 }
                }
            }
            .padding(.top, 8)
            // Close under the title, as the Mac's: its 44 pt target
            // reaches into the room under the serif's last line.
            metadataLine(list)
                .padding(.leading, Self.titleInset)
                .padding(.top, -8)
            parentLink
        }
        .background(alignment: .top) { OLListWash(hex: hex) }
    }

    /// From the page's edge to the title's words: the checkbox and its gap.
    private static let titleInset: CGFloat = 36

    /// The line under the title, the Mac inspector's: the list's emoji (the
    /// Inbox's tray) and its name, a menu that moves the task to another
    /// list. Its words in the secondary grey, its emoji in its own colours;
    /// 44 pt tall, the whole line its target.
    private func metadataLine(_ list: TaskList?) -> some View {
        let name = list?.displayTitle ?? "Inbox"
        let inbox = list?.isSystemInbox ?? true
        return listMenu {
            HStack(spacing: 6) {
                if inbox {
                    Image(systemName: "tray").imageScale(.small)
                } else if let icon = list?.icon {
                    Text(icon)
                }
                Text(name)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(OLFont.meta.weight(.medium))
            .foregroundStyle(OL.muted)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
        }
        .accessibilityLabel("List, \(name)")
        .accessibilityHint("Moves the task to another list.")
        .accessibilityIdentifier("detail.list")
    }

    private func titleField(done: Bool) -> some View {
        // The task's name in the serif Working and the triage card set it
        // in, at the size a list's page sets its own.
        TextField("Task", text: $title.value, axis: .vertical)
            .font(OLFont.posterTitle(bold: legibilityWeight == .bold))
            // The compact bar's title once the page has scrolled.
            .olScreenTitle(task.displayTitle)
            .foregroundStyle(done ? OL.muted : OL.ink)
            .strikethrough(done, color: OL.muted)
            .focused($focus, equals: .title)
            .submitLabel(.done)
            .onSubmit { commitTitle() }
            // A field that wraps takes Return as a new line; here it's Done.
            .onChange(of: title.value) { _, typed in
                guard typed.contains("\n") else { return }
                title.value = typed.replacingOccurrences(of: "\n", with: "")
                focus = nil
            }
            .accessibilityIdentifier("detail.title")
    }

    /// The page in the iPad's task column, beside the page it was opened
    /// from: its top bar has a × in place of the way back.
    private var inColumn: Bool { sidebarTopBar?.closesColumn == true }

    private var topBar: some View {
        OLTopBar {
            OLBackButton(env.backTitle(for: .taskDetail(task.id))) { env.navigator.pop() }
        } trailing: {
            // The title ends with Return, the note doesn't: Done is the
            // way out of either that the keyboard doesn't hide.
            if focus == .title || focus == .note {
                Button("Done") { focus = nil }
                    .buttonStyle(.olLink(strong: true))
                    .accessibilityIdentifier("detail.doneEditing")
            }
            if !inColumn { star }
            moreMenu
        }
    }

    private var star: some View {
        // At the accessibility sizes, on the larger disc, which leaves
        // the star room to grow with the back button's words.
        OLIconButton(task.isStarred ? "star.fill" : "star", label: task.isStarred ? "Unstar" : "Star", kind: .bare,
                     size: dynamicTypeSize.isAccessibilitySize ? .large : .regular,
                     iconSize: 22, tint: task.isStarred ? OL.star : OL.ink) {
            env.actions.edit([task], task.isStarred ? "Unstarred “\(task.displayTitle)”" : "Starred “\(task.displayTitle)”",
                             icon: "star") { env.store.toggleStar($0) }
        }
        .accessibilityIdentifier("detail.star")
        .accessibilityAddTraits(task.isStarred ? .isSelected : [])
    }

    /// A menu of every list, to move the task to, on `label`: the metadata
    /// line under the title.
    private func listMenu(@ViewBuilder label: () -> some View) -> some View {
        Menu {
            ForEach(library.lists) { destination in
                Button {
                    env.actions.move([task], to: destination)
                } label: {
                    if destination.isSystemInbox {
                        Label(destination.displayTitle, systemImage: "tray")
                    } else {
                        Text("\(destination.icon) \(destination.displayTitle)")
                    }
                }
                .disabled(destination.id == task.listID)
            }
        } label: {
            label()
                .contentShape(.rect(cornerRadius: 14))
                .contentShape(.hoverEffect, .rect(cornerRadius: 14))
        }
        .buttonStyle(OLPressStyle(scale: 0.97, hover: .lift))
    }

    /// Up to the parent, with how far through its subtasks it is, on a well.
    @ViewBuilder private var parentLink: some View {
        if let parent = TaskDetailContext.parent(of: task, in: env.store) {
            let siblings = library.subtasks(of: parent)
            let completed = siblings.count { $0.isCompleted || env.actions.isClosing($0.id) }
            Button { TaskDetailContext.openParent(of: task, in: env) } label: {
                Label("Subtask of \(parent.displayTitle) · \(completed)/\(siblings.count)", systemImage: "arrow.turn.up.left")
                    .font(OLFont.meta.weight(.medium))
                    .foregroundStyle(OL.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .background(OL.sunken, in: .capsule)
                    .contentShape(.hoverEffect, .capsule)
            }
            .buttonStyle(OLPressStyle(scale: 0.98))
            .accessibilityLabel("Subtask of \(parent.displayTitle), \(completed) of \(siblings.count) subtasks complete")
            .accessibilityHint("Opens the parent task.")
            .accessibilityIdentifier("detail.parent")
            .padding(.top, 12)
        }
    }

    // MARK: Properties

    /// The task's facts as cards: When across the width, as the one most
    /// often changed and the longest to say; Priority and Labels side by side.
    private func properties(now: Date) -> some View {
        let calendar = env.settings.calendar
        let labels = env.store.labels(for: task)
        return VStack(spacing: OLMetrics.cardGap) {
            Menu {
                Button("Due date…", systemImage: "calendar") { sheet = .due }
                ForEach([PhoneDay.today, .tomorrow, .nextWeek]) { day in
                    Button(day.title) { env.actions.schedule([task], on: day.date(now: now, calendar: calendar)) }
                    if day == .today, Tonight.time(now: now, calendar: calendar) != nil {
                        Button("Tonight") { env.actions.scheduleTonight([task]) }
                    }
                }
                let placed = !env.store.placements(taskID: task.id).filter { $0.occurrenceID == task.occurrenceID }.isEmpty
                if !task.isCompleted {
                    Button(placed ? "Move to another slot" : "Find a slot", systemImage: "calendar.badge.plus") {
                        env.actions.fit([task])
                    }
                    // A time of one's own, as dragging onto the timeline gives.
                    Button("Plan at a time…", systemImage: "clock") { sheet = .planAt }
                }
                if placed {
                    Button("Take off the calendar", systemImage: "calendar.badge.minus") { env.actions.unplace(task) }
                }
                if task.dueDate != nil {
                    Button("Clear due date", systemImage: "xmark", role: .destructive) { env.actions.schedule([task], on: nil) }
                }
                // Snoozed from triage: back to it now, rather than on its day.
                if InboxPolicy.isSnoozed(task, now: now, calendar: calendar) {
                    Button("Stop snoozing", systemImage: "moon.zzz") {
                        env.actions.edit([task], "Stopped snoozing “\(task.displayTitle)”", icon: "moon.zzz") { task in
                            env.store.clearDeferral(task, now: now)
                        }
                    }
                }
            } label: {
                OLPropertyCard("When", symbol: "calendar", tint: whenTint(now: now)) { when(now: now) }
            }
            .buttonStyle(OLPressStyle(scale: 0.98, hover: .lift))
            .accessibilityIdentifier("detail.when")
            OLCardPair {
                Menu {
                    Picker("Priority", selection: Binding(get: { task.priority }, set: { priority in
                        env.actions.edit([task], "Priority \(priority.title.lowercased()) · “\(task.displayTitle)”",
                                         icon: "exclamationmark") { env.store.setPriority(priority, for: $0) }
                    })) {
                        ForEach(TaskPriority.allCases.reversed(), id: \.self) { Text($0 == .none ? "None" : $0.title).tag($0) }
                    }
                } label: {
                    // The flag the rows draw, in ink, before its level's
                    // word; with none set, what a tap does, quietly.
                    OLPropertyCard("Priority", symbol: "flag") {
                        if task.priority == .none {
                            OLPropertyPrompt("Add priority")
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                // A step under the words' size, so the
                                // solid glyph doesn't outweigh them.
                                OLPriorityFlag().imageScale(.small)
                                Text(task.priority.title)
                            }
                            .foregroundStyle(OL.ink)
                        }
                    }
                }
                .buttonStyle(OLPressStyle(scale: 0.97, hover: .lift))
                .accessibilityIdentifier("detail.priority")
            } trailing: {
                Button { sheet = .labels } label: {
                    OLPropertyCard("Labels", symbol: "number", accessory: "chevron.right") {
                        if labels.isEmpty {
                            OLPropertyPrompt("Add labels")
                        } else {
                            // Each label's colour as a dot before its name.
                            Text.olLabels(labels.map { ($0.name, $0.accent.color) })
                                .font(OLFont.rowTitleStrong)
                                .foregroundStyle(OL.ink)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                                .accessibilityLabel(labels.map { "#\($0.name)" }.joined(separator: " "))
                        }
                    }
                }
                .buttonStyle(OLPressStyle(scale: 0.97, hover: .lift))
                .accessibilityIdentifier("detail.labels")
            }
        }
    }

    /// The When card's label wears what its value says: late in red, today
    /// in the brand's words.
    private func whenTint(now: Date) -> Color {
        guard slot(now: now) == nil, let date = task.dueDate,
              let due = CompactText.due(date, includesTime: task.includesTime, now: now, calendar: env.settings.calendar)
        else { return slot(now: now) == nil ? OL.muted : OL.accentText }
        return due.tone == .late ? OL.danger : due.tone == .today ? OL.accentText : OL.muted
    }

    /// The calendar slot when it has one, "Today, 10:00–11:30"; else when
    /// it's due, toned as a row's date is; else, quietly, Add date.
    @ViewBuilder private func when(now: Date) -> some View {
        let calendar = env.settings.calendar
        if let slot = slot(now: now) {
            let day = CompactText.dayOffset(from: now, to: slot.start, calendar: calendar) == 0 ? "Today"
                : CompactText.day(slot.start, now: now, calendar: calendar)
            Text("\(day), \(OLFormat.range(slot.start, slot.end, calendar: calendar))").foregroundStyle(OL.accentText)
        } else if let date = task.dueDate {
            let due = CompactText.due(date, includesTime: task.includesTime, now: now, calendar: calendar)
            Text(CompactText.captureWhen(date, includesTime: task.includesTime, now: now, calendar: calendar))
                .foregroundStyle(due?.tone == .late ? OL.danger : due?.tone == .today ? OL.accentText : OL.ink)
        } else if let until = task.deferredUntil, InboxPolicy.isSnoozed(task, now: now, calendar: calendar) {
            Text("Snoozed until \(CompactText.day(until, now: now, calendar: calendar))").foregroundStyle(OL.muted)
        } else {
            OLPropertyPrompt("Add date")
        }
    }

    private func slot(now: Date) -> PlannedBlock? {
        CalendarWeek.shownSlot(of: task.id, occurrenceID: task.occurrenceID, in: env.calendar.visibleBlocks, now: now,
                               calendar: env.settings.calendar)
            .flatMap { $0.isCompleted ? nil : $0 }
    }

    // MARK: Plan

    /// Plan for today, as a pill (ios-taste: a toggle in a section is a
    /// pill, Settings' own), over the estimate's slider. An open task due
    /// today or earlier is on Today whatever's set here, so its pill is set
    /// On and disabled, a small lock before it, with why under it, rather
    /// than Off beside "it's on Today".
    private var plan: some View {
        let now = env.now
        let planned = task.isPlanned(on: now, calendar: env.settings.calendar)
        let defaultEstimate = max(5, Int(env.calendar.preferences.defaultEstimateMinutes))
        let plannable = env.actions.canAddToToday(task, hierarchy: library.hierarchy)
        let blocked = !planned && !plannable
        let onTodayByDate = plannable && dueOffset(now: now).map { $0 <= 0 } == true
        let onToday = planned || onTodayByDate
        let caption = blocked ? planBlockedReason : planMeaning(planned: planned, byDate: onTodayByDate, now: now)
        let words = VStack(alignment: .leading, spacing: 4) {
            OLModuleLabel("Today", symbol: onToday ? "sun.max.fill" : "sun.max",
                          tint: onToday ? OL.accentText : OL.muted)
            Text(planned ? "Planned for today" : "Plan for today")
                .font(OLFont.rowTitle)
                .foregroundStyle(OL.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity, alignment: .leading)
        let toggle = HStack(spacing: 8) {
            if onTodayByDate {
                // Locked on, as the Mac's switch is: the lock says it
                // can't be changed, the line under the card's words why.
                Image(systemName: "lock.fill")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
            OLPillToggle("Plan for today", isOn: Binding(get: { onToday }, set: { plan in
                guard !onTodayByDate else { return }
                TaskDetailContext.setPlanned(plan, for: task, in: env)
            }))
            .olPillActivation(isOn: onToday)
            .disabled(blocked || onTodayByDate)
            .accessibilityHint(caption)
            .accessibilityIdentifier("detail.plan")
        }
        .fixedSize()
        return OLCard(padding: 16, spacing: 0) {
            // The pill beside the words while both fit on a line; under
            // them, whole, where the words are too large for that.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    words
                    toggle
                }
                VStack(alignment: .leading, spacing: 10) {
                    words
                    toggle
                }
            }
            // What the pill does; on by its date, or off with no way to
            // turn it on, why.
            Text(caption)
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
                .accessibilityHidden(true)
            // Five minutes to eight hours, or where a longer one made on the Mac is.
            let estimate = task.schedulingEstimateMinutes > 0 ? task.schedulingEstimateMinutes : defaultEstimate
            Rectangle()
                .fill(OL.line)
                .frame(height: 1)
                .padding(.top, 14)
                .padding(.bottom, 12)
                .accessibilityHidden(true)
            OLEstimateSlider(value: estimate, identifier: "detail.estimate") { env.actions.setEstimate($0, for: task) }
                .disabled(task.isCompleted)
        }
    }

    /// What Plan for today does for this task, or, on Today by its date,
    /// why it's on and stays on.
    private func planMeaning(planned: Bool, byDate: Bool, now: Date) -> String {
        if byDate {
            return (dueOffset(now: now) ?? 0) < 0 ? "It’s overdue, so it’s on Today already."
                : "It’s due today, so it’s on Today already."
        }
        if planned { return "On Today until it’s done. Its due date stays as it is." }
        return task.dueDate == nil ? "Puts it on Today without giving it a date."
            : "Puts it on Today without changing its due date."
    }

    /// Days from today to the task's due date: 0 today, negative overdue.
    private func dueOffset(now: Date) -> Int? {
        task.dueDate.map { CompactText.dayOffset(from: now, to: $0, calendar: env.settings.calendar) }
    }

    /// Why a task can't go on Today: it's done, or its list is archived.
    private var planBlockedReason: String {
        if task.isCompleted || env.actions.isClosing(task.id) { return "Reopen it to plan it for today." }
        if let list = env.store.list(id: task.listID) { return "Unarchive “\(list.displayTitle)” to plan its tasks." }
        return "Only open tasks in active lists go on Today."
    }

    // MARK: Subtasks

    /// The task's subtasks, how many are done, and a row to add more that
    /// stays open for the next: Return adds one, an empty Return or leaving
    /// the field ends, and text left in it is added rather than lost. A task
    /// with none has "Add subtask" in their place.
    @ViewBuilder private var subtasks: some View {
        let children = library.subtasks(of: task).sorted { $0.sortIndex < $1.sortIndex }
        if !children.isEmpty || addsSubtask {
            OLGroup("Subtasks") {
                if !children.isEmpty {
                    let completed = children.count { $0.isCompleted }
                    HStack(spacing: 6) {
                        // How far through them, at a glance.
                        OLProgressRing(value: Double(completed) / Double(children.count), lineWidth: 3)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        Text("\(completed) of \(children.count)")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .accessibilityIdentifier("detail.subtaskCount")
                    }
                }
            } content: {
                VStack(spacing: 0) {
                    ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                        PhoneTaskRow(task: child, context: .list, separator: index == 0 ? .none : .task(nested: false),
                                     showsCompletion: false)
                            .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                    }
                    if !task.isCompleted {
                        addSubtaskRow(separator: children.isEmpty ? .none : .task(nested: false))
                    }
                }
                .olCard()
            }
        } else if !task.isCompleted {
            Button(action: startSubtask) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 15, weight: .semibold))
                    Text("Add subtask")
                    Spacer(minLength: 0)
                }
                .font(OLFont.groupHeader)
                .foregroundStyle(OL.accentText)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle(scale: 0.98))
            .padding(.top, 12)
            .accessibilityIdentifier("detail.addSubtaskStart")
        }
    }

    private func addSubtaskRow(separator: OLSeparator) -> some View {
        let text = newSubtask.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(spacing: 14) {
            Image(systemName: "plus")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(focus == .subtask ? OL.accentText : OL.muted)
                .frame(width: 22, height: 22)
            TextField("Add a subtask", text: $newSubtask)
                .font(OLFont.rowTitle)
                .focused($focus, equals: .subtask)
                .submitLabel(.next)
                .onSubmit(submitSubtask)
                .accessibilityIdentifier("detail.addSubtask")
            if !text.isEmpty {
                Button(action: submitSubtask) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(OL.accentRing)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .contentShape(.hoverEffect, .circle)
                }
                .buttonStyle(OLPressStyle(scale: 0.9))
                .accessibilityLabel("Add subtask")
                .accessibilityIdentifier("detail.addSubtaskButton")
                .transition(style.reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .contentShape(.rect)
        .onTapGesture { focus = .subtask }
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
        .animation(style.fading(.snappy(duration: 0.2)), value: text.isEmpty)
    }

    /// Opens the field and gives it the keyboard once it's there; from the
    /// ⋯ menu, once the menu has closed, which would otherwise drop it.
    private func startSubtask() {
        addsSubtask = true
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if addsSubtask { focus = .subtask }
        }
    }

    /// Return: adds the subtask typed and keeps the field for the next; an
    /// empty one ends adding.
    private func submitSubtask() {
        if addSubtask() {
            focus = .subtask
        } else {
            newSubtask = ""
            focus = nil
            addsSubtask = false
        }
    }

    @discardableResult
    private func addSubtask() -> Bool {
        let text = newSubtask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        withAnimation(style.fading(.snappy(duration: 0.25))) {
            let child = env.store.insertChild(kind: .task, text: "", of: task, at: .last)
            env.store.setPlainText(child, text)
            env.store.save()
            newSubtask = ""
        }
        env.haptics.play(.soft)
        return true
    }

    // MARK: History

    /// The task's history, a step on: its first fact said here, so the card
    /// shows what the timeline holds before it's opened.
    private func history(now: Date) -> some View {
        let created = "Created \(NXFormat.moment(env.appDate(task.createdAt), now: now))"
        let detail = task.completedAt.map { "\(created) · Completed \(NXFormat.moment(env.appDate($0), now: now))" } ?? created
        return Button { env.navigator.open(.taskHistory(task.id)) } label: {
            HStack(spacing: 12) {
                OLTintTile("clock.arrow.circlepath", colour: nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text("History").font(OLFont.rowTitle).foregroundStyle(OL.ink)
                    Text(detail).font(OLFont.meta).foregroundStyle(OL.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(OLFont.meta.weight(.semibold))
                    .foregroundStyle(OL.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: OLMetrics.rowHeight)
            .olCard()
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle(scale: 0.98, hover: .lift))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.history")
    }

    // MARK: Bottom

    private func dock(done: Bool) -> some View {
        let working = env.calendar.activeSession?.taskID == task.id
        return OLActionDock(dropsLikeTheDock: true) {
            // Set apart by its place at the end, in ink rather than red (the
            // design DNA's destructive action).
            OLIconButton("trash", label: "Move to Trash", kind: .raised, size: .large, tint: OL.ink) {
                if env.actions.trash([task]) { env.navigator.closeTrashedPage(of: task.id) }
            }
            .accessibilityIdentifier("detail.trash")
            if done {
                Button { env.actions.toggle(task) } label: {
                    if dynamicTypeSize.isAccessibilitySize {
                        Text(env.actions.isClosing(task.id) ? "Undo" : "Reopen")
                    } else {
                        Label(env.actions.isClosing(task.id) ? "Undo" : "Reopen", systemImage: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(.ol(.neutral, size: .large, block: true))
            } else {
                Button {
                    if working || env.actions.startWork(task) { env.navigator.open(.working) }
                } label: {
                    if dynamicTypeSize.isAccessibilitySize {
                        Text(working ? "Open timer" : "Start working")
                    } else {
                        Label(working ? "Open timer" : "Start working", systemImage: working ? "timer" : "play.fill")
                    }
                }
                .buttonStyle(.ol(.primary, size: .large, block: true, glows: true))
                .accessibilityIdentifier("detail.start")
            }
        }
    }

    /// Opens the copy, with Undo in the tray to take it back to Trash.
    private func duplicate() {
        let copy = env.store.duplicateBlock(task)
        // A copy that failed comes back as the task itself; the notice says why.
        guard copy.id != task.id else { return env.haptics.play(.error) }
        env.store.save()
        env.haptics.play(.success)
        let navigator = env.navigator
        let actions = env.actions
        env.tray.show("Duplicated “\(task.displayTitle)”", icon: "plus.square.on.square", tone: .accent) {
            guard actions.trash([copy], label: "Took back the copy of “\(copy.displayTitle)”") else { return }
            if navigator.topRoute == .taskDetail(copy.id) { navigator.pop() }
        }
        navigator.open(.taskDetail(copy.id))
    }

    private var moreMenu: some View {
        Menu {
            if !task.isCompleted {
                Button("Add subtask", systemImage: "text.badge.plus", action: startSubtask)
            }
            Button("Task history", systemImage: "clock.arrow.circlepath") { env.navigator.open(.taskHistory(task.id)) }
            Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
            if let libraryID = env.libraryID {
                Button("Copy link", systemImage: "link") {
                    UIPasteboard.general.url = LocalLink(libraryID: libraryID, target: .task(task.id)).url()
                    env.tray.show("Copied a link to “\(task.displayTitle)”", icon: "link", tone: .neutral, seconds: 3)
                }
            }
            Divider()
            Button("Move to Trash", systemImage: "trash", role: .destructive) {
                if env.actions.trash([task]) { env.navigator.closeTrashedPage(of: task.id) }
            }
        } label: {
            // As large as the star beside it, up to its larger disc.
            let size = min(moreGlyph, 36)
            Image(systemName: "ellipsis")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(OL.ink)
                .frame(width: max(44, size + 20), height: max(44, size + 20))
                .contentShape(.circle)
        }
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel("More")
        .accessibilityIdentifier("detail.more")
    }

    // MARK: Drafts

    /// Everything typed and not yet saved, as the page goes: the title, the
    /// note, and a subtask left in its field.
    private func commitDrafts() {
        commitTitle()
        commitNote()
        addSubtask()
    }

    private func commitTitle() {
        guard let text = title.editedValue(normalize: { $0.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces) }), !text.isEmpty else { return }
        env.store.setText(text, for: task)
        title.reset(to: text)
    }

    private func commitNote() {
        guard let text = note.editedValue(normalize: { $0.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) })
        else { return }
        env.store.setNote(text, for: task)
        note.reset(to: text)
    }
}

/// The page's ground under Trash and Start working: clear 48 pt above the
/// bar's top, solid from 28 pt above it on down to the screen's edge, so
/// what scrolls under the bar fades out before it and nothing shows between
/// its buttons. The page's last card rests 56 pt above the bar, clear of it.
/// The solid part takes the taps that would otherwise reach a card hidden
/// under it; the fade lets them through to what it's over.
private struct DetailBarGround: View {
    /// How far the bar is drawn below its frame (`olDockDrop`).
    let drop: CGFloat

    private static let fade: CGFloat = 20
    private static let solidAbove: CGFloat = 28

    var body: some View {
        let page = OLSurfaceMode.utility.page
        VStack(spacing: 0) {
            // Short and eased, so what's at the fold is all but gone
            // before the solid part starts, not a half-line cut by it.
            LinearGradient(stops: [.init(color: page.opacity(0), location: 0),
                                   .init(color: page.opacity(0.6), location: 0.35),
                                   .init(color: page.opacity(0.92), location: 0.7),
                                   .init(color: page, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
                .allowsHitTesting(false)
            page
        }
        .padding(.top, drop - Self.fade - Self.solidAbove)
        .ignoresSafeArea(edges: .bottom)
        .accessibilityHidden(true)
    }
}

/// Contextual task actions revalidate live data before changing navigation or
/// Today membership, including after a parent or list changes through sync.
@MainActor
enum TaskDetailContext {
    static func parent(of task: Block, in store: Store) -> Block? {
        guard let parentID = task.parentID, let parent = store.block(id: parentID),
              parent.isTask, !parent.isDeleted, parent.trashID == nil else { return nil }
        var visited: Set<UUID> = [task.id]
        var ancestor: Block? = parent
        while let current = ancestor {
            guard visited.insert(current.id).inserted else { return nil }
            ancestor = current.parentID.flatMap { store.block(id: $0) }
        }
        return parent
    }

    static func openParent(of task: Block, in env: PhoneEnvironment) {
        guard let parent = parent(of: task, in: env.store) else { return }
        let route = PhoneRoute.taskDetail(parent.id)
        func parentPath(from original: [PhoneRoute]) -> [PhoneRoute] {
            if let index = original.firstIndex(of: route) { return Array(original.prefix(index + 1)) }
            var path = original
            // Going up from a directly opened child replaces that child. If
            // the parent was already below it, return to the existing page.
            if path.last == .taskDetail(task.id) { path.removeLast() }
            return path + [route]
        }
        let navigator = env.navigator
        if case .settings = navigator.sheet {
            navigator.settingsPath = parentPath(from: navigator.settingsPath)
        } else {
            navigator.setPath(parentPath(from: navigator.path(for: navigator.tab)), for: navigator.tab)
        }
    }

    static func setPlanned(_ planned: Bool, for task: Block, in env: PhoneEnvironment) {
        if planned {
            env.actions.addToToday(task)
        } else {
            env.actions.edit([task], "Removed “\(task.displayTitle)” from today", icon: "sun.max") {
                env.store.deselectForToday($0)
            }
        }
    }
}
