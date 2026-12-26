//
//  NextGallery.swift
//  openlist
//
//  Lists, its Done and search pages, and Trash, on the page frame:
//  the bare 40pt title with its controls at its right, as Today's.
//

import SwiftData
import SwiftUI

// MARK: Page frame

/// A page's bare 40/700 title, a secondary line under it, and its controls
/// (a + or a ⋯) on the title's line at the right, as Today's and a list's.
struct NXBarePageHeader<Trailing: View>: View {
    @Environment(\.nextStyle) private var style
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(.system(size: NXType.pageTitle, weight: .bold))
                    .kerning(-NXType.pageTitle * 0.025)
                    .foregroundStyle(NX.ink)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                trailing()
            }
            .padding(.bottom, NXShellMetrics.titleOffset)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: NXType.row))
                    .foregroundStyle(NX.textSecondary)
                    .contentTransition(NXMotion.number(style))
                    .padding(.top, 8)
            }
        }
    }
}

extension NXBarePageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// A header's round control, as its + (`NXNewTaskButton`): a glyph in a 36pt well.
struct NXRoundGlyph: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: NXGlyph.well, weight: .medium))
            .foregroundStyle(NX.newTaskGlyph)
            .frame(width: 36, height: 36)
            .background(NX.newTaskWell, in: Circle())
            .contentShape(Circle())
    }
}

extension View {
    /// Shared side margins for the task pages. NXPageScroll sets the top margin.
    func nxBarePage() -> some View {
        nxTaskPageWidth()
            .padding(.leading, NXShellMetrics.pageSide)
            .padding(.trailing, NXShellMetrics.inset + NXShellMetrics.pageSide)
    }
}

// MARK: Lists

/// Personal lists in sidebar order, with archived lists below.
struct NextListsGallery: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    private struct Shelf: Identifiable {
        var id: String
        var title: String
        var lists: [TaskList]
    }

    /// Each section's top-level lists, then the rest, then archived lists.
    private var shelves: [Shelf] {
        func topLevel(_ lists: [TaskList]) -> [TaskList] { lists.filter { library.hierarchy.parent(of: $0.id) == nil } }
        var shelves = library.sections.map { Shelf(id: $0.id.uuidString, title: $0.displayTitle, lists: topLevel(library.lists(in: $0))) }
        shelves.append(Shelf(id: "other", title: "Other lists", lists: topLevel(library.unsectioned)))
        let archived = Set(library.archived.map(\.id))
        shelves.append(Shelf(id: "archived", title: "Archived",
                             lists: library.archived.filter { $0.parentListID.map { !archived.contains($0) } ?? true }))
        return shelves.filter { !$0.lists.isEmpty }
    }

    var body: some View {
        let workbench = env.workbench
        let shelves = shelves
        // One shelf of lists in use needs no label; archived ones always say so.
        let labelled = shelves.filter { $0.id != "archived" }.count > 1
        NXPageScroll {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                NXBarePageHeader(title: "Lists") {
                    Button { workbench.createList() } label: { NXRoundGlyph(symbol: "plus") }
                        .buttonStyle(NXPressable(.dim))
                        .help("New List  ⇧⌘N")
                        .accessibilityLabel("New list")
                }
                ForEach(shelves) { shelf in
                    VStack(alignment: .leading, spacing: 10) {
                        if labelled || shelf.id == "archived" {
                            Text(shelf.title)
                                .font(.system(size: NXType.callout, weight: .semibold))
                                .foregroundStyle(NX.textSecondary)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.leading, 4)
                        }
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 12) {
                            ForEach(shelf.lists) { NXListTileCard(list: $0) }
                        }
                    }
                    .padding(.top, labelled || shelf.id == "archived" ? 22 : 12)
                }
                if shelves.isEmpty {
                    EmptyPage.lists { workbench.createList() }
                        .modifier(NXWaitForFirstImport())
                        .padding(.top, 18)
                }
                if !library.tasks.isEmpty || !library.archived.isEmpty {
                    NXChipLink(title: "Done", symbol: "checkmark", route: .done)
                        .padding(.top, 16)
                }
            }
            .nxBarePage()
        }
        .modifier(NXPageEntrance())
    }

    private static let columns = [GridItem(.adaptive(minimum: 200), spacing: 12, alignment: .top)]
}

/// A list's tile: its ring in its colour, its name, and how much is open.
private struct NXListTileCard: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let list: TaskList

    var body: some View {
        let workbench = env.workbench
        let detail = detail
        Button { workbench.go(workbench.route(for: list)) } label: {
            VStack(alignment: .leading, spacing: 18) {
                NXListIcon(list: list, size: 22)
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(list.displayTitle)
                        .font(.system(size: NXType.subhead, weight: .semibold))
                        .foregroundStyle(NX.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Text(detail)
                        .font(.system(size: NXType.callout))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(NX.inboxRow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(NXPressable(.dim))
        .accessibilityLabel("\(list.displayTitle), \(detail)")
        .contextMenu { NXListMenu(list: list, surface: .gallery) }
    }

    /// "7 open", "All done" once its tasks are, or "No tasks", as the iPhone's tile says.
    private var detail: String {
        let open = library.openCount(in: list.id)
        if open > 0 { return "\(open) open" }
        return library.tasks(in: list.id).isEmpty ? "No tasks" : "All done"
    }
}

/// Done under the lists.
private struct NXChipLink: View {
    @Environment(AppEnvironment.self) private var env
    let title: String
    let symbol: String
    let route: AppRoute

    var body: some View {
        Button { env.workbench.go(route) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: NXGlyph.chip, weight: .semibold))
                Text(title).font(.system(size: NXType.body, weight: .medium))
            }
            .foregroundStyle(NX.ink)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(NX.ink(0.06), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(NXPressable(.dim))
    }
}

// MARK: Someday and Done

/// Search results or what's done, newest first, today's and yesterday's
/// open and the rest folded. Rows as everywhere else.
struct NextResultsScreen: View {
    enum Kind: Equatable { case done, query(String) }

    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    /// Every document block, for the order the lists show their tasks in.
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]
    let kind: Kind

    var body: some View {
        // The design's 20s clock: done-ago chips move on, and Today moves at midnight.
        TimelineView(.periodic(from: .now, by: 20)) { context in
            page(now: context.now)
        }
    }

    private func page(now: Date) -> some View {
        let workbench = env.workbench
        let tasks = library.tasksInOutlineOrder(blocks: blocks)
        let groups = Self.groups(kind, tasks: tasks, closing: { workbench.closing[$0.id] != nil }, now: now,
                                 library: library, slots: env.calendar.visibleBlocks)
        let title: String = switch kind {
        case .done: "Done"
        case let .query(text): NXTaskSearch(text, library: library).title
        }
        let count = groups.reduce(0) { $0 + $1.rows.count }
        return NXPageScroll(rowIDs: NXGroupsStack.rowIDs(groups, workbench: workbench)) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                // How many, once there are any; the empty page says why it's empty.
                NXBarePageHeader(title: title,
                                 subtitle: count == 0 ? nil : kind == .done ? "\(count) done" : "\(count) \(count == 1 ? "task" : "tasks")")
                if count == 0 {
                    if kind == .done {
                        EmptyPage(scene: .welcome(checked: true), title: "No completed tasks yet",
                                  message: "Check off a task to see it here.",
                                  action: .init(title: "Go to Today") { workbench.go(.today) })
                    } else {
                        EmptyPage(scene: .search, title: "No matching tasks",
                                  message: "Press ⌘K to try another search.")
                    }
                } else {
                    NXGroupsStack(groups: groups, options: NXRowOptions(showList: kind == .done, now: now))
                        .padding(.top, 18)
                }
            }
            .nxBarePage()
        }
        .modifier(NXPageEntrance())
    }

    /// Done by completion date, keeping Earlier folded.
    static func groups(_ kind: Kind, tasks: [Block], closing: (Block) -> Bool, now: Date,
                       calendar: Calendar = NXFormat.calendar, library: NextLibrary, slots: [PlannedBlock] = []) -> [NXGroup] {
        switch kind {
        case let .query(text):
            return NXTaskSearch(text, library: library, slots: slots).groups(tasks: tasks, library: library, now: now)
        case .done:
            let done = tasks.filter { $0.isCompleted && !closing($0) }.sorted(by: Block.byCompletionDate)
            guard !done.isEmpty else { return [NXGroup(id: "done", rows: [], showHead: false, emptyText: "Nothing done yet.")] }
            func offset(_ task: Block) -> Int {
                TaskWhen.dayOffset(from: now, to: task.completedAt ?? .distantPast, calendar: calendar)
            }
            let buckets: [(String, (Int) -> Bool, Bool)] = [
                ("Today", { $0 == 0 }, true), ("Yesterday", { $0 == -1 }, true), ("Earlier", { $0 < -1 }, false),
            ]
            return buckets.compactMap { title, matches, open in
                let rows = done.filter { matches(offset($0)) }
                return rows.isEmpty ? nil : NXGroup(id: "done-\(title)", title: title, icon: "checkmark", rows: rows,
                                                    collapsible: true, defaultOpen: open)
            }
        }
    }
}

// MARK: Trash

struct NextTrashScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    @Query(filter: #Predicate<Block> { $0.trashID != nil }) private var blocks: [Block]
    @Query(filter: #Predicate<TaskList> { $0.trashID != nil }) private var lists: [TaskList]
    @State private var entries: [TrashEntry] = []
    @State private var query = ""
    /// Whether the last read of Trash failed, which rows read before still show.
    @State private var unreadable = false

    var body: some View {
        let listIDs = Dictionary(blocks.map { ($0.id, $0.listID) }, uniquingKeysWith: { first, _ in first })
        // An entry leaves as the store writes its restore or erase, as in the
        // design, not one reload later: a restored row that had flown out
        // never shows again, and an erased one just goes.
        let held = Set(blocks.compactMap(\.trashID)).union(lists.compactMap(\.trashID))
        let rows = entries.filter { held.contains($0.id) }
        let matches = TrashEntry.matching(query, in: rows)
        NXPageScroll {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: 0).id(ContentReveal.Anchor.pageHeader)
                // How much is here, then the fact that matters about it:
                // nothing is erased on a timer. The iPhone's words.
                NXBarePageHeader(title: "Trash",
                                 subtitle: rows.isEmpty ? "Kept until you empty it"
                                     : "\(rows.count) \(rows.count == 1 ? "item" : "items") · kept until you empty it") {
                    // Empty Trash… asks first, as File ▸ Empty Trash… does (PhoneTrash's ⋯).
                    Menu {
                        Button("Empty Trash…", role: .destructive) { env.confirmsEmptyingTrash = true }
                            .disabled(rows.isEmpty)
                    } label: {
                        NXRoundGlyph(symbol: "ellipsis")
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(NXPressable(.dim))
                    .fixedSize()
                    .help("More")
                    .accessibilityLabel("More")
                }
                if !rows.isEmpty {
                    HStack(spacing: 12) {
                        NXSearchWell(prompt: "Search Trash by name or list", query: $query)
                            .frame(maxWidth: 360)
                        if !query.isEmpty {
                            Text("\(matches.count) of \(rows.count)")
                                .font(.system(size: NXType.body))
                                .monospacedDigit()
                                .foregroundStyle(NX.textSecondary)
                        }
                    }
                    .padding(.top, 18)
                }
                LazyVStack(spacing: 2) {
                    ForEach(matches) { entry in
                        NXTrashRow(entry: entry, list: listIDs[entry.id].flatMap { library.list($0) })
                            .transition(.opacity)
                    }
                }
                .padding(.top, 18)
                if matches.isEmpty && !rows.isEmpty {
                    EmptyPage.trashSearch { query = "" }
                        .padding(.top, 10)
                }
                // Only a read that worked can say it's empty; the notice says why one didn't.
                if rows.isEmpty {
                    VStack(spacing: 12) {
                        if unreadable {
                            NXDashedEmpty(text: "Trash could not be read.")
                            Button("Try Again", action: reload)
                                .buttonStyle(NXPanelButtonStyle(kind: .secondary))
                        } else {
                            EmptyPage.trash
                                // The page's middle, as a Mac window shows a
                                // view with nothing in it, not a strip at its top.
                                .containerRelativeFrame(.vertical, alignment: .center) { height, _ in max(280, height - 300) }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .nxBarePage()
        }
        .modifier(NXPageEntrance())
        .onAppear(perform: reload)
        .onChange(of: blocks.map(\.id) + lists.map(\.id)) {
            withAnimation(NX.ease(300)) { reload() }
        }
    }

    private func reload() {
        do {
            entries = try env.store.trashEntries()
            if entries.isEmpty { query = "" }
            unreadable = false
        } catch {
            unreadable = true
            env.store.trashError = "Trash could not be read. \(error.localizedDescription)"
        }
    }
}

private struct NXTrashRow: View {
    @Environment(\.nxNarrowPage) private var narrow
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let entry: TrashEntry
    /// The list a trashed task still belongs to, while it exists.
    let list: TaskList?
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        let flying = workbench.flying.contains(entry.id)
        let layout = narrow
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 11))
        layout {
            HStack(spacing: 11) {
                // A muted trash glyph, not a task's open circle: nothing here
                // can be checked off until it's restored.
                Image(systemName: entry.isList ? "square.2.layers.3d" : "trash")
                    .font(.system(size: entry.isList ? NXType.headline : NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    // 400 13/1.3 over a 500 12/1 line: each line box
                    // as CSS draws it over SwiftUI's 16pt and 14pt lines, the extra
                    // leading halved around it.
                    let leading = max(0, NXType.body * 1.3 - NX.lineHeight(NXType.body))
                    Text(title)
                        .font(.system(size: NXType.body))
                        .lineSpacing(leading)
                        .foregroundStyle(NX.ink)
                        .lineLimit(2)
                        .padding(.vertical, leading / 2)
                    // Metadata at 12pt in the secondary ink, which reads in dark mode.
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        meta(now: context.now)
                            .font(.system(size: NXType.callout, weight: .medium))
                            .foregroundStyle(NX.textSecondary)
                            .lineLimit(narrow ? 2 : 1)
                            // The line without its list's glyph, which reads as a symbol's name.
                            .accessibilityLabel(metaText(now: context.now))
                    }
                    .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // One element, as it reads; Put back and Hold to Erase stay buttons of their own.
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 11) {
                // Named, as Hold to Erase beside it is, in the iPhone's words. The
                // same line-height 1 label, so the two buttons are one height.
                Button { workbench.restore(entry) } label: {
                    Text("Put back")
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .padding(.vertical, (NXType.callout - NX.lineHeight(NXType.callout)) / 2)
                }
                .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.06), radius: 7,
                                                padding: EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9),
                                                foreground: NX.textSecondary, hoverForeground: NX.ink))
                .fixedSize()
                .accessibilityLabel("Put back \(title)")
                // Put back always; the red only under the pointer or the keyboard,
                // as Today's tools, so a page of rows isn't a column of red words.
                NXHoldButton(title: "Hold to erase", holdingTitle: "Keep holding…",
                             padding: EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9), radius: 7, rest: 0,
                             confirmation: "Erase “\(title)”?", revealed: hovering) {
                    workbench.erase([entry.id])
                }
            }
            .padding(.leading, narrow ? 20 : 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(hovering ? NX.ink(0.03) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        // The design's fixed flight, whatever the Motion setting: the fade on
        // CSS's ease, the slide on the standard curve. Reduce Motion only
        // fades it, as its hint promises.
        .animation(NX.ease(300)) { $0.opacity(flying ? 0 : 1) }
        .animation(NX.ease(300)) { $0.offset(x: flying && style.slides ? -56 : 0) }
        .onHover { hovering = $0 }
    }

    private var title: String { entry.title.isEmpty ? "Untitled" : entry.title }

    /// The line after where it was, as the iPhone's says it: what a task's
    /// Put back and Hold to Erase take with it, and when it was deleted; a
    /// list's items, and when.
    private func tail(now: Date) -> String {
        let ago = entry.metadata.map { NXFormat.relative($0.deletedAt, now: now) }
        if entry.isList {
            let items = entry.blockCount == 1 ? "1 item" : "\(entry.blockCount) items"
            return [items, ago.map { "deleted \($0)" }].compactMap { $0 }.joined(separator: " · ")
        }
        return [entry.nestedSummary, ago].compactMap { $0 }.joined(separator: " · ")
    }

    /// The meta line as VoiceOver reads it.
    private func metaText(now: Date) -> String {
        if entry.isList { return "List · \(tail(now: now))" }
        guard let metadata = entry.metadata else { return tail(now: now).capitalizedFirstLetter }
        return [metadata.formerLocation, tail(now: now)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func meta(now: Date) -> Text {
        if entry.isList { return Text(verbatim: "List · \(tail(now: now))") }
        // One entry holds a task with its subtasks, so the row says what
        // Put back and Hold to Erase take with it, after its place so a
        // narrow row truncates the summary first.
        let rest = tail(now: now)
        guard let metadata = entry.metadata else { return Text(verbatim: rest.capitalizedFirstLetter) }
        // The icon the list had when this was deleted, older items the list's
        // current one: its symbol, or its ring where an emoji was.
        let glyph = list.map { NXListGlyph.text($0, size: NXType.callout) }
            ?? NXListGlyph.text(metadata.listIcon ?? ListIcon.ring, size: NXType.callout)
        return rest.isEmpty ? Text("\(glyph) \(metadata.formerLocation)") : Text("\(glyph) \(metadata.formerLocation) · \(rest)")
    }
}

/// Press and hold for 900 ms to act at once, the fill growing left to right
/// while held; leaving early cancels. Anything short of the hold asks
/// `confirmation` first, in a Next sheet like Settings' confirmations: a
/// click let go early, VoiceOver's action, and Space or Return once Tab has
/// reached it with Keyboard navigation on. So the pointer, the keyboard and
/// VoiceOver all reach the same question, and the hold is only a shortcut
/// past it (Pointing devices › Best practices: "Provide a consistent
/// experience ... whether people are using gestures, eyes, a pointing
/// device, or a keyboard").
struct NXHoldButton: View {
    let title: String
    /// Replaces the title while held; nil keeps it.
    var holdingTitle: String?
    var icon: String?
    var size: CGFloat = NXType.callout
    var padding = EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9)
    var radius: CGFloat = 7
    /// Red opacity at rest; at least 0.08 under the pointer.
    var rest: Double = 0.08
    let confirmation: String
    var confirmLabel = "Erase"
    /// The confirmation's button in the destructive style, and Return
    /// pressing it, as `NXConfirmationSheet` takes them.
    var confirmsDestructively = true
    var returnConfirms = false
    /// Drawn at rest; false shows it only under the row's pointer or with
    /// the keyboard on it, though VoiceOver always reaches it.
    var revealed = true
    let action: () -> Void

    @FocusState private var focused: Bool
    @State private var holding = false
    @State private var hovering = false
    @State private var progress: CGFloat = 0
    @State private var bounds: CGSize = .zero
    @State private var timer: Task<Void, Never>?
    @State private var confirming = false

    var body: some View {
        // Out of sight, its colours go clear rather than the button: VoiceOver
        // and the keyboard still reach it.
        let shown = revealed || focused || holding || hovering
        // A line-height 1 label and the design's 14pt icon box, whatever the
        // symbol's own height: Hold to Erase is 24pt, Hold to Empty Trash 28.
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: size + 2)).frame(height: 14) }
            Text(holding ? holdingTitle ?? title : title)
                .padding(.vertical, (size - NX.lineHeight(size)) / 2)
        }
        .font(.system(size: size, weight: .semibold))
        // Red, as it destroys: the deadline's red, the only one (DESIGN.md, Tokens).
        .foregroundStyle(shown ? NX.deadline : .clear)
        .padding(padding)
        .background {
            ZStack(alignment: .leading) {
                NX.deadline.opacity(hovering ? max(rest, 0.08) : shown ? rest : 0)
                GeometryReader { proxy in
                    NX.deadline.opacity(0.28).frame(width: proxy.size.width * progress)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(NXMotion.hover, value: shown)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onGeometryChange(for: CGSize.self, of: \.size) { bounds = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !isOver(value.location) { cancel() } else if !holding && timer == nil { start() }
                }
                .onEnded { value in
                    // Let go before the hold ran its course, on the button:
                    // a click, which asks first. A finished hold has acted.
                    let clicked = holding && isOver(value.location)
                    cancel()
                    if clicked { confirming = true }
                }
        )
        .onHover {
            hovering = $0
            if !$0 { cancel() }
        }
        .onDisappear { cancel() }
        .focusable(interactions: .activate)
        .focused($focused)
        .onKeyPress(keys: [.space, .return]) { _ in
            confirming = true
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { confirming = true }
        .sheet(isPresented: $confirming) {
            NXConfirmationSheet(title: confirmation, message: "This can’t be undone.", confirm: confirmLabel,
                                isDestructive: confirmsDestructively, returnConfirms: returnConfirms, action: action)
        }
    }

    /// Whether the pointer is on the button, give or take 4pt.
    private func isOver(_ point: CGPoint) -> Bool {
        CGRect(origin: .zero, size: bounds).insetBy(dx: -4, dy: -4).contains(point)
    }

    private func start() {
        holding = true
        withAnimation(.linear(duration: 0.9)) { progress = 1 }
        timer = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            action()
            reset()
        }
    }

    private func cancel() {
        guard holding || timer != nil else { return }
        timer?.cancel()
        reset()
    }

    private func reset() {
        timer = nil
        holding = false
        // The fill goes at once as the hold ends, as the design's.
        progress = 0
    }
}
