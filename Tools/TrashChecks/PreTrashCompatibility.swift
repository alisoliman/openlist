import Foundation

// These computed adapters let the current logical DTO describe the fixture.
// They are outside @Model and add no persisted fields to the prior schema.
extension Block {
    var isTrashed: Bool { false }
    var trashID: UUID? { get { nil } set {} }
    var trashMetadataData: Data? { get { nil } set {} }
}
extension TaskList {
    var coverFilename: String? { get { nil } set {} }
    var coverData: Data? { get { nil } set {} }
    var coverMetadataData: Data? { get { nil } set {} }
    var coverPresentationRaw: String? { get { nil } set {} }
    var trashID: UUID? { get { nil } set {} }
    var trashMetadataData: Data? { get { nil } set {} }
}

extension TaskList {
    var parentListID: UUID? { get { nil } set {} }
}

// Meeting notes' list fields, which this older TaskList predates: computed
// adapters outside @Model, so the prior schema gains no persisted fields.
extension TaskList {
    var inboxWaitingSince: Date? { get { nil } set {} }
    var meetingData: Data? { get { nil } set {} }
}
