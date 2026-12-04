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
        VStack(spacing: 0) {
            Color.clear.frame(height: 52)
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
            searchField
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(spacing: 1) {
                            ForEach(NavItem.all, id: \.route) { item in navRow(item) }
                        }
                        ForEach(library.sections, id: \.id) { section in
                            sectionBlock(section, title: section.displayTitle, collapsed: section.isCollapsed,
                                         lists: library.lists(in: section)) {
                                env.store.setCollapsed(!section.isCollapsed, for: section)
                            }
                            .id(section.id)
                        }
                        // Unpinned lists are only in the Lists gallery.
                        let other = library.unsectioned.filter(\.isPinned)
                        if !other.isEmpty {
                            sectionBlock(nil, title: "Other lists", collapsed: workbench.collapsedGroups.contains("sec-other"),
                                         lists: other) { toggle("sec-other") }
                        }
                        // Like "Other lists", no header until there's a label under it.
                        if !library.labels.isEmpty { labelsBlock }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.automatic)
                // File ▸ New Section's section: its name field opens, in view.
                .onChange(of: workbench.namingSectionID, initial: true) { _, id in
                    guard let id, let section = env.store.allSections().first(where: { $0.id == id }) else { return }
                    workbench.namingSectionID = nil
                    startRename(.section(id), draft: section.title)
                    DispatchQueue.main.async { withAnimation(style.ease(240)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            footer
        }
        .frame(width: 236)
        .background(NX.sidebar)
        .overlay(alignment: .trailing) { NXHairline(NX.ink(0.09), axis: .vertical) }
    }

    // MARK: Search

    private var searchField: some View {
        Button { env.navigator.isSearchOpen = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: NXType.callout, weight: .medium))
                // A button that opens Search, as its ellipsis and key say,
                // not a field that takes text itself.
                Text("Search…").font(.system(size: NXType.body, weight: .medium))
                Spacer()
                NXKeycap("/")
            }
            .frame(height: 28)
            .padding(.leading, 9)
            .padding(.trailing, 6)
        }
        .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.08), rest: NX.ink(0.05), radius: 8, padding: EdgeInsets(),
                                        foreground: NX.textTertiary))
        .help("Search (/)")
        .accessibilityLabel("Search")
        // The arrow, not an I-beam: this opens Search rather than taking
        // text itself (Pointing devices › Pointers).
    }

    // MARK: Nav

    struct NavItem {
        var route: AppRoute
        var icon: String
        var filledIcon: String
        var label: String
        /// Its View menu key and G chord, which the row names under the pointer.
        var keys: String

        /// The places the iPad's sidebar shares, in its order (Today, Inbox,
        /// Lists, Work), then the Mac's own.
        static let all: [NavItem] = [
            NavItem(route: .today, icon: "sun.max", filledIcon: "sun.max.fill", label: "Today", keys: "⌘1 or G then T"),
            NavItem(route: .inbox, icon: "tray", filledIcon: "tray.fill", label: "Inbox", keys: "⌘2 or G then I"),
            NavItem(route: .lists, icon: "square.2.layers.3d", filledIcon: "square.2.layers.3d.fill", label: "Lists", keys: "⌘3 or G then L"),
            NavItem(route: .work, icon: "timer", filledIcon: "timer", label: "Work", keys: "⌘4 or G then W"),
            NavItem(route: .calendar, icon: "calendar", filledIcon: "calendar", label: "Calendar", keys: "⌘5 or G then C"),
            NavItem(route: .tasks, icon: "checklist", filledIcon: "checklist", label: "Tasks", keys: "⌘6 or G then A"),
            NavItem(route: .activity, icon: "square.grid.2x2", filledIcon: "square.grid.2x2.fill", label: "Activity", keys: "⌘7 or G then H"),
        ]
    }

    private func count(for route: AppRoute) -> Int {
        switch route {
        case .inbox: library.inboxQueue(workbench).count
        case .today: library.todayCount(workbench)
        default: 0
        }
    }

    @ViewBuilder
    private func navRow(_ item: NavItem) -> some View {
        let on = route == item.route
        // The Inbox is a list too: rows dragged onto it move there, as onto any list.
        let inbox = item.route == .inbox ? library.inbox : nil
        let pulsing = inbox != nil && workbench.pulseListID == inbox?.id
        let count = count(for: item.route)
        let place = NXPlaceColor.of(item.route)
        let row = NXSidebarRow(on: on, pulsing: pulsing, ring: inbox != nil && dropTargetID == inbox?.id ? NX.dropRing : nil,
                               selection: style.placeSelection,
                               height: 29, title: item.label, help: "\(item.label) · \(item.keys)",
                               value: count > 0 ? "\(count) \(count == 1 ? "task" : "tasks")" : "") {
            // Sized to the design's 16px Material glyphs, which draw about 12pt
            // wide, in the place's own colour, as the iPad's sidebar draws it.
            Image(systemName: on ? item.filledIcon : item.icon)
                .font(.system(size: NXType.callout, weight: on ? .semibold : .medium))
                .foregroundStyle(place?.text ?? NX.ink(0.55))
                .frame(width: 16)
            Text(item.label)
                .font(.system(size: NXType.body, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? NX.ink : NX.textSecondary)
            Spacer(minLength: 4)
            if count > 0 {
                // What waits to be triaged on the one accent's badge, its
                // fill under its own words, as the iPhone's dock and the
                // iPad's sidebar draw it: the honey with white digits.
                if item.route == .inbox {
                    countText(count, pulsing: pulsing, color: style.onAccent, badge: true)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 20, minHeight: 17)
                        .background(style.accent, in: Capsule())
                } else {
                    // The secondary ink on the selection wash, where the
                    // tertiary's falls under 4.5:1 in dark.
                    countText(count, pulsing: pulsing, color: on ? NX.textSecondary : nil)
                }
            }
        } action: {
            workbench.go(item.route)
        }
        if let inbox {
            row.dropDestination(for: NXSidebarRowDrop.self) { items, _ in
                dropRows(items.map(\.value), on: inbox.id)
            } isTargeted: { setDropTarget(inbox.id, $0) }
            // The Inbox's list commands, those a system list has.
            .contextMenu { NXListMenu(list: inbox, surface: .sidebar) }
        } else {
            row
        }
    }

    private func countText(_ count: Int, pulsing: Bool, color: Color? = nil, badge: Bool = false) -> some View {
        Text("\(count)")
            .font(.system(size: NXType.caption, weight: pulsing || badge ? .bold : .medium))
            .foregroundStyle(color ?? (pulsing ? NX.ink : NX.textTertiary))
            .monospacedDigit()
            .contentTransition(.numericText())
            .modifier(NXBump(trigger: workbench.pulseRevision, active: pulsing))
    }

    // MARK: Sections

    /// A header and its lists, each followed by its nested lists. `section`
    /// is nil for "Other lists", which can't be renamed or filed into.
    private func sectionBlock(_ section: SidebarSection?, title: String, collapsed: Bool, lists: [TaskList],
                              onToggle: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let section {
                sectionHeader(for: section, open: !collapsed, action: onToggle)
            } else {
                sectionHeader(title, open: !collapsed, action: onToggle)
            }
            if !collapsed {
                VStack(spacing: 1) {
                    ForEach(library.outline(lists)) { row in
                        listRow(row.list, depth: row.depth)
                    }
                }
            }
        }
        .padding(.top, 14)
    }

    /// A section's header, renamed in place. Dropping a list on it files the
    /// list at the end of the section.
    @ViewBuilder
    private func sectionHeader(for section: SidebarSection, open: Bool, action: @escaping () -> Void) -> some View {
        if renaming == .section(section.id) {
            renameField("Section name", .section(section.id))
                .font(.system(size: NXType.caption, weight: .semibold))
                .foregroundStyle(NX.textSecondary)
                .padding(.top, 4)
                .padding(.bottom, 5)
                .padding(.horizontal, 8)
        } else {
            sectionHeader(section.displayTitle, open: open, action: action)
                .background(dropTargetID == section.id ? NX.selectedFill : .clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contextMenu {
                    // Its name field would take the keys from an open capture's card.
                    Button("Rename Section…") { startRename(.section(section.id), draft: section.title) }
                        .disabled(workbench.captureOpen)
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
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .kerning(0.735)
                    .textCase(.uppercase)
                    .foregroundStyle(NX.textTertiary)
                Image(systemName: "chevron.right")
                    .font(.system(size: NXGlyph.disclosure, weight: .bold))
                    .foregroundStyle(NX.ink(0.3))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    // Only the chevron turns, over the design's 160ms whatever the
                    // Motion setting; the lists show or go at once, as its do.
                    .animation(NX.cssEase(160), value: open)
                Spacer()
            }
            .padding(.top, 4)
            .padding(.bottom, 5)
            .padding(.horizontal, 8)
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
        let ring: Color? = dropTargetID == list.id ? NX.dropRing : pulsing ? NX.selectedRing : nil
        NXSidebarRow(on: on, pulsing: pulsing, ring: ring, selection: NXListTone.wash(list.nxHex), height: 29, title: list.displayTitle,
                     value: "\(count) open \(count == 1 ? "task" : "tasks")", isEditing: editing) {
            NXListGlyph(list: list, size: 12)
                .frame(width: 16)
            if editing {
                renameField("List name", .list(list.id))
                    .font(.system(size: NXType.body, weight: .semibold))
            } else {
                Text(list.displayTitle)
                    .font(.system(size: NXType.body, weight: on ? .semibold : .medium))
                    .foregroundStyle(on ? NX.ink : NX.textSecondary)
                    .lineLimit(1)
                    // The whole name under the pointer, only when it's cut short.
                    .modifier(NXHelpWhenTruncated(text: list.displayTitle))
            }
            Spacer(minLength: 4)
            if count > 0 { countText(count, pulsing: pulsing) }
        } action: {
            workbench.go(workbench.route(for: list))
        }
        // Never as text, which a document line would take in.
        .onDrag { DragPayload.list.provider(for: list.id) }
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

    // MARK: Labels

    private var labelsBlock: some View {
        let collapsed = workbench.collapsedGroups.contains("sec-labels")
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Labels", open: !collapsed) { toggle("sec-labels") }
            if !collapsed {
                VStack(spacing: 1) {
                    ForEach(library.labels, id: \.id) { label in
                        let on = route == .label(label.id)
                        let count = library.openCount(label: label.id)
                        NXSidebarRow(on: on, pulsing: false, fades: false, height: 27, title: label.name,
                                     value: "\(count) open \(count == 1 ? "task" : "tasks")") {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(label.nxColor)
                                .frame(width: 8, height: 8)
                                .padding(.horizontal, 4)
                            Text(label.name)
                                .font(.system(size: NXType.body, weight: on ? .semibold : .medium))
                                .foregroundStyle(on ? NX.ink : NX.textSecondary)
                                .lineLimit(1)
                                .modifier(NXHelpWhenTruncated(text: label.name))
                            Spacer(minLength: 4)
                            if count > 0 {
                                Text("\(count)").font(.system(size: NXType.caption, weight: .medium)).foregroundStyle(NX.textTertiary).monospacedDigit()
                            }
                        } action: {
                            workbench.go(.label(label.id))
                        }
                        .contextMenu {
                            Button("Delete Label", role: .destructive) { workbench.deleteLabel(label) }
                        }
                    }
                }
            }
        }
        .padding(.top, 14)
    }

    private func toggle(_ key: String) {
        if workbench.collapsedGroups.contains(key) { workbench.collapsedGroups.remove(key) }
        else { workbench.collapsedGroups.insert(key) }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            Button { workbench.createList() } label: {
                Image(systemName: "plus").font(.system(size: NXType.body, weight: .medium))
            }
            .buttonStyle(NXHoverButtonStyle(hover: NX.ink(0.05), radius: 7,
                                            padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6),
                                            foreground: NX.ink(0.5)))
            .help("New List (⇧⌘N)")
            .accessibilityLabel("New List")
            Spacer()
            footerButton(on: route == .trash, title: "Trash",
                         value: trashCount > 0 ? "\(trashCount) \(trashCount == 1 ? "item" : "items")" : "") {
                HStack(spacing: 4) {
                    Image(systemName: "trash").font(.system(size: NXType.body, weight: .medium))
                    if trashCount > 0 {
                        Text("\(trashCount)").font(.system(size: NXType.caption, weight: .medium))
                            .foregroundStyle(route == .trash ? NX.textSecondary : NX.textTertiary).monospacedDigit()
                    }
                }
            } action: { workbench.go(.trash) }
            footerButton(on: route == .settings, title: "Settings", help: "Settings (⌘,)") {
                Image(systemName: "gearshape").font(.system(size: NXType.body, weight: .medium))
            } action: { workbench.go(.settings) }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .overlay(alignment: .top) { NXHairline(NX.ink(0.09)) }
    }

    /// An icon button; `title` is what VoiceOver reads.
    private func footerButton<Label: View>(on: Bool, title: String, help: String? = nil, value: String = "",
                                           @ViewBuilder label: () -> Label, action: @escaping () -> Void) -> some View {
        Button(action: action, label: label)
            .help(help ?? title)
            // On show, Trash and Settings are places as the rows above are,
            // in the same selection wash.
            .buttonStyle(NXHoverButtonStyle(hover: on ? style.placeSelection : NX.ink(0.05), rest: on ? style.placeSelection : .clear, radius: 7,
                                            padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6),
                                            foreground: on ? NX.ink : NX.ink(0.5)))
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A sidebar row with a "current" fill and a hover wash: a button, which
/// Tab reaches with Keyboard navigation on. To VoiceOver it's one button
/// named `title`, unless a rename field is open in it.
private struct NXSidebarRow<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let on: Bool
    let pulsing: Bool
    /// Nav and list rows fade between rest, hover and current; label rows snap.
    var fades = true
    var ring: Color?
    /// The current row's fill: the places' one selection wash or a list's
    /// own wash, as the iPad's sidebar draws them, or the ink's grey.
    var selection: Color?
    let height: CGFloat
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
                    .buttonStyle(NXBareButtonStyle(radius: 8))
            }
        }
        .nxHelp(isEditing ? nil : help)
        .accessibilityElement(children: isEditing ? .contain : .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { action() }
    }

    private var row: some View {
        HStack(spacing: 9) { content() }
            .frame(height: height)
            .padding(.horizontal, 8)
            .background {
                // A flat wash for the current row, its place's or list's
                // colour, as on the iPad; grey for hover. Its name turns
                // semibold too, so the selection reads without colour, and
                // Increase Contrast edges it.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(on ? selection ?? NX.selectedFill : pulsing ? NX.highlightFill : hovering ? NX.hoverFill : .clear)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(ring ?? (on && contrast == .increased ? NX.ink(0.3) : .clear), lineWidth: 1)
                    }
                    .animation(NX.cssEase(300), value: pulsing)
                    .animation(fades ? NX.cssEase(300) : nil, value: on)
                    // The wash arrives with the pointer and trails it only
                    // briefly, where the design fades it over its 300ms too.
                    .animation(fades ? NX.cssEase(hovering ? 60 : 140) : nil, value: hovering)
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
struct NXBump: ViewModifier {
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
            .onChange(of: trigger) { if active { plays += 1 } }
            .onAppear { if active { plays += 1 } }
    }
}
