import Foundation

// Computed adapters that let current read-only projections (search, backup
// records) compile against a Block from before the planning fields. They are
// outside @Model and add no persisted fields to the prior schema.
extension Block {
    var deadline: Date? { get { nil } set {} }
    var somedayChosen: Bool { get { false } set {} }
    var eveningChosen: Bool { get { false } set {} }
    var sourceData: Data? { get { nil } set {} }
    var lastEditDevice: String? { get { nil } set {} }
    var lastEditAt: Date? { get { nil } set {} }
    var isSomeday: Bool { false }
    var isEvening: Bool { false }
    var isFlagged: Bool { isStarred || priorityRaw > 0 }
}
