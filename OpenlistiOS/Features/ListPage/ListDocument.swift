import Foundation
import SwiftData

/// The phone's document projection shares the Mac's heading boundaries,
/// task folds and completed-task rules, without mutating any stored blocks.
@MainActor
struct ListDocument {
    /// The phone keeps a footer under each section. On iPad the heading
    /// opens just one editor, in the same position as that footer.
    enum Entry {
        case hidden
        case footer
        case heading(active: UUID?)
    }

    enum Item: Identifiable {
        enum ID: Hashable {
            case block(UUID)
            case taskEntry(UUID)
        }

        case block(BlockRow, offersAdd: Bool)
        case taskEntry(heading: Block)

        var id: ID {
            switch self {
            case let .block(row, _): .block(row.id)
            case let .taskEntry(heading): .taskEntry(heading.id)
            }
        }
    }

    let page: ListPageRows
    let selectableTasks: [Block]
    private let sections: Set<UUID>
    private let children: [UUID?: [Block]]
    private let closing: Set<UUID>

    init(blocks: [Block], sorting: ListSorting, closing: Set<UUID> = []) {
        let live = blocks.filter { $0.modelContext != nil && !$0.isDeleted && $0.trashID == nil }
        let children = BlockTree.childIndex(of: live)
        var page = BlockTree.listPage(live, sorting: sorting, tasksOnly: false, closing: closing)
        // An incomplete import can leave a missing parent or a cycle. The
        // outline promotes a stable root without changing stored ancestry;
        // the done fold must use those same roots or a done orphan vanishes.
        let drawn = Set(page.rows.map(\.id))
        page.completed = (children[nil] ?? []).filter {
            $0.isTask && $0.isCompleted && !closing.contains($0.id) && !drawn.contains($0.id)
        }.sorted(by: Block.byCompletionDate)
        self.page = page
        selectableTasks = page.rows.map(\.block).filter { $0.isTask && !$0.isCompleted && !closing.contains($0.id) }
        let outline = BlockTree.flatten(live, respectCollapse: false)
        sections = Set(BlockTree.sections(in: outline).filter { !$0.value.isEmpty }.keys)
        self.children = children
        self.closing = closing
    }

    func canDisclose(_ row: BlockRow) -> Bool {
        row.block.isTask ? row.hasChildren : sections.contains(row.id)
    }

    /// Entry rows keep their heading's identity as new tasks push them down.
    /// Finish each direct section before starting the next heading at any level.
    func items(entry: Entry) -> [Item] {
        var items: [Item] = []
        var footer: Block?
        for row in page.rows {
            var offersAdd = false
            if row.depth == 0, BlockTree.sectionLevel(of: row.block.kind) != nil {
                if let footer { items.append(.taskEntry(heading: footer)) }
                footer = nil
                if row.block.parentID == nil, !row.block.isCollapsed || !canDisclose(row) {
                    switch entry {
                    case .hidden: break
                    case .footer: footer = row.block
                    case .heading(let active):
                        if active == row.id { footer = row.block } else { offersAdd = true }
                    }
                }
            }
            items.append(.block(row, offersAdd: offersAdd))
        }
        if let footer { items.append(.taskEntry(heading: footer)) }
        return items
    }

    /// Immediate child tasks, matching the count in Task detail. Prose does
    /// not count as work, and a completed task still in its dwell counts done.
    func progress(for task: Block) -> (done: Int, total: Int)? {
        let tasks = (children[task.id] ?? []).filter(\.isTask)
        guard !tasks.isEmpty else { return nil }
        return (tasks.count { $0.isCompleted || closing.contains($0.id) }, tasks.count)
    }
}
