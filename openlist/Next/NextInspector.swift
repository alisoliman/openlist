//
//  NextInspector.swift
//  openlist
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A task's ancestors in its list document, nearest first, looked up again
/// only when the chain changes, so typing in the task doesn't fetch them on
/// every keystroke.
@MainActor
private final class NXLineage {
    private var key: [UUID?] = []
    private var chain: [Block] = []

    func ancestors(of task: Block, store: Store) -> [Block] {
        let live = chain.allSatisfy { $0.modelContext != nil && !$0.isDeleted && $0.trashID == nil }
        // A chain that stopped short of the top, at a parent out of reach, is looked up again.
        let complete = (chain.last?.parentID ?? task.parentID) == nil
        if live, complete, key == Self.key(of: task, chain: chain) { return chain }
        var result: [Block] = []
        var seen: Set<UUID> = [task.id]
        var next = task.parentID
        while let id = next, seen.insert(id).inserted, let block = store.block(id: id) {
            result.append(block)
            next = block.parentID
        }
        chain = result
        key = Self.key(of: task, chain: result)
        return result
    }

    /// The task and each link's parent, read from the models without a fetch.
    private static func key(of task: Block, chain: [Block]) -> [UUID?] {
        [task.id, task.parentID] + chain.map(\.parentID)
    }
}

/// Ends the title's or note's editing when the mouse goes down off the field,
/// as a browser blurs an input on a click elsewhere. AppKit leaves a text field
/// first responder when a SwiftUI row, subtask, crumb or pill is clicked, so
/// the next key would type into the title, the next task's once the panel
/// moves on, rather than act on the row. A click in the box drawn around a
/// field is in the field, as in a textarea's padding. While capture, search
/// or the palette is open, the clicks are its card's, drawn over the panel.
@MainActor
private final class NXInspectorClicks {
    private var monitor: Any?
    /// The panel's own view, for its window and frame.
    weak var panel: NSView?
    /// The title's and the note box's areas, the padding around the text included.
    private let areas = NSHashTable<NSView>.weakObjects()
    /// Whether an overlay card covers the panel.
    private var covered: () -> Bool = { false }

    func install(covered: @escaping () -> Bool) {
        self.covered = covered
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    func uninstall() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    fileprivate func mark(_ view: NSView, as role: NXInspectorMark.Role) {
        switch role {
        case .panel: panel = view
        case .field: areas.add(view)
        }
    }

    /// Lets the field go at once, as the panel moves to another task.
    func endEditing() {
        guard let window = panel?.window, editedFrame(in: window) != nil else { return }
        window.makeFirstResponder(nil)
    }

    /// A click on text or a scroller goes as AppKit sends it: in the field it
    /// places the caret, another field takes the keys, and scrolling leaves
    /// the edit be. One in the box around a field puts the caret there;
    /// anywhere else it ends the edit.
    private func handle(_ event: NSEvent) {
        guard let window = panel?.window, event.window === window, !covered() else { return }
        let point = event.locationInWindow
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

    /// Where the field being edited is in the window, when it's the panel's.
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

    /// What shows of `view`, in the window. A view no longer clips to its
    /// bounds, so its visible rect can reach past them, over the whole
    /// scroll view it's in; only the part inside its bounds counts.
    private static func shownFrame(of view: NSView) -> CGRect {
        view.convert(view.visibleRect.intersection(view.bounds), to: nil)
    }

    private static func center(of view: NSView) -> CGPoint {
        let frame = view.convert(view.bounds, to: nil)
        return CGPoint(x: frame.midX, y: frame.midY)
    }
}

/// Hands `NXInspectorClicks` the panel's view, or the area drawn around a
/// field, taking no clicks itself.
private struct NXInspectorMark: NSViewRepresentable {
    enum Role { case panel, field }
    let role: Role
    let clicks: NXInspectorClicks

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

/// One task's details, as Superlist sets them: a slim bar, the title, one
/// quiet line of details, then the note as the task's body, its subtasks,
/// plan, files and activity. A 360pt panel that slides in from the right,
/// or, opened out, a page in the screen's place, in the column and margins
/// every screen reads in.
struct NextInspector: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.openURL) private var openURL
    /// The page's width with no details beside it.
    @Environment(\.nxPageRoom) private var pageRoom
    /// The narrowest the details get, giving the page its room in a narrow
    /// window, and the page's least beside them.
    static let width: CGFloat = 360
    /// The widest the page's note runs, so its lines stay comfortable to
    /// read; everything else on the page runs to the column's edge, as a
    /// screen's rows and controls do.
    static let noteMeasure: CGFloat = 720
    let task: Block
    /// Opened out over the main pane, in the screen's place.
    var isPage = false
    /// Drafts belong to `draftID`, which lags `task` until they are committed.
    @State private var title = SyncedTextDraft()
    @State private var note = SyncedTextDraft()
    @State private var draftID: UUID?
    /// The open popover, and the task it was opened on. The shell reuses this
    /// view for every task, so a popover never carries over to the next one.
    @State private var picker: (section: DetailPicker, taskID: UUID)?
    @State private var lineage = NXLineage()
    @State private var dropTargeted = false
    @State private var clicks = NXInspectorClicks()
    @State private var fields = NXInspectorFields()
    /// The field being written, as its text view reports it.
    @State private var focus: Field?
    /// Activity opens on request, and stays open from task to task while
    /// the panel does.
    @State private var showsActivity = false
    /// The page rises in as a screen does.
    @State private var appeared = false
    /// The note's `/` menu, while it's open.
    @State private var noteSlash: NXNoteSlash?

    typealias Field = NXInspectorText.Role

    private var workbench: Workbench { env.workbench }

    /// A search hit or link that landed in this task's title or note.
    private var reveal: ContentReveal? {
        guard let request = env.navigator.contentReveal, request.taskID == task.id else { return nil }
        return request
    }
    private var readyRevealID: UUID? { env.navigator.isSearchOpen ? nil : reveal?.id }

    var body: some View {
        VStack(spacing: 0) {
            if !isPage {
                topBar
                    .padding(.vertical, 9)
                    .padding(.horizontal, 12)
                    .overlay(alignment: .bottom) { NXHairline(NX.border) }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    // The page's 26/40/120, as `NXPage` pads every screen.
                    column {
                        content
                            .padding(.top, isPage ? 26 : 18)
                            .padding(.bottom, isPage ? 120 : 24)
                    }
                    .offset(y: isPage && !appeared ? 6 : 0)
                    .opacity(isPage && !appeared ? 0 : 1)
                }
                .scrollIndicators(.automatic)
                .task(id: readyRevealID) {
                    // A reminder, a link or a search hit opens the task as
                    // the design's search does, its row keeping the focus
                    // for the keys; a match only brings its field into view.
                    guard readyRevealID != nil, let reveal, !reveal.query.isEmpty else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    if reveal.field == .note {
                        proxy.scrollTo(ContentReveal.Anchor.taskNote(task.id), anchor: .center)
                    } else {
                        proxy.scrollTo(ContentReveal.Anchor.taskTitle(task.id), anchor: .top)
                    }
                }
            }

            column { footer }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { NXHairline(NX.border) }
        }
        .frame(width: isPage ? nil : panelWidth)
        .frame(maxWidth: isPage ? .infinity : nil, maxHeight: .infinity)
        // The page is the paper the screen was on.
        .background(isPage ? NX.paper : NX.inspector)
        .background(NXInspectorMark(role: .panel, clicks: clicks))
        // Files dropped anywhere on the panel are kept with the task.
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            NXTaskFiles(workbench: env.workbench).drop(providers, on: task.id)
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(NX.dropRing, lineWidth: 1)
                    .background(NX.ink(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        // Docked beside the page, it's divided from it rather than floating
        // over it, by an edge that drags to resize it.
        .overlay(alignment: .leading) {
            if !isPage {
                NXHairline(NX.border, axis: .vertical)
                NXDetailsResizeEdge()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear {
            load()
            adoptRequestedPicker()
            let env = env
            // The note's `/` menu takes its own clicks, as the cards do.
            clicks.install { env.workbench.captureOpen || env.navigator.isSearchOpen || env.navigator.isCommandPaletteOpen
                || noteSlash != nil }
            if isPage { withAnimation(style.ease(260)) { appeared = true } }
            takeNoteRequest()
        }
        .onChange(of: task.id) { _, _ in
            // The shell reuses this view for every task. A field being edited
            // lets go first, as a browser blurs it, so the caret doesn't
            // follow to the next task and the keys act on the row; then the
            // old task's drafts are saved before the new one's load.
            clicks.endEditing()
            focus = nil
            commitTitle()
            commitNote()
            if picker?.taskID != task.id { picker = nil }
            load()
            takeNoteRequest()
        }
        .onChange(of: workbench.noteWritingRequest) { _, _ in takeNoteRequest() }
        .onChange(of: task.text) { _, _ in title.receive(Self.title(of: task)) }
        .onChange(of: task.note) { _, _ in note.receive(task.note) }
        .onChange(of: focus) { old, new in
            // Task ▸ Open Details stands down while the note is written,
            // leaving ⌘↩ to finish it.
            workbench.isWritingInspectorNote = new == .note
            if old == .title { commitTitle() }
            if old == .note { commitNote() }
        }
        .onChange(of: env.requestedPicker) { _, _ in adoptRequestedPicker() }
        .onReceive(NotificationCenter.default.publisher(for: .commitPendingEditorDrafts)) { _ in
            commitTitle()
            commitNote()
        }
        .onDisappear {
            commitTitle()
            commitNote()
            clicks.uninstall()
            workbench.isWritingInspectorNote = false
        }
    }

    /// The width the details were dragged to, as far as the window has room
    /// for: a narrow window keeps the page 360pt beside them, down to the
    /// details' own 360.
    private var panelWidth: CGFloat {
        min(workbench.detailsWidth, max(Self.width, pageRoom - Self.width))
    }

    /// The page sets its parts in the column and margins every screen has
    /// (`NXPage`), so it opens where the screen's own header was; the panel,
    /// in its own 24pt margins.
    @ViewBuilder private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if isPage {
            NXReadingColumnView(measure: NXPageMeasure.reading + 80) {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 40)
            }
        } else {
            content().padding(.horizontal, 24)
        }
    }

    /// The details, then the note under a hairline as the task's body, then
    /// the sections.
    private var content: some View {
        let ancestors = lineage.ancestors(of: task, store: env.store)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: isPage ? 12 : 10) {
                if let parent = ancestors.first(where: \.isTask) {
                    NXInspectorParentCrumb(parent: parent)
                        .id(parent.id)
                }
                titleRow
                    .id(ContentReveal.Anchor.taskTitle(task.id))
                detailsLine
                TaskReminderStatus(block: task, attentionOnly: true)
            }
            NXHairline(NX.border)
                .padding(.top, isPage ? 20 : 16)
            // The note and every section after it share one column: on the
            // page, the note's reading measure, so their rules, toggles and
            // text line up.
            VStack(alignment: .leading, spacing: 0) {
                noteBox
                    .id(ContentReveal.Anchor.taskNote(task.id))
                    .padding(.top, isPage ? 16 : 12)
                    // Its `/` menu draws over the sections under it.
                    .zIndex(1)
                VStack(alignment: .leading, spacing: 28) {
                    // As the design: not two levels down.
                    if ancestors.count < OutlinePolicy.maximumDepth {
                        NXInspectorSubtasks(task: task, showsEmpty: offersSubtasks)
                            .id(task.id)
                    }
                    // Its slider, popover, sheet and expansion belong to one task.
                    NXInspectorPlan(task: task, isPage: isPage)
                        .id(task.id)
                    NXInspectorFiles(task: task)
                    activity
                }
                .padding(.top, 24)
            }
            .frame(maxWidth: isPage ? Self.noteMeasure : .infinity, alignment: .leading)
        }
    }

    /// Whether Subtasks shows before the task has any. The design's Inbox has
    /// no document, so its tasks get none; here they nest in the Inbox's
    /// document, so they do while the Inbox shows as one.
    private var offersSubtasks: Bool {
        guard library.isInbox(task) else { return true }
        return env.navigator.inboxListID.map { env.navigator.listViewMode(for: $0) == .document } ?? false
    }

    private func load() {
        draftID = task.id
        title.reset(to: Self.title(of: task))
        note.reset(to: task.note)
    }

    /// The title as written, so an untitled task shows the field's placeholder, as
    /// the design shows its text, rather than the "Untitled" it goes by elsewhere.
    /// On one line, as the title is written.
    private static func title(of task: Block) -> String {
        singleLine(task.text)
    }

    /// A title as it's kept: one line, as a list document line is, each break
    /// a space, and trimmed.
    private static func singleLine(_ text: String) -> String {
        NXInspectorTextView.oneLine(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The task the drafts were loaded from. Unlike `store.block(id:)` this
    /// also finds it in Trash, so when a menu or shortcut trashes the open
    /// task, what was typed goes with it and comes back on Undo or Restore.
    private var draftTarget: Block? {
        guard let block = env.store.blockIncludingTrash(id: draftID), block.modelContext != nil else { return nil }
        return block
    }

    /// Writes only what the user typed, to the task the draft was loaded
    /// from, as one Undo step with a Changes entry.
    private func commitTitle() {
        guard let target = draftTarget else { return }
        if let edited = title.editedValue(normalize: Self.singleLine),
           !edited.isEmpty, edited != Self.title(of: target) {
            workbench.setTitle(edited, of: target)
        }
        title.reset(to: Self.title(of: target))
    }

    /// As the list document commits a note: trailing space goes, and an
    /// emptied note closes there too.
    private func commitNote() {
        guard let target = draftTarget else { return }
        if let edited = note.editedValue(normalize: Workbench.committedNote), edited != target.note {
            workbench.setNote(edited, of: target)
        }
        note.reset(to: target.note)
    }

    /// ⇧↩, Edit Note or Add Note on this task: its note takes the keyboard,
    /// the caret at its end, once the note is in the window.
    private func takeNoteRequest() {
        guard let requested = workbench.noteWritingRequest, requested == task.id else { return }
        workbench.noteWritingRequest = nil
        let fields = fields
        DispatchQueue.main.async { fields.write(.note) }
    }

    /// ⇧⌘D and ⇧⌘L open their popover on the inspected task.
    private func adoptRequestedPicker() {
        guard let requested = env.requestedPicker else { return }
        env.requestedPicker = nil
        openPicker(requested)
    }

    // MARK: Bar

    /// The panel's slim bar, as Superlist's: close and Complete lead, the
    /// page and the task's menu trail.
    private var topBar: some View {
        HStack(spacing: 6) {
            closeButton
            completeButton
            Spacer(minLength: 6)
            pageButton
            moreMenu
        }
    }

    /// The page's, on its title's first line, as a screen's header keeps its
    /// controls at the trailing edge.
    private var pageControls: some View {
        HStack(spacing: 4) {
            completeButton
                .padding(.trailing, 4)
            pageButton
            moreMenu
            closeButton
        }
    }

    private var closeButton: some View {
        headerButton("xmark", label: "Hide Details", help: isPage ? "Hide Details (⌥⌘I)" : "Hide Details (Esc)") {
            env.navigator.closeTask()
        }
    }

    /// Opens the task out over the main pane, or puts it back; Esc puts it back too.
    private var pageButton: some View {
        headerButton(isPage ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                     label: isPage ? "Collapse Details" : "Expand Details",
                     help: isPage ? "Collapse Details (Esc)" : "Expand Details (⇧⌘↩)") {
            workbench.toggleTaskPage()
        }
    }

    /// The row's own menu, for everything the bar doesn't show.
    private var moreMenu: some View {
        Menu {
            NXTaskMenu(ids: [task.id])
        } label: {
            Image(systemName: "ellipsis").font(.system(size: NXType.callout, weight: .medium)).frame(width: 16, height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(Self.headerStyle)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More actions")
    }

    /// Complete, grey until the task is done, then a green tint: done is a
    /// status, and the title strikes through with it. Ticking it runs the
    /// rows' dwell, which a second click takes back.
    private var completeButton: some View {
        let done = task.isCompleted || workbench.closing[task.id] != nil
        return Button { workbench.toggle(task.id) } label: {
            HStack(spacing: 5) {
                Image(systemName: done ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.system(size: NXType.callout, weight: .medium))
                Text(done ? "Completed" : "Complete")
                    .font(.system(size: NXType.callout, weight: .medium))
            }
            .frame(height: 16)
        }
        .buttonStyle(NXHoverButtonStyle(hover: done ? NX.green.opacity(0.18) : NX.ink(0.08),
                                        rest: done ? NX.green.opacity(0.12) : NX.ink(0.05), radius: 7,
                                        padding: EdgeInsets(top: 4, leading: 7, bottom: 4, trailing: 9),
                                        foreground: done ? NX.greenText : NX.textSecondary,
                                        hoverForeground: done ? NX.greenText : NX.ink))
        .fixedSize()
        .help(done ? "Reopen (⌘D)" : "Mark as done (⌘D)")
        .accessibilityLabel(done ? "Reopen" : "Mark as done")
        .accessibilityValue(done ? "Completed" : "Open")
    }

    /// A symbol in the bar; as the design's close, only its fill shows on hover.
    private func headerButton(_ icon: String, label: String, help: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: NXType.callout, weight: .medium)).frame(width: 16, height: 16)
        }
        .buttonStyle(Self.headerStyle)
        .help(help)
        .accessibilityLabel(label)
    }

    private static let headerStyle = NXHoverButtonStyle(hover: NX.ink(0.06), radius: 6,
                                                        padding: EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4),
                                                        foreground: NX.ink(0.5), hoverForeground: NX.ink)

    // MARK: Title

    private var titleRow: some View {
        HStack(alignment: .top, spacing: 16) {
            // A task on its own is a title, in the serif as the Working
            // and triage cards set it: the serif's 26 in the panel, a screen
            // title's on the page, sans with serif titles off; grey and
            // struck through once done.
            NXInspectorText(role: .title, text: $title.value, done: task.isCompleted, large: isPage, serif: serifTitle,
                            caretColor: env.settings.accent.editorColor, fields: fields,
                            onFocus: { focused(.title, $0) },
                            onSwitch: { fields.write(.note) })
                .background(NXInspectorMark(role: .field, clicks: clicks))
            if isPage {
                // Centred on the title's 24pt-high first line.
                let line = NXInspectorTextView.metrics(.title, large: true, serif: serifTitle).line
                pageControls.padding(.top, max(0, (line - 24) / 2))
            }
        }
    }

    /// The title in the screens' serif, while they're set in it.
    private var serifTitle: Bool { style.serifTitles }

    // MARK: Details

    /// The task's details as one quiet line under its title, as Superlist
    /// sets them: each a grey symbol with its value, which opens its picker.
    /// One not set yet is the symbol alone, fainter, named under the
    /// pointer. Colour is kept for what it says: a late date, the
    /// priority's meter, the list's glyph, the labels' dots and the star,
    /// which shows only once the task has it.
    private var detailsLine: some View {
        let due = task.dueDate
        let late = due.map { !task.isCompleted && NXFormat.dayOffset($0) < 0 } ?? false
        // The due day and time are one pill, the time with the clock, as a
        // row's chip. The bell is a reminder's alone: a timed task with no
        // reminder of its own reminds you at the due time, which it says
        // rather than repeating the time.
        let reminderText = task.reminderAt.map { NXFormat.dueAndClock($0) }
        let atDueTime = reminderText == nil && ReminderPicker.dueTimeReminder(of: task) != nil
        let dueText = due.map { task.includesTime ? "\(NXFormat.dueLabel($0)), \(NXFormat.clock($0))" : NXFormat.dueLabel($0) }
        let bellText = reminderText ?? (atDueTime ? "At due time" : nil)
        let labels = library.labels.filter { task.labelIDs.contains($0.id) }
        // Only what's set shows; the rest waits behind one +.
        // A done task's date doesn't change (the date panel's rule): its
        // date reads as it was, and there's none to add.
        let schedulable = Workbench.isSchedulable(task)
        let unset = DetailPicker.addable.filter { detail in
            switch detail {
            case .due: due == nil && schedulable
            case .labels: labels.isEmpty
            case .repeatRule: task.recurrence == nil
            case .reminder: bellText == nil
            }
        }
        return NXFlow(spacing: 2) {
            if let dueText, schedulable {
                detailButton(icon: late ? "exclamationmark.circle" : task.includesTime ? "clock" : "calendar", value: dueText,
                             foreground: late ? NX.redText : nil,
                             help: "Date (⇧⌘D)", label: "Date \(dueText)") {
                    openPicker(.due)
                }
                // The 2030 date panel, as a row's date chip opens it.
                .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.inspector(task.id)))
            } else if let dueText {
                // Read only: the pill's words, nothing to press.
                HStack(spacing: 5) {
                    Image(systemName: task.includesTime ? "clock" : "calendar")
                        .font(.system(size: NXType.caption, weight: .medium))
                    Text(dueText).lineLimit(1)
                }
                .font(.system(size: NXType.callout, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .frame(height: 16)
                .padding(EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6))
                .help(Workbench.doneTaskSchedule)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Date \(dueText)")
                // Its state, said with hints off too.
                .accessibilityValue(Self.doneDateValue)
            }
            listMenu
            if !labels.isEmpty {
                Button { openPicker(.labels) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tag").font(.system(size: NXType.caption, weight: .medium))
                        ForEach(labels, id: \.id) { label in
                            HStack(spacing: 4) {
                                Circle().fill(label.nxColor).frame(width: 6, height: 6)
                                Text(label.name).lineLimit(1)
                            }
                        }
                    }
                    .font(.system(size: NXType.callout, weight: .medium))
                    .frame(height: 16)
                }
                .buttonStyle(Self.detailStyle(set: true))
                .help("Labels (⇧⌘L)")
                .accessibilityLabel("Labels: \(labels.map(\.name).joined(separator: ", "))")
                .popover(isPresented: pickerBinding(.labels), arrowEdge: .bottom) {
                    LabelPicker(block: task).id(task.id).environment(env)
                }
            }
            if let recurrence = task.recurrence {
                detailButton(icon: "repeat", value: recurrence.displayText, help: "Repeat",
                             label: "Repeats \(recurrence.displayText)") {
                    openPicker(.repeatRule)
                }
                .popover(isPresented: pickerBinding(.repeatRule), arrowEdge: .bottom) { schedulePopover(.repeatRule) }
            }
            if let bellText {
                detailButton(icon: "bell.fill", value: bellText, set: true,
                             help: atDueTime ? "Reminds you at the due time" : "Reminder",
                             label: atDueTime ? "Reminds you at the due time" : "Reminder \(bellText)") {
                    openPicker(.reminder)
                }
                .popover(isPresented: pickerBinding(.reminder), arrowEdge: .bottom) { schedulePopover(.reminder) }
            }
            if task.priority != .none { priorityMenu }
            // Only a starred task shows its star; ⋯ stars one.
            if task.isStarred {
                Button { workbench.star([task.id]) } label: {
                    Image(systemName: "star.fill")
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .foregroundStyle(NX.amber)
                        .frame(height: 16)
                }
                .buttonStyle(Self.detailStyle(set: true))
                .help("Unstar (F)")
                .accessibilityLabel("Starred")
                .accessibilityHint("Unstars the task")
            }
            if !unset.isEmpty || task.priority == .none { addMenu(unset) }
        }
        // The symbols line up with the title.
        .padding(.leading, -6)
    }

    /// The details not set yet, named, behind one +: each opens its picker
    /// from here, and priority's are in the menu itself.
    private func addMenu(_ unset: [DetailPicker]) -> some View {
        Menu {
            ForEach(unset, id: \.self) { detail in
                Button(Self.addTitle(detail)) {
                    // Once the menu has closed, so the popover can open.
                    DispatchQueue.main.async { openPicker(detail) }
                }
            }
            if task.priority == .none {
                Menu("Priority") {
                    ForEach([TaskPriority.high, .medium, .low], id: \.self) { option in
                        Button(Self.priorityTitle(option)) { workbench.setPriority(task.id, option) }
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: NXType.caption, weight: .semibold))
                .frame(height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(Self.detailStyle(set: false))
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Self.addHelp(unset, priority: task.priority == .none))
        .accessibilityLabel("Add a detail")
        // The pickers of what isn't set open from here, each on its own anchor.
        .background {
            ZStack {
                ForEach(unset, id: \.self) { detail in
                    Color.clear.popover(isPresented: pickerBinding(detail), arrowEdge: .bottom) {
                        if detail == .labels {
                            LabelPicker(block: task).id(task.id).environment(env)
                        } else {
                            schedulePopover(detail)
                        }
                    }
                }
            }
        }
    }

    /// What a done task's read-only date says to VoiceOver as its value.
    static let doneDateValue = "Done; " + Workbench.doneTaskSchedule.prefix(1).lowercased()
        + Workbench.doneTaskSchedule.dropFirst()

    /// The + menu's tooltip: what it offers, in its order, "Add a date,
    /// labels, a repeat, a reminder or a priority", without what it doesn't
    /// (a done task's date).
    static func addHelp(_ unset: [DetailPicker], priority: Bool) -> String {
        let names = unset.map { detail in
            switch detail {
            case .due: "a date"
            case .labels: "labels"
            case .repeatRule: "a repeat"
            case .reminder: "a reminder"
            }
        } + (priority ? ["a priority"] : [])
        guard let last = names.last else { return "Add a detail" }
        return "Add " + (names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " or " + last)
    }

    private static func addTitle(_ detail: DetailPicker) -> String {
        switch detail {
        case .due: "Due Date…"
        case .labels: "Labels…"
        case .repeatRule: "Repeat…"
        case .reminder: "Reminder…"
        }
    }

    /// The list, which moves the task to another.
    private var listMenu: some View {
        let list = library.list(task.listID)
        return Menu {
            ForEach(library.lists, id: \.id) { option in
                NXListMenuButton(list: option) { workbench.move([task.id], to: option.id, quiet: true) }
                    .disabled(option.id == task.listID)
            }
        } label: {
            HStack(spacing: 5) {
                if let list { NXListGlyph(list: list, size: 11) } else { Image(systemName: "tray").font(.system(size: NXType.caption, weight: .medium)) }
                Text(list?.displayTitle ?? "No list").lineLimit(1)
            }
            .font(.system(size: NXType.callout, weight: .medium))
            .frame(height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(Self.detailStyle(set: true))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Move to another list")
        .accessibilityLabel("List: \(list?.displayTitle ?? "No list")")
        .accessibilityHint("Moves the task to another list")
    }

    /// The priority's flag, as a row draws it, and its name; a menu of the four.
    private var priorityMenu: some View {
        let priority = task.priority
        return Menu {
            ForEach([TaskPriority.high, .medium, .low, .none], id: \.self) { option in
                Button { workbench.setPriority(task.id, option) } label: {
                    if option == priority {
                        Label(Self.priorityTitle(option), systemImage: "checkmark")
                    } else {
                        Text(Self.priorityTitle(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                // The rows' flag and the level's word, in the ink, as the
                // phone's PRIORITY field.
                Image(systemName: priority == .none ? "flag" : "flag.fill")
                    .font(.system(size: NXType.caption, weight: .medium))
                if priority != .none { Text(Self.priorityTitle(priority)) }
            }
            .font(.system(size: NXType.callout, weight: .medium))
            .frame(height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(Self.detailStyle(set: priority != .none, foreground: priority != .none ? NX.ink : nil))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Priority")
        .accessibilityLabel(priority == .none ? "Set a priority" : "\(Self.priorityTitle(priority)) priority")
    }

    /// One of the details: its symbol, and its value once it has one.
    private func detailButton(icon: String, value: String?, set: Bool = false, foreground: Color? = nil,
                              help: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: NXType.caption, weight: .medium))
                if let value { Text(value).lineLimit(1) }
            }
            .font(.system(size: NXType.callout, weight: .medium))
            .frame(height: 16)
        }
        .buttonStyle(Self.detailStyle(set: set || value != nil, foreground: foreground))
        .help(help)
        .accessibilityLabel(label)
    }

    /// Grey words on nothing, as Superlist's, that darken over a faint fill
    /// under the pointer; a detail not set yet is fainter still.
    private static func detailStyle(set: Bool, foreground: Color? = nil) -> NXHoverButtonStyle {
        NXHoverButtonStyle(hover: NX.ink(0.06), radius: 6, padding: EdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6),
                           foreground: foreground ?? (set ? NX.textTertiary : NX.textQuaternary),
                           hoverForeground: foreground ?? NX.ink)
    }

    private func openPicker(_ section: DetailPicker) {
        // A date changes in the 2030 date panel, hanging from the details' date.
        if section == .due {
            env.workbench.openDatePanel([task.id], anchor: NXDatePanelAnchor.inspector(task.id), hangsFromRow: false)
            return
        }
        picker = (section, task.id)
    }

    /// One popover per detail; the schedule ones each open the shared picker on their section.
    private func pickerBinding(_ section: DetailPicker) -> Binding<Bool> {
        Binding(get: { picker?.section == section && picker?.taskID == task.id },
                set: {
                    guard !$0, picker?.section == section else { return }
                    picker = nil
                })
    }

    private func schedulePopover(_ section: DetailPicker) -> some View {
        // Staged input belongs to the task the popover was opened on.
        TaskSchedulePicker(block: task, initialSection: section)
            .id(task.id)
            .environment(env)
    }

    static func priorityTitle(_ priority: TaskPriority) -> String {
        switch priority {
        case .none: "No priority"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    // MARK: Note & activity

    /// The title or note took the keyboard, or let it go.
    private func focused(_ field: Field, _ isFocused: Bool) {
        if isFocused { focus = field } else if focus == field { focus = nil }
    }

    /// The task's body, always there to read or start, set as a page's text
    /// rather than in a field: 400 13.5/1.6 in the reading ink, or the
    /// page's 14.5/1.65, with "Add a note…" while there's none. The room
    /// under it is the note's too, as a page's, so a click there writes.
    private var noteBox: some View {
        NXInspectorText(role: .note, text: $note.value, large: isPage, caretColor: env.settings.accent.editorColor,
                        fields: fields,
                        onFocus: { focused(.note, $0) },
                        onSwitch: { fields.write(.title) },
                        openLink: { openURL($0) },
                        // A box ticked at rest is saved at once, one step of its own.
                        onCommit: { commitNote() },
                        onSlash: { noteSlash = $0 })
            .overlay(alignment: .topLeading) {
                if let noteSlash {
                    NXNoteSlashCard(slash: noteSlash, apply: { fields.applySlash($0) }, dismiss: { fields.closeSlash() })
                        .offset(x: noteSlash.line.minX - 6, y: noteSlash.line.maxY + 6)
                }
            }
            .frame(maxWidth: isPage ? Self.noteMeasure : .infinity, minHeight: isPage ? 140 : 84, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A click anywhere in that room is in the note, as in a textarea.
            .background(NXInspectorMark(role: .field, clicks: clicks))
    }

    private var activity: some View {
        let captured = library.isInbox(task) ? "Inbox" : library.list(task.listID)?.displayTitle ?? "a list"
        // Newest first, like the log, with the capture always last.
        let entries = workbench.entries(for: task.id)
        return VStack(alignment: .leading, spacing: 0) {
            NXInspectorFold(title: "Activity", isExpanded: $showsActivity)
            if showsActivity {
                // Each row, the capture's too, plays the design's liftIn as it
                // appears: with the section, for another task or as a change
                // logs it. A row Undo takes back, or the last task's, goes at
                // once, as the design's does.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        activityRow(icon: entry.icon, text: entry.label, date: entry.at)
                            .modifier(NXLiftIn(animation: NX.ease(220)))
                            .transition(.identity)
                    }
                    activityRow(icon: "plus.circle", text: "Captured in \(captured)", date: task.createdAt)
                        .modifier(NXLiftIn(animation: NX.ease(220)))
                        .transition(.identity)
                        .id(task.id)
                    NXInspectorHistory(task: task)
                        .id(task.id)
                        .padding(.top, 6)
                }
                .padding(.top, 8)
                .transition(.opacity)
            }
        }
    }

    private func activityRow(icon: String, text: String, date: Date) -> some View {
        // 400 12/1.4, which sets the row's height, as in the design.
        let leading = NXType.callout * 1.4 - NX.lineHeight(NXType.callout)
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: icon).font(.system(size: NXType.callout, weight: .medium)).foregroundStyle(NX.ink(0.4)).frame(width: 14)
            Text(text).font(.system(size: NXType.callout)).lineSpacing(leading).foregroundStyle(NX.textSecondary)
                .padding(.vertical, leading / 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            // "just now" moves on while the panel stays open.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(NXFormat.relative(date, now: context.now)).font(.system(size: NXType.caption, weight: .medium)).foregroundStyle(NX.textQuaternary)
            }
        }
        .padding(.vertical, 5)
    }

    // MARK: Footer

    /// Trash and Attach as symbols, named under the pointer, and the one
    /// primary action, Start working.
    private var footer: some View {
        HStack(spacing: 2) {
            Button {
                // Save what is being typed first, so it goes to Trash, and
                // comes back on Undo, with the task and its subtasks: the
                // trash is a step of its own, which leaves the text alone.
                NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
                workbench.trash([task.id])
            } label: {
                Image(systemName: "trash").font(.system(size: NXType.callout, weight: .medium)).frame(width: 16, height: 16)
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.red.opacity(0.1), radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 7),
                                            foreground: NX.ink(0.5), hoverForeground: NX.redText))
            .help("Move to Trash")
            .accessibilityLabel("Move to Trash")
            Button { NXTaskFiles(workbench: workbench).choose(for: task) } label: {
                Image(systemName: "paperclip").font(.system(size: NXType.callout, weight: .medium)).frame(width: 16, height: 16)
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 7),
                                            foreground: NX.ink(0.5), hoverForeground: NX.ink))
            .help("Attach files")
            .accessibilityLabel("Attach files to task")
            Spacer(minLength: 8)
            startButton
        }
        // The symbols line up with the text above them.
        .padding(.leading, -7)
    }

    private var startButton: some View {
        // Work on this task, running or paused, reads "Working…" as the
        // design's does; Resume is the notch's.
        let working = workbench.workTask?.id == task.id
        return Button {
            if !working { workbench.startWork(task.id) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: working ? "timer" : "play.fill").font(.system(size: NXType.callout, weight: .medium))
                Text(working ? "Working…" : "Start Working").font(.system(size: NXType.callout, weight: .semibold))
            }
            .foregroundStyle(working ? NX.textTertiary : style.onAccent)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(working ? NX.ink(0.06) : style.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
        .disabled(task.isCompleted)
        // Why it's off, or does nothing, under the pointer.
        .help(task.isCompleted ? "Reopen this task to start working on it"
              : working ? "Working on this task. Pause or finish it in the toolbar." : "")
    }
}

/// The inspector's small toggle pills: a darker grey and ink words when on,
/// faint grey when off. As the design's, they have no hover; only choosing one
/// changes its fill.
struct NXInspectorPill<Label: View>: View {
    @Environment(\.nextStyle) private var style
    let isOn: Bool
    var padding = EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8)
    /// The label's line box, 12/1: the label is this tall, and text or a
    /// symbol running taller overflows it evenly, as CSS lays out line-height 1.
    /// A fixed box, not half-leading, as SF Symbols stand taller than the
    /// design's icons.
    var line: CGFloat = NXType.callout
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: NXType.callout, weight: .medium))
                .lineLimit(1)
                .frame(height: line)
                .padding(padding)
                .modifier(NXInspectorPillFade(isOn: isOn, on: (style.chosenText, style.chosenFill),
                                              off: (NX.textSecondary, NX.ink(0.05))))
                .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
    }
}

/// The design's pill `transition: background 140ms ease, color 140ms ease`:
/// the text's and the fill's colours fade, while the label, and the width it
/// takes, change at once, as CSS moves neither. The colours follow in a step
/// of their own, since an animation scoped to them wouldn't reach the text.
private struct NXInspectorPillFade: ViewModifier {
    let isOn: Bool
    let on: (text: Color, fill: Color)
    let off: (text: Color, fill: Color)
    /// The colours shown, `isOn`'s once it has changed.
    @State private var shown: Bool

    init(isOn: Bool, on: (text: Color, fill: Color), off: (text: Color, fill: Color)) {
        self.isOn = isOn
        self.on = on
        self.off = off
        _shown = State(initialValue: isOn)
    }

    func body(content: Content) -> some View {
        let colors = shown ? on : off
        content
            .foregroundStyle(colors.text)
            .background(colors.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onChange(of: isOn) { _, now in withAnimation(NX.ease(140)) { shown = now } }
    }
}

/// The details' leading edge, which drags to make them wider or narrower,
/// between 420 and 720pt, kept on this Mac.
private struct NXDetailsResizeEdge: View {
    @Environment(AppEnvironment.self) private var env
    /// The width the drag started from.
    @State private var start: CGFloat?

    var body: some View {
        Color.clear
            .frame(width: 9)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: .leading))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let workbench = env.workbench
                    let base = start ?? workbench.detailsWidth
                    if start == nil { start = base }
                    workbench.detailsWidth = Workbench.clampedDetailsWidth(base - drag.translation.width)
                }
                .onEnded { _ in start = nil })
            .offset(x: -4)
            .help("Drag to resize the details")
            .accessibilityHidden(true)
    }
}

extension DetailPicker {
    /// The inspector's details in the order its + menu offers them.
    static let addable: [DetailPicker] = [.due, .labels, .repeatRule, .reminder]
}
