//
//  ListsScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Personal lists as cards or as their open tasks. Inbox has its own tab.
/// Pull down to search. Done and archived lists are at the foot of either view.
struct ListsScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("lists.showsTasks", store: ReviewSession.defaults) private var showsTasks = false
    @State private var makesList = false
    @State private var jump: OLPageJump?

    var body: some View {
        let navigator = env.navigator
        let lists = library.lists.filter { !$0.isSystemInbox && library.hierarchy.parent(of: $0.id) == nil }
        let viewingTasks = showsTasks && !lists.isEmpty
        let scope = PhoneRoute.lists.screenIdentifier
        OLScreen(identifier: scope, jump: jump) {
            OLPageHeading {
                OLPageTitle("Lists")
                    .accessibilityAction(named: "Search") { navigator.openSearch() }
            } actions: {
                if !lists.isEmpty { ListsViewSwitch(showsTasks: $showsTasks) }
                OLRoundButton("plus", label: "New list", identifier: "lists.new") { makesList = true }
            }
        } content: {
            Group {
                if env.awaitsFirstImport(library) {
                    OLLoadingState("Getting your lists from iCloud…")
                } else if viewingTasks {
                    ListsOpenTasks { showsTasks = false }
                } else {
                    cards(lists)
                }
            }
            .animation(OLStyle.crossFade, value: viewingTasks)
        }
        .environment(\.olSelectionScope, viewingTasks ? scope : nil)
        .onChange(of: viewingTasks) {
            jump = OLPageJump(target: nil)
            if env.selection.isSelecting(in: scope) { env.selection.end() }
        }
        .olHaptic(.selection, trigger: showsTasks)
        .olPullToSearch { navigator.openSearch() }
        .sheet(isPresented: $makesList) {
            NewListSheet(lists: library.lists) { navigator.open(.list($0.id)) }
        }
    }

    /// What's done: Find's "done", whose page ends with the archived lists.
    static let doneQuery = "done"

    private func cards(_ lists: [TaskList]) -> some View {
        ListsContent(empty: lists.isEmpty) {
            if lists.isEmpty {
                EmptyPage.lists(hasArchived: !library.archived.isEmpty) { makesList = true }
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                    count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(lists) { list in card(list) }
                }
                .padding(.top, 20)
            }
        }
    }

    private func card(_ list: TaskList) -> some View {
        return OLListTileCard(title: list.displayTitle, hex: list.accent.hex, symbol: OLListSymbol(icon: list.icon),
                              progress: library.progress(of: list.id),
                              value: library.cardDetail(for: list)) { env.navigator.open(.list(list.id)) }
            .contextMenu { ListMenuItems(list: list) }
            .accessibilityIdentifier("lists.list.\(list.id.uuidString)")
    }
}

private struct ListsViewSwitch: View {
    @Binding var showsTasks: Bool
    @Environment(\.olStyle) private var style
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            option(false, symbol: "square.grid.2x2", label: "List cards", id: "lists.cards")
            option(true, symbol: "checklist", label: "Open tasks", id: "lists.tasks")
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(OL.sunken).frame(height: 36) }
        .animation(style.fading(OLStyle.snappy), value: showsTasks)
    }

    private func option(_ tasks: Bool, symbol: String, label: String, id: String) -> some View {
        let selected = showsTasks == tasks
        return Button { showsTasks = tasks } label: {
            Image(systemName: symbol)
                .font(OLFont.meta.weight(selected ? .semibold : .medium))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(selected ? OL.ink : OL.muted)
                .frame(width: 44, height: 44)
                .background {
                    if selected {
                        Capsule().fill(OL.raised).frame(height: 30)
                            .selectionIndicator("view", in: indicator)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

private struct ListsContent<Content: View>: View {
    let empty: Bool
    @ViewBuilder let content: Content
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        VStack(alignment: empty ? .center : .leading, spacing: 0) {
            content
            if !library.tasks.isEmpty || !library.archived.isEmpty {
                OLChipLink(title: "Done", symbol: "checkmark") { env.navigator.open(.find(ListsScreen.doneQuery)) }
                    .accessibilityIdentifier("lists.done")
                    .padding(.horizontal, OLMetrics.contentInset)
                    .padding(.top, empty ? 0 : 14)
            }
        }
        .olCenteredOnPage(when: empty)
    }
}

/// Fetch the outlines only while viewing tasks. Cards only need the library's counts.
private struct ListsOpenTasks: View {
    let showCards: () -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    var body: some View {
        let groups = library.openTaskGroups(blocks: blocks)
        let ids = groups.flatMap { $0.tasks.map(\.id) }
        ListsContent(empty: groups.isEmpty) {
            if groups.isEmpty {
                EmptyPage(scene: .lists, title: "No open tasks", message: "Open a list to add a task.",
                          titleID: "lists.tasks.empty",
                          action: .init(title: "Show lists", id: "lists.showCards", perform: showCards))
            } else {
                LazyVStack(spacing: 16) {
                    ForEach(groups) { group in
                        VStack(spacing: 0) {
                            ListLinkRow(list: group.list, placement: .heading)
                                .accessibilityIdentifier("lists.group.\(group.id.uuidString)")
                                .contextMenu { ListMenuItems(list: group.list) }
                            OLPageRows(group.tasks, lined: false, lazy: group.tasks.count > 24) { task, separator in
                                PhoneTaskRow(task: task, separator: separator)
                            }
                        }
                    }
                }
                .padding(.top, 8)
                .animation(style.fading(OLStyle.snappy), value: groups.map(\.id))
                .padRowOrder(ids.map { PadRowEntry(task: $0, scrollID: $0) })
            }
        }
        .onChange(of: ids) { _, visible in
            if env.selection.isSelecting(in: PhoneRoute.lists.screenIdentifier) {
                env.selection.keep(Set(visible))
            }
        }
    }
}

struct ListTaskGroup: Identifiable {
    let list: TaskList
    let tasks: [Block]
    var id: UUID { list.id }
}

/// What a list holds, for its card and its page: open and all tasks, how
/// many are late, and the next day one is due.
struct ListFigures: Equatable {
    var open = 0
    var total = 0
    var late = 0
    var nextDue: Date?
}

extension NextLibrary {
    /// Keep each list's sort and include folded subtasks without changing its outline.
    /// A nested list has its own heading, even if its parent has no open tasks.
    func openTaskGroups(blocks: [Block]) -> [ListTaskGroup] {
        let ordered = tasksInOutlineOrder(blocks: blocks).filter { !$0.isCompleted }
        let grouped = Dictionary(grouping: ordered, by: \.listID)
        return destinations.compactMap { list in
            grouped[list.id].map { ListTaskGroup(list: list, tasks: $0) }
        }
    }

    /// Archived lists whose parent isn't archived with them.
    var archivedRoots: [TaskList] {
        let ids = Set(archived.map(\.id))
        return archived.filter { list in list.parentListID.map { !ids.contains($0) } ?? true }
    }

    /// Find's language over this library: its lists, labels and "done".
    var findQuery: TaskQuery { TaskQuery(lists: lists, labels: labels, readsStatus: true) }

    /// A list card's line: "7 open", "All done" once its tasks are, or
    /// "No tasks" if it only holds notes, child lists or nothing yet.
    func cardDetail(for list: TaskList) -> String {
        let open = openCount(in: list.id)
        if open > 0 { return "\(open) open" }
        return tasks(in: list.id).isEmpty ? "No tasks" : "All done"
    }

    /// A list's figures: its open and all tasks, late ones (due on an
    /// earlier day) and the next due date from today on.
    func figures(for list: TaskList, now: Date, calendar: Calendar) -> ListFigures {
        let today = calendar.startOfDay(for: now)
        var figures = ListFigures(open: openCount(in: list.id))
        for task in tasks(in: list.id) {
            figures.total += 1
            guard !task.isCompleted, let due = task.dueDate else { continue }
            if due < today {
                figures.late += 1
            } else if figures.nextDue.map({ due < $0 }) ?? true {
                figures.nextDue = due
            }
        }
        return figures
    }
}

extension PhoneEnvironment {
    /// The first iCloud import still on its way to a library with nothing in
    /// it yet. Screens say so rather than look empty, and offer nothing to
    /// make meanwhile, which would be there twice once the import lands.
    func awaitsFirstImport(_ library: NextLibrary) -> Bool {
        sync.state.isAwaitingFirstImport && library.isEmptyLibrary
    }
}
