//
//  ListsScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Lists as the 2030 canvas draws them (`PhoneLists`): the Inbox first, its
/// captures to file, then each list as a tile of its progress ring in its
/// colour over its name, two to a row, and under them Someday and Done.
/// ⋯ holds the rest: every task across the lists, labels, Find, archived
/// lists and Settings; + makes a list.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let navigator = env.navigator
        let lists = library.lists.filter { !$0.isSystemInbox && library.hierarchy.parent(of: $0.id) == nil }
        let archived = library.archivedRoots
        let toFile = library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: env.now).count
        OLScreen(identifier: PhoneRoute.lists.screenIdentifier, mode: .utility) {
            OLPageBar {
                options(archived: archived)
                OLRoundButton("plus", label: "New list", identifier: "lists.new") {
                    newName = ""
                    namesList = true
                }
            }
            OLPageTitle("Lists")
        } content: {
            if mode == .tasks {
                ListsTasksView(selectedLists: $selectedLists)
            } else if env.awaitsFirstImport(library) {
                OLLoadingState("Getting your lists from iCloud…")
                    .padding(.top, 60)
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top),
                                    count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                VStack(spacing: 12) {
                    OLInboxCard(count: toFile) { navigator.open(.inbox) }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(lists) { list in card(list) }
                    }
                }
                .padding(.top, 20)
                HStack(spacing: 8) {
                    OLChipLink(title: "Someday", symbol: "moon") { navigator.open(.find(Self.somedayQuery)) }
                        .accessibilityIdentifier("lists.someday")
                    OLChipLink(title: "Done", symbol: "checkmark") { navigator.open(.find("done")) }
                        .accessibilityIdentifier("lists.done")
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 14)
                if !archived.isEmpty, showsArchived {
                    OLQuietHeader("Archived")
                        .padding(.top, 20)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(archived) { list in card(list) }
                    }
                    .padding(.top, 8)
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

    /// Someday's tasks: until the model's own Someday lands, the open tasks
    /// with no day (Find's "undated"), which is what Someday replaces.
    static let somedayQuery = "undated"

    /// Lists' ⋯: the view, labels, Find, archived lists and Settings.
    private func options(archived: [TaskList]) -> some View {
        let navigator = env.navigator
        return Menu {
            Picker("View", selection: $mode) {
                Label("Lists", systemImage: "square.grid.2x2").tag(ListsViewMode.cards)
                Label("All tasks", systemImage: "checklist").tag(ListsViewMode.tasks)
            }
            Button("Find", systemImage: "magnifyingglass") { navigator.open(.find("")) }
            if !library.labels.isEmpty {
                let query = library.findQuery
                Menu("Labels", systemImage: "tag") {
                    ForEach(library.labels) { label in
                        Button(label.name) { navigator.open(.find(query.key(for: label))) }
                    }
                }
            }
            if !archived.isEmpty {
                Toggle("Show archived", systemImage: "archivebox", isOn: $showsArchived)
            }
            if !showsWorkspaceToolbar {
                Divider()
                Button("Settings", systemImage: "gearshape") { navigator.open(.settings) }
            }
        } label: {
            OLRoundGlyph(symbol: "ellipsis")
        }
        .buttonStyle(OLPressStyle(scale: 0.96))
        .accessibilityLabel("More")
        .accessibilityIdentifier("lists.more")
    }

    private func card(_ list: TaskList) -> some View {
        let figures = library.figures(for: list, now: env.now, calendar: env.settings.calendar)
        return OLListTileCard(title: list.displayTitle, hex: list.accent.hex,
                              progress: figures.total > 0 ? Double(figures.total - figures.open) / Double(figures.total) : 0,
                              value: library.cardDetail(for: list)) { env.navigator.open(.list(list.id)) }
            .contextMenu { ListMenuItems(list: list) }
            .accessibilityIdentifier("lists.list.\(list.id.uuidString)")
    }

    /// The summary with each "·" part kept whole, so a large text size
    /// wraps it between parts ("6 in Inbox"), never inside one.
    static func unbroken(_ summary: String) -> String {
        summary.components(separatedBy: " · ")
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: " · ")
    }

    /// "25 open · 19 in lists · 6 in Inbox": one sentence for both views, so
    /// the cards (the lists) and the Tasks view (the Inbox too) never seem to
    /// disagree. Nil for a library with nothing in it yet.
    static func summary(open: Int, inbox: Int, hasLists: Bool) -> String? {
        guard hasLists || open > 0 else { return nil }
        if open == 0 { return "Nothing open" }
        if inbox == 0 { return "\(open) open" }
        if inbox == open { return "\(open) open, all in Inbox" }
        return "\(open) open · \(open - inbox) in lists · \(inbox) in Inbox"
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

    /// The card's line, always one, by one rule: what's late first, then
    /// the next due date, otherwise "Nothing due" ("All done" with nothing
    /// open, "Empty" with nothing at all).
    func note(now: Date, calendar: Calendar) -> OLListNote {
        if late > 0 { return OLListNote(text: "\(late) late", tone: .late) }
        if let nextDue { return OLListNote(text: "Next due \(CompactText.day(nextDue, now: now, calendar: calendar))") }
        if total == 0 { return OLListNote(text: "Empty") }
        if open == 0 { return OLListNote(text: "All done", tone: .done) }
        return OLListNote(text: "Nothing due")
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
