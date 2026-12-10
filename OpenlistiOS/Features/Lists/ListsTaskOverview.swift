import Foundation

/// Where a task comes from, for the rows and cards that name it.
enum ListsTaskOverview {
    /// The full path distinguishes equally named nested lists.
    static func source(of task: Block, in library: NextLibrary) -> String? {
        guard let list = library.list(task.listID) else { return nil }
        return (library.hierarchy.ancestors(of: list.id) + [list]).map(\.displayTitle).joined(separator: " › ")
    }
}
