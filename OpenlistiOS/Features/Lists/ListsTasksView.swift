import SwiftData
import SwiftUI

/// Tasks from any combination of lists share the same actions and detail
/// screen as their source lists. A completed row stays through its Undo dwell.
struct ListsTasksView: View {
    @Binding var selectedLists: Set<UUID>
    @Environment(\.phoneLibrary) private var library
    @Query(filter: #Predicate<Block> { $0.trashID == nil }) private var blocks: [Block]

    var body: some View {
        // Ordered here, where no tick is read, so a row's dwell doesn't walk
        // every outline again.
        ListsTasksGroup(tasks: ListsTaskOverview.tasks(in: library, blocks: blocks, selectedLists: selectedLists),
                        selectedLists: $selectedLists)
            .onChange(of: library.lists.map(\.id), initial: true) { _, ids in
                selectedLists.formIntersection(ids)
            }
    }
}

/// The lists filter, the open count once it's narrowed, and the rows, over
/// tasks already in order.
struct ListsTasksGroup: View {
    let tasks: [Block]
    @Binding var selectedLists: Set<UUID>
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let open = tasks.filter { !env.actions.isClosing($0.id) }
        VStack(alignment: .leading, spacing: 8) {
            // The filter leads, as the group's title: it says whose tasks
            // these are. The count follows only once it's narrowed.
            HStack(spacing: 8) {
                filter
                Spacer(minLength: 0)
                if let title = Self.title(open: open.count, filtered: !selectedLists.isEmpty) {
                    Text(title)
                        .font(OLFont.groupHeader)
                        .foregroundStyle(OL.muted)
                        .contentTransition(.numericText())
                        .padding(.trailing, 4)
                }
            }
            if tasks.isEmpty, env.awaitsFirstImport(library) {
                OLLoadingState("Getting your lists from iCloud…")
                    .padding(.top, 40)
            } else if tasks.isEmpty {
                OLEmptyState(symbol: "checkmark", tint: OL.successText, title: "All caught up",
                             message: selectedLists.isEmpty ? "No open tasks across your lists." : "No open tasks in these lists.",
                             actionTitle: selectedLists.isEmpty ? "Add a task" : "Show all lists") {
                    if selectedLists.isEmpty { env.navigator.open(.capture(CaptureRequest())) }
                    else { selectedLists = [] }
                }
                .padding(.top, 40)
            } else {
                OLCardRows(tasks, lazy: true) { task, separator in
                    PhoneTaskRow(task: task, context: .list, subtitle: ListsTaskOverview.source(of: task, in: library),
                                 separator: separator, showsCompletion: false)
                }
                .accessibilityIdentifier("lists.tasks")
                // The iPad's keys reach rows not drawn yet.
                .padRowOrder(tasks.map { PadRowEntry(task: $0.id, scrollID: $0.id) })
            }
        }
        .padding(.top, 14)
    }

    private var filter: some View {
        Menu {
            Button {
                selectedLists = []
            } label: {
                Label("All lists", systemImage: selectedLists.isEmpty ? "checkmark" : "square.stack")
            }
            .accessibilityIdentifier("lists.filter.all")
            Divider()
            ForEach(library.lists) { list in
                Button {
                    toggle(list.id)
                } label: {
                    Label(library.hierarchy.path(for: list.id), systemImage: selectedLists.contains(list.id) ? "checkmark" : "circle")
                }
                .accessibilityIdentifier("lists.filter.\(list.id)")
            }
        } label: {
            HStack(spacing: 5) {
                Text(filterTitle)
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(OLFont.chipSmall)
            .foregroundStyle(OL.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(OL.sunken, in: .capsule)
        }
        .accessibilityLabel("Filter lists")
        .accessibilityValue(filterTitle)
        .accessibilityHint("Choose one or more lists")
        .accessibilityIdentifier("lists.filter")
    }

    /// "3 open" in the lists picked. Nil with every list in: the page's
    /// sentence over it already says "25 open", and says it once.
    static func title(open: Int, filtered: Bool) -> String? { filtered ? "\(open) open" : nil }

    private var filterTitle: String {
        if selectedLists.count == 1, let id = selectedLists.first, library.list(id) != nil {
            return library.hierarchy.path(for: id)
        }
        return selectedLists.isEmpty ? "All lists" : "\(selectedLists.count) lists"
    }

    private func toggle(_ id: UUID) {
        if selectedLists.contains(id) { selectedLists.remove(id) }
        else { selectedLists.insert(id) }
    }
}
