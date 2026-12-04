//
//  NextInbox.swift
//  openlist
//

import SwiftUI

struct NextInboxScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    var body: some View {
        // The design's 20s clock: the card's "Captured …" age moves on, and
        // its days and the rows' chips read the day it is.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            page(now: context.now)
        }
    }

    /// The header's "N to triage · M skipped · K snoozed", which the
    /// Inbox's document mode shows too; "All triaged" once nothing's left
    /// nor skipped, as the iPhone's Inbox says it, not "0 to triage".
    @MainActor
    static func subtitle(queue: [Block], kept: [Block], snoozed: Int, workbench: Workbench) -> String {
        (queue.isEmpty && workbench.kept.isEmpty ? "All triaged" : "\(queue.count) to triage")
            + (workbench.kept.isEmpty ? "" : " · \(kept.count) skipped")
            + (snoozed == 0 ? "" : " · \(snoozed) snoozed")
    }

    private func page(now: Date) -> some View {
        let workbench = env.workbench
        let queue = library.inboxQueue(workbench)
        let kept = library.keptInbox(workbench)
        let snoozed = library.snoozedInbox(now: now)
        var groups: [NXGroup] = []
        if queue.count > 1 {
            groups.append(NXGroup(id: "next", title: "Up next", icon: "text.append", color: NX.ink(0.45),
                                  rows: Array(queue.dropFirst())))
        }
        if !kept.isEmpty {
            groups.append(NXGroup(id: "kept", title: "Skipped for now", icon: "clock.fill", color: NX.ink(0.45), rows: kept,
                                  collapsible: true))
        }
        // Back by themselves on their day; folded, as they're out of the way.
        if !snoozed.isEmpty {
            groups.append(NXGroup(id: "snoozed", title: "Snoozed", icon: "moon.zzz.fill", color: NX.ink(0.45), rows: snoozed,
                                  collapsible: true, defaultOpen: false))
        }
        // Only the rows below are focus targets: the triage card's keys work while nothing is focused.
        let rowIDs = NXGroupsStack.rowIDs(groups, workbench: workbench)
        return NXPage(rowIDs: rowIDs) {
            NXScreenHeader(tile: .icon("tray.fill"), place: .copper, title: "Inbox",
                           subtitle: Self.subtitle(queue: queue, kept: kept, snoozed: snoozed.count, workbench: workbench)) {
                // In the overflow menu, as a list page's options are, where
                // its name says what it does.
                if let inbox = library.inbox {
                    NXInboxOptions { env.navigator.setListViewMode(.document, for: inbox.id) }
                }
            }
            Group {
                // One card for the whole session, as in the design: it takes
                // each task in turn, so the progress dots can slide between them.
                if let task = queue.first {
                    NXTriageCard(task: task, remaining: queue.count, now: now)
                } else {
                    NXTriageEmpty(hasKept: !kept.isEmpty)
                }
            }
            .padding(.top, 22)
            NXGroupsStack(groups: groups, options: NXRowOptions(showList: false, now: now), topPadding: 10)
        }
        // A focused row that becomes the card, or leaves the page, gives the keys back to triage.
        .onChange(of: rowIDs) { _, ids in dropStaleFocus(ids) }
        .onChange(of: workbench.focusID) { _, _ in dropStaleFocus(rowIDs) }
    }

    private func dropStaleFocus(_ rowIDs: [UUID]) {
        if let id = env.workbench.focusID, !rowIDs.contains(id) { env.workbench.focusID = nil }
    }
}

/// The Inbox's overflow menu, as a list page's options: the document view,
/// named, where a bare glyph in the header said nothing of what it did.
private struct NXInboxOptions: View {
    let showDocument: () -> Void

    var body: some View {
        Menu {
            Button("Show as Document", systemImage: "doc.text", action: showDocument)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: NXType.headline, weight: .medium))
        }
        .menuStyle(.button)
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.07), radius: 7,
                                        padding: EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5),
                                        foreground: NX.ink(0.45), hoverForeground: NX.ink))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Inbox Options")
        .accessibilityLabel("Inbox Options")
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
        NXPage(rowIDs: documentRowIDs + NXGroupsStack.rowIDs(groups, workbench: workbench)) {
            NXScreenHeader(tile: .icon("tray.fill"), place: .copper, title: "Inbox",
                           subtitle: NextInboxScreen.subtitle(queue: library.inboxQueue(workbench),
                                                              kept: library.keptInbox(workbench),
                                                              snoozed: library.snoozedInbox().count, workbench: workbench)) {
                Button { env.navigator.setListViewMode(.tasks, for: inbox.id) } label: {
                    Image(systemName: "rectangle.stack").font(.system(size: NXType.headline, weight: .medium))
                }
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.07), radius: 7,
                                                padding: EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5),
                                                foreground: NX.ink(0.45), hoverForeground: NX.ink))
                .help("Triage")
                .accessibilityLabel("Show as Triage")
            }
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
    }
}

private struct NXTriageCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let task: Block
    let remaining: Int
    /// The Inbox's clock, which the card's age and days read.
    let now: Date
    /// The task whose lift-in has played. Each new task starts lowered and
    /// faded, like the design's liftIn, while the dots animate across.
    @State private var liftedID: UUID?
    /// The edit line has the keyboard.
    @FocusState private var editFocused: Bool

    var body: some View {
        let workbench = env.workbench
        let exit = workbench.triageExit
        let lifted = liftedID == task.id
        let editing = workbench.triageEdit?.taskID == task.id
        // A task on its own is a title, in the serif's 26/1.1 as the
        // inspector and the Working card set it; with serif titles off, the
        // design's 22/1.3 over SwiftUI's 26pt line: 2.6pt between lines,
        // half of it above the first and below the last.
        let serif = style.serifTitles
        let titleLeading = serif ? 2 * NX.serifLeading(Self.serifSize, lineHeight: 1.1)
                                 : NXType.largeTitle * 1.3 - NX.lineHeight(NXType.largeTitle)
        VStack(alignment: .leading, spacing: 0) {
            topLine
            Group {
                if editing {
                    editLine
                } else {
                    Text(task.displayTitle)
                        .font(titleFont)
                        .kerning(serif ? 0 : -0.11)
                        .lineSpacing(max(0, titleLeading))
                        .foregroundStyle(NX.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        // A click on the title edits it, as R does.
                        .contentShape(Rectangle())
                        .onTapGesture { workbench.beginTriageEdit(task) }
                        .help("Edit the title, or type a date, @list, #label, !priority or ~estimate (R)")
                        .accessibilityAction(named: "Edit") { workbench.beginTriageEdit(task) }
                }
            }
            .padding(.top, 12 + titleLeading / 2)
            .padding(.horizontal, 18)
            .padding(.bottom, 4 + titleLeading / 2)
            // What the task holds, so it can be filed without opening it: its
            // note's words, without the Markdown they're written in.
            let note = editing ? "" : NoteMarkdown.plainText(task.note)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 4)
                    .accessibilityLabel("Note: \(note)")
            }
            HStack(spacing: 6) {
                ForEach(editing ? editChips : chips) { chip in
                    if chip.schedules { NXScheduleChip(task: task, chip: chip) } else { NXChip(chip: chip) }
                }
            }
            .frame(minHeight: 4)
            .padding(.top, 4)
            .padding(.horizontal, 18)

            HStack(alignment: .top, spacing: 18) {
                fileInto.frame(maxWidth: .infinity, alignment: .topLeading)
                schedule.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 16)

            footer
        }
        .background(NX.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        // Done rings the card in place of its shadow, on the design's own
        // `box-shadow 200ms ease`, which motion doesn't scale.
        .transaction { transaction in
            if exit != nil, transaction.animation != nil { transaction.animation = NX.cssEase(200) }
        } body: { card in
            card
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(exit == .done ? NX.green : NX.ink(0.12), lineWidth: exit == .done ? 2 : 0.5))
                .shadow(color: NX.shadowWarm.opacity(exit == .done ? 0 : 0.09), radius: 20, y: 14)
        }
        .offset(x: exit == .left ? -90 : exit == .right || exit == .snooze ? 90 : 0,
                y: exit == .up ? -26 : exit == .down || exit == .snooze ? 26 : 0)
        .rotationEffect(.degrees(exit == .left ? -1.5 : exit == .right ? 1.5 : 0))
        .scaleEffect(exit == .up ? 0.97 : exit == .done ? 0.95 : 1)
        // The card moves on the standard curve but fades on plain `ease`.
        .transaction { transaction in
            if exit != nil, transaction.animation != nil {
                transaction.animation = style.cssEase(230)
            }
        } body: { $0.opacity(exit == nil ? 1 : 0) }
        .offset(y: lifted ? 0 : 10)
        .scaleEffect(lifted ? 1 : 0.985)
        .opacity(lifted ? 1 : 0)
        // The next task swaps in at once, hidden, and lifts in on a later
        // update so the two changes don't merge.
        .transaction(value: task.id) { $0.animation = nil }
        .task(id: task.id) { withAnimation(style.ease(320)) { liftedID = task.id } }
        // An edit line left open on a card that moved on goes with it.
        .onChange(of: task.id) { _, _ in
            if let line = workbench.triageEdit, line.taskID != task.id { workbench.triageEdit = nil }
        }
    }

    /// The card's edit line, in the title's place: the title to keep or
    /// change, and the capture grammar's tokens to add. Return writes it
    /// over the task, filing it when it names a list and dating it when it
    /// names a day; Escape puts it away.
    private var editLine: some View {
        let workbench = env.workbench
        return TextField("Title, a date, @list, #label, !priority, ~estimate",
                         text: Binding(get: { workbench.triageEdit?.text ?? "" },
                                       set: { workbench.triageEdit?.text = $0 }))
            .textFieldStyle(.plain)
            .font(titleFont)
            .kerning(style.serifTitles ? 0 : -0.11)
            .foregroundStyle(NX.ink)
            .focused($editFocused)
            .onSubmit { workbench.commitTriageEdit(task) }
            .onExitCommand { workbench.triageEdit = nil }
            .onAppear { DispatchQueue.main.async { editFocused = true } }
            .accessibilityLabel("Edit task")
            .accessibilityHint("Type a new title, or a date, @list, #label, !priority or ~estimate. Return applies it, Escape cancels.")
            .accessibilityIdentifier("triage.edit")
    }

    private static let serifSize: CGFloat = 26

    /// The title's face, and its edit line's, so editing doesn't change it.
    private var titleFont: Font {
        style.serifTitles ? NX.serif(Self.serifSize) : .system(size: NXType.largeTitle, weight: .medium)
    }

    /// What the edit line will write, as capture's chips preview it.
    private var editChips: [NXChipModel] {
        guard let line = env.workbench.triageEdit, line.taskID == task.id else { return [] }
        let parse = CaptureParse(line.text, parsesDates: env.settings.parsesNaturalLanguageDates, reference: now,
                                 lists: library.lists.map { ($0.id, $0.displayTitle) })
        return parse.chips(for: parse.snapshot(), forToday: false, now: now).map { chip in
            var model = NXChipModel.capture(chip, library: library)
            // Here a chip only previews; the line itself is edited.
            model.raw = nil
            return model
        }
    }

    private var chips: [NXChipModel] {
        var chips: [NXChipModel] = []
        if let due = task.dueDate {
            // As a row's due chip reads it: an earlier day is overdue, in red.
            let offset = NXFormat.dayOffset(due, now: now)
            chips.append(NXChipModel(id: "due", label: NXFormat.dueLabel(due, now: now),
                                     icon: offset < 0 ? "exclamationmark.circle.fill" : "calendar",
                                     tone: offset < 0 ? .over : offset == 0 ? .accent : .neutral, fill: offset < 0,
                                     schedules: true))
        }
        if let recurrence = task.recurrence {
            chips.append(NXChipModel(id: "repeat", label: recurrence.displayText, icon: "repeat"))
        }
        if task.priority != .none {
            // In the ink, never the lateness red: High a step darker, the
            // others in the chip's quiet ink, which stays legible on the card.
            chips.append(NXChipModel(id: "prio", label: "\(task.priority.title) priority", icon: "flag.fill",
                                     tone: task.priority == .high ? .accent : .neutral))
        }
        for id in task.labelIDs {
            if let label = library.label(id) {
                chips.append(NXChipModel(id: "label-\(id)", label: label.name, tone: .label(label.nxColor)))
            }
        }
        // Its subtasks go with it, and its files.
        let subtasks = task.listID.map { listID in library.tasks(in: listID).filter { $0.parentID == task.id } } ?? []
        if !subtasks.isEmpty {
            let open = subtasks.count { !$0.isCompleted }
            chips.append(NXChipModel(id: "subtasks", label: open == subtasks.count ? "\(open) subtask\(open == 1 ? "" : "s")"
                                     : "\(open) of \(subtasks.count) subtasks open", icon: "checklist"))
        }
        let files = env.store.attachments(for: task.id).count
        if files > 0 {
            chips.append(NXChipModel(id: "files", label: "\(files) file\(files == 1 ? "" : "s")", icon: "paperclip"))
        }
        return chips
    }

    private var topLine: some View {
        let workbench = env.workbench
        let total = min(12, workbench.reviewed + remaining)
        // Each label takes the design's line-height 1 box, so the row is its
        // 11pt, the count's and age's.
        return HStack(spacing: 10) {
            Text("Triage")
                .font(.system(size: NXType.caption, weight: .semibold))
                .kerning(0.84)
                .textCase(.uppercase)
                .foregroundStyle(NX.textTertiary)
                .padding(.vertical, (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
            HStack(spacing: 3) {
                ForEach(0..<total, id: \.self) { index in
                    Capsule()
                        .fill(index <= workbench.reviewed ? style.accentMark : NX.track)
                        .frame(width: index == workbench.reviewed ? 16 : 5, height: 5)
                }
            }
            // The design's `transition: all 300ms ease`.
            .animation(NX.cssEase(300), value: workbench.reviewed)
            Text("\(remaining) to go")
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .padding(.vertical, (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
            Spacer(minLength: 8)
            Text("Captured \(NXFormat.relative(task.createdAt, now: now))")
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .padding(.vertical, (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
        }
        .padding(.top, 14)
        .padding(.horizontal, 18)
    }

    private var fileInto: some View {
        let workbench = env.workbench
        let picked = workbench.triagePickedDay.map { NXFormat.dueLabel(NXFormat.day(offset: $0, now: now), now: now) }
        let suggested = library.suggestedDestination(for: task)
        let numbered = Array(library.destinations.prefix(9))
        return VStack(alignment: .leading, spacing: 0) {
            caps(picked.map { "File into · due \($0)" } ?? "File into")
            VStack(alignment: .leading, spacing: 2) {
                // The list its words point to, which 0 files into, is marked
                // among the numbered ones, or leads them when it's further down.
                if let suggested, !numbered.contains(where: { $0.id == suggested.id }) {
                    NXTriageListRow(key: "0", list: suggested, count: library.openCount(in: suggested.id), suggested: true) {
                        workbench.triage(task, action: .left, listID: suggested.id)
                    }
                }
                ForEach(Array(numbered.enumerated()), id: \.element.id) { index, list in
                    NXTriageListRow(key: "\(index + 1)", list: list, count: library.openCount(in: list.id),
                                    suggested: list.id == suggested?.id) {
                        workbench.triage(task, action: .left, listID: list.id)
                    }
                }
                // Every list, by name, in the palette.
                if !library.destinations.isEmpty {
                    NXTriageMoreRow { workbench.fileFromPalette(task) }
                }
            }
        }
    }

    private var schedule: some View {
        let workbench = env.workbench
        let load = Dictionary(grouping: library.open.compactMap { $0.dueDate.map { NXFormat.dayOffset($0, now: now) } }, by: { $0 })
            .mapValues(\.count)
        // The hint's 11/1.4 over a 14pt line: 1.4pt between lines, half of
        // it above the first and below the last.
        let hintLeading = NXType.caption * 1.4 - NX.lineHeight(NXType.caption)
        let picked = workbench.triagePickedDay
        return VStack(alignment: .leading, spacing: 0) {
            caps("Or pick a day (stays in Inbox)")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4), count: 4), spacing: 4) {
                ForEach(0..<8, id: \.self) { offset in
                    NXTriageDay(offset: offset, load: load[offset] ?? 0, now: now, picked: picked == offset) {
                        // ⇧-click picks the day for the list it's filed into next.
                        if NSEvent.modifierFlags.contains(.shift) {
                            workbench.triagePickedDay = picked == offset ? nil : offset
                        } else {
                            workbench.triage(task, action: .up, offset: offset)
                        }
                    }
                }
            }
            Text(picked == nil ? "T today · M tomorrow · ⇧ picks a day to file with"
                 : "A list's number files it with that day · esc unpicks")
                .font(.system(size: NXType.caption, weight: .medium))
                .lineSpacing(hintLeading)
                // The metadata ink, 4.5:1, so the keys read without leaning in.
                .foregroundStyle(NX.textTertiary)
                .padding(.top, 8 + hintLeading / 2)
                .padding(.bottom, hintLeading / 2)
        }
    }

    private var footer: some View {
        let workbench = env.workbench
        return HStack(spacing: 6) {
            footerButton("Already Done", icon: "checkmark.circle", key: "E", hover: NX.green.opacity(0.12), hoverText: NX.greenText) {
                workbench.triage(task, action: .done)
            }
            footerButton("Discard", icon: "trash", key: "D", hover: NX.red.opacity(0.1), hoverText: NX.redText) {
                workbench.triage(task, action: .down)
            }
            // Out of the way until a day, back on its own that morning.
            Menu {
                ForEach(Workbench.snoozeDays(now: now), id: \.title) { option in
                    Button("\(option.title) · \(NXFormat.dueLabel(option.day, now: now))") {
                        workbench.triage(task, action: .snooze, until: option.day)
                    }
                }
            } label: {
                footerLabel("Snooze", icon: "moon.zzz")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10),
                                            foreground: NX.textSecondary))
            .fixedSize()
            .help("Snooze (S until tomorrow, ⇧S until next week)")
            .accessibilityLabel("Snooze")
            // Opens the inspector without focusing the card, so triage keys still apply once it closes.
            // Only its fill changes on hover, as the design's.
            footerButton("Details", icon: "sidebar.right", key: "↩", hover: NX.ink(0.06)) {
                env.navigator.openTask(task.id)
            }
            // Leaving it for another pass is an option, not the decision.
            footerButton("Skip", icon: "clock", key: "→", hover: NX.ink(0.06)) {
                workbench.triage(task, action: .right)
            }
            Spacer(minLength: 8)
            // The decision the card is for: filed into the list its words
            // point to, or the first, on that list's own key.
            if let target = primaryDestination {
                // The label takes the design's line-height 1 box, so the button
                // is its 28pt: 8 + 12 + 8.
                Button { workbench.triage(task, action: .left, listID: target.list.id) } label: {
                    HStack(spacing: 6) {
                        Text("File to \(target.list.displayTitle)").font(.system(size: NXType.callout, weight: .semibold))
                            .lineLimit(1)
                        NXKeycap(target.key, onPrimary: true)
                    }
                    .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                }
                .buttonStyle(NXHoverButtonStyle(hover: style.accentHover, rest: style.accent, radius: 8,
                                                padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 10),
                                                foreground: style.onAccent, hoverForeground: style.onAccent))
                .help("File to \(target.list.displayTitle) (\(target.key))")
                .accessibilityLabel("File to \(target.list.displayTitle)")
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(NX.ink(0.02))
        .overlay(alignment: .top) { NXHairline(NX.ink(0.08)) }
    }

    /// The list the card's primary button files into, and its key: the one
    /// its words point to (0, or its own number), else the first (1).
    private var primaryDestination: (list: TaskList, key: String)? {
        let numbered = Array(library.destinations.prefix(9))
        if let suggested = library.suggestedDestination(for: task) {
            let index = numbered.firstIndex { $0.id == suggested.id }
            return (suggested, index.map { "\($0 + 1)" } ?? "0")
        }
        return numbered.first.map { ($0, "1") }
    }

    private func caps(_ text: String) -> some View {
        NXCapsTitle(text: text)
            // Wraps, as the design's does, when the column is narrow.
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 8)
    }

    /// The design's 15pt icon box and 12/1 label, so each button is its
    /// 29pt, 7 + 15 + 7, whatever the symbol's height, and the footer its 53pt.
    private func footerLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: NXType.body, weight: .medium))
                .frame(height: 15)
            Text(title).font(.system(size: NXType.callout, weight: .medium))
                .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
        }
    }

    private func footerButton(_ title: String, icon: String, key: String, hover: Color, hoverText: Color? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) { footerLabel(title, icon: icon) }
            .buttonStyle(NXHoverButtonStyle(hover: hover, radius: 8,
                                            padding: EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10),
                                            foreground: NX.textSecondary, hoverForeground: hoverText))
            .help("\(title) (\(key))")
            .accessibilityLabel(title)
    }
}

private struct NXTriageListRow: View {
    let key: String
    let list: TaskList
    let count: Int
    /// The list the card's words point to, which 0 files into.
    var suggested = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Text(key)
                .font(NX.mono(NXType.micro, weight: .semibold))
                .foregroundStyle(NX.textQuaternary)
                .frame(width: 16, height: 16)
            NXListGlyph(list: list, size: 13)
            // The design's 13/1, wrapping inside the row when the column is
            // narrow: exact 13pt lines, which trim SwiftUI's 16 from below,
            // raised by half the trim so the ink is centred as CSS centres it.
            // Never inside a word: a column too narrow for its longest one
            // gets one truncated line instead.
            Text(list.displayTitle).font(.system(size: NXType.body, weight: .medium)).foregroundStyle(NX.ink)
                .lineHeight(.exact(points: NXType.body))
                .offset(y: (NXType.body - NX.lineHeight(NXType.body)) / 2)
                .nxWordFloor(NX.wordFloor(list.displayTitle, size: NXType.body, weight: .medium))
            if suggested {
                Image(systemName: "sparkle")
                    .font(.system(size: NXType.micro, weight: .semibold))
                    .foregroundStyle(NX.ink(0.5))
                    .help("Suggested from the task's words: 0 files into it")
            }
            // The design's `flex: 1`, so the name can come within two gaps of the count.
            Spacer(minLength: 0)
            Text("\(count)").font(.system(size: NXType.caption, weight: .medium)).monospacedDigit().foregroundStyle(NX.textTertiary)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .background(hovering ? NX.hoverFill : suggested ? NX.ink(0.035) : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("File into \(list.displayTitle)" + (suggested ? ", suggested" : ""))
        .accessibilityValue("\(count) open")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

/// "Other list…" under the numbered lists: the palette, listing every list
/// to type the name of, nested ones by their path.
private struct NXTriageMoreRow: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Text("L")
                .font(NX.mono(NXType.micro, weight: .semibold))
                .foregroundStyle(NX.textQuaternary)
                .frame(width: 16, height: 16)
            Image(systemName: "magnifyingglass")
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .frame(width: 13)
            Text("Other list…").font(.system(size: NXType.body, weight: .medium)).foregroundStyle(NX.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 9)
        .background(hovering ? NX.ink(0.05) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .help("File into any list by name (L)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("File into another list")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

private struct NXTriageDay: View {
    @Environment(\.nextStyle) private var style
    let offset: Int
    let load: Int
    let now: Date
    /// ⇧ picked it for the list the card is filed into next.
    var picked = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let date = NXFormat.day(offset: offset, now: now)
        // A button, which Tab reaches with Keyboard navigation on. Both
        // labels take the design's line-height 1 box, so the tile is its
        // 52pt: 8 + 10 + 4 + 15 + 4 + 4 + 7.
        Button(action: action) {
            VStack(spacing: 4) {
                // Every tile but today's by its weekday, so the row reads as a week.
                Text(offset == 0 ? "Today" : date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: NXType.micro, weight: .semibold))
                    .kerning(0.38)
                    .textCase(.uppercase)
                    .foregroundStyle(picked ? NX.ink : NX.textTertiary)
                    .padding(.vertical, (NXType.micro - NX.lineHeight(NXType.micro)) / 2)
                Text("\(Calendar.current.component(.day, from: date))")
                    .font(.system(size: NXType.headline, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(NX.ink)
                    .padding(.vertical, (NXType.headline - NX.lineHeight(NXType.headline)) / 2)
                HStack(spacing: 2) {
                    ForEach(0..<min(load, 4), id: \.self) { _ in
                        Circle().fill(load >= 3 ? NX.red : NX.ink(0.3)).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .padding(.bottom, 7)
            .background(picked ? style.selectedFill : hovering ? NX.hoverFill : NX.ink(0.035),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                if picked { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(style.accentMark, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NXBareButtonStyle(radius: 9))
        .onHover { hovering = $0 }
        .help("Schedule, or ⇧-click to pick the day for the list it's filed into")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schedule for " + (offset == 0 ? "today" : offset == 1 ? "tomorrow"
            : date.formatted(.dateTime.weekday(.wide).day().month(.wide))))
        .accessibilityValue(load == 0 ? "Nothing due" : "\(load) already due")
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }
}

private struct NXTriageEmpty: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    /// Tasks kept for later this session are still in the Inbox.
    let hasKept: Bool

    var body: some View {
        let workbench = env.workbench
        // Nothing triaged and nothing kept, as on a first run, is just empty.
        let untouched = workbench.reviewed == 0 && !hasKept
        // The summary's 13/1.45 over a 16pt line: 2.85pt between lines, half
        // of it above the first and below the last.
        let summaryLeading = NXType.body * 1.45 - NX.lineHeight(NXType.body)
        HStack(spacing: 18) {
            Circle().fill(untouched ? NX.ink(0.05) : NX.green.opacity(0.12))
                .frame(width: 48, height: 48)
                .overlay(Image(systemName: untouched ? "tray" : "checkmark")
                    .font(.system(size: NXType.largeTitle, weight: untouched ? .medium : .bold))
                    .foregroundStyle(untouched ? NX.ink(0.4) : NX.greenText))
            VStack(alignment: .leading, spacing: 4) {
                Text(untouched ? "Inbox is empty" : "Inbox triaged")
                    .font(NX.serif(26)).padding(.vertical, NX.serifLeading(26, lineHeight: 1.1)).foregroundStyle(NX.ink)
                Text(untouched ? "Tasks you capture land here, ready to sort into lists." : "\(workbench.reviewed) reviewed this session.")
                    .font(.system(size: NXType.body))
                    .lineSpacing(summaryLeading)
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, summaryLeading / 2)
            }
            Spacer(minLength: 8)
            // Kept tasks come back for review; with none kept, a new task goes in.
            // The design's 600 12/1, so the button is its 28pt: 8 + 12 + 8.
            Button {
                if hasKept {
                    workbench.kept = []
                    workbench.reviewed = 0
                } else {
                    workbench.openCapture(listID: library.inbox?.id, forToday: false)
                }
            } label: {
                Text(hasKept ? "Review Kept Tasks" : "New Task")
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.1), rest: NX.ink(0.06), radius: 8,
                                            padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12),
                                            foreground: NX.textSecondary))
            .help(hasKept ? "" : "New Task (N)")
        }
        .padding(.vertical, 34)
        .padding(.horizontal, 28)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .nxCardShadow(radius: 16, hairline: 0.1, drop: 0.06, y: 10, blur: 30)
        .modifier(NXLiftIn())
    }
}
