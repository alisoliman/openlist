//
//  NextDocument.swift
//  openlist
//
//  The list as the design's document: every line of it written in place,
//  over the outline engine, OutlineEditor.
//

import AppKit
import SwiftData
import SwiftUI

/// The document's task rows in order, for the page's J/K and ⌘A.
struct NXDocumentRowsKey: PreferenceKey {
    static let defaultValue: [UUID] = []
    static func reduce(value: inout [UUID], nextValue: () -> [UUID]) { value += nextValue() }
}

/// A list's lines, then the add row and the shortcut hints. Done top-level
/// tasks leave it for the Completed group the screen shows below.
struct NXDocumentOutline: View {
    @Environment(AppEnvironment.self) private var env
    let list: TaskList
    /// Draws only the tasks, as the list's Tasks presentation.
    var tasksOnly = false

    var body: some View {
        NXDocumentLines(list: list, tasksOnly: tasksOnly, env: env)
            // One engine per list, as the outline requires.
            .id(list.id)
    }
}

private struct NXDocumentLines: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Query private var fetched: [Block]
    @State private var editor: OutlineEditor
    @State private var contents = NXContentCache()
    /// The reveal whose line is lit, until it fades.
    @State private var litRevealID: UUID?
    /// Lines started from the composer at the end, where Return on a
    /// question asks Openlist instead.
    @State private var composer = NXComposerLines()
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    let tasksOnly: Bool

    init(list: TaskList, tasksOnly: Bool, env: AppEnvironment) {
        self.list = list
        self.tasksOnly = tasksOnly
        let document = DocumentContext(listID: list.id)
        // SwiftUI keeps the first editor for the view's lifetime and drops the
        // one built on each later init. Building one only assigns its inputs.
        _editor = State(initialValue: OutlineEditor(env: env, document: document, sorting: list.sorting))
        _fetched = OutlineEditor.blocksQuery(for: document)
    }

    var body: some View {
        let document = DocumentContext(listID: list.id)
        editor.configure(document: document, sorting: list.sorting, hooks: hooks)
        editor.tasksOnly = tasksOnly
        let blocks = fetched.filter { $0.modelContext != nil && !$0.isDeleted }
        let rows = editor.rowsToDraw(in: blocks)
        let workbench = env.workbench
        // The whole document, hidden lines too, for sections and progress.
        let everything = BlockTree.flatten(blocks, respectCollapse: false)
        let reveal = editor.reveal
        let card = Self.card(rows: rows, open: workbench.expandedTaskID)
        let context = NXLineContext(
            editor: editor,
            listID: list.id,
            focus: editor.focus,
            slashBlockID: editor.slash?.blockID,
            sections: BlockTree.sections(in: everything),
            progress: Self.progress(in: blocks, closing: Set(workbench.closing.keys)),
            contents: contents,
            drawnIDs: rows.map(\.id),
            reveal: reveal,
            readyRevealID: editor.readyRevealID,
            lightsReveal: reveal != nil && litRevealID == reveal?.id,
            tasksOnly: tasksOnly,
            roles: card.roles)

        return LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(rows) { row in
                if row.block.modelContext != nil, !row.block.isDeleted {
                    NXDocumentRow(row: row, context: context)
                        // The grip's drags land before, after or inside a line.
                        .modifier(BlockDragAndDrop(
                            row: row,
                            isEnabled: list.sorting == .manual,
                            holdsDrops: OutlinePolicy.holdsDrops(row),
                            accent: style.accent,
                            indicatorInset: 10,
                            radius: 9,
                            onMove: { ids, position in editor.move(ids, relativeTo: row, position: position) },
                            onDropText: { text, position in editor.dropText(text, on: row.block, position: position) }))
                        .id(row.id)
                }
            }
            // Openlist's answer to a question typed into the composer, above it.
            // The answer belongs to the page it was asked on; going elsewhere puts it away.
            if let asked = workbench.composerAsk.asked {
                NXAnswerCard(asked: asked, addInstead: {
                    workbench.composerAsk.dismiss()
                    addAsTask(asked.question)
                }, dismiss: { workbench.composerAsk.dismiss() })
                    .padding(.top, 10)
                    .padding(.horizontal, 6)
                    .transition(NXMotion.transition(.opacity.combined(with: .offset(y: 6)), style))
            }
            // The composer: a new line at the end, where "/" turns it into
            // anything and a question asks Openlist.
            NXDocumentAddRow(text: rows.isEmpty && !tasksOnly
                             ? "Start typing — # for a heading, / to turn a line into anything"
                             : AskOpenlist.isAvailable() ? "New task, or ask Openlist…" : "New task…") {
                composer.adding = true
                editor.appendTask()
                composer.adding = false
            }
            NXDocumentHints(tasksOnly: tasksOnly, shown: rows.isEmpty || editor.focus.blockID != nil)
        }
        .padding(.top, 24)
        .animation(NXMotion.state(style), value: workbench.composerAsk.isShown)
        // The open task's card: one raised white shape behind its lines.
        .backgroundPreferenceValue(NXListCardKey.self) { anchors in
            NXListCardBackground(anchors: anchors, depth: card.depth)
        }
        .animation(NXMotion.state(style), value: workbench.expandedTaskID)
        // A task's card closes once the focus goes to a line outside it.
        .onChange(of: workbench.focusID) { _, focus in
            guard let focus, workbench.expandedTaskID != nil, card.roles[focus] == nil,
                  rows.contains(where: { $0.id == focus }) else { return }
            workbench.expandedTaskID = nil
        }
        .overlayPreferenceValue(EditorTextBoundsKey.self) { anchors in
            NXSlashCard(editor: editor, anchors: anchors)
        }
        .modifier(OutlineEditorLifecycle(editor: editor, document: document,
                                         visibleIDs: rows.map(\.id), blockIDs: blocks.map(\.id)))
        .preference(key: NXDocumentRowsKey.self, value: rows.filter(\.block.isTask).map(\.id))
        .onAppear {
            workbench.document = editor
            // The inspector's Add subtask, once this list's document is on show.
            if let id = workbench.pendingSubtaskParentID, env.store.block(id: id)?.listID == list.id {
                workbench.pendingSubtaskParentID = nil
                editor.appendSubtask(to: id)
            }
        }
        .onDisappear { if workbench.document === editor { workbench.document = nil } }
        // N and ⌘N start the composer line, as a click on it does.
        .onChange(of: workbench.composerFocusRequest) {
            guard workbench.document === editor else { return }
            composer.adding = true
            editor.appendTask()
            composer.adding = false
        }
        .onChange(of: blocks.map(\.id)) { _, ids in contents.retain(Set(ids)) }
        // The line a search hit or link lands on lights up as the design's
        // fresh rows do, then fades, once search has stepped aside.
        .task(id: editor.readyRevealID) {
            litRevealID = editor.readyRevealID
            guard litRevealID != nil else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            // The design's row background transition: 700ms ease.
            withAnimation(NX.ease(700)) { litRevealID = nil }
        }
    }

    /// "Add as task instead": the question, as a task at the list's end,
    /// added as the composer adds one, with its Undo and log entry.
    private func addAsTask(_ text: String) {
        env.workbench.addFromComposer(text, toList: list.id)
    }

    /// The open task's card: its head and every line under it, each with
    /// where it sits, and the head's depth.
    static func card(rows: [BlockRow], open: UUID?) -> (roles: [UUID: NXListRowRole], depth: Int) {
        guard let open, let index = rows.firstIndex(where: { $0.id == open }), rows[index].block.isTask else { return ([:], 0) }
        let depth = rows[index].depth
        var end = index + 1
        while end < rows.count, rows[end].depth > depth { end += 1 }
        var roles: [UUID: NXListRowRole] = [open: .head(last: end == index + 1)]
        for position in (index + 1)..<end {
            roles[rows[position].id] = .step(level: rows[position].depth - depth, last: position == end - 1)
        }
        return (roles, depth)
    }

    /// Where the design's document defers to the workbench: the inspector,
    /// focus and selection, Task-menu commands, and the change log with its
    /// names.
    private var hooks: OutlineHooks {
        let workbench = env.workbench
        let store = env.store
        var hooks = OutlineHooks()
        hooks.didFocus = { id in
            guard let block = store.block(id: id) else { return }
            // As the design's startEdit: a task takes the focus, and the
            // selection clears. A closing task keeps closing: only a click
            // on it takes it back, which its text view hears first. The
            // inspector stays where it is; a click beside the text, J/K or
            // Return move it.
            workbench.clearSelection()
            workbench.focusID = block.isTask ? id : nil
        }
        // The caret leaves; a task stays focused for the keys. A heading or
        // text line takes no focus, as in the design, and the keys go back
        // to it from where Escape left it: Return and the arrows are the
        // Next keys' once the caret has left.
        hooks.didEscape = { id in workbench.focusID = store.block(id: id)?.isTask == true ? id : nil }
        hooks.taskCommand = { command, ids in
            env.performTaskCommand(command, on: ids.filter { store.block(id: $0)?.isTask == true })
        }
        hooks.commandTargets = { workbench.targetIDs }
        hooks.nameEdit = { Self.name(of: $0, store: store) }
        hooks.didRecordEdit = { edit, name in workbench.logEdit(name, ids: Self.ids(of: edit)) }
        // What a line saved as it was written, the new task before it had
        // text, its title as typed, and the line itself if it went, is the
        // one entry the design logs for it, or none.
        hooks.didEndLine = { [composer] ids in
            workbench.noteLineWrites(ids)
            // Once written, a composer's line is a line like any other.
            composer.ids.subtract(ids)
        }
        hooks.didAddLine = { [composer] id in
            // A line started from the composer is the composer's.
            if composer.adding { composer.ids.insert(id) }
            workbench.flash(\.fresh, [id], for: 1100)
            // A new task takes the focus, so the page brings it into view.
            if store.block(id: id)?.isTask == true { workbench.focusID = id }
        }
        // ⇧↩ on a task line writes its note in the details beside the list.
        hooks.editNote = { workbench.writeNote($0) }
        // Return on a question in the composer asks Openlist instead of adding
        // it, with Apple Intelligence here; the line gives way to the answer.
        hooks.willReturn = { [composer, editor, library] id, text in
            guard composer.ids.contains(id), editor.isWritingNewLine(id), store.block(id: id)?.isTask == true,
                  NXComposerAsk.route(text, available: AskOpenlist.isAvailable()) == .ask else { return false }
            workbench.composerAsk.ask(text.trimmingCharacters(in: .whitespacesAndNewlines), tasks: NXComposerAsk.askable(library))
            // The line was only ever the question: it goes as if never typed,
            // and the focus with it.
            DispatchQueue.main.async {
                if editor.discardNewLine(id), workbench.focusID == id { workbench.focusID = nil }
                composer.ids.remove(id)
            }
            return true
        }
        return hooks
    }

    /// The design's undo labels.
    private static func name(of edit: OutlineEdit, store: Store) -> String {
        func quoted(_ id: UUID) -> String {
            guard let block = store.block(id: id) else { return "a line" }
            let text = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return NXFormat.quoted(text.isEmpty ? block.kind.title : text)
        }
        func described(_ ids: [UUID]) -> String { ids.count == 1 ? quoted(ids[0]) : "\(ids.count) lines" }
        switch edit {
        case let .added(id): return "Added \(quoted(id))"
        case let .edited(id): return "Edited \(quoted(id))"
        case .removedEmptyLine: return "Removed an empty line"
        case let .deleted(id): return "Deleted \(quoted(id))"
        case let .indented(ids): return "Indented \(described(ids))"
        case let .outdented(ids): return "Outdented \(described(ids))"
        case let .moved(ids, up): return "Moved \(described(ids)) \(up ? "up" : "down")"
        case let .dragged(ids): return "Moved \(described(ids))"
        case let .pasted(ids): return "Added \(described(ids))"
        case let .captioned(id): return "Edited caption on \(quoted(id))"
        }
    }

    private static func ids(of edit: OutlineEdit) -> [UUID] {
        switch edit {
        case let .added(id), let .edited(id), let .removedEmptyLine(id), let .deleted(id), let .captioned(id): [id]
        case let .indented(ids), let .outdented(ids), let .moved(ids, _), let .dragged(ids), let .pasted(ids): ids
        }
    }

    /// Done and total tasks under every task, counting those closing as done,
    /// as the design's progress chip does.
    private static func progress(in blocks: [Block], closing: Set<UUID>) -> [UUID: (done: Int, total: Int)] {
        let index = BlockTree.childIndex(of: blocks)
        var counts: [UUID: (done: Int, total: Int)] = [:]
        func visit(_ block: Block) -> (done: Int, total: Int) {
            if let cached = counts[block.id] { return cached }
            var result = (done: 0, total: 0)
            for child in index[block.id] ?? [] {
                let below = visit(child)
                if child.isTask {
                    result.total += 1
                    if child.isCompleted || closing.contains(child.id) { result.done += 1 }
                }
                result.done += below.done
                result.total += below.total
            }
            counts[block.id] = result
            return result
        }
        for block in blocks where block.isTask { _ = visit(block) }
        return counts
    }
}

/// The lines started from the composer at the document's end.
@MainActor
private final class NXComposerLines {
    var adding = false
    var ids: Set<UUID> = []
}

/// What every line reads from its document in one pass.
private struct NXLineContext {
    let editor: OutlineEditor
    let listID: UUID
    let focus: EditorFocus
    let slashBlockID: UUID?
    let sections: [UUID: ArraySlice<BlockRow>]
    let progress: [UUID: (done: Int, total: Int)]
    let contents: NXContentCache
    /// The rows drawn, in order, for the grip to drag a selection in.
    let drawnIDs: [UUID]
    /// A search hit or link shown in the document.
    let reveal: ContentReveal?
    let readyRevealID: UUID?
    /// The revealed line is still lit.
    let lightsReveal: Bool
    /// Only the document's tasks are drawn.
    let tasksOnly: Bool
    /// The open card's lines (MacList), and where each sits in it.
    var roles: [UUID: NXListRowRole] = [:]
}

/// Decoded line content, kept until its block changes, so a render doesn't
/// decode every line's rich text again.
@MainActor
private final class NXContentCache {
    private struct Key: Equatable {
        let updatedAt: Date
        let kind: BlockKind
        let isCompleted: Bool
        let text: String
    }

    private var entries: [UUID: (key: Key, content: NSAttributedString)] = [:]
    private var widths: [UUID: (content: NSAttributedString, width: CGFloat, used: CGFloat)] = [:]

    func content(of block: Block, store: Store) -> NSAttributedString {
        let key = Key(updatedAt: block.updatedAt, kind: block.kind, isCompleted: block.isCompleted, text: block.text)
        if let entry = entries[block.id], entry.key == key { return entry.content }
        let content = store.attributedContent(of: block)
        entries[block.id] = (key, content)
        return content
    }

    /// How wide the line's text is laid out at `width`, laid out again only
    /// once its content or its width changes.
    func usedWidth(of block: Block, store: Store, width: CGFloat) -> CGFloat {
        let content = content(of: block, store: store)
        if let entry = widths[block.id], entry.content === content, entry.width == width { return entry.used }
        let used = NXTextMeasure.usedWidth(of: content, width: width)
        widths[block.id] = (content, width, used)
        return used
    }

    func retain(_ ids: Set<UUID>) {
        entries = entries.filter { ids.contains($0.key) }
        widths = widths.filter { ids.contains($0.key) }
    }
}

// MARK: - Lines

/// One line: a task on the Next row's chrome, or a heading, list item, text
/// or one of the editor's other kinds in the same language. It plays the
/// design's morphIn when its kind changes and rowIn when it's new.
private struct NXDocumentRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let row: BlockRow
    let context: NXLineContext
    @State private var morphing = false
    @State private var entered = false
    @State private var hovering = false
    /// Lets the pointer cross the margin to the grip before it hides.
    @State private var unhover: Task<Void, Never>?

    private var block: Block { row.block }
    private var workbench: Workbench { env.workbench }

    var body: some View {
        let fresh = workbench.fresh.contains(row.id)
        let revealed = context.reveal?.blockID == row.id
        let role = context.roles[row.id] ?? .plain
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if block.isTask {
                    NXDocumentTask(row: row, context: context, role: role)
                } else {
                    NXDocumentBlock(row: row, context: context)
                        // In the open card, under its steps' edge.
                        .padding(.leading, role.inCard ? NXListRowMetrics.shift(.step(level: 1, last: false)) : 0)
                        .padding(.trailing, role.inCard ? NXListRowMetrics.cardSide : 0)
                        .padding(.bottom, role.isLast ? NXListRowMetrics.cardBottom : 0)
                }
            }
            .anchorPreference(key: NXListCardKey.self, value: .bounds) { role.inCard ? [$0] : [] }
            .background {
                // Where a search hit or link landed, in the design's fresh tint.
                if revealed, context.lightsReveal {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(NX.highlightFill)
                        .transition(.opacity)
                }
            }
            // A note found on a line that isn't a task, which has no inspector.
            if revealed, context.reveal?.field == .note, !block.isTask, !block.note.isEmpty {
                ContentRevealNote(text: block.note, query: context.reveal?.query ?? "", requestID: context.readyRevealID)
                    .id(ContentReveal.Anchor.blockNote(row.id))
                    .padding(.leading, CGFloat(row.depth) * 26 + 10)
                    .padding(.vertical, 4)
            }
        }
        .overlay(alignment: .topLeading) {
            if hasCaret, role == .plain {
                NXDocumentCaret(open: !block.isCollapsed, title: block.displayTitle, keyed: block.isTask) {
                    // The line being written is left first, as the design's input blurs.
                    // The lines show or hide at once; only the chevron turns.
                    NXDocumentEditing.end()
                    context.editor.actions(for: row).onToggleCollapse()
                }
                .offset(x: CGFloat(row.depth) * 26 - 10, y: caretTop)
            }
        }
        .overlay(alignment: .topLeading) {
            // In the margin, left of the caret's place.
            if role == .plain {
                NXLineGrip(row: row, context: context, lineHovered: hovering)
                    .offset(x: CGFloat(row.depth) * 26 - 28, y: caretTop)
            }
        }
        .onHover { inside in
            unhover?.cancel()
            guard !inside else { hovering = true; return }
            unhover = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { hovering = false }
            }
        }
        // morphIn, when a line turns into another kind. Both entrances play
        // at the design's fixed lengths; with Reduce Motion they only fade.
        .opacity(morphing ? 0.3 : 1)
        .offset(x: morphing && style.slides ? -6 : 0)
        // rowIn, for a new line of any kind. Only here, so a line that turns
        // into another kind while it's still fresh plays only morphIn.
        .opacity(fresh && !entered ? 0 : 1)
        .offset(y: fresh && !entered && style.slides ? -8 : 0)
        .scaleEffect(fresh && !entered && style.slides ? 0.99 : 1)
        .onAppear { if fresh { enter() } else { entered = true } }
        .onChange(of: block.kind) { _, _ in morph() }
    }

    /// Tasks with anything under them and headings with a section always
    /// show their caret, as the design's do; nothing else folds. Showing only
    /// tasks, a task folds only the tasks under it.
    private var hasCaret: Bool {
        if block.isTask { return context.tasksOnly ? (context.progress[row.id]?.total ?? 0) > 0 : row.hasChildren }
        return BlockTree.sectionLevel(of: block.kind) != nil && context.sections[row.id]?.isEmpty == false
    }

    /// The chevron and grip centred on the line's first line of text.
    private var caretTop: CGFloat {
        // A task's chevron centred on its 40pt row.
        guard !block.isTask else { return (NXListRowMetrics.row - 16) / 2 }
        let top = NXDocumentBlock.padding(for: block.kind, first: context.drawnIDs.first == row.id).top
        switch block.kind {
        case .heading1: return top + 3
        case .heading2: return top + 2
        default: return top + 1
        }
    }

    private func morph() {
        withTransaction(\.disablesAnimations, true) { morphing = true }
        // Released on the next update, so the two changes don't merge into none.
        Task { @MainActor in
            withAnimation(style.ease(400)) { morphing = false }
        }
    }

    private func enter() {
        withAnimation(style.ease(400)) { entered = true }
    }
}

/// The hover grip in a line's margin: drag it to move the line, with the
/// rows selected alongside it, before, after or into another line, or onto
/// a list in the sidebar. A click focuses the line, as a click on it does.
private struct NXLineGrip: View {
    @Environment(AppEnvironment.self) private var env
    let row: BlockRow
    let context: NXLineContext
    let lineHovered: Bool
    @State private var hovering = false

    var body: some View {
        let ids = draggedIDs
        ZStack {
            // Six dots, two by three.
            VStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2.5) {
                        Circle().frame(width: 2.5, height: 2.5)
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }
            .foregroundStyle(NX.ink(0.3))
            .opacity(lineHovered || hovering ? 1 : 0)
            .animation(.easeOut(duration: 0.12), value: lineHovered || hovering)
        }
        .frame(width: 14, height: 16)
        .background(hovering ? NX.ink(0.06) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        // 20 by 22 to grab, past the Mac's 20-point minimum.
        .contentShape(Rectangle().inset(by: -3))
        .onHover { hovering = $0 }
        .pointerStyle(.grabIdle)
        .onTapGesture { click() }
        .onDrag { provider() } preview: {
            NXLineDragPreview(title: row.block.kind.isVoid ? row.block.kind.title : row.block.displayTitle, count: ids.count)
        }
        .accessibilityHidden(true)
    }

    /// The line, or the drawn rows selected with it, in document order.
    private var draggedIDs: [UUID] {
        let selection = env.workbench.selection
        guard selection.contains(row.id) else { return [row.id] }
        return context.drawnIDs.filter(selection.contains)
    }

    /// The row drag the document, and the sidebar's lists, take: this
    /// library's own payload, never text another app or a line could read.
    private func provider() -> NSItemProvider {
        NXBlockDrag.provider(for: draggedIDs, session: env.navigator.blockDragSessionID)
    }

    private func click() {
        if row.block.isTask {
            NXDocumentEditing.end()
            env.workbench.click(row.id, command: NXModifiers.command, shift: NXModifiers.shift)
        } else if !row.block.kind.isVoid {
            context.editor.edit(row.id)
        } else {
            // A divider or image takes no caret: as a click on the line, it
            // leaves whatever holds the keys.
            NXDocumentEditing.leaveFields(env.workbench)
        }
    }
}

/// What a dragged line looks like under the pointer: its text on a card,
/// with a count of the rows moving with it.
private struct NXLineDragPreview: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: NXEditor.bodyPointSize))
                .foregroundStyle(NX.ink)
                .lineLimit(1)
            if count > 1 {
                Text("+\(count - 1)")
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .foregroundStyle(NX.textTertiary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: 320, alignment: .leading)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .nxCardShadow(radius: 9, drop: 0.12, y: 6, blur: 18)
    }
}

/// The disclosure chevron left of a line.
private struct NXDocumentCaret: View {
    let open: Bool
    /// The line's title, for VoiceOver.
    let title: String
    /// A task's, which ← and → fold from its focused row too.
    var keyed = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.right")
                .font(.system(size: NXType.caption, weight: .semibold))
                .rotationEffect(.degrees(open ? 90 : 0))
                .animation(NX.ease(180), value: open)
                .frame(width: 16, height: 16)
                .foregroundStyle(hovering ? NX.ink : NX.ink(0.34))
                .background(hovering ? NX.ink(0.06) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                // A 20-point target, the Mac's minimum, around the 16-point caret.
                .contentShape(Rectangle().inset(by: -2))
        }
        .buttonStyle(NXPressStyle())
        .focusable(false)
        .onHover { hovering = $0 }
        .help((open ? "Collapse" : "Expand") + (keyed ? (open ? " (←)" : " (→)") : ""))
        .accessibilityLabel("\(open ? "Collapse" : "Expand") \(NXFormat.quoted(title))")
    }
}

// MARK: Tasks

/// A task line: the Next row's chrome, its title the live text, with the
/// subtask progress chip, and the glyph that says it has a note. The note
/// itself is read and written in the details, never in the line.
private struct NXDocumentTask: View {
    @Environment(AppEnvironment.self) private var env
    let row: BlockRow
    let context: NXLineContext
    var role: NXListRowRole = .plain
    /// The title's width, to tell whether the note glyph fits after it.
    @State private var titleWidth: CGFloat = 0

    private var task: Block { row.block }
    private var workbench: Workbench { env.workbench }

    var body: some View {
        let id = row.id
        let editing = context.focus.blockID == id
        // A line being written shows only what's typed, as the design's
        // input does; the open card shows its note itself.
        let glyph = editing || role.inCard ? nil : NXNoteGlyph.kind(of: task)
        let placement = glyph.map { _ in
            NXNoteGlyph.placement(after: context.contents.content(of: task, store: env.store), width: titleWidth,
                                  topInset: NXEditor.lineBoxInset(for: .task))
        }
        let closing = workbench.closing[id]
        let struck = closing ?? task.isCompleted
        let head = role == .head(last: true) || role == .head(last: false)
        // An open card's title is drawn semibold, so its strike is measured so too.
        let strikeWidth = !struck || editing ? 0
            : head ? NXTextMeasure.usedWidth(of: NXLineText.semibold(context.contents.content(of: task, store: env.store)),
                                             width: titleWidth)
            : context.contents.usedWidth(of: task, store: env.store, width: titleWidth)
        // The design's 20s clock, so a day's words turn with the time.
        TimelineView(.periodic(from: .now, by: 20)) { clock in
            NXListTaskRow(task: task, depth: row.depth, role: role, editing: editing, now: clock.now, onClick: {
                // Clicking beside the text leaves any line being written, as a click away does.
                NXDocumentEditing.end()
                workbench.click(id, command: NXModifiers.command, shift: NXModifiers.shift)
            }) {
                // An open card's title is semibold, as MacList draws it.
                NXLineText(row: row, context: context, editing: editing, emphasized: head)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                    .overlay(alignment: .topLeading) {
                        if !editing { NXDocumentStrike(struck: struck, closing: closing != nil, width: strikeWidth) }
                    }
                    // A glyph with no room after the last line takes the next,
                    // as the design's inline icon wraps.
                    .padding(.bottom, placement?.wraps == true ? NXNoteGlyph.linePitch : 0)
                    .overlay(alignment: .topLeading) {
                        if let glyph, let placement {
                            NXNoteGlyph(kind: glyph, placement: placement) {
                                NXDocumentEditing.end()
                                workbench.toggleExpanded(id)
                            }
                        }
                    }
            }
        }
    }
}

/// The design's strike across a task line's title, as `NXStrikeText` draws
/// it on the other screens: 1.5pt at 52% of the first line's glyph box,
/// drawn across as the task closes, in the accent until it settles, and
/// back as it reopens or the close is taken back.
private struct NXDocumentStrike: View {
    @Environment(\.nextStyle) private var style
    let struck: Bool
    let closing: Bool
    /// The title's text as wide as it's laid out, 0 while it isn't struck.
    let width: CGFloat

    var body: some View {
        // The glyph box sits in the task's line box as the text view's
        // inset centres it.
        let glyph = NX.lineHeight(NXEditor.bodyPointSize)
        GeometryReader { geo in
            // Only its width moves, as the design's: its colour changes at
            // once, so a line reopened in its dwell undraws in grey. The
            // stroke spans the line, so it's there to undraw once the text's
            // width is gone.
            Rectangle()
                .fill(closing ? style.accentMark : NX.ink(0.36))
                .frame(width: geo.size.width + 2, height: 1.5)
                .mask(alignment: .leading) {
                    Capsule()
                        .frame(width: struck ? width + 2 : 0)
                        .animation(style.ease(400), value: struck)
                }
                .offset(y: (NXEditor.lineHeight(for: .task) - glyph) / 2 + glyph * 0.52)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where a line's text ends, laid out by TextKit as its text view lays it.
enum NXTextMeasure {
    static func end(of content: NSAttributedString, width: CGFloat) -> (x: CGFloat, baseline: CGFloat) {
        guard content.length > 0, width > 1 else { return (0, 13) }
        let storage = NSTextStorage(attributedString: content)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let last = max(0, layout.numberOfGlyphs - 1)
        let line = layout.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil)
        return (line.maxX, line.minY + layout.location(forGlyphAt: last).y)
    }

    /// How wide the text is laid out at `width`: its widest line's.
    static func usedWidth(of content: NSAttributedString, width: CGFloat) -> CGFloat {
        guard content.length > 0, width > 1 else { return 0 }
        let storage = NSTextStorage(attributedString: content)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return layout.usedRect(for: container).width
    }
}

// MARK: Other kinds

/// A heading, list item, text line or one of the editor's other kinds.
private struct NXDocumentBlock: View {
    @Environment(AppEnvironment.self) private var env
    let row: BlockRow
    let context: NXLineContext

    private var block: Block { row.block }

    var body: some View {
        let editing = context.focus.blockID == row.id
        let heading = BlockTree.sectionLevel(of: block.kind) != nil
        HStack(alignment: .top, spacing: 0) {
            if row.depth > 0 { Color.clear.frame(width: CGFloat(row.depth) * 26, height: 1) }
            gutter
            content(editing: editing)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            if let chip = openChip {
                NXChip(chip: chip)
                    .padding(.top, 1)
                    .padding(.leading, 6)
            }
        }
        .padding(.top, padding.top)
        .padding(.bottom, padding.bottom)
        .padding(.horizontal, 10)
        // The design's editing fill, which a heading goes without.
        .background(editing && !heading ? NX.ink(0.035) : .clear,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(NX.ease(180), value: editing)
        .zIndex(editing ? 4 : 0)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !block.kind.isVoid else {
                // A divider or image takes no caret: the click leaves whatever
                // holds the keys, as one on the page does.
                NXDocumentEditing.leaveFields(env.workbench)
                return
            }
            context.editor.edit(row.id)
        }
        .contextMenu { NXLineMenu(id: row.id, kind: block.kind, editor: context.editor) }
    }

    private var padding: (top: CGFloat, bottom: CGFloat) {
        let spacing = Self.padding(for: block.kind, first: context.drawnIDs.first == row.id)
        // Text straight after a task at the list's own level is the list's,
        // not that task's note, so it stands a section's gap apart from it.
        guard block.kind == .paragraph, row.depth == 0, let index = context.drawnIDs.firstIndex(of: row.id), index > 0,
              env.store.block(id: context.drawnIDs[index - 1])?.isTask == true else { return spacing }
        return (max(spacing.top, 18), spacing.bottom)
    }

    /// A heading sits closer to what it titles than to what came before it,
    /// and text keeps a paragraph's gap from the lines around it. The first
    /// line takes no extra room above it, under the page's header.
    static func padding(for kind: BlockKind, first: Bool) -> (top: CGFloat, bottom: CGFloat) {
        let spacing: (top: CGFloat, bottom: CGFloat) = switch kind {
        case .heading1: (28, 8)
        case .heading2: (20, 6)
        case .heading3: (14, 4)
        case .paragraph, .quote: (7, 7)
        default: (5, 5)
        }
        return first ? (min(spacing.top, 5), spacing.bottom) : spacing
    }

    /// The widest a line of prose runs, so its lines stay comfortable to read
    /// on a wide page.
    static let measure: CGFloat = 640

    /// A collapsed heading counts the open tasks it folds away.
    private var openChip: NXChipModel? {
        guard block.isCollapsed, let section = context.sections[row.id] else { return nil }
        let tasks = section.filter(\.block.isTask)
        guard !tasks.isEmpty else { return nil }
        return NXChipModel(id: "open", label: "\(tasks.filter { !$0.block.isCompleted }.count) open")
    }

    @ViewBuilder
    private var gutter: some View {
        switch block.kind {
        case .bullet:
            Circle()
                .fill(NX.ink(0.45))
                .frame(width: 5, height: 5)
                .padding(.top, 8)
                .frame(width: 26)
        case .numbered:
            // The ordinal's baseline on the text's first baseline.
            let font = NSFont.monospacedDigitSystemFont(ofSize: NXEditor.ordinalPointSize, weight: .regular)
            let baseline = NXEditor.lineBoxInset(for: .numbered) + NXEditor.baselineOffset(for: .numbered)
            Text("\(row.ordinal).")
                .font(.system(size: NXEditor.ordinalPointSize).monospacedDigit())
                .foregroundStyle(NX.textTertiary)
                .padding(.top, max(0, baseline - font.ascender))
                .frame(width: 26, alignment: .leading)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func content(editing: Bool) -> some View {
        switch block.kind {
        case .divider:
            NXHairline(NX.border)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        case .image:
            NXDocumentImage(block: block, editor: context.editor)
        case .code:
            NXLineText(row: row, context: context, editing: editing)
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(NX.ink(0.035), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .quote:
            // A 2.5pt grey rail down the quote's side.
            NXLineText(row: row, context: context, editing: editing)
                .padding(.leading, 13.5)
                .overlay(alignment: .leading) {
                    Capsule().fill(NX.ink(0.16)).frame(width: 2.5)
                }
                .frame(maxWidth: Self.measure, alignment: .leading)
        default:
            NXLineText(row: row, context: context, editing: editing)
                .frame(maxWidth: Self.measure, alignment: .leading)
        }
    }
}

/// An image line: rounded 11, a hairline, its caption under it. A click on
/// the caption writes it, and on a line without one, hovering offers "Add a
/// caption…" in the row kept for it, so nothing below moves; Return or a
/// click away commits it as a step of its own, and Escape leaves it as it was.
private struct NXDocumentImage: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.displayScale) private var displayScale
    let block: Block
    let editor: OutlineEditor
    @State private var hovering = false
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool
    /// The image decoded off the main thread, for the file and size in `key`;
    /// nil when it couldn't be read.
    @State private var loaded: (key: String, image: NSImage?)?

    /// As wide as the image is drawn: the line's measure, or its own width.
    private var width: CGFloat { min(560, block.mediaWidth > 0 ? block.mediaWidth : 560) }

    /// Its shape, when its size is known.
    private var aspectRatio: CGFloat? {
        block.mediaWidth > 0 && block.mediaHeight > 0 ? block.mediaWidth / block.mediaHeight : nil
    }

    /// The longest side it's drawn, in pixels: its width, or for a tall
    /// image the height that width gives it.
    private var drawnPixels: Int {
        Int((width * max(1, aspectRatio.map { 1 / $0 } ?? 2) * displayScale).rounded(.up))
    }

    /// What's decoded for the line: its file at the size it's drawn.
    private var key: String? { block.mediaFilename.map { "\($0)@\(drawnPixels)" } }

    /// The image drawn: decoded already for this key, or kept from before, so
    /// a line scrolled back into view has it at once.
    private var image: NSImage? {
        guard let filename = block.mediaFilename else { return nil }
        if let loaded, loaded.key == key { return loaded.image }
        return MediaStore.shared.cachedThumbnail(named: filename, maxPixelSize: drawnPixels)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: width, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(NXHairlineBorder(RoundedRectangle(cornerRadius: 11, style: .continuous), NX.border))
            } else if let aspectRatio, key != nil, loaded?.key != key {
                // Its own shape while it's decoded, so nothing below moves as it appears.
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NX.ink(0.035))
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(maxWidth: width, alignment: .leading)
            } else {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(NX.ink(0.035))
                    .frame(height: 80)
                    .overlay {
                        if editor.attachingImages.contains(block.id) {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Attaching…").font(.system(size: NXType.callout)).foregroundStyle(NX.textTertiary)
                            }
                            .accessibilityElement(children: .combine)
                        } else {
                            Image(systemName: "photo").foregroundStyle(NX.ink(0.3))
                        }
                    }
            }
            caption
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .task(id: key) { await load() }
    }

    /// Decodes the line's image at the size it's drawn, off the main thread:
    /// a large photo no longer holds up scrolling to it.
    private func load() async {
        guard let filename = block.mediaFilename, let key else { return }
        let pixels = drawnPixels
        if let image = MediaStore.shared.cachedThumbnail(named: filename, maxPixelSize: pixels) {
            loaded = (key, image)
            return
        }
        let data = block.mediaData
        let image = await Task.detached(priority: .userInitiated) {
            MediaStore.shared.thumbnail(named: filename, data: data, maxPixelSize: pixels)
        }.value
        guard !Task.isCancelled else { return }
        loaded = (key, image)
    }

    @ViewBuilder
    private var caption: some View {
        if editing {
            TextField("Caption", text: $draft, prompt: Text("Add a caption…"))
                .textFieldStyle(.plain)
                .font(.system(size: NXType.callout))
                .foregroundStyle(NX.textTertiary)
                .focused($focused)
                .onSubmit(commit)
                .onExitCommand { editing = false }
                .onAppear {
                    draft = block.mediaCaption
                    // Once the field is on screen, or the focus can miss it.
                    DispatchQueue.main.async { focused = true }
                }
                .onChange(of: focused) { _, now in if !now { commit() } }
                // Scrolled away or gone with its line, it keeps what's typed.
                .onDisappear(perform: commit)
                .accessibilityLabel("Image caption")
        } else {
            // The caption, or where it goes, in the document's placeholder ink.
            // The prompt fades in over its row rather than making room, as
            // the design's hovers only tint.
            let shown = !block.mediaCaption.isEmpty || hovering || voiceOver
            Text(block.mediaCaption.isEmpty ? "Add a caption…" : block.mediaCaption)
                .font(.system(size: NXType.callout))
                .foregroundStyle(block.mediaCaption.isEmpty ? NX.textQuaternary : NX.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: shown)
                .contentShape(Rectangle())
                .onTapGesture {
                    // A line being written is left first, as a click away leaves it.
                    NXDocumentEditing.end()
                    editing = true
                }
                .pointerStyle(.horizontalText)
                .accessibilityLabel(block.mediaCaption.isEmpty ? "Add a caption" : "Caption: \(block.mediaCaption)")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Edits the image's caption")
                .accessibilityAction {
                    NXDocumentEditing.end()
                    editing = true
                }
        }
    }

    private func commit() {
        guard editing else { return }
        editing = false
        guard block.modelContext != nil, !block.isDeleted else { return }
        editor.setCaption(block.id, to: draft)
    }
}

// MARK: Text

/// A line's live text, in its kind's font and the design's line box.
private struct NXLineText: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let row: BlockRow
    let context: NXLineContext
    let editing: Bool
    /// Drawn semibold while it isn't being written, as an open card's
    /// title: only its look, never what's saved, which writing it saves.
    var emphasized = false

    var body: some View {
        let block = row.block
        let workbench = env.workbench
        let id = row.id
        let editor = context.editor
        var callbacks = editor.actions(for: row).editorCallbacks
        callbacks.onInactiveClick = { event in
            // As the design's onEdit: a closing row's click takes it back,
            // and ⌘ or ⇧ selects rather than writes.
            if workbench.closing[id] != nil {
                workbench.cancelClosing([id])
                return true
            }
            let flags = event.modifierFlags.intersection([.command, .shift])
            guard flags.isEmpty else {
                // As a click beside the text: ⌘ adds or removes the row, ⇧
                // selects the run from the focused one.
                if block.isTask { workbench.click(id, command: flags.contains(.command), shift: flags.contains(.shift)) }
                return true
            }
            return false
        }
        callbacks.onDoubleClick = {
            guard block.isTask else { return }
            // Only the inspector opens, with the row focused for the keys, not
            // the text a double-click selected, whose word doesn't stay marked.
            if let text = NSApp.keyWindow?.firstResponder as? BlockNSTextView {
                text.setSelectedRange(NSRange(location: NSMaxRange(text.selectedRange()), length: 0))
            }
            NXDocumentEditing.end()
            // On a list page the task opens into its card, as MacList's.
            workbench.toggleExpanded(id)
        }
        // Right-click shows the line's menu, as it does beside the text. Once
        // the line is being written, the text's own menu.
        if !editing {
            callbacks.contextMenu = { [env, library] in
                let menu = block.isTask
                    ? AnyView(NXTaskMenu(ids: workbench.selection.contains(id) ? Array(workbench.selection) : [id]))
                    : AnyView(NXLineMenu(id: id, kind: block.kind, editor: editor))
                return NSHostingMenu(rootView: menu.environment(env).environment(\.nextLibrary, library))
            }
        }
        return BlockTextView(
            blockID: id,
            kind: block.kind,
            isCompleted: block.isCompleted,
            // A task's strike is drawn over its text, to draw across it as
            // the design's does. Written, a done task reads at full ink, as
            // the design's input does.
            dimsStruck: !(block.isTask && editing),
            drawsStrike: !block.isTask,
            verticalInset: NXEditor.lineBoxInset(for: block.kind),
            attributedText: emphasized && !editing ? Self.semibold(context.contents.content(of: block, store: env.store))
                                                   : context.contents.content(of: block, store: env.store),
            placeholder: editing ? Self.placeholder(for: block.kind, tasksOnly: context.tasksOnly) : "",
            isFocused: editor.isFocused(id),
            pendingCaret: editor.pendingCaret(for: id),
            focusToken: context.focus.token,
            convertsPrefixes: !context.tasksOnly,
            isSlashMenuOpen: context.slashBlockID == id,
            accentColor: env.settings.accent.editorColor,
            onSlashCommand: { editor.handleSlashCommand($0) },
            callbacks: callbacks
        )
        .anchorPreference(key: EditorTextBoundsKey.self, value: .bounds) { [id: $0] }
    }

    /// `text` with each font at least semibold, its other traits kept.
    static func semibold(_ text: NSAttributedString) -> NSAttributedString {
        let copy = NSMutableAttributedString(attributedString: text)
        copy.enumerateAttribute(.font, in: NSRange(location: 0, length: copy.length)) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let weight = (font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat ?? 0
            guard weight < NSFont.Weight.semibold.rawValue else { return }
            var traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any] ?? [:]
            traits[.weight] = NSFont.Weight.semibold.rawValue
            let descriptor = font.fontDescriptor.addingAttributes([.traits: traits])
            copy.addAttribute(.font, value: NSFont(descriptor: descriptor, size: font.pointSize) ?? font, range: range)
        }
        return copy
    }

    /// The design's placeholders, and the editor's for its other kinds.
    /// Showing only tasks, "/" turns a task into nothing else.
    static func placeholder(for kind: BlockKind, tasksOnly: Bool = false) -> String {
        switch kind {
        case .task: tasksOnly ? "Task — ⇥ makes it a subtask" : "Task — “/” turns it into anything, ⇥ makes it a subtask"
        case .bullet, .numbered: "List item"
        case .heading1: "Heading"
        case .heading2: "Subheading"
        case .heading3: "Small heading"
        case .quote: "Quote"
        case .code: "Code"
        default: "Write something…"
        }
    }
}

/// The menu of a line that isn't a task: turn it into another kind, or
/// delete it. A task's is the Next rows' own.
private struct NXLineMenu: View {
    let id: UUID
    let kind: BlockKind
    let editor: OutlineEditor

    var body: some View {
        if !kind.isVoid {
            Menu("Turn Into", systemImage: "arrow.triangle.2.circlepath") {
                let options = OutlineSlashOption.all.filter { !$0.kind.isVoid && $0.kind != kind }
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if option.isExtra, index > 0, !options[index - 1].isExtra { Divider() }
                    Button(option.label, systemImage: option.symbol) {
                        NXDocumentEditing.end()
                        editor.turn(id, into: option.kind)
                    }
                }
            }
            Divider()
        }
        Button("Delete", systemImage: "trash", role: .destructive) {
            NXDocumentEditing.end()
            editor.deleteLine(id)
        }
    }
}

/// Ends the writing of any document line, as a click away from it does.
enum NXDocumentEditing {
    @MainActor
    static func end() {
        guard let window = NSApp.keyWindow, window.firstResponder is BlockNSTextView else { return }
        window.makeFirstResponder(nil)
    }

    /// A click on a line that takes no caret, a divider or image: as one on
    /// the page, it leaves any field holding the keys, a caption being
    /// written or the Tasks bar's query too, and the task focus, but it
    /// keeps the inspector open.
    @MainActor
    static func leaveFields(_ workbench: Workbench) {
        workbench.focusID = nil
        workbench.tasksQueryFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}

// MARK: - Turn into

/// The design's "Turn into" card under a line that starts with `/`: its
/// five kinds, and the editor's others as a query brings them up. It opens
/// above the line when it wouldn't fit below it on the visible page.
private struct NXSlashCard: View {
    let editor: OutlineEditor
    let anchors: [UUID: Anchor<CGRect>]
    /// The card's height as last laid out, and for how many rows.
    @State private var measured: (rows: Int, height: CGFloat)?

    var body: some View {
        if let slash = editor.slash, let anchor = anchors[slash.blockID] {
            GeometryReader { proxy in
                let line = proxy[anchor]
                let options = OutlineSlashOption.matching(slash.query)
                let height = measured.flatMap { $0.rows == options.count ? $0.height : nil }
                    ?? Self.estimatedHeight(rows: options.count)
                // The line's viewport is in its text view's space.
                let above = SlashMenuLayout.cardOpensAbove(line: line, height: height,
                    viewport: slash.viewport.offsetBy(dx: line.minX, dy: line.minY))
                card(options: options, selected: slash.selectedIndex, above: above)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured = (options.count, $0) }
                    // Above, its bottom 6pt over the line, whatever its height.
                    .frame(height: above ? max(0, line.minY - 6) : nil, alignment: .bottomLeading)
                    .offset(x: line.minX - 6, y: above ? 0 : line.maxY + 6)
            }
            .id(slash.blockID)
        }
    }

    /// The card's height for `rows` rows before it has been laid out.
    private static func estimatedHeight(rows: Int) -> CGFloat {
        12 + CGFloat(rows) * 36
    }

    private func card(options: [OutlineSlashOption], selected: Int, above: Bool) -> some View {
        // MacList's slash menu: 260pt, 16pt corners, white at 96% with its
        // `0 20px 50px` drop, 36pt rows; it grows from the caret.
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                item(option, index: index, selected: index == selected)
            }
        }
        .padding(6)
        .frame(width: 260, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(NX.panel)
                .shadow(color: NX.slashShadow, radius: 25, y: 20)
        }
        .background(SlashMenuDismissal(onDismiss: { editor.dismissSlashMenu() }))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Turn into")
        .modifier(NXPopIn(fromBelow: above))
    }

    private func item(_ option: OutlineSlashOption, index: Int, selected: Bool) -> some View {
        Button { editor.applySlashSelection(option.kind) } label: {
            HStack(spacing: 10) {
                Image(systemName: option.kind == .task ? "checkmark" : option.symbol)
                    .font(.system(size: NXGlyph.row))
                    .foregroundStyle(NX.icon)
                    .frame(width: 16, height: 16)
                Text(option.label)
                    .font(.system(size: NXType.subhead))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !option.hint.isEmpty {
                    Text(option.hint).font(.system(size: NXType.callout)).foregroundStyle(NX.textTertiary)
                }
            }
            .foregroundStyle(NX.ink)
            .frame(height: 36)
            .padding(.horizontal, 10)
            // The highlight, the ink at 10%, as MacList draws it.
            .background(selected ? NX.ink(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .animation(NXMotion.hover, value: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
        .focusable(false)
        .onHover { inside in
            // A row that comes up under a still pointer, as the card opens
            // or filters with a key, leaves the highlight Return picks.
            let typing = NSApp.currentEvent.map { [.keyDown, .keyUp, .flagsChanged].contains($0.type) } ?? false
            if inside, !typing { editor.highlightSlashResult(index) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The design's popIn, from the top-left corner, each time a card opens,
/// at its own speed whatever the Motion setting, as the other cards play
/// theirs. A card over its line pops in from the bottom-left, toward the
/// line. With Reduce Motion it only fades.
private struct NXPopIn: ViewModifier {
    @Environment(\.nextStyle) private var style
    var fromBelow = false
    @State private var shown = false

    func body(content: Content) -> some View {
        let settled = shown || !style.slides
        // It grows from the caret's corner on a spring; with Reduce Motion it only fades.
        content
            .scaleEffect(settled ? 1 : 0.86, anchor: fromBelow ? .bottomLeading : .topLeading)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(NXMotion.state(style)) { shown = true } }
    }
}

// MARK: - Add row and hints

/// MacList's composer line: the + and "New task, or ask Openlist…"; a
/// click adds a task line at the end and writes it.
private struct NXDocumentAddRow: View {
    let text: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus")
                .font(.system(size: NXGlyph.row, weight: .medium))
                .frame(width: 18)
            Text(text).font(.system(size: NXType.row))
            Spacer(minLength: 0)
        }
        .foregroundStyle(hovering ? NX.textSecondary : NX.textTertiary)
        .frame(height: NXListRowMetrics.row)
        .padding(.horizontal, 10)
        .background(hovering ? NX.hoverWell : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(NXMotion.hover, value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .pointerStyle(.horizontalText)
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// The shortcut strip under the document. Showing only tasks, just the
/// keys that work there. It shows while a line is being written, or on an
/// empty document, and otherwise steps out of sight, keeping its room so
/// nothing below it moves.
private struct NXDocumentHints: View {
    var tasksOnly = false
    var shown = true

    private static let hints: [(key: String, label: String)] = [
        ("#", "Heading"), ("##", "Subheading"), ("-", "Bullet"), ("[ ]", "Task"),
        ("/", "Turn into"), ("⇥", "Subtask"), ("⇧↩", "Note"), ("Space", "Open"),
    ]
    private static let taskHints = hints.suffix(3)

    var body: some View {
        NXFlow(spacing: 14) {
            ForEach(tasksOnly ? Array(Self.taskHints) : Self.hints, id: \.key) { hint in
                HStack(spacing: 5) {
                    Text(hint.key)
                        .font(NX.mono(NXType.micro))
                        // The design's line-height 1, inside 2/5 padding.
                        .padding(.vertical, 2 + (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
                        .padding(.horizontal, 5)
                        .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 4))
                        .fixedSize()
                    Text(hint.label)
                        .fixedSize()
                }
            }
        }
        .font(.system(size: NXType.caption, weight: .medium))
        .foregroundStyle(NX.textQuaternary)
        .padding(.top, 10)
        .padding(.horizontal, 10)
        .opacity(shown ? 1 : 0)
        .animation(NX.ease(shown ? 200 : 120), value: shown)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(!shown)
    }
}

extension NX {
    /// The slash menu's drop, `0 20px 50px rgba(30,30,60,.18)`.
    static let slashShadow = dynamicAlpha(light: (0x1E1E3C, 0.18), dark: (0x000000, 0.55))
}
