//
//  NextTaskDetails.swift
//  openlist
//
//  A task's details (MacTask): a card floating on the right of the page the
//  task is on, 460pt of white .92 glass with a rim and the raised shadow,
//  radius 24. A breadcrumb to the task's list and heading, Open in new
//  window, the task's menu and Close; the ring and the title, written in
//  place; its properties as chips with a + for the rest; the note; the
//  steps; the files; History; and the keys, Move to Trash and Focus.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Where the details are shown: the card beside the page, or a window of
/// their own (Open in new window).
enum NXDetailsPlace: String {
    case card = "details"
    case window

    /// What the date panel's anchors are named under, so the panel opens
    /// in the window its chip is in.
    var scope: String { rawValue }

    /// Before what shows in the main window (another task's details, the
    /// list, the Calendar, Focus): from a task's own window, the main window
    /// comes forward, opened again if it was closed.
    @MainActor
    static func showMain(from place: NXDetailsPlace, env: AppEnvironment) {
        if place == .window { env.openMainWindow() }
    }
}

extension NXDatePanelAnchor {
    /// One of the details' date chips: `part` is "date", "deadline" or
    /// "add" (the + offering a deadline).
    static func details(_ id: UUID, _ part: String = "date", in place: NXDetailsPlace = .card) -> String {
        "\(place.scope):\(part):\(id)"
    }

    /// Whether `anchor` hangs from a task's own window rather than the main one.
    static func isInTaskWindow(_ anchor: String) -> Bool { anchor.hasPrefix(NXDetailsPlace.window.scope + ":") }

    /// The task whose own window `anchor` hangs in; nil for the main window's.
    static func taskWindow(of anchor: String) -> UUID? {
        guard isInTaskWindow(anchor), let id = anchor.split(separator: ":").last else { return nil }
        return UUID(uuidString: String(id))
    }

    /// Whether a panel hanging from `anchor` shows in the window of the task
    /// `taskWindowID`, or with nil, in the main window: each window only its own.
    static func shows(_ anchor: String, inTaskWindowOf taskWindowID: UUID?) -> Bool {
        taskWindowID.map { taskWindow(of: anchor) == $0 } ?? !isInTaskWindow(anchor)
    }

    /// Whether `anchor` is one of the details' chips, in the card or a window.
    static func isInDetails(_ anchor: String) -> Bool {
        anchor.hasPrefix(NXDetailsPlace.card.scope + ":") || isInTaskWindow(anchor)
    }
}

extension NX {
    /// The details card's white .92 glass; the panels' near-black in dark mode.
    static let detailsCard = dynamicAlpha(light: (0xFFFFFF, 0.92), dark: (0x0E0F12, 0.92),
                                          increasedLight: (0xFFFFFF, 1), increasedDark: (0x16171B, 1))
    /// Its rim, `1px rgba(255,255,255,.95)`.
    static let detailsRim = dynamicAlpha(light: (0xFFFFFF, 0.95), dark: (0xFFFFFF, 0.08),
                                         increasedLight: (0x111214, 0.3), increasedDark: (0xFFFFFF, 0.3))
    /// Its raised shadow's soft part, `0 24px 60px rgba(30,30,60,.14)`.
    static let detailsShadow = dynamicAlpha(light: (0x1E1E3C, 0.14), dark: (0x000000, 0.6))
}

extension Workbench {
    /// A step can be opened from any ancestor's card, including a grandparent's.
    func inspectStep(_ id: UUID, from source: UUID) {
        let trail = navigator.openTaskID == source ? navigator.stepOrigins : []
        inspect(id)
        navigator.stepOrigins = trail + [source]
    }

    func backFromStep(_ id: UUID) {
        guard inspectedTaskID == id, let step = store.block(id: id), let listID = step.listID,
              step.parentID != nil else { return }
        let ancestors = BlockTree.ancestors(of: step, in: store.blocks(inList: listID)).filter(\.isTask)
        // A step moved or restored since it opened follows its current branch.
        let trail = navigator.stepOrigins.filter { origin in ancestors.contains { $0.id == origin } }
        guard let target = trail.last ?? ancestors.first?.id else { return }
        NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
        inspect(target)
        navigator.stepOrigins = Array(trail.dropLast())
    }

    /// The details' Open in new window, and Task ▸ Open in New Window
    /// (⇧⌘↩): the task in a window of its own, what was being typed in it
    /// saved first, and the card beside the page closed, its room the page's.
    func openInWindow(_ id: UUID) {
        guard let task = store.block(id: id), task.isTask, task.trashID == nil, let openTaskWindow else { return }
        NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
        openTaskWindow(id)
        if navigator.openTaskID == id { navigator.closeTask() }
    }
}

/// The card's size and place on the page (MacTask): 460pt of content inside
/// 24pt sides, 36pt below the window's top and above its foot, 44pt in from
/// its right, and 24pt clear of the page's rows, which end 52pt before their
/// own edge.
enum NXDetailsMetrics {
    /// Space inside the row highlight, beyond the aligned checkbox and deadline.
    static let stepInset: CGFloat = 9
    static let content: CGFloat = 460
    static let side: CGFloat = 24
    static let width: CGFloat = content + side * 2 + 2
    /// The narrowest the card gets in a narrow window.
    static let minimumWidth: CGFloat = 380
    static let vertical: CGFloat = NXShellMetrics.inset + 20
    static let trailing: CGFloat = NXShellMetrics.inset + 28
    /// How far the card reaches into the page's own trailing margin, so its
    /// rows end 24pt before it.
    static let overlap: CGFloat = NXShellMetrics.inset + NXShellMetrics.pageSide - 24

    /// The card's width in a page `room` wide: the design's, or less in a
    /// narrow window, leaving the page 380pt.
    static func width(room: CGFloat) -> CGFloat {
        guard room > 0 else { return width }
        return min(width, max(minimumWidth, room - trailing + overlap - 380))
    }

    /// What the card takes from the page's width.
    static func taken(room: CGFloat) -> CGFloat { width(room: room) + trailing - overlap }
}

/// The details card beside the page. It slides in from the trailing edge
/// (`NextMain`); moving to another task cross-fades what it shows while
/// the card stays where it is.
struct NXTaskDetailsCard: View {
    @Environment(\.nxPageRoom) private var room
    let task: Block

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        ZStack {
            NXTaskDetails(task: task, place: .card)
                .id(task.id)
                // Clear the old words first, without queuing a delayed
                // entrance on each arrow-key press.
                .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(NX.ease(90))))
        }
        .animation(NXMotion.fade, value: task.id)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .padding(.horizontal, NXDetailsMetrics.side)
        .frame(width: NXDetailsMetrics.width(room: room))
        .frame(maxHeight: .infinity)
        // What scrolls under the card's edge stays inside its corners; its
        // shadow, drawn behind, falls outside them.
        .clipShape(shape)
        .background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(NX.detailsCard)
                shape.strokeBorder(NX.detailsRim, lineWidth: 1)
            }
            .compositingGroup()
            .shadow(color: NX.edgeShadow, radius: 1, y: 1)
            .shadow(color: NX.detailsShadow, radius: 30, y: 24)
        }
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task details")
    }
}

/// One task's details, in the card or in a window of their own.
struct NXTaskDetails: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.openURL) private var openURL
    let task: Block
    let place: NXDetailsPlace
    @State private var title = SyncedTextDraft()
    @State private var note = SyncedTextDraft()
    @State private var clicks = NXTaskDetailsClicks()
    @State private var revealedStep: UUID?
    @State private var fields: NXTaskFields
    /// The field being written, as its text view reports it.
    @State private var focus: NXTaskText.Role?
    /// The note's `/` menu, while it's open.
    @State private var noteSlash: NXNoteSlash?
    /// The scrolling part's height, which History sits at the foot of.
    @State private var viewport: CGFloat = 0
    @State private var dropTargeted = false
    @State private var deferring = false
    @State private var showsCalendarHistory = false
    @State private var showsHandoff = false
    @State private var composing = false
    @State private var collapsedOffer: UUID?
    /// The chips' popover on show: labels, repeat, reminder or estimate.
    @State private var picker: NXDetailsPicker?

    init(task: Block, place: NXDetailsPlace = .card) {
        self.task = task
        self.place = place
        // Return on the page's open row writes the card's title, not a window's.
        _fields = State(initialValue: NXTaskFields(isCard: place == .card))
    }

    private var workbench: Workbench { env.workbench }

    /// A search hit or link that landed in this task's title or note.
    private var reveal: ContentReveal? {
        guard let request = env.navigator.contentReveal, request.taskID == task.id else { return nil }
        return request
    }
    private var readyRevealID: UUID? { env.navigator.isSearchOpen || place == .window ? nil : reveal?.id }

    var body: some View {
        if task.modelContext != nil, !task.isDeleted { details }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        titleRow
                            .id(ContentReveal.Anchor.taskTitle(task.id))
                        VStack(alignment: .leading, spacing: 10) {
                            NXDetailsChips(task: task, place: place, picker: $picker)
                            TaskReminderStatus(block: task, attentionOnly: true)
                            assistance
                        }
                        .padding(.top, -6)
                        // An empty note asks for nothing while an agent has the task.
                        if !(task.note.isEmpty && env.handoffs.item(of: task) != nil) {
                            noteBox
                                .id(ContentReveal.Anchor.taskNote(task.id))
                                // Its slash menu draws over what's under it.
                                .zIndex(1)
                        }
                        NXHandoffDetails(task: task)
                        NXDetailsSteps(task: task, place: place, revealedStep: $revealedStep,
                                       canSuggest: !showingComposer && !env.handoffs.hasDraft(task.id))
                        NXDetailsFiles(task: task)
                        Spacer(minLength: 0)
                        NXDetailsHistory(task: task)
                    }
                    .padding(.top, 20)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, minHeight: viewport, alignment: .topLeading)
                    // Keep the step highlights inside the scroll view's clip, with the text aligned to the header.
                    .padding(.horizontal, NXDetailsMetrics.stepInset)
                }
                .swipeActionsContainer()
                .scrollIndicators(.automatic)
                .scrollClipDisabled(false)
                .padding(.horizontal, -NXDetailsMetrics.stepInset)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { viewport = $0 }
                .task(id: readyRevealID) {
                    // A match brings its field into view.
                    guard readyRevealID != nil, let reveal, !reveal.query.isEmpty else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(reveal.field == .note ? ContentReveal.Anchor.taskNote(task.id)
                                                         : ContentReveal.Anchor.taskTitle(task.id),
                                   anchor: reveal.field == .note ? .center : .top)
                }
            }
            if let handoff = env.handoffs.item(of: task) {
                NXHandoffFooter(task: task, handoff: handoff).id(handoff.id)
                    .disabled(workbench.closing[task.id] != nil)
                    .opacity(workbench.closing[task.id] != nil ? 0.4 : 1)
                    .animation(NXMotion.fade, value: workbench.closing[task.id] != nil)
            } else if let job = env.chatGPT.handoffs[task.id], job.dot != nil,
                      DotInbox(connection: env.chatGPT).canUpdate(job) {
                HStack(spacing: 8) {
                    NXDotMessage(job: job, inspector: place == .card).id(job.id)
                    if ReviewSession.identifier == nil, env.dotPickupMode.canSend {
                        switch DotInbox(connection: env.chatGPT).pickup(for: job) {
                        case .retry: NXDotRetry(job: job)
                        case .prompt: NXDotPickup(job: job, compact: true)
                        case .details, nil: EmptyView()
                        }
                    }
                    if job.inProgress { NXHandoffButton(title: "Details", action: openHandoff) }
                }
                .padding(.top, 12)
                .overlay(alignment: .top) { NXHairline(NX.border) }
                .disabled(workbench.closing[task.id] != nil)
            } else {
                footer
            }
        }
        .background(NXTaskDetailsMark(role: .panel, clicks: clicks))
        // Files dropped anywhere on the details are kept with the task.
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            NXTaskFiles(workbench: workbench).drop(providers, on: task.id)
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(NX.dropRing, lineWidth: 1)
                    .background(NX.ink(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .allowsHitTesting(false)
            }
        }
        .sheet(isPresented: $showsCalendarHistory) { CalendarHistoryView(taskID: task.id).environment(env) }
        .sheet(isPresented: $showsHandoff) {
            TaskHandoffSheet(taskID: task.id).environment(env)
        }
        .modifier(HandoffAcknowledgement(connection: env.chatGPT, taskID: task.id,
                                         visible: place == .window || workbench.inspectedTaskID == task.id))
        .onChange(of: env.chatGPT.enabled) { _, enabled in
            if !enabled { composing = false }
        }
        .onChange(of: workbench.handoffRequest, initial: true) { _, id in
            if place == .card, id == task.id {
                workbench.handoffRequest = nil
                openHandoff()
            }
        }
        .onAppear {
            load()
            let env = env
            // The note's `/` menu takes its own clicks, as the cards do.
            clicks.install { env.navigator.isSearchOpen || noteSlash != nil }
            if place == .card {
                let workbench = env.workbench
                clicks.onKeys = { inside in if workbench.detailsHaveKeys != inside { workbench.detailsHaveKeys = inside } }
                clicks.onSwipeBack = { [id = task.id] in workbench.backFromStep(id) }
                clicks.canSwipeBack = { revealedStep == nil && picker == nil && !showsCalendarHistory }
            }
            takeNoteRequest()
            adoptRequestedPicker()
        }
        .onChange(of: workbench.noteWritingRequest) { _, _ in takeNoteRequest() }
        .onChange(of: env.requestedPicker) { _, _ in adoptRequestedPicker() }
        .onChange(of: task.text) { _, _ in title.receive(Self.title(of: task)) }
        .onChange(of: task.note) { _, _ in note.receive(task.note) }
        .onChange(of: focus) { old, new in
            // Task ▸ Open Details stands down while the note is written,
            // leaving ⌘↩ to finish it.
            if place == .card { workbench.isWritingDetailsNote = new == .note }
            if old == .title { commitTitle() }
            if old == .note { commitNote() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .commitPendingEditorDrafts)) { _ in
            commitTitle()
            commitNote()
        }
        .onDisappear {
            // Another task's details, or none: what was typed is saved first.
            commitTitle()
            commitNote()
            clicks.uninstall()
            // Closed, rather than moved on to another task's, whose own
            // view now says what it has.
            if place == .card, workbench.inspectedTaskID == nil {
                workbench.isWritingDetailsNote = false
                workbench.detailsHaveKeys = false
            }
        }
    }

    // MARK: Drafts

    private func load() {
        title.reset(to: Self.title(of: task))
        note.reset(to: task.note)
    }

    /// The title as written, on one line, so an untitled task shows the
    /// field's placeholder rather than the "Untitled" it goes by elsewhere.
    private static func title(of task: Block) -> String { singleLine(task.text) }

    private static func singleLine(_ text: String) -> String {
        NXTaskTextView.oneLine(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The task the drafts belong to, in Trash too, so what was typed goes
    /// there with it and comes back on Undo or Restore.
    private var draftTarget: Block? {
        guard let block = env.store.blockIncludingTrash(id: task.id), block.modelContext != nil else { return nil }
        return block
    }

    /// Writes only what was typed, as one Undo step with a Changes entry.
    private func commitTitle() {
        guard let target = draftTarget else { return }
        if let edited = title.editedValue(normalize: Self.singleLine), !edited.isEmpty, edited != Self.title(of: target) {
            workbench.setTitle(edited, of: target)
        }
        title.reset(to: Self.title(of: target))
    }

    /// As the list document commits a note: trailing space goes.
    private func commitNote() {
        guard let target = draftTarget else { return }
        if let edited = note.editedValue(normalize: Workbench.committedNote), edited != target.note {
            workbench.setNote(edited, of: target)
        }
        note.reset(to: target.note)
    }

    /// ⇧↩, Edit Note or Add Note on this task: its note takes the keyboard,
    /// the caret at its end, once it's in the window.
    private func takeNoteRequest() {
        guard place == .card, let requested = workbench.noteWritingRequest, requested == task.id else { return }
        workbench.noteWritingRequest = nil
        let fields = fields
        DispatchQueue.main.async { fields.write(.note) }
    }

    /// ⇧⌘L opens the labels on the task on show.
    private func adoptRequestedPicker() {
        guard place == .card, env.requestedPicker == .labels else { return }
        env.requestedPicker = nil
        picker = .labels
    }

    private func focused(_ field: NXTaskText.Role, _ isFocused: Bool) {
        if isFocused { focus = field } else if focus == field { focus = nil }
    }

    // MARK: Header

    private var offersSignIn: Bool {
        env.chatGPT.offersTaskSignIn && env.store.canHandOff(task) && env.handoffs.allowsDraft(task)
    }

    private var showingComposer: Bool {
        guard env.chatGPT.handoffs[task.id] == nil, env.offersDraft(task) else { return false }
        if composing { return true }
        guard let entry = env.chatGPT.planner.entries[task.id] else { return false }
        return entry.id != collapsedOffer && entry.brief != nil
    }

    @ViewBuilder private var assistance: some View {
        if let job = env.chatGPT.handoffs[task.id] {
            Group {
                if case .questions = job.state, collapsedOffer != job.id, env.chatGPT.canDraft,
                   env.chatGPT.currentTask?(job.request) == true {
                    TaskHandoffSheet(taskID: task.id, inTask: { collapsedOffer = job.id }, commitTask: commitFields)
                        .id(job.id)
                } else if case .result(let review) = job.state {
                    NXTaskDraftResult(job: job, review: review, commit: commitFields, open: openHandoff).id(job.id)
                } else {
                    HandoffTicketRow(ticket: HandoffTicket(job), compact: true, open: openHandoff)
                }
            }
            .onAppear { composing = false }
        } else if composing, env.chatGPT.offersTaskSignIn || env.chatGPT.showWelcome {
            ChatGPTSettings(connection: env.chatGPT, closeTaskSignIn: { composing = false })
                .padding(.vertical, 10)
                .overlay(alignment: .top) { NXHairline(NX.border) }
                .overlay(alignment: .bottom) { NXHairline(NX.border) }
        } else if showingComposer {
            TaskHandoffSheet(taskID: task.id, inTask: {
                composing = false
                collapsedOffer = env.chatGPT.planner.entries[task.id]?.id
            }, commitTask: commitFields, usesTaskShortcuts: place == .card)
            .id(task.id)
        } else if let entry = env.chatGPT.planner.entries[task.id], entry.visibleInActivity {
            HandoffTicketRow(ticket: HandoffTicket(entry), compact: true, open: openHandoff)
        }
    }

    private func commitFields() {
        commitTitle()
        commitNote()
    }

    private func openHandoff() {
        commitFields()
        if let job = env.chatGPT.handoffs[task.id] {
            if case .questions = job.state, env.chatGPT.canDraft, env.chatGPT.currentTask?(job.request) == true {
                collapsedOffer = nil
            } else {
                showsHandoff = true
            }
        } else if env.offersDraft(task) || offersSignIn {
            collapsedOffer = nil
            composing = true
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            NXDetailsCrumb(task: task, place: place)
                .frame(maxWidth: .infinity, alignment: .leading)
            if place == .card {
                Button { workbench.openInWindow(task.id) } label: {
                    Image(systemName: "square.and.arrow.up").font(.system(size: NXGlyph.bar, weight: .medium))
                }
                .buttonStyle(NXIconButtonStyle())
                .help("Open in new window  ⇧⌘↩")
                .accessibilityLabel("Open in new window")
            }
            Menu {
                NXDetailsPlanningItems(task: task, place: place, deferring: $deferring, showsHistory: $showsCalendarHistory)
                if !composing, offersSignIn {
                    Button("Ask ChatGPT…", systemImage: "text.bubble", action: openHandoff)
                    .accessibilityIdentifier("detail.connect")
                }
                NXTaskMenu(ids: [task.id], surface: .details,
                    showMain: { [place, env] in NXDetailsPlace.showMain(from: place, env: env) })
            } label: {
                Image(systemName: "ellipsis").font(.system(size: NXGlyph.bar, weight: .medium))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle())
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
            // Defer Work… opens from the menu it was chosen in.
            .popover(isPresented: $deferring, arrowEdge: .bottom) { TaskDeferralPicker(block: task).environment(env) }
            if place == .card {
                Button { env.navigator.closeTask() } label: {
                    Image(systemName: "xmark").font(.system(size: NXGlyph.chip + 2, weight: .medium))
                }
                .buttonStyle(NXIconButtonStyle())
                .help("Close  esc")
                .accessibilityLabel("Close")
            }
        }
        .frame(height: 32)
    }

    // MARK: Title

    private var titleRow: some View {
        let workbench = workbench
        let closing = workbench.closing[task.id]
        let done = task.isCompleted || closing != nil
        let line = NXTaskTextView.metrics(.title).line
        return HStack(alignment: .top, spacing: 14) {
            NXCheckbox(filled: done, closing: closing, title: task.displayTitle, size: 24,
                       agent: env.handoffs.item(of: task), draft: env.handoffs.draft(of: task)) {
                // While an agent's on it, a click on its arc does nothing by accident.
                if env.handoffs.isAway(task.id) { return }
                workbench.toggle(task.id)
            }
            .help(done ? "Reopen  ⌘↵" : "Complete  ⌘↵")
            .padding(.top, max(0, (line - 24) / 2))
            NXTaskText(role: .title, text: $title.value, done: done, caretColor: env.settings.accent.editorColor,
                       fields: fields, onFocus: { focused(.title, $0) }, onSwitch: { fields.write(.note) })
                .background(NXTaskDetailsMark(role: .field, clicks: clicks))
                .animation(NXMotion.state(style), value: done)
        }
    }

    // MARK: Note

    private var noteBox: some View {
        NXTaskText(role: .note, text: $note.value, caretColor: env.settings.accent.editorColor, fields: fields,
                   onFocus: { focused(.note, $0) },
                   onSwitch: { fields.write(.title) },
                   openLink: { openURL($0) },
                   // A box ticked at rest is saved at once, a step of its own.
                   onCommit: { commitNote() },
                   onSlash: { noteSlash = $0 })
            .overlay(alignment: .topLeading) {
                if let noteSlash {
                    NXNoteSlashCard(slash: noteSlash, apply: { fields.applySlash($0) }, dismiss: { fields.closeSlash() })
                        .offset(x: noteSlash.line.minX - 6, y: noteSlash.line.maxY + 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NXTaskDetailsMark(role: .field, clicks: clicks))
    }

    // MARK: Footer

    private var footer: some View {
        let workbench = workbench
        let startable = !task.isCompleted && env.calendar.validWorkTask(WorkTaskReference(task)) != nil
        let scope: NXKeyHints.Window = place == .window ? .task(task.id) : .main
        let hints: [(NXKeyHints.Action, String, String)] = [
            (.complete, "⌘↵ complete", "Command Return completes"),
            (.date, "D date", "D changes the date"),
            (.trash, "⌫ delete", "Delete moves to Trash"),
        ]
        // A single handoff entry point. Once there is work to review, the
        // live row above takes its place.
        let occupied = env.chatGPT.handoffs[task.id] != nil || env.chatGPT.planner.entries[task.id]?.visibleInActivity == true
        let draft = !occupied && !composing && env.offersDraft(task)
        let coding = !occupied && !composing && env.handoffs.offers(task)
        let shown = Array(hints.filter { workbench.hints.shows($0.0, in: scope) }.prefix(draft || coding ? 1 : 3))
        let words = shown.map { $0.1 }.joined(separator: " · ")
        return HStack(spacing: 8) {
            Text(words)
                .contentTransition(.opacity)
                .animation(NXMotion.hover, value: words)
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(shown.map { $0.2 }.joined(separator: ", "))
                .accessibilityHidden(shown.isEmpty)
            Button {
                // What's being typed goes to Trash with the task, and comes
                // back on Undo; the trash is a step of its own.
                NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
                workbench.trash([task.id])
            } label: {
                Image(systemName: "trash").font(.system(size: NXGlyph.bar, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 36, radius: 12))
            .help("Move to Trash  ⌫")
            .accessibilityLabel("Move to Trash")
            if draft {
                HandoffButton {
                    if env.opensProjectChooser(task) { env.handoffs.choose([task.id], above: true) }
                    else { openHandoff() }
                }
            } else if coding { NXHandButton(task: task) }
            Button { startFocus() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill").font(.system(size: NXGlyph.sparkle))
                    Text("Focus").font(.system(size: NXType.body, weight: .semibold))
                }
                .foregroundStyle(NX.onPrimary)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(NX.primaryButton, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.lift))
            .disabled(!startable)
            .opacity(startable ? 1 : 0.4)
            .help(task.isCompleted ? "Reopen this task to focus on it" : "Start focus")
            .accessibilityLabel("Start focus")
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { NXHairline(NX.border) }
    }

    private func startFocus() {
        commitTitle()
        commitNote()
        NXDetailsPlace.showMain(from: place, env: env)
        workbench.openFocus(on: task.id)
    }
}

/// The task's list in its ring and colour, then the heading it's under and,
/// for a step, the task it's a step of: "Side projects › Lantern 0.9". The
/// list opens its page, the heading the page at the task, and the task above
/// its details.
struct NXDetailsCrumb: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let task: Block
    let place: NXDetailsPlace
    @Query private var blocks: [Block]

    init(task: Block, place: NXDetailsPlace) {
        self.task = task
        self.place = place
        _blocks = OutlineEditor.blocksQuery(for: DocumentContext(listID: task.listID ?? UUID()))
    }

    var body: some View {
        let list = library.list(task.listID) ?? env.store.list(id: task.listID)
        let (heading, parent) = Self.place(of: task, in: blocks)
        HStack(spacing: 6) {
            if let list {
                if list.isSystemInbox {
                    Image(systemName: NXListGlyph.inboxSymbol).font(.system(size: NXGlyph.chip, weight: .medium))
                        .foregroundStyle(NX.textSecondary)
                } else {
                    NXProgressRing(progress: library.progress(of: list.id), color: list.nxColor, size: 13)
                }
                part(list.displayTitle) { go(to: list) }
            }
            if let heading {
                separator
                part(heading.displayTitle) {
                    guard let list else { return }
                    go(to: list)
                    env.workbench.focusID = task.id
                }
            }
            if let parent {
                separator
                part(parent.displayTitle) {
                    NXDetailsPlace.showMain(from: place, env: env)
                    env.workbench.inspect(parent.id)
                }
            }
        }
        .font(.system(size: NXType.body))
        .foregroundStyle(NX.textSecondary)
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("In " + ([list?.displayTitle, heading?.displayTitle, parent?.displayTitle]
            .compactMap(\.self).joined(separator: ", ")))
    }

    private var separator: some View {
        Text("›").accessibilityHidden(true)
    }

    private func part(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).truncationMode(.tail)
        }
        .buttonStyle(NXCrumbButtonStyle())
    }

    private func go(to list: TaskList) {
        NXDetailsPlace.showMain(from: place, env: env)
        env.workbench.go(env.workbench.route(for: list))
    }

    /// The heading whose section holds the task, and the task it's a step
    /// of, if any.
    static func place(of task: Block, in blocks: [Block]) -> (heading: Block?, parent: Block?) {
        let live = blocks.filter { $0.modelContext != nil && !$0.isDeleted }
        let byID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var parent: Block?
        var top = task
        var seen: Set<UUID> = [task.id]
        while let id = top.parentID, seen.insert(id).inserted, let next = byID[id] {
            if parent == nil, next.isTask { parent = next }
            top = next
        }
        let rows = BlockTree.flatten(live, respectCollapse: false)
        let heading = BlockTree.enclosingSections(of: top.id, in: rows).first.flatMap { byID[$0] }
        return (heading, parent)
    }
}

private struct NXCrumbButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(hovering || configuration.isPressed ? NX.ink : NX.textSecondary)
                .animation(NXMotion.hover, value: hovering)
                .nxPress(configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Pointer input

/// One deliberate two-finger right swipe. Ignore momentum and any gesture that
/// started as a vertical scroll or a left swipe to reveal a row action.
struct NXStepBackSwipe {
    private var travel: CGSize?

    mutating func update(phase: NSEvent.Phase, dx: CGFloat, dy: CGFloat) -> Bool {
        if phase.contains(.began) { travel = .zero }
        guard var delta = travel else { return false }
        delta.width += dx
        delta.height += dy
        if phase.contains(.cancelled) || delta.width < -5 || abs(delta.height) > max(6, delta.width * 0.6) {
            travel = nil
        } else if phase.contains(.ended) {
            travel = nil
            return delta.width >= 70
        } else {
            travel = delta
        }
        return false
    }
}

/// Ends the title's or note's editing when the mouse goes down off the field,
/// as a browser blurs an input on a click elsewhere. AppKit leaves a text field
/// first responder when a SwiftUI row, step, crumb or chip is clicked, so
/// the next key would type into the title, the next task's once the card
/// moves on, rather than act on the row. A click in the box drawn around a
/// field is in the field, as in a textarea's padding. While capture, search
/// or the palette is open, the clicks are its card's, drawn over the card.
/// A click on the card gives it the keys (D, ⌫ and ⌘↵ act on its task, D
/// opening the date panel from its chip); one elsewhere takes them back.
@MainActor
final class NXTaskDetailsClicks {
    private var monitor: Any?
    /// The card's own view, for its window and frame.
    weak var panel: NSView?
    /// The title's and the note box's areas, the padding around the text included.
    private let areas = NSHashTable<NSView>.weakObjects()
    /// Whether an overlay card covers the card.
    private var covered: () -> Bool = { false }
    /// Told when a click lands on the card, or off it.
    var onKeys: ((Bool) -> Void)?
    var onSwipeBack: (() -> Void)?
    var canSwipeBack: () -> Bool = { false }
    private var swipe = NXStepBackSwipe()

    func install(covered: @escaping () -> Bool) {
        self.covered = covered
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    func uninstall() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        onSwipeBack = nil
        canSwipeBack = { false }
        covered = { false }
    }

    fileprivate func mark(_ view: NSView, as role: NXTaskDetailsMark.Role) {
        switch role {
        case .panel: panel = view
        case .field: areas.add(view)
        }
    }

    /// A click on text or a scroller goes as AppKit sends it: in the field it
    /// places the caret, another field takes the keys, and scrolling leaves
    /// the edit be. One in the box around a field puts the caret there;
    /// anywhere else it ends the edit.
    private func handle(_ event: NSEvent) {
        if event.type == .scrollWheel {
            guard let panel, let window = panel.window, event.window === window, window.isKeyWindow,
                  event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, !event.phase.isEmpty,
                  Self.shownFrame(of: panel).contains(event.locationInWindow), !covered(), canSwipeBack() else {
                swipe = NXStepBackSwipe()
                return
            }
            if swipe.update(phase: event.phase, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY) {
                onSwipeBack?()
            }
            return
        }
        guard let window = panel?.window, event.window === window, !covered() else { return }
        let point = event.locationInWindow
        if let panel { onKeys?(panel.convert(panel.bounds, to: nil).contains(point)) }
        // Only what shows of a box counts, not the part scrolled under the bars.
        let area = areas.allObjects.lazy.filter { $0.window === window }
            .map { Self.shownFrame(of: $0) }.first { $0.contains(point) }
        guard area != nil || editedFrame(in: window) != nil else { return }
        if let hit = window.contentView?.hitTest(point),
           hit is NSScroller || sequence(first: hit, next: \.superview).contains(where: { $0 is NSText || $0 is NSTextField }) {
            return
        }
        if let area {
            // A right click there leaves things be, as a textarea keeps its focus.
            guard event.type == .leftMouseDown, let field = field(in: area, window: window) else { return }
            if !isEditing(field, in: window) { window.makeFirstResponder(field) }
            placeCaret(near: point, in: window)
        } else {
            window.makeFirstResponder(nil)
        }
    }

    /// Where the field being edited is in the window, when it's the card's.
    private func editedFrame(in window: NSWindow) -> CGRect? {
        guard let panel, let editor = window.firstResponder as? NSText else { return nil }
        let field = editor.delegate as? NSView ?? editor
        let frame = Self.shownFrame(of: field)
        return panel.convert(panel.bounds, to: nil).contains(CGPoint(x: frame.midX, y: frame.midY)) ? frame : nil
    }

    private func isEditing(_ field: NSView, in window: NSWindow) -> Bool {
        guard let editor = window.firstResponder as? NSText else { return false }
        return (editor.delegate as? NSView ?? editor) === field
    }

    /// The editable field an area is drawn around: the one being edited, or
    /// the one found inside it.
    private func field(in area: CGRect, window: NSWindow) -> NSView? {
        if let editor = window.firstResponder as? NSText {
            let field = editor.delegate as? NSView ?? editor
            if area.contains(Self.center(of: field)) { return field }
        }
        return window.contentView.flatMap { Self.editableText(in: area, under: $0) }
    }

    private static func editableText(in area: CGRect, under view: NSView) -> NSView? {
        for subview in view.subviews where !subview.isHidden {
            if (subview as? NSTextField)?.isEditable == true || (subview as? NSTextView)?.isEditable == true,
               area.contains(center(of: subview)) {
                return subview
            }
            if let found = editableText(in: area, under: subview) { return found }
        }
        return nil
    }

    /// The caret at the place in the text nearest the click, as a textarea
    /// puts it for a click in its padding: below the last line, at its end.
    private func placeCaret(near point: CGPoint, in window: NSWindow) {
        guard let editor = window.firstResponder as? NSTextView else { return }
        let local = editor.convert(point, from: nil)
        let bounds = editor.bounds
        let clamped = CGPoint(x: min(max(local.x, bounds.minX), bounds.maxX),
                              y: min(max(local.y, bounds.minY), bounds.maxY))
        let length = (editor.string as NSString).length
        let index = editor.characterIndexForInsertion(at: clamped)
        editor.setSelectedRange(NSRange(location: index == NSNotFound ? length : min(index, length), length: 0))
    }

    /// What shows of `view`, in the window: only the part inside its bounds.
    private static func shownFrame(of view: NSView) -> CGRect {
        view.convert(view.visibleRect.intersection(view.bounds), to: nil)
    }

    private static func center(of view: NSView) -> CGPoint {
        let frame = view.convert(view.bounds, to: nil)
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}

/// Hands `NXTaskDetailsClicks` the card's view, or the area drawn around a
/// field, taking no clicks itself.
private struct NXTaskDetailsMark: NSViewRepresentable {
    enum Role { case panel, field }
    let role: Role
    let clicks: NXTaskDetailsClicks

    func makeNSView(context: Context) -> NSView {
        let view = MarkView()
        clicks.mark(view, as: role)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { clicks.mark(nsView, as: role) }

    private final class MarkView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
