import Foundation
import SwiftData

/// Only immutable values cross to the search worker. Model reads happen on
/// MainActor inside the observed corpus view, including reads for non-matches.
nonisolated struct SearchCorpus: Equatable, Sendable {
    struct BlockRecord: Equatable, Sendable {
        let id: UUID
        let listID: UUID?
        let parentID: UUID?
        let text: String
        let note: String
        let displayTitle: String
        let isTask: Bool
        let isCompleted: Bool
        let dueDate: Date?
        let updatedAt: Date
        let createdAt: Date
        let symbol: String
        var deadline: Date? = nil
        var isFlagged = false
        var isSomeday = false
        var isEvening = false
    }
    struct ListRecord: Equatable, Sendable {
        let id: UUID
        let title: String
        let displayTitle: String
        let summary: String
        let path: String
        let icon: String
        let isArchived: Bool
        let mergedIntoID: UUID?
        let createdAt: Date
    }
    let blocks: [BlockRecord]
    let lists: [ListRecord]

    @MainActor
    init(blocks: [Block], lists: [TaskList]) {
        let hierarchy = ListHierarchy(lists)
        self.blocks = blocks.filter { !$0.isDeleted && !$0.isTrashed && $0.listID.flatMap { hierarchy.retainedGroup(for: $0) } == nil }.map {
            BlockRecord(id: $0.id, listID: $0.listID, parentID: $0.parentID,
                text: $0.text, note: $0.note, displayTitle: $0.displayTitle,
                isTask: $0.isTask, isCompleted: $0.isCompleted, dueDate: $0.dueDate, updatedAt: $0.updatedAt,
                createdAt: $0.createdAt, symbol: $0.kind.symbol, deadline: $0.deadline, isFlagged: $0.isFlagged,
                isSomeday: $0.isSomeday, isEvening: $0.isEvening)
        }
        self.lists = lists.filter { !$0.isDeleted && hierarchy.availableIDs.contains($0.id) }.map {
            ListRecord(id: $0.id, title: $0.title, displayTitle: $0.displayTitle,
                summary: $0.summary, path: hierarchy.path(for: $0.id), icon: $0.icon,
                isArchived: hierarchy.isArchived($0.id), mergedIntoID: $0.mergedIntoID, createdAt: $0.createdAt)
        }
    }
}
