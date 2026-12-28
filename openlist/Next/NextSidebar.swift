//
//  NextSidebar.swift
//  openlist
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What a list in the sidebar takes: another list, or the rows a task row
/// or a list document's grip drags, in this library's own payloads.
private nonisolated struct NXSidebarDrop: Transferable {
    let value: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: UTType(exportedAs: DragPayload.listTypeIdentifier)) { data in
            NXSidebarDrop(value: String(decoding: data, as: UTF8.self))
        }
        DataRepresentation(importedContentType: UTType(exportedAs: DragPayload.blockTypeIdentifier)) { data in
            NXSidebarDrop(value: String(decoding: data, as: UTF8.self))
        }
    }
}

/// What the Inbox takes: only rows, as it can't take a list.
private nonisolated struct NXSidebarRowDrop: Transferable {
    let value: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: UTType(exportedAs: DragPayload.blockTypeIdentifier)) { data in
            NXSidebarRowDrop(value: String(decoding: data, as: UTF8.self))
        }
    }
}

/// What a sidebar section takes: only a list, so a row dragged over it
/// marks no drop it would refuse.
private nonisolated struct NXSidebarListDrop: Transferable {
    let value: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: UTType(exportedAs: DragPayload.listTypeIdentifier)) { data in
            NXSidebarListDrop(value: String(decoding: data, as: UTF8.self))
        }
    }
}

struct NextSidebar: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Query(filter: #Predicate<Block> { $0.trashID != nil }) private var trashedBlocks: [Block]
    @Query(filter: #Predicate<TaskList> { $0.trashID != nil }) private var trashedLists: [TaskList]
    @State private var renaming: Renaming?
    @State private var renameDraft = ""
    @FocusState private var renameFocused: Bool
    /// The list row or section header a drag is over.
    @State private var dropTargetID: UUID?

    /// What the shared rename field is editing.
    private enum Renaming: Equatable {
        case list(UUID)
        case section(UUID)
    }

    private var workbench: Workbench { env.workbench }
    private var route: AppRoute { env.navigator.route }

    /// Trash entries: a trashed list counts once, not once per item inside it.
    private var trashCount: Int {
        trashedBlocks.filter { $0.trashID == $0.id }.count + trashedLists.filter { $0.trashID == $0.id }.count
    }

    var body: some View {
        let showsAgents = !NXAgentsCorner.ids(env).isEmpty
        VStack(alignment: .leading, spacing: 18) {
            topRow
            searchField
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(spacing: 1) {
                            ForEach(NavItem.all, id: \.route) { item in navRow(item) }
                            if env.chatGPT.showsHandoffs {
                                NXSidebarRow(on: route == .handoffs, pulsing: false, title: "Handoffs",
                                             value: env.chatGPT.statusSummary) {
                                    Image(systemName: "paperplane").font(.system(size: NXGlyph.row))
                                        .foregroundStyle(NX.textSecondary).frame(width: 16)
                                    Text("Handoffs")
                                        .font(.system(size: NXType.body, weight: route == .handoffs ? .semibold : .regular))
                                        .foregroundStyle(NX.ink)
                                    Spacer(minLength: 4)
                                    HandoffBadge(connection: env.chatGPT)
                                } action: { workbench.go(.handoffs) }
                                .accessibilityIdentifier("sidebar.handoffs")
                            }
                        }
                        listsBlock
                    }
                    .modifier(NXSidebarSelectionWell())
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                // Lists that run on under Agents fade into it.
                .mask {
                    VStack(spacing: 0) {
                        Rectangle()
                        if showsAgents { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) }
                    }
                }
                // File ▸ New Section's section: its name field opens, in view.
                .onChange(of: workbench.namingSectionID, initial: true) { _, id in
                    guard let id, let section = env.store.allSections().first(where: { $0.id == id }) else { return }
                    workbench.namingSectionID = nil
                    startRename(.section(id), draft: section.title)
                    DispatchQueue.main.async { withAnimation(style.ease(240)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            if showsAgents { NXAgentsCorner() }
            footer
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .frame(width: NXShellMetrics.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(NX.sidebar, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            // Increase Contrast edges the card, as it edges the rows.
            NXSidebarEdge()
        }
    }

    // MARK: Top row

    /// The traffic lights' row (NXWindowChrome puts them here) and Hide
    /// sidebar; dragging the empty part moves the window.
    private var topRow: some View {
        HStack(spacing: 8) {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
            Button { workbench.toggleSidebar() } label: {
                Image(systemName: "sidebar.left").font(.system(size: NXGlyph.bar))
            }
            .buttonStyle(NXIconButtonStyle())
            .help("Hide sidebar  ⌘\\")
            .accessibilityLabel("Hide sidebar")
        }
        .frame(height: 32)
        .padding(.leading, 8)
        .padding(.trailing, 4)
    }

    // MARK: Search

    private var searchField: some View {
        Button { env.navigator.isSearchOpen = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: NXGlyph.chip, weight: .semibold))
                // A button that opens Search, as its key says, not a field
                // that takes text itself.
                Text("Search").font(.system(size: NXType.body))
                Spacer(minLength: 4)
                Text("⌘K").font(.system(size: NXType.callout))
            }
            .foregroundStyle(NX.textSecondary)
            .frame(height: 34)
            .padding(.horizontal, 10)
            .background(NX.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NXPressStyle())
        .help("Search (⌘K)")
        .accessibilityLabel("Search")
    }

    // MARK: Nav

    /// A place's ⌘-number, shown while Command is held.
    @ViewBuilder private func placeKey(_ route: AppRoute) -> some View {
        if route.commandNumber != nil { NXToolKey(route.commandKey) }
    }

    struct NavItem {
        var route: AppRoute
        var icon: String { NXPlaces.symbol(route) }
        var label: String { NXPlaces.title(route) }
        /// Its View menu key and G chord, which the row names under the pointer.
        var keys: String { route.keysHelp }

        /// The main places, above the user’s lists.
        static let all: [NavItem] = [
            NavItem(route: .today),
            NavItem(route: .inbox),
            NavItem(route: .thisWeek),
            NavItem(route: .calendar),
        ]
    }

    @ViewBuilder
    private func navRow(_ item: NavItem) -> some View {
        if item.route == .inbox {
            inboxRow
        } else if item.route == .today {
            // Today's ring keeps the same clock as Today's page, so it moves
            // on at midnight too.
            TimelineView(.periodic(from: .now, by: 20)) { context in
                placeRow(item, now: context.now)
            }
        } else {
            placeRow(item, now: .now)
        }
    }

    private func placeRow(_ item: NavItem, now: Date) -> some View {
        let today = item.route == .today
        // Activity opens from Today's ring, so Today stays chosen over it.
        let on = route == item.route || (today && route == .activity) || (item.route == .thisWeek && route.planningPeriod != nil)
        // Today's ring: what's done of what Today holds, as Today counts it,
        // on the app's clock.
        let progress = today ? NXTodayProgress.of(library.tasks, workbench: workbench, now: now) : (done: 0, total: 0)
        let fraction = progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
        return NXSidebarRow(on: on, pulsing: false, title: item.label, help: "\(item.label) · \(item.keys)",
                            value: today ? "\(Int((fraction * 100).rounded()))% done" : "") {
            Group {
                if today {
                    NXProgressRing(progress: fraction, color: on ? NX.ink : NX.textSecondary)
                        .animation(NXMotion.state(style), value: fraction)
                        // The ring opens Activity, the row Today.
                        .padding(6)
                        .contentShape(Circle())
                        .highPriorityGesture(TapGesture().onEnded { workbench.go(.activity) })
                        .padding(-6)
                        .help("Activity · \(AppRoute.activity.keysHelp)")
                } else {
                    Image(systemName: item.icon).font(.system(size: NXGlyph.row))
                        .foregroundStyle(NX.textSecondary)
                }
            }
            .frame(width: 16)
            Text(item.label)
                .font(.system(size: NXType.body, weight: on ? .semibold : .regular))
                .foregroundStyle(NX.ink)
            Spacer(minLength: 4)
            placeKey(item.route)
        } action: {
            workbench.goToPlace(item.route)
        }
        // Rows held over Calendar open it, so they can be dropped on a day
        // there (MacDragSelect); Today stays where it is.
        .springLoadingBehavior(item.route == .calendar ? .enabled : .disabled)
        .accessibilityActions {
            if today { Button("Show Activity") { workbench.go(.activity) } }
        }
    }

    // MARK: Lists

    /// "Lists" and its +, then every list as a ring in its
    /// colour, section by section. Sections after the first keep a quiet
    /// header of their own, which renames, folds and takes dropped lists.
    private var listsBlock: some View {
        let listsCurrent = route == .lists || route == .done
        return VStack(alignment: .leading, spacing: 1) {
            HStack {
                // Opens the Lists page, where every list is, the unpinned too.
                Button { workbench.go(.lists) } label: {
                    Text("Lists")
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .contentShape(Rectangle())
                }
                // The word goes to the ink under the pointer, and on the page.
                .buttonStyle(NXHoverButtonStyle(hover: .clear, padding: EdgeInsets(),
                                                foreground: listsCurrent ? NX.ink : NX.textSecondary, hoverForeground: NX.ink))
                .help("Lists · \(AppRoute.lists.keysHelp)")
                .accessibilityAddTraits(listsCurrent ? [.isHeader, .isSelected] : .isHeader)
                Spacer()
                placeKey(.lists)
                Button { workbench.createList() } label: {
                    Image(systemName: "plus").font(.system(size: NXGlyph.chip, weight: .semibold))
                }
                .buttonStyle(NXIconButtonStyle(size: 26, radius: 8))
                .help("New List (⇧⌘N)")
                .accessibilityLabel("New list")
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.bottom, 4)
            ForEach(Array(library.sections.enumerated()), id: \.element.id) { index, section in
                sectionBlock(section, title: section.displayTitle, collapsed: index > 0 && section.isCollapsed,
                             showsHeader: index > 0, lists: library.lists(in: section)) {
                    env.store.setCollapsed(!section.isCollapsed, for: section)
                }
                .id(section.id)
            }
            // Unpinned lists are only in the Lists gallery.
            let other = library.unsectioned.filter(\.isPinned)
            if !other.isEmpty {
                sectionBlock(nil, title: "Other lists", collapsed: workbench.collapsedGroups.contains("sec-other"),
                             showsHeader: !library.sections.isEmpty, lists: other) { toggle("sec-other") }
            }
        }
    }


    /// The Inbox’s tray in the secondary ink and what
    /// waits to be filed. Rows dragged onto it move there, as onto any list.
    @ViewBuilder
    private var inboxRow: some View {
        // A meeting's notes waiting in the Inbox show under it.
        let waitingMeeting = if case let .list(id) = route { env.store.list(id: id)?.waitsInInbox == true } else { false }
        let on = route == .inbox || waitingMeeting
        let inbox = library.inbox
        let pulsing = inbox != nil && workbench.pulseListID == inbox?.id
        // Meetings' notes waiting to be filed count with the captures.
        let count = library.inboxQueue(workbench).count + env.store.meetingsWaitingInInbox().count
        let row = NXSidebarRow(on: on, pulsing: pulsing, target: inbox.map { isDropTarget($0.id) } ?? false,
                               title: "Inbox", help: "Inbox · \(AppRoute.inbox.keysHelp)",
                               value: count > 0 ? "\(count) to file" : "") {
            Image(systemName: "tray").font(.system(size: NXGlyph.row))
                .foregroundStyle(NX.textSecondary)
                .frame(width: 16)
            Text("Inbox")
                .font(.system(size: NXType.body, weight: on ? .semibold : .regular))
                .foregroundStyle(NX.ink)
            Spacer(minLength: 4)
            if count > 0 { countText(count, pulsing: pulsing) }
            placeKey(.inbox)
        } action: {
            workbench.go(.inbox)
        }
        if let inbox {
            row
                // A drop target, never opened by a drag held over it.
                .springLoadingBehavior(.disabled)
                .dropDestination(for: NXSidebarRowDrop.self) { items, _ in
                    dropRows(items.map(\.value), on: inbox.id)
                } isTargeted: { setDropTarget(inbox.id, $0) }
                // The Inbox's list commands, those a system list has.
                .contextMenu { NXListMenu(list: inbox, surface: .sidebar) }
        } else {
            row
        }
    }

    private func countText(_ count: Int, pulsing: Bool) -> some View {
        Text("\(count)")
            .font(.system(size: NXType.callout, weight: .semibold))
            .foregroundStyle(NX.ink)
            .monospacedDigit()
            .contentTransition(NXMotion.number(style))
            .animation(NXMotion.state(style), value: count)
            .modifier(NXBump(trigger: workbench.pulseRevision, active: pulsing))
    }

    // MARK: Sections

    /// A header and its lists, each followed by its nested lists. `section`
    /// is nil for "Other lists", which can't be renamed or filed into.
    private func sectionBlock(_ section: SidebarSection?, title: String, collapsed: Bool, showsHeader: Bool,
                              lists: [TaskList], onToggle: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if showsHeader || (section.map { renaming == .section($0.id) } ?? false) {
                Group {
                    if let section {
                        sectionHeader(for: section, open: !collapsed, action: onToggle)
                    } else {
                        sectionHeader(title, open: !collapsed, action: onToggle)
                    }
                }
                .padding(.top, 10)
            }
            if !collapsed {
                ForEach(library.outline(lists)) { row in
                    listRow(row.list, depth: row.depth)
                }
            }
        }
        // The first section's lists sit under "Lists". Its
        // context menu and drops are on its lists.
        .contextMenu {
            if !showsHeader, let section {
                Button("Rename Section…") { startRename(.section(section.id), draft: section.title) }
                Button("New List in Section") { workbench.createList(in: section) }
            }
        }
    }

    /// A section's header, renamed in place. Dropping a list on it files the
    /// list at the end of the section.
    @ViewBuilder
    private func sectionHeader(for section: SidebarSection, open: Bool, action: @escaping () -> Void) -> some View {
        if renaming == .section(section.id) {
            renameField("Section name", .section(section.id))
                .font(.system(size: NXType.callout, weight: .semibold))
                .foregroundStyle(NX.textSecondary)
                .padding(.top, 4)
                .padding(.bottom, 5)
                .padding(.horizontal, 10)
        } else {
            sectionHeader(section.displayTitle, open: open, action: action)
                .background(dropTargetID == section.id ? NX.selectedFill : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contextMenu {
                    Button("Rename Section…") { startRename(.section(section.id), draft: section.title) }
                    Button("New List in Section") { workbench.createList(in: section) }
                    if !section.isDefault {
                        Divider()
                        Button("Delete Section", role: .destructive) { deleteSection(section) }
                    }
                }
                .dropDestination(for: NXSidebarListDrop.self) { items, _ in
                    guard let dragged = draggedList(items.map(\.value)) else { return false }
                    workbench.moveList(dragged, toSection: section.id, above: nil)
                    return true
                } isTargeted: { setDropTarget(section.id, $0) }
        }
    }

    private func sectionHeader(_ title: String, open: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: NXGlyph.disclosure, weight: .bold))
                    .foregroundStyle(NX.textTertiary)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    // Only the chevron turns, over the design's 160ms whatever the
                    // Motion setting; the lists show or go at once, as its do.
                    .animation(NX.ease(160), value: open)
                Spacer()
            }
            .padding(.top, 4)
            .padding(.bottom, 5)
            .padding(.horizontal, 10)
        }
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.035), radius: 6, padding: EdgeInsets()))
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }

    /// Its lists stay in the sidebar, under "Other lists"; Undo files them back.
    private func deleteSection(_ section: SidebarSection) {
        if renaming == .section(section.id) { renaming = nil }
        workbench.deleteSection(section)
    }

    @ViewBuilder
    private func listRow(_ list: TaskList, depth: Int) -> some View {
        let on = route == .list(list.id)
        let pulsing = workbench.pulseListID == list.id
        let count = library.openCount(in: list.id)
        let editing = renaming == .list(list.id)
        NXSidebarRow(on: on, pulsing: pulsing, ring: pulsing ? NX.selectedRing : nil, target: isDropTarget(list.id),
                     title: list.displayTitle,
                     value: "\(count) open \(count == 1 ? "task" : "tasks")", isEditing: editing) {
            NXListIcon(list: list)
                .frame(width: 16)
            if editing {
                renameField("List name", .list(list.id))
                    .font(.system(size: NXType.body, weight: .semibold))
            } else {
                Text(list.displayTitle)
                    .font(.system(size: NXType.body, weight: on ? .semibold : .regular))
                    .foregroundStyle(NX.ink)
                    .lineLimit(1)
                    // The whole name under the pointer, only when it's cut short.
                    .modifier(NXHelpWhenTruncated(text: list.displayTitle))
            }
            Spacer(minLength: 4)
        } action: {
            workbench.go(workbench.route(for: list))
        }
        // Never as text, which a document line would take in.
        .onDrag { DragPayload.list.provider(for: list.id) }
        // A drop target: rows held over it move into it when let go, and
        // never open it on the way.
        .springLoadingBehavior(.disabled)
        // Past three levels the title keeps its room.
        .padding(.leading, CGFloat(min(depth, 3)) * 14)
        .contextMenu { NXListMenu(list: list, surface: .sidebar, rename: { startRename(.list(list.id), draft: list.title) }) }
        .dropDestination(for: NXSidebarDrop.self) { items, _ in
            drop(items.map(\.value), on: list, nested: depth > 0)
        } isTargeted: { setDropTarget(list.id, $0) }
    }

    // MARK: Drag and drop

    /// Rows dropped on a list move into it. A list dropped on a top-level
    /// list moves above it, in its section.
    private func drop(_ items: [String], on list: TaskList, nested: Bool) -> Bool {
        if items.contains(where: { DragPayload.list.decode($0) != nil }) {
            guard !nested, let sectionID = list.sectionID, let dragged = draggedList(items),
                  dragged.id != list.id else { return false }
            workbench.moveList(dragged, toSection: sectionID, above: list)
            return true
        }
        return dropRows(items, on: list.id)
    }

    /// Rows move only in this library's session payload. A bare row ID,
    /// from another app or library, is not one. Any line a document's grip
    /// drags moves, a heading or text too. Rows already all in the list are
    /// refused, as they'd go nowhere, and so is any line but a task on the
    /// Inbox while it shows as triage, which draws only tasks.
    private func dropRows(_ items: [String], on listID: UUID) -> Bool {
        let session = env.navigator.blockDragSessionID
        let ids = items.flatMap { item -> [UUID] in
            guard case let .blocks(ids) = DragPayload.blockDrop(item, session: session) else { return [] }
            return ids
        }
        guard ids.contains(where: { env.store.block(id: $0).map { $0.listID != listID } ?? false }) else { return false }
        if listID == library.inbox?.id, env.navigator.listViewMode(for: listID) != .document,
           ids.contains(where: { env.store.block(id: $0).map { !$0.isTask } ?? false }) {
            env.store.refuse("Only tasks go to the Inbox while it shows as triage.")
            return false
        }
        workbench.move(ids, to: listID, lines: true)
        return true
    }

    /// The dragged list, when it's one the sidebar can reorder: an active,
    /// top-level list. Nested lists move with their parent.
    private func draggedList(_ items: [String]) -> TaskList? {
        guard let id = items.lazy.compactMap({ DragPayload.list.decode($0) }).first,
              library.hierarchy.activeIDs.contains(id), library.hierarchy.parent(of: id) == nil,
              let list = library.list(id), !list.isSystemInbox else { return nil }
        return list
    }

    /// Rows or a list dragged over it: outlined in the ink as the drop
    /// target (MacDragSelect), or as a review script holds them there.
    private func isDropTarget(_ id: UUID) -> Bool {
        #if DEBUG
        if workbench.reviewLift?.listID == id { return true }
        #endif
        return dropTargetID == id
    }

    private func setDropTarget(_ id: UUID, _ targeted: Bool) {
        if targeted { dropTargetID = id } else if dropTargetID == id { dropTargetID = nil }
    }

    // MARK: Rename

    /// The field that replaces a list's or section's title while renaming.
    private func renameField(_ prompt: String, _ target: Renaming) -> some View {
        TextField(prompt, text: $renameDraft)
            .textFieldStyle(.plain)
            .focused($renameFocused)
            // Focus once the field is on screen. Set in the menu action that
            // inserts it, focus can miss, and typed keys then run commands.
            .onAppear { DispatchQueue.main.async { renameFocused = true } }
            .onSubmit { commitRename(target) }
            .onExitCommand { renaming = nil }
            .onChange(of: renameFocused) { _, focused in if !focused { commitRename(target) } }
    }

    /// The draft and focus are shared, so an unfinished rename commits first.
    private func startRename(_ target: Renaming, draft: String) {
        // Already open: keep what's typed and just return focus to it.
        guard renaming != target else {
            DispatchQueue.main.async { renameFocused = true }
            return
        }
        if let renaming { commitRename(renaming) }
        renameFocused = false
        renameDraft = draft
        renaming = target
    }

    private func commitRename(_ target: Renaming) {
        guard renaming == target else { return }
        let name = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch target {
        case let .list(id):
            if let list = library.list(id), !name.isEmpty, name != list.title { env.workbench.renameList(id, to: name) }
        case let .section(id):
            if let section = library.sections.first(where: { $0.id == id }), !section.isDeleted, section.modelContext != nil {
                workbench.renameSection(section.id, to: name)
            }
        }
        renaming = nil
    }

    private func toggle(_ key: String) {
        if workbench.collapsedGroups.contains(key) { workbench.collapsedGroups.remove(key) }
        else { workbench.collapsedGroups.insert(key) }
    }

    // MARK: Footer

    /// Settings, Trash and iCloud's state.
    private var footer: some View {
        HStack(spacing: 2) {
            footerButton(on: route == .settings, title: "Settings", help: "Settings (⌘,)", icon: "gearshape") {
                workbench.go(.settings)
            }
            footerButton(on: route == .trash, title: "Trash", icon: "trash",
                         value: trashCount > 0 ? "\(trashCount) \(trashCount == 1 ? "item" : "items")" : "") {
                workbench.go(.trash)
            }
            Spacer()
            NXSyncGlyph()
        }
        .padding(.horizontal, 4)
    }

    /// An icon button; `title` is what VoiceOver reads. On show, Trash and
    /// Settings are places as the rows above are, in the same selection well.
    private func footerButton(on: Bool, title: String, help: String? = nil, icon: String, value: String = "",
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: NXGlyph.bar))
        }
        .buttonStyle(NXIconButtonStyle(on: on))
        .help(help ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Increase Contrast edges the sidebar card.
private struct NXSidebarEdge: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased {
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(NX.border, lineWidth: 1)
        }
    }
}

/// A list's icon: its ring in its colour, filled as its tasks are done, or
/// the symbol picked for it in its colour. Emoji stay in the data but no
/// longer draw; the Inbox is its tray.
struct NXListIcon: View {
    @Environment(\.nextLibrary) private var library
    let list: TaskList
    /// What's done of it; by default the library's count (`NextLibrary.progress(of:)`).
    var progress: Double?
    var size: CGFloat = 16

    var body: some View {
        let progress = progress ?? library.progress(of: list.id)
        if list.isSystemInbox {
            Image(systemName: "tray").font(.system(size: NXGlyph.row)).foregroundStyle(NX.textSecondary)
        } else if NXListGlyph.isSymbolName(list.glyph) {
            Image(systemName: list.glyph).font(.system(size: NXGlyph.row)).foregroundStyle(list.nxColor)
        } else {
            NXProgressRing(progress: progress, color: list.nxColor, size: size)
        }
    }
}

/// A sidebar row with a "current" fill and a hover wash: a button, which
/// Tab reaches with Keyboard navigation on. To VoiceOver it's one button
/// named `title`, unless a rename field is open in it.
private struct NXSidebarRow<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let on: Bool
    let pulsing: Bool
    var ring: Color?
    /// Under a drag that would drop here: white, outlined 1.5pt in the ink.
    var target = false
    let title: String
    /// Said under the pointer, where the row has more to tell than its title.
    var help: String?
    var value = ""
    var isEditing = false
    @ViewBuilder var content: () -> Content
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Group {
            // A name being written takes the clicks inside it.
            if isEditing {
                row
            } else {
                Button(action: action) { row }
                    .buttonStyle(NXBareButtonStyle(radius: 9))
            }
        }
        .nxHelp(isEditing ? nil : help)
        .accessibilityElement(children: isEditing ? .contain : .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }

    /// The design's 32pt row: 10pt in, 10pt between icon and name, the
    /// current one on the ink's 12% well and its name semibold, so the
    /// selection reads without colour; Increase Contrast edges it.
    private var row: some View {
        HStack(spacing: 10) { content() }
            .frame(height: 32)
            .padding(.horizontal, 10)
            .background {
                let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                // The chosen row's well is the sidebar's one sliding well
                // (`NXSidebarSelectionWell`), drawn under every row.
                shape.fill(pulsing ? NX.highlightFill : hovering && !on ? NX.hoverWell : .clear)
                    .animation(NX.ease(300), value: pulsing)
                    .animation(NXMotion.hover, value: hovering)
                    .anchorPreference(key: NXSidebarSelectionKey.self, value: .bounds) { on ? $0 : nil }
                .overlay {
                    shape.strokeBorder(ring ?? (on && contrast == .increased ? NX.ink(0.3) : .clear), lineWidth: 1)
                }
                .overlay {
                    // Over the chosen row's well too, which it hides.
                    ZStack {
                        shape.fill(NX.rowRaised)
                        shape.strokeBorder(NX.ink, lineWidth: 1.5)
                    }
                    .opacity(target ? 1 : 0)
                    .animation(NXMotion.hover, value: target)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Names a one-line text in full under the pointer when it doesn't fit, as
/// a tooltip that repeated a whole name would only say it twice.
struct NXHelpWhenTruncated: ViewModifier {
    let text: String
    @State private var shown: CGFloat = 0
    @State private var whole: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { shown = $0 }
            .background(alignment: .leading) {
                content.fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { whole = $0 }
            }
            .nxHelp(whole > shown + 0.5 ? text : nil)
    }
}

/// The count bump when something lands in a list. It plays when `trigger`
/// moves on while `active`, and when the count first appears mid-pulse, so a
/// list's first task bumps too and the pulse ending doesn't bump again.
/// With Reduce Motion there's no bounce: the count only rolls, as a
/// cross-fade (`NXMotion.number`).
struct NXBump: ViewModifier {
    @Environment(\.nextStyle) private var style
    let trigger: Int
    var active = true
    @State private var plays = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 1.0, trigger: plays) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(1.35, duration: 0.17)
                CubicKeyframe(1, duration: 0.25)
            }
            .onChange(of: trigger) { if active && style.slides { plays += 1 } }
            .onAppear { if active && style.slides { plays += 1 } }
    }
}

/// Where the chosen row is, for the one well that slides between rows.
private struct NXSidebarSelectionKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The selection well: one rounded well under the chosen row, which slides
/// to the next one chosen (`NXMotion.snappy`), or fades with Reduce Motion.
private struct NXSidebarSelectionWell: ViewModifier {
    @Environment(\.nextStyle) private var style

    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(NXSidebarSelectionKey.self) { anchor in
            GeometryReader { geo in
                if let anchor {
                    let rect = geo[anchor]
                    if style.slides {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(NX.chosenFill)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                            .animation(NXMotion.snappy, value: rect)
                            .transition(.opacity)
                    } else {
                        // With Reduce Motion it doesn't travel: it fades out of
                        // one row and into the next, each well drawn in place.
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(NX.chosenFill)
                                .frame(width: rect.width, height: rect.height)
                                .offset(x: rect.minX, y: rect.minY)
                                .id(rect.minY)
                                .transition(.opacity)
                        }
                        .animation(NXMotion.fade, value: rect)
                    }
                }
            }
        }
    }
}
