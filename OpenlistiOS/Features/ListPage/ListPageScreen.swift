//
//  ListPageScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// A list's page (mockup 10), the screen become the list (ios-taste, the
/// Contacts poster; docs/design/ios-taste/C.md): its colour behind the top
/// bar, its glyph on a glass disc, its name, a glass card of how far through
/// it is, then its tasks as its document orders them with subtasks under their task, the
/// done ones folded under "N done", and lists nested in it. The check-circle
/// selects many (mockup 11); the menu renames, sorts, archives or trashes it,
/// trashing at once with Undo, as its long-press menu on Lists does.
/// The glyph, like the menu's Icon & colour, changes the list's icon and colour.
struct ListPageScreen: View {
    let listID: UUID
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.showsWorkspaceToolbar) private var showsSidebar
    @Query private var blocks: [Block]
    @State private var isSelecting = false
    @State private var showsDone: Bool?
    @State private var renaming = false
    @State private var name = ""
    @State private var namesChild = false
    @State private var editsAppearance = false
    @State private var activeSection: UUID?
    @State private var sectionDrafts: [UUID: String] = [:]
    @State private var addedTask: UUID?

    init(listID: UUID) {
        self.listID = listID
        _blocks = Query(filter: #Predicate<Block> { $0.listID == listID && $0.trashID == nil })
    }

    var body: some View {
        ScrollViewReader { scroll in screen(scroll: scroll) }
    }

    private func screen(scroll: ScrollViewProxy) -> some View {
        let navigator = env.navigator
        let list = env.store.list(id: listID)
        let document = ListDocument(blocks: blocks, sorting: list?.sorting ?? .manual, closing: env.actions.closing)
        let page = document.page
        let allowsTaskEntry = list?.isEffectivelyArchived == false && !isSelecting
        let items = document.items(allowsTaskEntry: allowsTaskEntry)
        let activeEntryVisible = activeSection.map { section in items.contains { $0.id == .taskEntry(section) } } ?? false
        let addedTaskIsVisible = addedTask.map { id in page.rows.contains { $0.id == id } } ?? false
        let children = list.map(library.children(of:)) ?? []
        let doneOpen = showsDone ?? list?.showsCompleted(default: env.settings.showsCompletedTasks) ?? false
        let hex = list.map { $0.isSystemInbox ? ListAccent.inboxHex : $0.accent.hex } ?? ListAccent.graphite.hex
        let figures = list.map { library.figures(for: $0, now: env.now, calendar: env.settings.calendar) } ?? ListFigures()
        let isEmpty = page.rows.isEmpty && page.completed.isEmpty && children.isEmpty
        return OLScreen(identifier: PhoneRoute.list(listID).screenIdentifier) {
            OLPosterHeader(hex: hex) {
                VStack(spacing: 0) {
                    // Opened from an iPad's sidebar, which shows where it is
                    // and is the way back, the page has no bar of its own.
                    if !env.isSidebarPlace(.list(listID), showsSidebar: showsSidebar) {
                        OLTopBar {
                            OLGlassBackButton(env.backTitle(for: .list(listID))) { navigator.pop() }
                                .padding(.leading, 10)
                        } trailing: {
                            // Beside a sidebar they're in the window's toolbar,
                            // in one row with its own buttons (below).
                            if !showsSidebar {
                                HStack(spacing: 10) {
                                    selectButton(document, glass: true) { OLGlassCircle("checkmark.circle") }
                                    if let list { menu(list) { OLGlassCircle("ellipsis") } }
                                }
                                .padding(.trailing, 10)
                            }
                        }
                    }
                    monogram(list)
                        .padding(.top, 6)
                    OLTitle(list?.displayTitle ?? "List")
                        .multilineTextAlignment(.center)
                        .padding(.top, 14)
                        .padding(.horizontal, 12)
                    // "Empty" with no tasks at all, as its card says, not "All done".
                    OLListProgressCard(open: page.openCount, total: figures.total, hex: hex,
                                       archived: list?.isEffectivelyArchived == true)
                        .padding(.top, 20)
                }
                .padding(.bottom, 8)
            }
        } content: {
            if isEmpty {
                let archived = list?.isEffectivelyArchived == true
                // Archived, it offers its way back; a list archived with its
                // parent comes back with the parent, as on the Mac.
                let unarchives = archived && list?.isArchived == true
                OLSkeletonState(.rows(3), title: "Nothing here yet",
                                message: archived ? "This list is archived." : "Tasks you add to this list show here.",
                                actionTitle: archived ? (unarchives ? "Unarchive" : nil) : "Add a task") {
                    if !archived { navigator.open(.capture(CaptureRequest(listID: listID))) }
                    else if let list { env.actions.setArchived(false, for: list) }
                }
                .padding(.top, 28)
            }
            if !items.isEmpty {
                documentCard(document, items: items)
            }
            if !page.completed.isEmpty {
                OLFold("done", count: page.completed.count,
                       isExpanded: Binding(get: { doneOpen }, set: { showsDone = $0 })) {
                    OLCardRows(page.completed, lazy: true, shadow: .softCard) { task, separator in
                        PhoneTaskRow(task: task, context: .list, separator: separator)
                    }
                }
                .accessibilityIdentifier("list.done")
            }
            if !children.isEmpty {
                OLGroup("Lists") {
                    OLListGrid {
                        ForEach(children) { child in
                            ListShelfCard(list: child, shadow: .softCard) { navigator.open(.list(child.id)) }
                        }
                    }
                }
            }
        }
        .toolbar {
            // The page's Select and options join the window's toolbar row,
            // after its Say tasks and + (the toolbar orders the window's
            // items first), rather than a second row of buttons under the
            // bar. Select mode has a bar of its own.
            if showsSidebar, !isSelecting {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    selectButton(document, glass: false) { Label("Select tasks", systemImage: "checkmark.circle") }
                    if let list { menu(list) { Label("List options", systemImage: "ellipsis") } }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
        }
        .modifier(SelectMode(isSelecting: $isSelecting, listTitle: list?.displayTitle ?? "",
                             tasks: document.selectableTasks))
        .alert("Rename list", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if let list { env.actions.rename(list, to: name) } }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("New list inside", isPresented: $namesChild) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                if let list, let child = env.actions.createList(named: name, under: list) { navigator.open(.list(child.id)) }
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .sheet(isPresented: $editsAppearance) {
            if let list { ListAppearanceSheet(list: list) }
        }
        // Somewhere else taking the screen takes its questions with it.
        .onChange(of: env.navigator.arrivals) {
            renaming = false
            namesChild = false
            editsAppearance = false
            activeSection = nil
        }
        .onChange(of: activeEntryVisible) { _, visible in
            if !visible { activeSection = nil }
        }
        .onChange(of: addedTaskIsVisible) { _, visible in
            guard visible else { return }
            addedTask = nil
            guard let activeSection else { return }
            // The entry moves with the new row. Keep it above the Undo tray
            // that appears at the bottom of the keyboard's safe area.
            withAnimation(style.animation(.easeOut(duration: 0.2))) {
                scroll.scrollTo(ListDocument.Item.ID.taskEntry(activeSection), anchor: .center)
            }
        }
        .onAppear { list.map(env.store.markOpened) }
        .onDisappear { activeSection = nil }
    }

    private func documentCard(_ document: ListDocument, items: [ListDocument.Item]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                switch item {
                case let .block(row, previousTaskDepth):
                    if row.block.isTask {
                        ListDocumentTaskRow(row: row, separator: .task(depth: row.depth, previousDepth: previousTaskDepth),
                                            canDisclose: document.canDisclose(row), progress: document.progress(for: row.block))
                    } else {
                        ListDocumentTextRow(row: row, canDisclose: document.canDisclose(row))
                    }
                case let .taskEntry(heading):
                    let headingID = heading.id
                    ListSectionTaskEntry(headingID: headingID, headingTitle: heading.displayTitle,
                                         activeSection: $activeSection, draft: draft(for: headingID)) { title in
                        addTask(title, under: headingID)
                    }
                    .id(item.id)
                }
            }
        }
        .olCard(shadow: .softCard)
        .padding(.top, 14)
    }

    /// The list's glyph on a 120 pt glass disc, which opens its Icon & colour.
    @ViewBuilder private func monogram(_ list: TaskList?) -> some View {
        // The Inbox in the tray glyph its tab and sidebar row wear.
        let icon = list?.isSystemInbox == true ? "tray" : list?.icon ?? "📋"
        let hex = list.map { $0.isSystemInbox ? ListAccent.inboxHex : $0.accent.hex }
        let disc = Group {
            if ListIcon.isSymbolName(icon) {
                OLGlassMonogram(symbol: icon, accent: hex)
            } else {
                OLGlassMonogram(icon.isEmpty ? "📋" : icon, accent: hex)
            }
        }
        if let list, !list.isSystemInbox {
            Button { editsAppearance = true } label: {
                disc.contentShape(.circle).contentShape(.hoverEffect, .circle)
            }
            .buttonStyle(OLPressStyle(hover: .lift))
            .accessibilityLabel("Icon & colour")
            .accessibilityValue(ListIcon.isSymbolName(icon) ? "" : icon)
            .accessibilityIdentifier("list.icon")
        } else {
            disc
        }
    }

    /// Select many, dimmed with nothing open to select; dimmed, it still
    /// answers a tap with why. `glass`: drawn on the page as a glass disc,
    /// rather than an item the toolbar draws.
    @ViewBuilder
    private func selectButton(_ document: ListDocument, glass: Bool, @ViewBuilder label: () -> some View) -> some View {
        let button = Button { isSelecting = true } label: { label() }
        if glass {
            selectState(button.buttonStyle(OLPressStyle()), document: document)
        } else {
            selectState(button, document: document)
        }
    }

    private func selectState(_ button: some View, document: ListDocument) -> some View {
        let nothingToSelect = document.selectableTasks.isEmpty
        return button
            .disabled(nothingToSelect)
            .accessibilityLabel("Select tasks")
            .accessibilityHint(nothingToSelect ? "No open tasks to select" : "")
            .accessibilityIdentifier("list.select")
            .overlay {
                if nothingToSelect {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture {
                            env.tray.show("No open tasks to select", icon: "checkmark.circle", tone: .neutral, seconds: 3)
                        }
                        .accessibilityHidden(true)
                }
            }
    }

    private func draft(for headingID: UUID) -> Binding<String> {
        Binding(get: { sectionDrafts[headingID, default: ""] },
                set: { sectionDrafts[headingID] = $0.isEmpty ? nil : $0 })
    }

    private func addTask(_ title: String, under headingID: UUID) -> Bool {
        do {
            let task = try env.store.saveCapture(.init(title: title), destinationID: listID, headingID: headingID)
            addedTask = task.id
            env.actions.reportCapture(task)
            return true
        } catch {
            env.tray.show("Couldn’t add the task. Try again.", icon: "exclamationmark.circle", tone: .danger, seconds: 5)
            env.haptics.play(.error)
            return false
        }
    }

    private func menu(_ list: TaskList, @ViewBuilder label: () -> some View) -> some View {
        Menu {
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
                Button("New list inside", systemImage: "plus.square.on.square") {
                    name = ""
                    namesChild = true
                }
                Divider()
                // Gone to Trash, its page goes back to where it came from.
                ListMenuItems(list: list) { env.navigator.pop() }
            }
        } label: {
            label()
        }
        .accessibilityLabel("List options")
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
