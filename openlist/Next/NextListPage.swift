//
//  NextListPage.swift
//  openlist
//
//  A list as the 2030 artboard MacList draws it: its ring and 40pt title
//  with the + (⌘N) at its right (MacNewTask), then share, copy link and
//  ⋯, the list's menu; the summary under them; rows of 40pt with the open
//  ring and a secondary day at their end, Change date, Flag and More under the
//  pointer; the open task as a raised white card with its day and red
//  deadline chips, note and steps; archived lists folded at the end and
//  the lists nested in it as cards with their task count.
//

import AppKit
import SwiftData
import SwiftUI

// MARK: - Header

/// The list's ring, its 40pt title (a click renames it) and its summary.
struct NXListPageHeader: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    @Binding var renaming: Bool
    /// A list just made is named from an empty field.
    var naming = false
    @Binding var appearanceOpen: Bool
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let tasks = library.tasks(in: list.id)
        let progress = tasks.isEmpty ? 0 : Double(tasks.count { $0.isCompleted }) / Double(tasks.count)
        HStack(spacing: 14) {
            Group {
                if list.isSystemInbox {
                    Image(systemName: "tray").font(.system(size: NXGlyph.well, weight: .medium)).foregroundStyle(NX.ink)
                } else {
                    ListAppearanceTile(list: list, isPresented: $appearanceOpen) {
                        NXListIcon(list: list, progress: progress, size: 34)
                            .animation(NXMotion.state(env.workbench.style), value: progress)
                    }
                }
            }
            .frame(width: 34, height: 34)
            if renaming {
                TextField("Untitled list", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: NXType.pageTitle, weight: .bold))
                    .kerning(-NXType.pageTitle * 0.025)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { renaming = false }
                    .onAppear {
                        draft = naming ? "" : list.title
                        DispatchQueue.main.async { focused = true }
                    }
                    .onChange(of: focused) { _, now in if !now { commit() } }
                    .accessibilityLabel("List name")
            } else {
                Text(list.displayTitle)
                    .font(.system(size: NXType.pageTitle, weight: .bold))
                    .kerning(-NXType.pageTitle * 0.025)
                    .foregroundStyle(NX.ink)
                    .lineLimit(2)
                    .contentShape(Rectangle())
                    .onTapGesture { if !list.isSystemInbox { renaming = true } }
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityAction(named: "Rename") { if !list.isSystemInbox { renaming = true } }
            }
            Spacer(minLength: 12)
            // New task (⌘N), on the title's line at the right (MacNewTask),
            // then MacList's share, link and ⋯.
            if !list.isEffectivelyArchived { NXNewTaskButton() }
            NXListPageControls(list: list)
        }
        .padding(.bottom, NextInboxScreen.titleOffset)
    }

    private func commit() {
        guard renaming else { return }
        renaming = false
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != list.title { env.workbench.renameList(list.id, to: name) }
    }
}

/// MacList's controls after the +: Share, Copy Link and the list's ⋯, its
/// own menu (`NXListMenu`), which leaves out what a list like the Inbox
/// can't do. Glass, as the artboard floats them.
struct NXListPageControls: View {
    @Environment(AppEnvironment.self) private var env
    let list: TaskList

    var body: some View {
        HStack(spacing: 2) {
            Button { NXListShare.share(list, store: env.store) } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: NXGlyph.row, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 10))
            .help("Share…")
            .accessibilityLabel("Share")
            Button { env.copyLink(to: .list(list.id)) } label: {
                Image(systemName: "link").font(.system(size: NXGlyph.row, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 10))
            .help("Copy Link")
            .accessibilityLabel("Copy link")
            Menu {
                NXListMenu(list: list, surface: .page)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: NXGlyph.row, weight: .medium))
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 10))
            .fixedSize()
            .help("List options")
            .accessibilityLabel("List options")
        }
        .padding(3)
        .nxGlass(radius: 13)
    }
}

// MARK: - Lists in it

/// The lists nested in this one, as MacList's cards: a page, the name and
/// its task count, then a chevron; a click opens it.
struct NXListChildCards: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList

    var body: some View {
        let children = library.children(of: list)
        if !children.isEmpty {
            VStack(spacing: 8) {
                ForEach(children, id: \.id) { child in
                    let count = library.tasks(in: child.id).count
                    Button { env.workbench.go(env.workbench.route(for: child)) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text").font(.system(size: NXGlyph.bar)).foregroundStyle(NX.icon)
                            Text(child.displayTitle).font(.system(size: NXType.row)).foregroundStyle(NX.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(count) \(count == 1 ? "task" : "tasks")")
                                .font(.system(size: NXType.body))
                                .foregroundStyle(NX.textSecondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right").font(.system(size: NXGlyph.chip, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 56)
                        .nxGlass(radius: 16)
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(NXPressable(.dim))
                    .contextMenu { NXListMenu(list: child, surface: .childRow) }
                    .accessibilityLabel("\(child.displayTitle), \(count) \(count == 1 ? "task" : "tasks")")
                }
            }
            .padding(.top, 10)
        }
    }
}

/// "› Archived · OpenRay 0.8 · 6 tasks": a list archived inside this one,
/// folded; open, its tasks as quiet rows, and a click on one opens it.
struct NXListArchivedFold: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let archived: TaskList
    @State private var open = false

    var body: some View {
        let all = library.tasks(in: archived.id)
        let ids = Set(all.map(\.id))
        let tasks = all.filter { task in task.parentID.map { !ids.contains($0) } ?? true }
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(NXMotion.state(style)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: NXGlyph.chip, weight: .semibold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text("Archived · \(archived.displayTitle) · \(tasks.count) \(tasks.count == 1 ? "task" : "tasks")")
                        .font(.system(size: NXType.subhead))
                        .monospacedDigit()
                }
                .foregroundStyle(NX.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(NXPressable(.well(9)))
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(tasks, id: \.id) { task in
                        HStack(spacing: 12) {
                            Circle()
                                .strokeBorder(NX.openRing, lineWidth: 1.5)
                                .background(Circle().fill(task.isCompleted ? NX.ink : .clear))
                                .frame(width: 16, height: 16)
                            Text(task.displayTitle)
                                .font(.system(size: NXType.subhead))
                                .foregroundStyle(NX.textSecondary)
                                .strikethrough(task.isCompleted, color: NX.textTertiary)
                                .lineLimit(1)
                        }
                        .frame(height: 30)
                        .padding(.leading, 32)
                        .contentShape(Rectangle())
                        .onTapGesture { env.workbench.go(.list(archived.id)) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens \(archived.displayTitle)")
                        .accessibilityAction { env.workbench.go(.list(archived.id)) }
                    }
                }
                .transition(NXMotion.transition(.opacity.combined(with: .offset(y: -6)), style))
            }
        }
        .padding(.top, 14)
    }
}

// MARK: - Rows

/// Where a task line sits: on its own, opened as the card's head, or one
/// of the open card's steps.
enum NXListRowRole: Equatable {
    case plain
    case head(last: Bool)
    case step(level: Int, last: Bool)

    var inCard: Bool { self != .plain }
    var isStep: Bool { if case .step = self { true } else { false } }
    var isLast: Bool {
        switch self {
        case .plain: false
        case let .head(last), let .step(_, last): last
        }
    }
}

/// The open card's rows report where they are, so one white card can be
/// drawn behind them all.
struct NXListCardKey: PreferenceKey {
    static let defaultValue: [Anchor<CGRect>] = []
    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) { value += nextValue() }
}

enum NXListRowMetrics {
    /// MacList's 40pt row, the open card's 30pt step.
    static let row: CGFloat = 40
    static let step: CGFloat = 30
    /// The card's `margin-left:30px`, and its steps' 30 more inside it.
    static let cardInset: CGFloat = 30
    static let stepInset: CGFloat = 30
    /// The card's padding, `12px 14px 14px`.
    static let cardTop: CGFloat = 12
    static let cardSide: CGFloat = 14
    static let cardBottom: CGFloat = 14
    static var line: CGFloat { NXEditor.lineHeight(for: .task) }
    /// How far a row whose details are open is set in (MacTask's 28pt).
    static let openInset: CGFloat = 28
    /// The open card's deadline chip, which the date panel hangs from.
    static func deadlineAnchor(_ id: UUID) -> String { "deadline:\(id)" }

    /// How far right of a plain row of the same depth a card row starts.
    static func shift(_ role: NXListRowRole) -> CGFloat {
        switch role {
        case .plain: 0
        case .head: cardInset + cardSide - 10
        case let .step(level, _): cardInset + cardSide - 10 + stepInset + CGFloat(max(0, level - 1)) * 26 - CGFloat(level) * 26
        }
    }
}

/// A task line on a list page: the open ring (16 in a step), the line's own
/// text, and at its end the day in the secondary ink with a red deadline
/// and the flag; Change date, Flag and More under the pointer. The card's
/// head shows its day and deadline as chips and its note under the title.
struct NXListTaskRow<Title: View>: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let depth: Int
    let role: NXListRowRole
    let editing: Bool
    let now: Date
    let onClick: () -> Void
    @ViewBuilder var title: () -> Title
    @State private var hovering = false

    var body: some View {
        if task.modelContext != nil, !task.isDeleted { row }
    }

    @ViewBuilder private var row: some View {
        let workbench = env.workbench
        let id = task.id
        let closing = workbench.closing[id]
        let focused = workbench.focusID == id
        let selected = workbench.selection.contains(id)
        let fresh = workbench.fresh.contains(id) || workbench.restored.contains(id)
        let ring: CGFloat = role.isStep ? 16 : 18
        let line = NXListRowMetrics.line
        let height = role.isStep ? NXListRowMetrics.step : NXListRowMetrics.row
        let open = workbench.datePanel?.anchor == NXDatePanelAnchor.row(id)
        // Its details are on show beside the page (MacTask): white, ringed
        // in the ink and set in 28pt, keeping its day at the end.
        let opened = env.navigator.openTaskID == id && !role.inCard && !editing
        let tools = (hovering || (focused && workbench.selection.isEmpty && !opened)) && !open && !editing && !role.inCard
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: role.isStep ? 10 : 12) {
                NXCheckbox(filled: task.isCompleted || closing != nil, closing: closing,
                           title: task.displayTitle, size: ring) {
                    NXDocumentEditing.end()
                    workbench.toggle(id)
                }
                .help(task.isCompleted || closing != nil ? "Reopen (⌘D)" : "Mark as done (E)")
                .padding(.top, max(0, (line - ring) / 2))
                title()
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                trailing(tools: tools, open: open)
                    .frame(minHeight: line)
                    .animation(NXMotion.hover, value: tools)
            }
            if case .head = role { note }
        }
        .padding(.top, (height - line) / 2 + (role == .head(last: true) || role == .head(last: false) ? NXListRowMetrics.cardTop - 10 : 0))
        .padding(.bottom, (height - line) / 2 + (role.isLast ? NXListRowMetrics.cardBottom - (height - line) / 2 : 0))
        .padding(.leading, 10 + CGFloat(depth) * 26 + NXListRowMetrics.shift(role) + (opened ? NXListRowMetrics.openInset : 0))
        .padding(.trailing, role.inCard ? NXListRowMetrics.cardSide : 6)
        .background {
            if !role.inCard {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                ZStack {
                    shape.fill(fresh ? NX.highlightFill : .clear).animation(NX.ease(700), value: fresh)
                    shape.fill(!selected && (hovering || focused || open) && !opened ? NX.hoverWell : .clear)
                        .animation(NXMotion.hover, value: hovering || focused)
                    RoundedRectangle(cornerRadius: NXRowWell.radius, style: .continuous)
                        .fill(selected ? NX.selectedRow : .clear)
                        .animation(NXMotion.hover, value: selected)
                    NXOpenRowBackground(radius: 11, shown: opened && !selected)
                }
            }
        }
        .animation(NXMotion.layout(style), value: opened)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onClick)
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The card's note, in the strong secondary ink, under the title.
    @ViewBuilder private var note: some View {
        let text = NoteMarkdown.plainText(task.note)
        if !text.isEmpty {
            Text(text)
                .font(.system(size: NXType.subhead))
                .lineSpacing(NXType.subhead * 1.5 - NX.lineHeight(NXType.subhead))
                .foregroundStyle(NX.textStrong)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 18 + 12)
                .padding(.top, 8)
                .contentShape(Rectangle())
                .onTapGesture { env.workbench.writeNote(task.id) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Edits the note")
                .accessibilityAction { env.workbench.writeNote(task.id) }
                .help("Edit the note (⇧↩)")
                .transition(.opacity)
        }
    }

    @ViewBuilder private func trailing(tools: Bool, open: Bool) -> some View {
        let workbench = env.workbench
        HStack(spacing: 6) {
            if case .head = role {
                // A done task's date stays as it was done, as its deadline does.
                if !task.isCompleted { NXListDateChip(task: task, now: now) }
                if let deadline = task.deadline, !task.isCompleted {
                    let anchor = NXListRowMetrics.deadlineAnchor(task.id)
                    let open = workbench.datePanel?.anchor == anchor
                    // The date panel, its Deadline row on, from the chip.
                    Button {
                        workbench.openDatePanel([task.id], anchor: anchor)
                        workbench.datePanel?.picksDeadline = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "flag").font(.system(size: NXGlyph.chip, weight: .medium))
                            Text(TaskDeadline.label(deadline, now: now))
                        }
                        .font(.system(size: NXType.body))
                        .foregroundStyle(open ? NX.onPrimary : NX.deadline)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(open ? NX.ink : NX.deadlineWash, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NXPressable(open ? .lift : .dim))
                    .fixedSize()
                    .modifier(NXDatePanelAnchorReport(anchor: anchor))
                    .help("Change the deadline")
                    .accessibilityLabel(TaskDeadline.label(deadline, now: now))
                    .accessibilityHint("Changes the deadline")
                }
            } else if tools {
                // As Today's: a done task's date stays as it was done.
                if !task.isCompleted {
                    Button { workbench.openDatePanel([task.id], anchor: NXDatePanelAnchor.row(task.id)) } label: {
                        Image(systemName: "calendar").font(.system(size: NXGlyph.row))
                    }
                    .buttonStyle(NXIconButtonStyle(size: 28, radius: 9))
                    .help("Change date  D")
                    .accessibilityLabel("Change date")
                }
                Button { workbench.star([task.id]) } label: {
                    Image(systemName: task.isFlagged ? "flag.fill" : "flag").font(.system(size: NXGlyph.row))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffectsRemoved(!style.slides)
                }
                // The ink, not red: a deadline is the only red in a row.
                .buttonStyle(NXIconButtonStyle(size: 28, radius: 9, foreground: task.isFlagged ? NX.ink : NX.icon))
                .help(task.isFlagged ? "Unflag  F" : "Flag  F")
                .accessibilityLabel(task.isFlagged ? "Unflag" : "Flag")
                Menu {
                    NXTaskMenu(ids: workbench.selection.contains(task.id) ? Array(workbench.selection) : [task.id])
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: NXGlyph.row))
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(NXIconButtonStyle(size: 28, radius: 9))
                .fixedSize()
                .help("More")
                .accessibilityLabel("More")
            } else {
                meta
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .transition(.opacity)
    }

    /// At rest: a red deadline, the day in the secondary ink, the flag.
    @ViewBuilder private var meta: some View {
        if !task.isCompleted {
            if let deadline = task.deadline {
                HStack(spacing: 4) {
                    Image(systemName: "flag").font(.system(size: NXGlyph.chip, weight: .medium))
                    Text(TaskDeadline.label(deadline, now: now))
                }
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.deadline)
            }
            let when = task.when
            if when.hasDay || when.isSomeday {
                Text(when.label(now: now))
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .monospacedDigit()
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: when.label(now: now))
            }
            // In the secondary ink, as Today's: a deadline is the only red in a row.
            if task.isFlagged {
                Image(systemName: "flag.fill").font(.system(size: NXGlyph.chip)).foregroundStyle(NX.textSecondary)
                    .accessibilityLabel("Flagged")
            }
        }
    }
}

/// The open card's day: 28pt, the calendar and its words on the well; a
/// click opens the date panel from it.
private struct NXListDateChip: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let task: Block
    let now: Date

    var body: some View {
        let workbench = env.workbench
        let open = workbench.datePanel?.anchor == NXDatePanelAnchor.chip(task.id)
        let when = task.when
        let label = when.hasDay || when.isSomeday ? when.label(now: now) : "No date"
        Button { workbench.openDatePanel([task.id], anchor: NXDatePanelAnchor.chip(task.id)) } label: {
            HStack(spacing: 6) {
                Image(systemName: "calendar").font(.system(size: NXGlyph.chip))
                Text(label).monospacedDigit().contentTransition(NXMotion.number(style))
            }
            .font(.system(size: NXType.body))
            .foregroundStyle(open ? NX.onPrimary : NX.ink)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(open ? NX.ink : NX.well, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(open ? .lift : .dim))
        .fixedSize()
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.chip(task.id)))
        .help("Change date  D")
        .accessibilityLabel("Date: \(label)")
    }
}

/// The open card: one raised white shape behind its head and steps, which
/// fades in as the card opens and out as it closes.
struct NXListCardBackground: View {
    let anchors: [Anchor<CGRect>]
    /// The head's depth in the outline, which moves the card right with it.
    let depth: Int

    var body: some View {
        GeometryReader { proxy in
            let rects = anchors.map { proxy[$0] }
            if let first = rects.first {
                let union = rects.dropFirst().reduce(first) { $0.union($1) }
                let left = union.minX + NXListRowMetrics.cardInset + CGFloat(depth) * 26
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(NX.rowRaised)
                    .shadow(color: NX.edgeShadow, radius: 1, y: 1)
                    .shadow(color: NX.cardShadow, radius: 15, y: 12)
                    .frame(width: max(0, union.maxX - left), height: union.height)
                    .offset(x: left, y: union.minY)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }
}
