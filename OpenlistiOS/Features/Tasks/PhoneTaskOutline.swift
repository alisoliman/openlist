import Foundation

/// Expand branches in place, keeping document order and counting direct
/// children at each level. The cycle-safe index is built once per list.
struct PhoneTaskOutline {
    struct Row: Identifiable {
        let task: Block
        let depth: Int
        let progress: (done: Int, total: Int)?
        let isExpanded: Bool

        var id: UUID { task.id }
    }

    private(set) var children: [UUID: [Block]] = [:]

    init(library: NextLibrary, listIDs: Set<UUID>) {
        for listID in listIDs {
            for (parent, children) in BlockTree.childIndex(of: library.tasks(in: listID)) {
                if let parent { self.children[parent] = children }
            }
        }
    }

    func rows(for roots: [Block], expanded: Set<UUID>, closing: Set<UUID>,
              includes: (Block) -> Bool = { _ in true }) -> [Row] {
        var rows: [Row] = []
        func visit(_ task: Block, depth: Int) {
            let subtasks = (children[task.id] ?? []).filter(includes)
            let progress = subtasks.isEmpty || closing.contains(task.id) ? nil
                : (done: subtasks.count { $0.isCompleted || closing.contains($0.id) }, total: subtasks.count)
            let isExpanded = progress != nil && expanded.contains(task.id)
            rows.append(Row(task: task, depth: depth, progress: progress, isExpanded: isExpanded))
            if isExpanded {
                for child in subtasks { visit(child, depth: depth + 1) }
            }
        }
        for root in roots { visit(root, depth: 0) }
        return rows
    }
}
