//
//  TaskDetailScreen.swift
//  OpenlistiOS
//

import SwiftUI
import SwiftData
import UIKit

struct TaskDetailScreen: View {
    let taskID: UUID
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        if let task = env.store.block(id: taskID), task.isTask, task.trashID == nil {
            TaskDetailPage(task: task)
                // Its sync conflict, waiting, is offered as it shows.
                .olOffersSyncConflict(taskID: taskID)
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

/// The task as the design canvas draws it (`PhoneTask`): ‹ and ⋯ in glass
/// circles; its ring and 28 pt title; its properties as chips in wells (its
/// day, its list with its ring, its labels, where it came from, Flagged,
/// and + for another); its note; its steps, each with its ring, and Add a
/// step; and at the foot when it was made, Trash and ▶ for Focus.
struct TaskDetailPage: View {
    let task: Block
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.olStyle) private var style
    @Environment(\.olSidebarTopBar) private var sidebarTopBar
    @Environment(\.olFocusZoom) private var focusZoom
    @State private var title = SyncedTextDraft()
    @State private var note = SyncedTextDraft()
    @State private var newStep = ""
    /// The step field is up, from Add a step.
    private enum StepEntry { case inline, menu }
    @State private var stepEntry: StepEntry?
    private var addsStep: Bool { stepEntry != nil }
    @State private var revealedStep: UUID?
    @State private var expandedSteps: Set<UUID> = []
    @State private var sheet: DetailSheet?
    @State private var signInHeight: CGFloat = 240
    @FocusState private var focus: Field?

    private enum Field: Hashable { case title, note, step }

    enum DetailSheet: Hashable, Identifiable {
        case date, deadline, labels, planAt, handoff, connect
        case repeats(RepeatRemindSheet.Part)
        var id: Self { self }
    }

    var body: some View {
        let closing = env.actions.isClosing(task.id)
        let done = task.isCompleted || closing
        OLScreen(identifier: PhoneRoute.taskDetail(task.id).screenIdentifier) {
            topBar
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                header(done: done, closing: closing)
                TaskPropertyChips(task: task, now: env.now, open: { sheet = $0 })
                    .padding(.top, 18)
                    .padding(.horizontal, 4)
                parentLink
                if let job = env.chatGPT.handoffs[task.id] {
                    Group {
                        if !done, let review = job.stepsInTask(env.store) {
                            HandoffTaskChecklist(job: job, review: review, commit: finishEditing, open: openHandoff)
                                .id(job.id)
                        } else {
                            HandoffTicketRow(ticket: HandoffTicket(job), compact: true, open: openHandoff)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 16)
                } else if let entry = env.chatGPT.planner.entries[task.id], entry.visibleInActivity {
                    HandoffTicketRow(ticket: HandoffTicket(entry), compact: true, open: openHandoff)
                        .padding(.horizontal, 4)
                        .padding(.top, 16)
                }
                noteField
                    .padding(.top, 18)
                    .padding(.horizontal, 4)
                steps
                    .padding(.top, 20)
                    .padding(.horizontal, 4)
                // Keep Add a step in place. Only one source of suggestions
                // should be on screen, including while a title is checked.
                if env.chatGPT.handoffs[task.id] == nil, env.chatGPT.planner.entries[task.id] == nil {
                    TaskSuggestedSteps(task: task)
                }
            }
        }
        .swipeActionsContainer()
        // A pushed task can always go back. In a column only an open
        // subtask has a parent to return to. Don't interrupt text selection.
        .gesture(HorizontalTaskPan(changed: swipeBack,
                                   isEnabled: (!inColumn || task.parentID != nil) && revealedStep == nil && focus == nil,
                                   navigatesBack: true))
        // Its own foot in the dock's place.
        .environment(\.olDockRoom, 0)
        .safeAreaInset(edge: .bottom, spacing: 12) {
            if focus == nil {
                footer(done: done)
                    .transition(.opacity)
            }
        }
        .animation(style.fading(OLStyle.press), value: focus == nil)
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
        }
        .modifier(HandoffAcknowledgement(connection: env.chatGPT, taskID: task.id,
                                         visible: env.navigator.visibleRoute.taskID == task.id))
        // Somewhere else taking the screen takes this page's sheet with it.
        .onChange(of: env.navigator.arrivals) { sheet = nil }
        .onChange(of: env.navigator.handoffRequest, initial: true) { _, id in
            if id == task.id {
                env.navigator.handoffRequest = nil
                openHandoff()
            }
        }
        .onAppear {
            title.reset(to: task.text)
            note.reset(to: task.note)
        }
        .onChange(of: task.text) { _, text in title.receive(text) }
        .onChange(of: task.note) { _, text in note.receive(text) }
        .onChange(of: focus) { old, new in
            if old == .title { commitTitle() }
            if old == .note { commitNote() }
            // A tap elsewhere during menu dismissal wins over delayed focus.
            if stepEntry == .menu, new == .title || new == .note { stepEntry = nil }
            // Leaving the step field adds what's typed there, and ends adding.
            if old == .step, new != .step {
                addStep()
                stepEntry = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .commitPendingEditorDrafts)) { _ in commitDrafts() }
        .onDisappear { commitDrafts() }
    }

    @ViewBuilder private func sheetContent(_ sheet: DetailSheet) -> some View {
        switch sheet {
        // The date sheet (`PhoneSwipeDate`), as a row's date opens it, from
        // this page wherever it is (a tab, Focus, Settings, the iPad's
        // column): the chip's label rolls as the sheet goes. The deadline
        // opens it with its Deadline row on.
        case .date: PhoneDateSheet(request: DateSheetRequest(ids: [task.id]))
        case .deadline: PhoneDateSheet(request: DateSheetRequest(ids: [task.id], picksDeadline: true))
        case .labels: FlagLabelsSheet(task: task)
        case let .repeats(part): RepeatRemindSheet(task: task, part: part)
        case .planAt: PlanAtSheet(task: task)
        case .connect where !env.chatGPT.connected || env.chatGPT.showWelcome:
            ScrollView {
                ChatGPTSettings(connection: env.chatGPT, closeTaskSignIn: { self.sheet = nil })
                    .padding(22)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { signInHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(ceil(signInHeight))])
            .olSheet(grabber: false)
        case .handoff, .connect:
            TaskHandoffSheet(taskID: task.id)
        }
    }

    // MARK: Header

    /// The page in the iPad's task column, beside the page it was opened
    /// from: it closes with × rather than going back.
    private var inColumn: Bool { sidebarTopBar?.closesColumn == true }

    private func swipeBack(_ state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat) {
        guard state == .ended, translation >= TaskSwipeMotion.threshold,
              env.navigator.visibleRoute == .taskDetail(task.id), SwipeBack.suspensions.isEmpty else { return }
        // The iPad column replaces its parent. A pushed step has the previous page underneath.
        if inColumn {
            TaskDetailContext.openParent(of: task, in: env)
        } else {
            env.navigator.pop()
        }
    }

    private var topBar: some View {
        OLPageBar {
            if inColumn {
                // Marked as the page's way back, so the compact bar keeps × as
                // the page scrolls.
                OLRoundBackButton(env.backTitle(for: .taskDetail(task.id)), symbol: "xmark", label: "Close",
                                  identifier: "column.close") { env.navigator.closeTaskColumn() }
                    .keyboardShortcut(.cancelAction)
            } else {
                OLRoundBackButton(env.backTitle(for: .taskDetail(task.id))) { env.navigator.pop() }
                    .keyboardShortcut(.cancelAction)
            }
        } trailing: {
            // The title ends with Return, the note doesn't: Done is the way
            // out of either that the keyboard doesn't hide.
            if focus == .title || focus == .note {
                Button("Done") { focus = nil }
                    .buttonStyle(.olLink(strong: true))
            } else if env.chatGPT.connected, env.store.canHandOff(task), env.chatGPT.handoffs[task.id] == nil,
                   env.chatGPT.planner.entries[task.id]?.visibleInActivity != true {
                HandoffButton(open: openHandoff)
            }
            moreMenu
        }
    }

    private func header(done: Bool, closing: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            OLCheckbox(PhoneTaskRow.check(for: task, closing: closing, now: env.now, calendar: env.settings.calendar),
                       size: 26, title: task.displayTitle) { env.actions.toggle(task) }
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            titleField(done: done)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 22)
        .padding(.horizontal, 4)
    }

    private func titleField(done: Bool) -> some View {
        TextField("Task", text: $title.value, axis: .vertical)
            .font(.system(.title, weight: .bold))
            .fontWeight(legibilityWeight == .bold ? .heavy : .bold)
            .tracking(-0.6)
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

    /// Up to the parent, with how far through its steps it is, on a well.
    @ViewBuilder private var parentLink: some View {
        if let parent = TaskDetailContext.parent(of: task, in: env.store) {
            let siblings = library.subtasks(of: parent)
            let completed = siblings.count { $0.isCompleted || env.actions.isClosing($0.id) }
            Button { TaskDetailContext.openParent(of: task, in: env) } label: {
                OLWellChip("Step of \(parent.displayTitle) · \(completed)/\(siblings.count)", symbol: "arrow.turn.up.left")
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Step of \(parent.displayTitle), \(completed) of \(siblings.count) steps done")
            .accessibilityHint("Opens the task it's a step of.")
            .accessibilityIdentifier("detail.parent")
            .padding(.top, 10)
            .padding(.horizontal, 4)
        }
    }

    private var noteField: some View {
        TextField("Note", text: $note.value, prompt: Text("Add a note").foregroundStyle(OL.muted), axis: .vertical)
            .font(.callout)
            .lineSpacing(4)
            .foregroundStyle(OL.mutedStrong)
            .focused($focus, equals: .note)
            .accessibilityIdentifier("detail.note")
            .frame(minHeight: 44, alignment: .topLeading)
            .contentShape(.rect)
            .onTapGesture { focus = .note }
    }

    // MARK: Steps

    /// The task's steps under a hairline, each with its ring, and Add a step,
    /// which stays open for the next: Return adds one, an empty Return or
    /// leaving the field ends, and words left in it are added, not lost.
    /// Steps come and go without the page jumping; a tick lands as a row's.
    private var steps: some View {
        let outline = PhoneTaskOutline(library: library, listIDs: task.listID.map { [$0] } ?? [])
        let children = outline.children[task.id] ?? []
        let completed = children.count { $0.isCompleted || env.actions.isClosing($0.id) }
        let rows = outline.rows(for: children, expanded: expandedSteps, closing: env.actions.closing)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                if let parentID = row.task.parentID {
                    PhoneTaskDisclosureRow(taskTitle: row.task.displayTitle, separator: .none, progress: row.progress,
                                           isExpanded: row.isExpanded, identifier: "detail.disclosure.\(row.id)",
                                           toggle: row.progress == nil ? nil : { toggleSteps(row.id) }) {
                        TaskStepRow(step: row.task, parentID: parentID, revealedStep: $revealedStep)
                    }
                    .padding(.leading, OLMetrics.taskIndent(row.depth))
                    .transition(style.reduceMotion ? .opacity.animation(OLStyle.crossFade)
                                : .opacity.combined(with: .offset(y: -8)))
                }
            }
            if !task.isCompleted {
                addStepRow
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(OL.rowLine).frame(height: 1) }
        .animation(style.animation(OLStyle.snappy), value: rows.map(\.id))
        .onChange(of: rows.map(\.id)) { _, visible in
            if let revealedStep, !visible.contains(revealedStep) { self.revealedStep = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(children.isEmpty ? "Steps" : "Steps, \(completed) of \(children.count) done")
        .accessibilityIdentifier("detail.steps")
    }

    private func toggleSteps(_ id: UUID) {
        if !expandedSteps.insert(id).inserted { expandedSteps.remove(id) }
    }

    private var addStepRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(OL.muted)
                .frame(width: 20, height: 20)
            if addsStep {
                TextField("Add a step", text: $newStep, prompt: Text("Add a step").foregroundStyle(OL.muted))
                    .font(.callout)
                    .foregroundStyle(OL.ink)
                    .focused($focus, equals: .step)
                    .submitLabel(.next)
                    .onSubmit(submitStep)
                    .accessibilityIdentifier("detail.addSubtask")
                    .task(id: stepEntry) {
                        // Only the menu has to finish dismissing first.
                        // A direct tap can focus as soon as the field mounts.
                        if stepEntry == .menu {
                            try? await Task.sleep(for: .milliseconds(350))
                        }
                        guard !Task.isCancelled, addsStep else { return }
                        focus = .step
                    }
            } else {
                Text("Add a step")
                    .font(.callout)
                    .foregroundStyle(OL.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .onTapGesture(perform: startStep)
        .accessibilityElement(children: addsStep ? .contain : .ignore)
        .accessibilityLabel(addsStep ? "" : "Add a step")
        .accessibilityAddTraits(addsStep ? [] : .isButton)
        .accessibilityAction { startStep() }
        .accessibilityIdentifier(addsStep ? "" : "detail.addSubtaskStart")
    }

    private func startStep() {
        if addsStep { focus = .step }
        stepEntry = .inline
    }

    /// Return: adds the step typed and keeps the field for the next; an
    /// empty one ends adding.
    private func submitStep() {
        if addStep() {
            focus = .step
        } else {
            newStep = ""
            focus = nil
            stepEntry = nil
        }
    }

    @discardableResult
    private func addStep() -> Bool {
        let text = newStep.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        withAnimation(style.fading(OLStyle.snappy)) {
            let child = env.store.insertChild(kind: .task, text: "", of: task, at: .last)
            env.store.setPlainText(child, text)
            env.store.save()
            newStep = ""
        }
        env.haptics.play(.soft)
        return true
    }

    // MARK: Footer

    /// When it was made, Trash, and ▶, which opens Focus on it, zooming
    /// from the button.
    private func footer(done: Bool) -> some View {
        let working = env.calendar.activeSession?.taskID == task.id
        let reopen = env.actions.isClosing(task.id) ? "Undo" : "Reopen"
        let play = working ? "Back to focus" : "Start focus"
        return HStack(spacing: 10) {
            Text(Self.created(env.appDate(task.createdAt), now: env.now, calendar: env.settings.calendar))
                .font(OLFont.meta)
                .foregroundStyle(OL.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)
            OLWellCircle(symbol: "trash", label: "Move to Trash", identifier: "detail.trash") {
                env.haptics.play(.warning)
                if env.actions.trash([task]) { env.navigator.closeTrashedPage(of: task.id) }
            }
            // Completing inside Focus replaces Play with Undo. Keep the
            // same source view alive for the zoom back to this button.
            OLWellCircle(symbol: done ? "arrow.uturn.backward" : "play.fill", label: done ? reopen : play,
                         strong: true, identifier: done ? "detail.reopen" : "detail.start") {
                if done { env.actions.toggle(task) }
                else { startFocus(working: working) }
            }
            .olFocusSource("task-\(task.id)", zoom: focusZoom)
        }
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.top, 10)
        .background(alignment: .bottom) {
            // The page fades under the foot rather than ending at a line,
            // and is gone under its words however tall they grow.
            VStack(spacing: 0) {
                LinearGradient(colors: [OL.ground.opacity(0), OL.ground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 24)
                OL.ground
            }
            .padding(.top, -24)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func startFocus(working: Bool) {
        guard working || env.actions.startWork(task) else { return }
        env.navigator.focusSource = "task-\(task.id)"
        env.navigator.open(.working)
    }

    /// "Created today", "Created yesterday", "Created Tuesday" within the
    /// week, else "Created 3 December".
    static func created(_ date: Date, now: Date, calendar: Calendar) -> String {
        let offset = TaskWhen.dayOffset(from: now, to: date, calendar: calendar)
        func format(_ pattern: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = calendar.locale ?? .current
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate(pattern)
            return formatter.string(from: date)
        }
        switch offset {
        case 0: return "Created today"
        case -1: return "Created yesterday"
        case -6 ... -2: return "Created \(format("EEEE"))"
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return "Created \(format(sameYear ? "dMMMM" : "dMMMMyyyy"))"
        }
    }

    // MARK: More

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

    private func finishEditing() {
        focus = nil
        commitDrafts()
    }

    private func openHandoff() {
        finishEditing()
        sheet = .handoff
    }

    private var moreMenu: some View {
        let now = env.now
        let calendar = env.settings.calendar
        let planned = task.isPlanned(on: now, calendar: calendar)
        let plannable = env.actions.canAddToToday(task, hierarchy: library.hierarchy)
        let placed = !env.store.placements(taskID: task.id).filter { $0.occurrenceID == task.occurrenceID }.isEmpty
        return Menu {
            Section {
                if planned {
                    Button("Take off Today", systemImage: "sun.max") { TaskDetailContext.setPlanned(false, for: task, in: env) }
                } else if plannable {
                    Button("Plan for today", systemImage: "sun.max") { TaskDetailContext.setPlanned(true, for: task, in: env) }
                }
                if !task.isCompleted {
                    Button(placed ? "Move to another slot" : "Find a slot", systemImage: "calendar.badge.plus") {
                        env.actions.fit([task])
                    }
                    Button("Plan at a time…", systemImage: "clock") { sheet = .planAt }
                }
                if placed {
                    Button("Take off the calendar", systemImage: "calendar.badge.minus") { env.actions.unplace(task) }
                }
                // Snoozed while filing: back now, rather than on its day.
                if InboxPolicy.isSnoozed(task, now: now, calendar: calendar) {
                    Button("Stop snoozing", systemImage: "moon.zzz") {
                        env.actions.edit([task], "Stopped snoozing “\(task.displayTitle)”", icon: "moon.zzz") { task in
                            env.store.clearDeferral(task, now: now)
                        }
                    }
                }
            }
            Section {
                if !task.isCompleted {
                    Button("Add a step", systemImage: "text.badge.plus") { stepEntry = .menu }
                }
                if env.chatGPT.offersTaskSignIn, env.store.canHandOff(task) {
                    Button("Ask ChatGPT…", systemImage: "text.bubble") {
                        focus = nil
                        commitDrafts()
                        sheet = .connect
                    }
                }
                Button("Task history", systemImage: "clock.arrow.circlepath") { env.navigator.open(.taskHistory(task.id)) }
                Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
                if let libraryID = env.libraryID {
                    Button("Copy link", systemImage: "link") {
                        UIPasteboard.general.url = LocalLink(libraryID: libraryID, target: .task(task.id)).url()
                        env.tray.show("Copied a link to “\(task.displayTitle)”", icon: "link", tone: .neutral, seconds: 3)
                    }
                }
            }
            Button("Move to Trash", systemImage: "trash", role: .destructive) {
                if env.actions.trash([task]) { env.navigator.closeTrashedPage(of: task.id) }
            }
        } label: {
            OLRoundGlyph(symbol: "ellipsis")
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("More")
        .accessibilityIdentifier("detail.more")
    }

    // MARK: Drafts

    /// Everything typed and not yet saved, as the page goes: the title, the
    /// note, and a step left in its field.
    private func commitDrafts() {
        commitTitle()
        commitNote()
        addStep()
    }

    /// The task as it is saved now, in Trash too: the one held here can be
    /// from before another device moved it there, and saving that would bring
    /// it back.
    private var savedTask: Block? { env.store.blockIncludingTrash(id: task.id) }

    private func commitTitle() {
        guard title.value != title.original, let task = savedTask else { return }
        if let text = title.editedValue(normalize: { $0.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces) }), !text.isEmpty { env.store.setText(text, for: task) }
        // A title left blank, or a note with only spaces added, saves nothing.
        // It still ends the draft, which would stop following the task.
        title.reset(to: task.text)
    }

    private func commitNote() {
        guard note.value != note.original, let task = savedTask else { return }
        if let text = note.editedValue(normalize: { $0.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) }) {
            env.store.setNote(text, for: task)
        }
        note.reset(to: task.note)
    }
}

/// One of a task's steps (`PhoneTask`): its 20 pt ring, which ticks as a
/// row's does (the fill, the tick's spring, the dwell with Undo), and its
/// words, muted and struck through once done. The words open the step's
/// own page. A left swipe reveals Trash, or moves the step there in one swipe.
struct TaskStepRow: View {
    let step: Block
    let parentID: UUID
    @Binding var revealedStep: UUID?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    var body: some View {
        let closing = env.actions.isClosing(step.id)
        let done = step.isCompleted || closing
        HStack(spacing: 12) {
            OLCheckbox(done ? .done : .open, size: 20, title: step.displayTitle) { env.actions.toggle(step) }
            Button { env.navigator.open(.taskDetail(step.id)) } label: {
                Text(step.displayTitle)
                    .font(.callout)
                    .foregroundStyle(done ? OL.muted : OL.ink)
                    .strikethrough(done, color: OL.muted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .olTaskRowButton()
            .accessibilityHint("Opens the step")
        }
        .olTaskHighlight(false)
        // Keep the entire rounded hover inside the swipe action's clipped bounds.
        .padding(.horizontal, OLTaskRowMetrics.highlightOutset)
        .animation(style.fading(OLStyle.snappy), value: done)
        .contextMenu {
            Button("Move to Trash", systemImage: "trash", role: .destructive, action: trashStep)
        }
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: trashStep) {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Move to Trash")
        } onPresentationChanged: { shown in
            if shown { revealedStep = step.id }
            else if revealedStep == step.id { revealedStep = nil }
        }
        .padding(.horizontal, -OLTaskRowMetrics.highlightOutset)
    }

    private func trashStep() {
        if revealedStep == step.id { revealedStep = nil }
        guard step.parentID == parentID else { return }
        if env.actions.trash([step]) { env.haptics.play(.warning) }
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
