import Foundation

nonisolated enum SearchDestination: Hashable, Sendable {
    case list(UUID)
    case block(UUID)
}

nonisolated enum SearchField: Equatable, Sendable {
    case text, note, summary
}

/// Values, not retained SwiftData models: a hit is re-resolved when activated.
nonisolated struct SearchHit: Identifiable, Equatable, Sendable {
    let id: SearchDestination
    let title: String
    let context: String
    let snippet: String
    let symbol: String
    let field: SearchField
    /// When an open task is due, for its subtitle.
    var dueDate: Date? = nil
    /// An open task's deadline, Someday, Tonight and flag, as its row shows them.
    var deadline: Date? = nil
    var isSomeday = false
    var isEvening = false
    var isFlagged = false
    /// The icon of the list a block is in, an emoji or an SF Symbol name,
    /// drawn before `context`, which starts with the list's path.
    var listIcon: String? = nil
}
