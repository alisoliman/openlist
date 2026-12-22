//
//  NextInbox.swift
//  openlist
//

import SwiftData
import SwiftUI

/// The Inbox as the page (MacInbox): its tray, "3 to file"
/// and "✦ File all as suggested"; the captures, the selected one opened
/// into a white card with where it's suggested and the other lists keyed
/// 1–9, snooze and trash; the Inbox's notes as text; and the key legend.
struct NextInboxScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style

    static func countText(_ count: Int, meetings: Int = 0) -> String {
        let total = count + meetings
        return total == 0 ? "Nothing to file" : "\(total) to file"
    }

    var body: some View {
        // A 20s clock: "2 h ago" and the suggested days move on with it.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            page(now: context.now)
        }
    }

    private func page(now: Date) -> some View {
        let workbench = env.workbench
        let captures = workbench.inboxCaptures(library)
        let ids = captures.map(\.id)
        let staying = ids.filter { workbench.inboxLeaving[$0] == nil }
        let open = captures.first { $0.id == workbench.focusID && workbench.inboxLeaving[$0.id] == nil }
        let selecting = NXSelectionBar.shows(workbench, navigator: env.navigator)
        let legend = NXInboxLegend(suggested: workbench.canFileAsSuggested(open?.id, library: library),
                                   numbered: open.map { workbench.numberedDestinations(for: $0, library: library).count } ?? 0)
        let canFile = captures.contains { workbench.inboxLeaving[$0.id] == nil && library.inboxSuggestion(for: $0) != nil }
        // Meetings' notes waiting to be filed count, and keep "Everything's filed" away.
        let meetings = env.store.meetingsWaitingInInbox().count
        return NXPageScroll(rowIDs: staying, footerRoom: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                NXInboxHeader(count: staying.count, canFile: canFile, meetings: meetings)
                ZStack(alignment: .topLeading) {
                    if captures.isEmpty && meetings == 0 {
                        NXInboxEmpty()
                            .padding(.top, 30)
                            .transition(.opacity.animation(NXMotion.fade.delay(0.08)))
                    } else if !captures.isEmpty {
                        NXInboxCaptures(captures: captures, now: now)
                            .padding(.top, 26)
                    }
                }
                .animation(NXMotion.state(style), value: [captures.isEmpty, meetings == 0])
                // A new capture joins the end, where the new-task row opens.
                NXNewTaskSlot(top: captures.isEmpty ? 18 : 4, card: NXNewTaskCard(inset: 14, gap: 14))
                NXOfflineLine()
                // Meetings' notes waiting to be filed (MacMeeting).
                NXMeetingInboxCards()
                if let inbox = library.inbox { NXInboxNotes(inboxID: inbox.id) }
                if !selecting { legend.padding(.top, 28) }
            }
            .nxPartsForNewTask(workbench, style: style)
            .nxTaskPageWidth()
            .padding(.leading, NXShellMetrics.pageSide)
            .padding(.trailing, NXShellMetrics.inset + NXShellMetrics.pageSide)
            .padding(.bottom, selecting ? 16 : 120)
        }
        // Keep both key lines above the selection bar, clear of the scrolling rows.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting {
                legend
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nxTaskPageWidth()
                    .padding(.leading, NXShellMetrics.pageSide)
                    .padding(.trailing, NXShellMetrics.inset + NXShellMetrics.pageSide)
                    .padding(.top, 12)
                    .padding(.bottom, NXNewTaskHints.height + NXNewTaskHints.selectRise + 14)
                    // Fade the scrolling rows above the pinned shortcuts,
                    // keeping both lines of text at full contrast.
                    .background {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [NX.ground.opacity(0), NX.ground], startPoint: .top, endPoint: .bottom)
                                .frame(height: 16)
                            NX.ground
                        }
                        .padding(.top, -16)
                    }
                    .transition(.opacity)
            }
        }
        .animation(NXMotion.state(style), value: selecting)
        .modifier(NXPageEntrance())
        .nxNewTaskHints(leading: NXShellMetrics.pageSide, trailing: NXShellMetrics.inset + NXShellMetrics.pageSide,
                        fadesRows: !selecting)
        // The first capture is open, as the page opens and as captures arrive
        // with none selected.
        .onAppear {
            // An Undo made elsewhere doesn't choose what's selected here.
            workbench.inboxReturning = []
            selectFirst(staying)
        }
        .onChange(of: workbench.selection) { _, selected in
            if workbench.focusID.map(staying.contains) != true, let first = staying.first(where: selected.contains) {
                workbench.focusID = first
            }
        }
        .onChange(of: staying) { old, new in
            // A capture Undo brought back is selected again, as the
            // prototype's undo puts back its selection.
            if let back = new.first(where: { workbench.inboxReturning.contains($0) && !old.contains($0) }) {
                workbench.inboxReturning = []
                workbench.focusID = back
            } else if let focus = workbench.focusID, !new.contains(focus), old.contains(focus) {
                workbench.focusID = Workbench.neighbour(of: focus, leaving: [focus], in: old)
            } else if old.isEmpty {
                selectFirst(new)
            }
        }
    }

    private func selectFirst(_ ids: [UUID]) {
        let workbench = env.workbench
        if workbench.focusID.map(ids.contains) != true {
            workbench.focusID = ids.first(where: workbench.selection.contains) ?? ids.first
        }
    }
}

/// The tray in its well, "Inbox", "File all as suggested" while there's
/// something to file, and the count under them, which rolls.
private struct NXInboxHeader: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let count: Int
    let canFile: Bool
    /// Meetings' notes waiting to be filed, which the count names too.
    var meetings = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "tray")
                    .font(.system(size: NXGlyph.well, weight: .medium))
                    .foregroundStyle(NX.ink)
                    .frame(width: 38, height: 38)
                    .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                Text("Inbox")
                    .font(.system(size: NXType.pageTitle, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .kerning(-NXType.pageTitle * 0.025)
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if canFile && !narrow { fileAll }
                // New task and the ⋯ with what the Inbox can do (`NXListMenu`),
                // in one capsule as a list's page has them.
                if let inbox = library.inbox { NXListPageControls(list: inbox, addsTasks: true) } else { NXNewTaskButton() }
            }
            .animation(NXMotion.state(style), value: canFile)
            Text(NextInboxScreen.countText(count, meetings: meetings))
                .font(.system(size: NXType.row))
                .foregroundStyle(NX.textSecondary)
                .monospacedDigit()
                .contentTransition(NXMotion.number(style))
                .animation(NXMotion.state(style), value: count + meetings)
                .padding(.top, 8)
                .padding(.bottom, -NXShellMetrics.titleOffset)
            if canFile && narrow { fileAll.padding(.top, 12) }
        }
    }

    private var fileAll: some View {
        let workbench = env.workbench
        return Button { workbench.fileAllCapturesAsSuggested(library: library) } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkle").font(.system(size: NXGlyph.chip, weight: .semibold))
                Text("File all as suggested").font(.system(size: NXType.body, weight: .semibold))
            }
            .foregroundStyle(NX.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(NX.chosenFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(.dim))
        .disabled(workbench.isFilingAllCaptures || !workbench.inboxLeaving.isEmpty)
        .help("File every capture where it’s suggested")
        .transition(.opacity)
    }
}

/// The captures, oldest first, 4pt apart. Rows that come or go move and
/// fade; the open one's card grows and shrinks.
private struct NXInboxCaptures: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let captures: [Block]
    let now: Date
    /// How each capture last left, kept past its leaving mark.
    @State private var exits: [UUID: NXInboxExit] = [:]

    var body: some View {
        let workbench = env.workbench
        // The captures still waiting. Filed, snoozed or trashed, one draws as
        // gone, the way it left, even once it's no longer marked leaving: the
        // list is kept on screen a moment as the last one goes, and would draw
        // them back. One gone without leaving here, as sync takes it, fades.
        let queued = Set(workbench.inboxCaptures(library).map(\.id))
        VStack(alignment: .leading, spacing: 4) {
            ForEach(captures, id: \.id) { task in
                let suggestion = library.inboxSuggestion(for: task, now: now)
                NXInboxCapture(task: task, suggestion: suggestion,
                               others: workbench.focusID == task.id ? workbench.numberedDestinations(for: task, library: library) : [],
                               open: workbench.focusID == task.id && workbench.inboxLeaving[task.id] == nil,
                               exit: workbench.inboxLeaving[task.id] ?? (queued.contains(task.id) ? nil : exits[task.id] ?? .gone),
                               now: now)
                    .transition(NXMotion.transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: -40)),
                                                                removal: .opacity), style))
            }
        }
        .animation(NXMotion.state(style), value: captures.map(\.id))
        .animation(NXMotion.state(style), value: workbench.focusID)
        .onChange(of: workbench.inboxLeaving, initial: true) { _, leaving in exits.merge(leaving) { _, latest in latest } }
    }
}

/// One capture: its ring, title and where it came from; closed, the
/// suggestion at its right; open, a raised white card with the ink
/// suggestion (↵), the other lists keyed 1–9, Snooze and Trash.
private struct NXInboxCapture: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Environment(\.nextStyle) private var style
    let task: Block
    let suggestion: InboxSuggestion?
    let others: [TaskList]
    let open: Bool
    let exit: NXInboxExit?
    let now: Date
    @State private var hovering = false

    var body: some View {
        if task.modelContext != nil, !task.isDeleted { capture }
    }

    private var capture: some View {
        let workbench = env.workbench
        let id = task.id
        let selected = workbench.selection.contains(id)
        let label = suggestion?.label(now: now)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                NXCheckbox(filled: task.isCompleted || workbench.closing[id] != nil, closing: workbench.closing[id],
                           title: task.displayTitle, size: 18) {
                    workbench.toggle(id)
                }
                .help("Mark as done (E)")
                let columns = narrow
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(spacing: 14))
                columns {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.displayTitle)
                            .font(.system(size: NXType.row, weight: open ? .semibold : .regular))
                            .foregroundStyle(NX.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(InboxCaptureText.sourceLine(for: task, now: now))
                            .font(.system(size: NXType.callout))
                            .foregroundStyle(NX.textSecondary)
                            .monospacedDigit()
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    NXRowDeadline(task: task, now: now)
                    if !open, let label {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkle").font(.system(size: NXGlyph.sparkle, weight: .semibold))
                                .foregroundStyle(NX.textTertiary)
                            Text(label).font(.system(size: NXType.callout)).foregroundStyle(NX.textSecondary)
                        }
                        .lineLimit(1)
                        .transition(.opacity)
                        .accessibilityHidden(true)
                    }
                }
            }
            .frame(minHeight: 40)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
            .onTapGesture {
                // A click on the open capture closes it, as the prototype's.
                if workbench.focusID == id, workbench.selection.isEmpty { workbench.focusID = nil }
                else { workbench.click(id, command: NXModifiers.command, shift: NXModifiers.shift) }
            }
            .simultaneousGesture(TapGesture(count: 2).onEnded { workbench.inspect(id) })
            if open {
                actions(label: label)
                    .transition(.opacity)
            }
        }
        .background {
            ZStack {
                // Selected, it sits in the grey well, open or under the
                // pointer too, as Today's and a list's rows do.
                let raised = open && !selected
                shape.fill(raised ? NX.rowRaised : hovering && exit == nil && !selected ? NX.hoverWell : .clear)
                    .shadow(color: raised ? NX.edgeShadow : .clear, radius: 1, y: 1)
                    .shadow(color: raised ? NX.cardShadow : .clear, radius: 15, y: 10)
                    .animation(NXMotion.hover, value: hovering)
                shape.fill(selected ? NX.selectedRow : .clear)
                    .animation(NXMotion.hover, value: selected)
            }
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
        // On its way: toward the sidebar's lists, down until tomorrow, or into Trash.
        .offset(x: exit == .file && style.slides ? -90 : 0, y: exit == .snooze && style.slides ? 10 : 0)
        .scaleEffect(exit == .trash && style.slides ? 0.96 : 1, anchor: .leading)
        .opacity(exit == nil ? 1 : 0)
        .zIndex(open ? 2 : 0)
        .contextMenu { NXTaskMenu(ids: workbench.selection.contains(id) ? Array(workbench.selection) : [id]) }
        // Onto a list in the sidebar files it there; onto a Calendar day, plans it.
        .modifier(NXRowDrag(id: id, isEnabled: exit == nil))
        .modifier(NXDatePanelAnchorReport(anchor: NXDatePanelAnchor.row(id)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(task.displayTitle)
        .accessibilityValue([InboxCaptureText.sourceLine(for: task, now: now), label.map { "Suggested: \($0)" }]
            .compactMap { $0 }.joined(separator: ", "))
        // Selected as the multi-selection has it, not as the open card.
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityActions {
            if workbench.selection.isEmpty, let label {
                Button("File in \(label)") { workbench.fileAsSuggested(id, library: library) }
            } else if open, workbench.canFileAsSuggested(id, library: library) {
                Button("File selection as suggested") { workbench.fileAsSuggested(id, library: library) }
            }
        }
        .accessibilityAction(named: workbench.selection.isEmpty ? "Snooze until tomorrow" : "Snooze selection until tomorrow") {
            workbench.snoozeCaptures(id, library: library)
        }
        .accessibilityAction(named: workbench.selection.isEmpty ? "Move to Trash" : "Move selection to Trash") {
            workbench.trashCaptures(id, library: library)
        }
        .id(id)
    }

    private func actions(label: String?) -> some View {
        let workbench = env.workbench
        let id = task.id
        let layout = narrow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            NXFlow(spacing: 8, alignment: .center) {
                if let label = workbench.selection.isEmpty ? label
                    : (workbench.canFileAsSuggested(id, library: library) ? "As suggested" : nil) {
                    let title = label
                    let help = workbench.selection.isEmpty ? "File in \(label)" : "File selection as suggested"
                    Button { workbench.fileAsSuggested(id, library: library) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkle").font(.system(size: NXGlyph.sparkle, weight: .semibold))
                            Text(title).font(.system(size: NXType.subhead, weight: .semibold))
                                .lineLimit(1)
                                .frame(maxWidth: narrow ? 148 : 240)
                                .contentTransition(NXMotion.number(style))
                                .animation(NXMotion.state(style), value: title)
                            NXCap("↵", onInk: true)
                        }
                        .foregroundStyle(NX.onPrimary)
                        .padding(.leading, 14)
                        .padding(.trailing, 10)
                        .frame(height: 38)
                        .background(NX.ink, in: Capsule())
                        .shadow(color: NX.inkShadow, radius: 9, y: 8)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NXPressable(.lift))
                    .help("\(help)  ↵")
                    .accessibilityLabel(help)
                }
                ForEach(Array(others.enumerated()), id: \.element.id) { index, list in
                    Button { workbench.fileNumberedCapture(index + 1, library: library) } label: {
                        HStack(spacing: 8) {
                            NXCap("\(index + 1)")
                            Circle().fill(list.nxColor).frame(width: 9, height: 9)
                            Text(list.displayTitle).font(.system(size: NXType.subhead)).foregroundStyle(NX.ink)
                                .lineLimit(1)
                                .frame(maxWidth: narrow ? 148 : 240)
                        }
                        .padding(.leading, 8)
                        .padding(.trailing, 12)
                        .frame(height: 38)
                        .background(NX.well, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(NXPressable(.dim))
                    .help("File in \(list.displayTitle)  \(index + 1)")
                    .accessibilityLabel("File in \(list.displayTitle)")
                }
            }
            if !narrow { Spacer(minLength: 8) }
            HStack(spacing: 0) {
                Button { workbench.snoozeCaptures(id, library: library) } label: {
                    Image(systemName: "moon").font(.system(size: NXGlyph.bar))
                }
                .buttonStyle(NXIconButtonStyle(size: 38, radius: 19))
                .help("Snooze until tomorrow  S")
                .accessibilityLabel("Snooze until tomorrow")
                Button { workbench.trashCaptures(id, library: library) } label: {
                    Image(systemName: "trash").font(.system(size: NXGlyph.bar))
                }
                .buttonStyle(NXIconButtonStyle(size: 38, radius: 19))
                .help("Move to Trash  ⌫")
                .accessibilityLabel("Move to Trash")
            }
        }
        .padding(.leading, narrow ? 14 : 46)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
    }
}

extension NX {
    /// The open capture's drop, `0 10px 30px rgba(30,30,60,.08)`.
    static let cardShadow = dynamicAlpha(light: (0x1E1E3C, 0.08), dark: (0x000000, 0.5))
    /// Under the ink suggestion, `0 8px 18px rgba(17,18,20,.18)`.
    static let inkShadow = dynamicAlpha(light: (0x111214, 0.18), dark: (0x000000, 0.5))
}

/// "Everything’s filed": the ink tick on a quiet card, fading in as the
/// last capture leaves.
private struct NXInboxEmpty: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: NXGlyph.bar, weight: .bold))
                .foregroundStyle(NX.onPrimary)
                .frame(width: 36, height: 36)
                .background(NX.ink, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Everything’s filed").font(.system(size: NXType.lead, weight: .semibold)).foregroundStyle(NX.ink)
                Text("New captures land here.").font(.system(size: NXType.body)).foregroundStyle(NX.textSecondary)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The Inbox's notes, the lines in it that aren't tasks, as plain text
/// under the captures.
private struct NXInboxNotes: View {
    @Query private var blocks: [Block]

    init(inboxID: UUID) {
        _blocks = Query(filter: #Predicate<Block> { $0.listID == inboxID && $0.trashID == nil })
    }

    var body: some View {
        let lines = Self.lines(in: blocks.filter { $0.modelContext != nil && !$0.isDeleted })
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines, id: \.id) { block in
                    Text(block.displayTitle)
                        .font(.system(size: NXType.row))
                        .lineSpacing(NXType.row * 1.6 - NX.lineHeight(NXType.row))
                        .foregroundStyle(NX.textStrong)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            .padding(.top, 26)
        }
    }

    /// The lines with words that sit outside any task, in document order.
    static func lines(in blocks: [Block]) -> [Block] {
        BlockTree.flatten(blocks, respectCollapse: false).map(\.block).filter { block in
            !block.isTask && !block.kind.isVoid && !block.displayTitle.isEmpty
                && !hasTaskAbove(block, in: blocks)
        }
    }

    private static func hasTaskAbove(_ block: Block, in blocks: [Block]) -> Bool {
        var parentID = block.parentID
        var seen: Set<UUID> = [block.id]
        while let id = parentID, seen.insert(id).inserted, let parent = blocks.first(where: { $0.id == id }) {
            if parent.isTask { return true }
            parentID = parent.parentID
        }
        return false
    }
}

/// ↑ ↓ move, ↵ file as suggested, 1–9 file into, D date, S snooze: each
/// cap presses as its key is used.
private struct NXInboxLegend: View {
    let suggested: Bool
    let numbered: Int

    var body: some View {
        NXFlow(spacing: 12, alignment: .center) {
            item(["↑", "↓"], "move")
            if suggested { item(["↵"], "file as suggested") }
            if numbered > 0 {
                HStack(spacing: 2) {
                    NXInboxLegendCap(cap: "1", group: "digit")
                    if numbered > 1 {
                        Text("–")
                        NXInboxLegendCap(cap: String(numbered), group: "digit")
                    }
                    Text("file into").padding(.leading, 4)
                }
            }
            item(["D"], "date")
            item(["S"], "snooze")
        }
        .font(.system(size: NXType.callout))
        .foregroundStyle(NX.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        var parts = ["Arrow keys move"]
        if suggested { parts.append("Return files as suggested") }
        if numbered > 0 { parts.append(numbered == 1 ? "1 files into a list" : "1 to \(numbered) file into a list") }
        return (parts + ["D changes the date", "S snoozes"]).joined(separator: ", ")
    }

    private func item(_ caps: [String], _ words: String) -> some View {
        HStack(spacing: 4) {
            ForEach(caps, id: \.self) { NXInboxLegendCap(cap: $0, group: $0) }
            Text(words)
        }
    }
}

/// A legend cap that presses when the Inbox takes its key.
private struct NXInboxLegendCap: View {
    @Environment(AppEnvironment.self) private var env
    let cap: String
    /// The key it answers to: "digit" for any of 1–9.
    let group: String
    @State private var pressed = false

    var body: some View {
        NXCap(cap, pressed: pressed)
            .animation(NXMotion.press, value: pressed)
            .onChange(of: env.workbench.inboxKeyPress) { _, press in
                guard let press, press.cap == group || (group == "digit" && Int(press.cap) != nil) else { return }
                pressed = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(140))
                    pressed = false
                }
            }
    }
}

/// The Inbox as its document, a native extra: the list document every list
/// shows, under the Inbox's own header. Triage stays the Inbox's default.
struct NextInboxDocumentScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let inbox: TaskList
    /// The document's task rows, which lead the page's J/K order.
    @State private var documentRowIDs: [UUID] = []

    var body: some View {
        let workbench = env.workbench
        let groups = NextListScreen.completedGroups(library.tasks(in: inbox.id), in: inbox.id, workbench: workbench,
                                                    showsCompleted: inbox.showsCompleted(default: env.settings.showsCompletedTasks),
                                                    inDocument: Set(documentRowIDs))
        NXPageScroll(rowIDs: documentRowIDs + NXGroupsStack.rowIDs(groups, workbench: workbench)) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                // A list's header: the tray, "Inbox", the + and the list's
                // controls, whose ⋯ shows it as triage again.
                NXListPageHeader(list: inbox, renaming: .constant(false), appearanceOpen: .constant(false))
                NXDocumentOutline(list: inbox)
                    // The Turn into card draws over the Completed group.
                    .zIndex(1)
                    .onPreferenceChange(NXDocumentRowsKey.self) { documentRowIDs = $0 }
                // The design's 20s clock, so Completed's done-ago chips move on.
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    NXGroupsStack(groups: groups, options: NXRowOptions(showList: false, listID: inbox.id,
                                                                        now: context.now))
                }
            }
            .nxBarePage()
        }
        .modifier(NXPageEntrance())
        .nxNewTaskHints(leading: NXShellMetrics.pageSide, trailing: NXShellMetrics.inset + NXShellMetrics.pageSide)
    }
}
