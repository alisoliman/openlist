//
//  ListsScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Personal lists in their own colours. The system Inbox and Upcoming
/// have their own tabs. Done and archived lists remain available here.
/// The bar has only + (New list, `NewListSheet`), as drawn: Settings is Today's ⋯,
/// labels are in Settings › Labels, pulling the page down searches (its
/// Open filter, nothing typed, lists every open task), and archived lists
/// end the Done chip's page.
struct ListsScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @State private var makesList = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let navigator = env.navigator
        let lists = library.lists.filter { !$0.isSystemInbox && library.hierarchy.parent(of: $0.id) == nil }
        OLScreen(identifier: PhoneRoute.lists.screenIdentifier, mode: .utility) {
            OLPageBar {
                OLRoundButton("plus", label: "New list", identifier: "lists.new") { makesList = true }
            }
            OLPageTitle("Lists")
                // Pulling the page down searches; VoiceOver has it here.
                .accessibilityAction(named: "Search") { navigator.openSearch() }
        } content: {
            if env.awaitsFirstImport(library) {
                OLLoadingState("Getting your lists from iCloud…")
                    .padding(.top, 60)
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                    count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                if lists.isEmpty {
                    OLSkeletonState(.rows(2), title: "No lists yet",
                                    message: "Create a list to group tasks and notes for a project.",
                                    actionTitle: "New list") { makesList = true }
                        .padding(.top, OLMetrics.headerGap)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(lists) { list in card(list) }
                    }
                    .padding(.top, 20)
                }
                if !library.tasks.isEmpty || !library.archived.isEmpty {
                    OLChipLink(title: "Done", symbol: "checkmark") { navigator.open(.find(Self.doneQuery)) }
                        .accessibilityIdentifier("lists.done")
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.top, 14)
                }
            }
        }
        .olPullToSearch { navigator.openSearch() }
        .sheet(isPresented: $makesList) {
            NewListSheet(lists: library.lists) { navigator.open(.list($0.id)) }
        }
    }

    /// What's done: Find's "done", whose page ends with the archived lists.
    static let doneQuery = "done"

    private func card(_ list: TaskList) -> some View {
        return OLListTileCard(title: list.displayTitle, hex: list.accent.hex, symbol: OLListSymbol(icon: list.icon),
                              progress: library.progress(of: list.id),
                              value: library.cardDetail(for: list)) { env.navigator.open(.list(list.id)) }
            .contextMenu { ListMenuItems(list: list) }
            .accessibilityIdentifier("lists.list.\(list.id.uuidString)")
    }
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

    /// Nothing in it yet but the Inbox every library starts with.
    var isEmptyLibrary: Bool { tasks.isEmpty && archived.isEmpty && lists.allSatisfy(\.isSystemInbox) }
}

extension PhoneEnvironment {
    /// The first iCloud import still on its way to a library with nothing in
    /// it yet. Screens say so rather than look empty, and offer nothing to
    /// make meanwhile, which would be there twice once the import lands.
    func awaitsFirstImport(_ library: NextLibrary) -> Bool {
        sync.state.isAwaitingFirstImport && library.isEmptyLibrary
    }
}
