import Foundation

// DTO adapter only; the preceding persisted schema has no ownership field.
extension TaskList {
    var parentListID: UUID? { get { nil } set {} }
}

// Meeting notes' list fields, which this older TaskList predates: computed
// adapters outside @Model, so the prior schema gains no persisted fields.
extension TaskList {
    var inboxWaitingSince: Date? { get { nil } set {} }
    var meetingData: Data? { get { nil } set {} }
}
