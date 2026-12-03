//
//  ListsScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Lists (mockup 09): browse the list cards or one task queue across lists.
/// Labels open Find and archived lists remain folded away under the cards.
///
/// 0.5 s (docs/design/ios-taste/C.md): a shelf of cards, each topped by its
/// list's own colour, a large open count and a bar of how far through it
/// is. The Tasks view is a queue of rows; both are on the utility canvas,
/// so the switch between them leaves the page as it is.
struct ListsScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @State private var namesList = false
    @State private var newName = ""
    @State private var showsArchived = false
    @AppStorage("phone.lists.view", store: ReviewSession.defaults) private var mode: ListsViewMode = .cards
    @State private var selectedLists: Set<UUID> = []
    /// An iPad's sidebar, which has Settings in it.
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar

    var body: some View {
        let navigator = env.navigator
        let lists = library.lists.filter { !$0.isSystemInbox && library.hierarchy.parent(of: $0.id) == nil }
        let archived = library.archivedRoots
        // One page under both views: switching Cards and Tasks changes what's
        // on the page, not the page itself.
        OLScreen(identifier: PhoneRoute.lists.screenIdentifier, mode: .utility) {
            // The title in the bar, Settings at its end, as the Inbox has
            // them; an iPad's sidebar has Settings already.
            OLTopBar {
                OLTitle("Lists").padding(.leading, 10)
            } trailing: {
                if !showsWorkspaceToolbar {
                    OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { navigator.open(.settings) }
                        .accessibilityIdentifier("lists.settings")
                }
            }
            .padding(.top, 4)
        } content: {
            if let summary = summary(lists) {
                Text(summary)
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            OLSearchLink { navigator.open(.find("")) }
                .padding(.top, OLMetrics.headerGap)
                .accessibilityIdentifier("lists.find")
            ListsViewPicker(selection: $mode)
                .padding(.top, 16)
            if mode == .tasks {
                ListsTasksView(selectedLists: $selectedLists)
            } else if env.awaitsFirstImport(library) {
                OLLoadingState("Getting your lists from iCloud…")
                    .padding(.top, 60)
            } else {
                OLListGrid {
                    ForEach(lists) { list in
                        card(list)
                    }
                    OLNewListCard {
                        newName = ""
                        namesList = true
                    }
                    .accessibilityIdentifier("lists.new")
                }
                .padding(.top, 16)
                if !library.labels.isEmpty {
                    let query = library.findQuery
                    OLGroup("Labels") {
                        OLFlowLayout {
                            ForEach(library.labels) { label in
                                let key = query.key(for: label)
                                OLChipButton(OLChip(key, dot: label.accent.color)) { navigator.open(.find(key)) }
                            }
                        }
                    }
                }
                if !archived.isEmpty {
                    OLFold("archived", count: archived.count, isExpanded: $showsArchived) {
                        OLListGrid {
                            ForEach(archived) { list in card(list) }
                        }
                    }
                }
            }
        }
        .alert("New list", isPresented: $namesList) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                if let list = env.actions.createList(named: newName) { navigator.open(.list(list.id)) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        // Somewhere else taking the screen takes the question with it.
        .onChange(of: env.navigator.arrivals) { namesList = false }
    }

    private func card(_ list: TaskList) -> some View {
        ListShelfCard(list: list) { env.navigator.open(.list(list.id)) }
            .contextMenu { ListMenuItems(list: list) }
    }

    /// "5 lists · 19 open": what the shelf's cards hold, the same in either
    /// view. The Tasks view's own count adds the Inbox's and says so.
    private func summary(_ lists: [TaskList]) -> String? {
        guard !lists.isEmpty else { return nil }
        let count = "\(lists.count) \(lists.count == 1 ? "list" : "lists")"
        let open = lists.reduce(0) { $0 + library.openCount(in: $1.id) }
        return "\(count) · \(open) open"
    }
}

/// A list's card on the shelf (Lists, and a list's page for the lists inside
/// it), with its figures from the library.
struct ListShelfCard: View {
    let list: TaskList
    var shadow: OLShadow?
    let action: () -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let figures = library.figures(for: list, now: env.now, calendar: env.settings.calendar)
        OLListShelfCard(title: list.displayTitle, icon: list.icon, hex: list.isSystemInbox ? ListAccent.inboxHex : list.accent.hex,
                        open: figures.open, total: figures.total, detail: library.cardDetail(for: list),
                        note: figures.note(now: env.now, calendar: env.settings.calendar), shadow: shadow, action: action)
    }
}

/// What a list holds, for its card and its page: open and all tasks, how
/// many are late, and the next day one is due.
struct ListFigures: Equatable {
    var open = 0
    var total = 0
    var late = 0
    var nextDue: Date?

    /// The card's line: "2 late", "Next due Sat", "All done" or "Empty".
    func note(now: Date, calendar: Calendar) -> OLListNote? {
        if late > 0 { return OLListNote(text: "\(late) late", tone: .late) }
        if let nextDue { return OLListNote(text: "Next due \(CompactText.day(nextDue, now: now, calendar: calendar))") }
        if total == 0 { return OLListNote(text: "Empty") }
        if open == 0 { return OLListNote(text: "All done", tone: .done) }
        return nil
    }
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
    /// "Empty" with none at all.
    func cardDetail(for list: TaskList) -> String {
        let open = openCount(in: list.id)
        if open > 0 { return "\(open) open" }
        return tasks(in: list.id).isEmpty ? "Empty" : "All done"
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
