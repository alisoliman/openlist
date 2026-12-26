//
//  ListPageScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// A list's page as the design canvas draws it (`PhoneList`): back, share and
/// ⋯ in glass circles; its progress ring in its colour beside its name; its
/// summary; then its document straight on the page, headings and tasks with
/// subtasks under their task, the done ones folded under "N done", and the
/// lists inside it as white cards; empty, where its first task goes
/// (`PhoneEmptyList`, `ListEmptyState`). ⋯ selects many, renames, sorts,
/// archives or trashes it, trashing at once with Undo, as its long-press
/// menu on Lists does. The ring, like the menu's Icon & colour, changes the
/// list's colour.
struct ListPageScreen: View {
    let listID: UUID
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.showsWorkspaceToolbar) private var showsSidebar
    @Query private var blocks: [Block]
    @State private var showsDone: Bool?
    @State private var renaming = false
    @State private var name = ""
    @State private var makesChild = false
    @State private var editsAppearance = false
    @State private var activeSection: UUID?
    @State private var sectionDrafts: [UUID: String] = [:]
    @State private var addedTask: UUID?
    @State private var sharing: ShareItem?
    // Keep the same section controls as an iPad window narrows to the dock.
    private let usesHeadingActions = UIDevice.current.userInterfaceIdiom == .pad
    @ScaledMetric(relativeTo: .body) private var entryTrayRoom: CGFloat = 56

    init(listID: UUID) {
        self.listID = listID
        _blocks = Query(filter: #Predicate<Block> { $0.listID == listID && $0.trashID == nil })
    }

    var body: some View {
        ScrollViewReader { scroll in screen(scroll: scroll) }
    }

    /// This list's page, as its selection knows it.
    private var selectionScope: String { PhoneSelection.scope(for: .list(listID)) ?? "" }

    private func screen(scroll: ScrollViewProxy) -> some View {
        let navigator = env.navigator
        let list = env.store.list(id: listID)
        let document = ListDocument(blocks: blocks, sorting: list?.sorting ?? .manual, closing: env.actions.closing)
        let page = document.page
        let isSelecting = env.selection.isSelecting(in: selectionScope)
        let allowsTaskEntry = list?.isEffectivelyArchived == false && !isSelecting
        let entry: ListDocument.Entry = usesHeadingActions ? .heading(active: activeSection) : .footer
        let items = document.items(entry: allowsTaskEntry ? entry : .hidden)
        let activeEntryVisible = activeSection.map { section in items.contains { $0.id == .taskEntry(section) } } ?? false
        let addedTaskIsVisible = addedTask.map { id in page.rows.contains { $0.id == id } } ?? false
        let children = list.map(library.children(of:)) ?? []
        let doneOpen = showsDone ?? list?.showsCompleted(default: env.settings.showsCompletedTasks) ?? false
        let figures = list.map { library.figures(for: $0, now: env.now, calendar: env.settings.calendar) } ?? ListFigures()
        let isEmpty = page.rows.isEmpty && page.completed.isEmpty && children.isEmpty
        let progress = figures.total > 0 ? Double(figures.total - figures.open) / Double(figures.total) : 0
        // Steps for a list just made, suggested on this iPhone (`PhoneDraft`).
        let offersSteps = list.map { ListSuggestedSteps.offers($0, env: env, library: library) } ?? false
        return OLScreen(identifier: PhoneRoute.list(listID).screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                let back = env.isSidebarPlace(.list(listID), showsSidebar: showsSidebar) ? nil
                    : OLRoundBackButton(env.backTitle(for: .list(listID))) { navigator.pop() }
                OLPageHeading(back: back, titleSpacing: 18) {
                    HStack(alignment: .center, spacing: 12) {
                        tile(list, progress: progress)
                        OLTitle(list?.displayTitle ?? "List", size: 32)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, OLMetrics.contentInset)
                } actions: {
                    if let list {
                        // Nothing to share yet on an empty list (`PhoneEmptyList`).
                        if !isEmpty {
                            OLRoundButton("square.and.arrow.up", label: "Share", identifier: "list.share") {
                                sharing = ShareItem(text: MarkdownExporter.sharedText(for: list, store: env.store))
                            }
                        }
                        menu(list, document: document) { OLRoundGlyph(symbol: "ellipsis") }
                    }
                }
                if let summary = list?.summary.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
                    Text(summary)
                        .font(.callout)
                        .foregroundStyle(OL.mutedStrong)
                        .lineSpacing(4)
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.top, 14)
                        .accessibilityIdentifier("list.summary")
                } else if !offersSteps, !isEmpty || list?.isEffectivelyArchived == true {
                    // While steps are on offer the offer says what's here
                    // (`PhoneDraft`), and an empty list's page says so under
                    // its New task row (`PhoneEmptyList`).
                    Text(Self.figuresLine(open: page.openCount, total: figures.total,
                                          archived: list?.isEffectivelyArchived == true))
                        .font(OLFont.meta)
                        .foregroundStyle(OL.muted)
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.top, 8)
                        .contentTransition(.numericText())
                }
            }
        } content: {
            if let list, offersSteps {
                ListSuggestedSteps(list: list)
            }
            if isEmpty && !offersSteps {
                if list?.isEffectivelyArchived == true {
                    // Archived, it offers its way back; a list archived with
                    // its parent comes back with the parent, as on the Mac.
                    OLSkeletonState(.rows(3), title: "Nothing here yet", message: "This list is archived.",
                                    actionTitle: list?.isArchived == true ? "Unarchive" : nil) {
                        if let list { env.actions.setArchived(false, for: list) }
                    }
                    .padding(.top, 28)
                } else {
                    ListEmptyState(showsRow: !usesHeadingActions) {
                        navigator.open(.capture(CaptureRequest(listID: listID)))
                    }
                    .padding(.top, 24)
                }
            }
            if !items.isEmpty {
                documentCard(document, items: items)
            }
            PhoneOfflineLine()
            if !page.completed.isEmpty {
                OLQuietFold("\(page.completed.count) done", identifier: "list.done",
                            isExpanded: Binding(get: { doneOpen }, set: { showsDone = $0 })) {
                    OLPageRows(page.completed, lined: false, lazy: true) { task, _ in
                        PhoneTaskRow(task: task, context: .list)
                    }
                }
                .padding(.top, 10)
            }
            if !children.isEmpty {
                VStack(spacing: 8) {
                    ForEach(children) { child in
                        ListChildCard(list: child) { navigator.open(.list(child.id)) }
                    }
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 8)
            }
        }
        .environment(\.olRowDensity, .list)
        // The last editor needs to clear Undo as well as the keyboard.
        .safeAreaPadding(.bottom, usesHeadingActions && activeEntryVisible ? entryTrayRoom : 0)
        .preference(key: PadInlineEntryKey.self, value: usesHeadingActions && activeEntryVisible)
        // A row coming or going moves the page in one animation, its
        // collapse (`olRow`) and everything under it together.
        .animation(style.fading(OLStyle.snappy),
                   value: items.map { AnyHashable($0.id) } + page.completed.map { AnyHashable($0.id) })
        // The iPad's keys reach rows not drawn yet, the done ones while their
        // fold is open, whether or not any are open.
        .padRowOrder(Self.rowOrder(items, done: doneOpen ? page.completed : []))
        .sheet(item: $sharing) { ShareSheet(item: $0) }
        .olSelectionScope(selectionScope)
        .olPullToSearch { navigator.openSearch() }
        .onChange(of: document.selectableTasks.map(\.id)) { _, ids in env.selection.keep(Set(ids)) }
        .alert("Rename list", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if let list { env.actions.rename(list, to: name) } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .sheet(isPresented: $makesChild) {
            if let list { NewListSheet(parent: list, lists: library.lists) { navigator.open(.list($0.id)) } }
        }
        .sheet(isPresented: $editsAppearance) {
            if let list { ListAppearanceSheet(list: list) }
        }
        // Somewhere else taking the screen takes its questions with it.
        .onChange(of: env.navigator.arrivals) {
            renaming = false
            makesChild = false
            editsAppearance = false
            activeSection = nil
        }
        .onChange(of: activeEntryVisible) { _, visible in
            if !visible { activeSection = nil }
        }
        .onChange(of: activeSection) { _, section in
            // Reveal a distant editor without moving an already visible one.
            guard usesHeadingActions, let section else { return }
            scroll.scrollTo(ListDocument.Item.ID.taskEntry(section))
        }
        .onChange(of: addedTaskIsVisible) { _, visible in
            guard visible else { return }
            addedTask = nil
            guard let activeSection else { return }
            // The entry moves with the new row. Keep it above the Undo tray
            // that appears at the bottom of the keyboard's safe area.
            withAnimation(style.animation(OLStyle.press)) {
                scroll.scrollTo(ListDocument.Item.ID.taskEntry(activeSection), anchor: usesHeadingActions ? nil : .center)
            }
        }
        .onAppear { list.map(env.store.markOpened) }
        .onDisappear { activeSection = nil }
    }

    /// The page's task rows in order, for the iPad's keys: the document's,
    /// then the done ones.
    static func rowOrder(_ items: [ListDocument.Item], done: [Block]) -> [PadRowEntry] {
        items.compactMap { item -> PadRowEntry? in
            guard case let .block(row, _) = item, row.block.isTask else { return nil }
            return PadRowEntry(task: row.block.id, scrollID: item.id)
        } + done.map { PadRowEntry(task: $0.id, scrollID: $0.id) }
    }

    private func documentCard(_ document: ListDocument, items: [ListDocument.Item]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                switch item {
                case let .block(row, offersAdd):
                    Group {
                        if row.block.isTask {
                            ListDocumentTaskRow(row: row, separator: .none,
                                                canDisclose: document.canDisclose(row), progress: document.progress(for: row.block))
                        } else {
                            ListDocumentTextRow(row: row, canDisclose: document.canDisclose(row),
                                                hasDraft: sectionDrafts[row.id]?.contains { !$0.isWhitespace } == true,
                                                addTask: offersAdd ? { activeSection = row.id } : nil)
                        }
                    }
                    // A row leaving collapses, the rest closing up with it.
                    .transition(.olRow(reduceMotion: style.reduceMotion))
                case let .taskEntry(heading):
                    let headingID = heading.id
                    ListSectionTaskEntry(headingID: headingID, headingTitle: heading.displayTitle,
                                         usesHeadingActions: usesHeadingActions,
                                         activeSection: $activeSection, draft: draft(for: headingID)) { title in
                        addTask(title, under: headingID)
                    }
                    .id(item.id)
                }
            }
        }
        .padding(.horizontal, OLMetrics.contentInset)
        .padding(.top, 14)
    }

    /// "7 open · 2 of 9 done", for a list with no summary of its own.
    static func figuresLine(open: Int, total: Int, archived: Bool) -> String {
        if archived { return "Archived" }
        if total == 0 { return "Empty" }
        if open == 0 { return "All done" }
        let done = total - open
        return done == 0 ? "\(open) open" : "\(open) open · \(done) of \(total) done"
    }

    /// The list's ring, or its symbol, in its colour, which opens its Icon
    /// & colour; the Inbox's tray.
    @ViewBuilder private func tile(_ list: TaskList?, progress: Double) -> some View {
        if let list, !list.isSystemInbox {
            Button { editsAppearance = true } label: {
                OLListMark(list: list, progress: progress, size: 30)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .contentShape(.hoverEffect, .circle)
            }
            .buttonStyle(OLPressStyle(hover: .lift))
            .padding(-7)
            .accessibilityLabel("Icon & colour")
            // Its colour, and its symbol if it has one: the ring is the
            // list's icon otherwise, its emoji no longer drawn (DESIGN.md,
            // "List icons").
            .accessibilityValue([list.accent.title, OLListSymbol(icon: list.icon)?.title]
                .compactMap(\.self).joined(separator: ", "))
            .accessibilityIdentifier("list.icon")
        } else {
            OLInboxMark(size: 34)
        }
    }


    private func draft(for headingID: UUID) -> Binding<String> {
        Binding(get: { sectionDrafts[headingID, default: ""] },
                set: { sectionDrafts[headingID] = $0.isEmpty ? nil : $0 })
    }

    private func addTask(_ title: String, under headingID: UUID) -> Bool {
        do {
            let task = try env.store.saveCapture(.init(title: title), destinationID: listID, headingID: headingID,
                                                 calendar: env.settings.calendar)
            addedTask = task.id
            // The destination is already on screen. A long list name would
            // turn Undo into a multi-line panel over the next task.
            env.actions.reportCapture([task], text: usesHeadingActions ? "Task added" : nil)
            return true
        } catch {
            env.tray.show("Couldn’t add the task. Try again.", icon: "exclamationmark.circle", tone: .danger, seconds: 5)
            env.haptics.play(.error)
            return false
        }
    }

    private func menu(_ list: TaskList, document: ListDocument, @ViewBuilder label: () -> some View) -> some View {
        Menu {
            Button("Select tasks", systemImage: "checkmark.circle") { env.selection.begin(in: selectionScope) }
                .disabled(document.selectableTasks.isEmpty)
                .accessibilityIdentifier("list.select")
            Button("Search", systemImage: "magnifyingglass") { env.navigator.openSearch() }
                .accessibilityIdentifier("list.search")
            if !list.isSystemInbox {
                Button("Rename", systemImage: "pencil") {
                    name = list.title
                    renaming = true
                }
                Button("Icon & colour", systemImage: "face.smiling") { editsAppearance = true }
            }
            Picker(selection: Binding(get: { list.sorting }, set: { env.store.setSorting($0, for: list) })) {
                ForEach(ListSorting.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: {
                Label("Sort by", systemImage: "arrow.up.arrow.down")
            }
            .pickerStyle(.menu)
            Picker(selection: Binding(get: { list.completedVisibility },
                                      set: { env.store.setCompletedVisibility($0, for: list); showsDone = nil })) {
                ForEach(TaskList.CompletedVisibility.allCases) { Text($0.title).tag($0) }
            } label: {
                Label("Done tasks", systemImage: "checkmark.circle")
            }
            .pickerStyle(.menu)
            if !list.isSystemInbox {
                // An archived list takes no new lists inside it.
                if !list.isEffectivelyArchived {
                    Button("New list inside", systemImage: "plus.square.on.square") { makesChild = true }
                }
                Divider()
                // Gone to Trash, its page goes back to where it came from.
                ListMenuItems(list: list) { env.navigator.pop() }
            }
        } label: {
            label()
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("More")
        .accessibilityIdentifier("list.options")
    }
}

/// A list's archive and trash items, in its long-press menu and on its page.
/// Move to Trash acts at once, with Undo in the tray, rather than asking
/// first: it's common and undoable (Alerts › Best practices: "Avoid
/// displaying alerts for common, undoable actions, even when they're
/// destructive").
struct ListMenuItems: View {
    let list: TaskList
    /// Runs once the list has gone to Trash: its own page goes back.
    var trashed: (() -> Void)?
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        if !list.isSystemInbox {
            Button(list.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox") {
                env.actions.setArchived(!list.isArchived, for: list)
            }
            Button("Move to Trash", systemImage: "trash", role: .destructive) {
                if env.actions.trashList(list) { trashed?() }
            }
        }
    }
}

extension PhoneEnvironment {
    /// Whether `route` is a place an iPad's sidebar lists and highlights (a
    /// list, Find), opened from it as its tab's first page. Its page leaves
    /// out a back button: the sidebar is the way back, and both at once are
    /// two navigations for one place.
    func isSidebarPlace(_ route: PhoneRoute, showsSidebar: Bool) -> Bool {
        showsSidebar && navigator.path(for: navigator.tab).first == route
    }
}

/// A list inside this one, as the canvas draws a page's notes: a white card
/// of its ring, its name and a chevron.
struct ListChildCard: View {
    let list: TaskList
    let action: () -> Void
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                OLListRowMark(list: list, size: 18)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(list.displayTitle)
                        .font(OLFont.note)
                        .foregroundStyle(OL.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(library.cardDetail(for: list))
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
                        .monospacedDigit()
                        .layoutPriority(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OL.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(OL.Tint.pill.color, in: .rect(cornerRadius: OLMetrics.noteRadius, style: .continuous))
            .contentShape([.interaction, .hoverEffect], .rect(cornerRadius: OLMetrics.noteRadius, style: .continuous))
        }
        .buttonStyle(OLPressStyle())
        .contextMenu { ListMenuItems(list: list) }
        .accessibilityLabel(list.displayTitle)
        .accessibilityValue(library.cardDetail(for: list))
    }
}
