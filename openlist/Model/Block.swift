//
//  Block.swift
//  openlist
//

import Foundation
import SwiftData

/// A single line of content inside a list document.
///
/// Blocks form an arbitrarily deep tree. Parentage is expressed with
/// `parentID` rather than a SwiftData relationship so that reordering,
/// re-parenting and cross-container moves stay cheap and predictable.
/// `sortIndex` uses fractional ordering: inserting between two neighbours is
/// just the midpoint of their indices, so a move touches exactly one row.
@Model
final class Block {
    var id: UUID = UUID()

    /// Retained records keep their identity and payload until explicitly erased.
    var trashID: UUID?
    /// Present on the root; retained after recovery to explain its former location.
    var trashMetadataData: Data?

    /// Raw `BlockKind`. Stored as a string for schema stability.
    var kindRaw: String = BlockKind.paragraph.rawValue

    /// Plain-text mirror of the block's content. Kept in sync with `richData`
    /// so search, sorting and quick previews never need to decode RTF.
    var text: String = ""

    /// RTF archive preserving inline bold / italic / strikethrough / code / links.
    var richData: Data?

    /// Fractional position among siblings.
    var sortIndex: Double = 0

    /// The document this block belongs to. Every block has one, including
    /// deeply nested subtasks, which makes list-scoped queries a single predicate.
    var listID: UUID?

    /// Parent block, or `nil` when the block sits at the document root.
    var parentID: UUID?

    /// Collapsed blocks hide their subtree in the editor.
    var isCollapsed: Bool = false

    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    // MARK: Task payload

    var isCompleted: Bool = false
    var completedAt: Date?
    /// When: the day the task is planned for (with `includesTime`, the
    /// moment). A past one isn't late; only `deadline` is. See `when`.
    var dueDate: Date?
    /// `true` when the user picked a specific time rather than just a day.
    var includesTime: Bool = false
    var reminderAt: Date?
    /// The flag. Read and write it through `isFlagged`, which a priority
    /// from older versions also raises.
    var isStarred: Bool = false
    /// Retained for CloudKit and backup compatibility. Nothing reads it but
    /// `isFlagged`: a task with a priority reads as flagged.
    var priorityRaw: Int = 0
    /// The day the task must be done by, apart from when it's planned; the
    /// start of that day. The only date a row draws in red.
    var deadline: Date?
    /// Stored half of `isSomeday`, which also requires no `dueDate`, so a
    /// day set by a version that doesn't know Someday wins.
    var somedayChosen: Bool = false
    /// Stored half of `isEvening`, which also requires a `dueDate`.
    var eveningChosen: Bool = false
    /// JSON-encoded `TaskSource`: where the task came from. See `source`.
    var sourceData: Data?
    /// The kind of device that last changed the task's title, day or note
    /// ("iPhone", "iPad", "Mac"), and when, so a sync conflict can say
    /// which version came from where (`SyncConflictLog`). Nil from a version
    /// that doesn't write them.
    var lastEditDevice: String?
    var lastEditAt: Date?
    /// JSON-encoded `Recurrence`.
    var recurrenceData: Data?
    var labelIDs: [UUID] = []
    /// Free-form note shown under the title in the list document and the task's details.
    var note: String = ""

    /// Inert legacy queue payload, retained for CloudKit and backup compatibility.
    /// Inbox membership is now determined solely by list ownership.
    var inboxMembershipData: Data?

    // MARK: Adaptive calendar

    /// Zero inherits the editable default estimate for this Mac.
    var schedulingEstimateMinutes: Int = 0
    /// Selection is separate from a deadline and carries forward until done.
    var selectedForDay: Date?
    var deferredUntil: Date?
    /// Set by earlier versions and read by nothing now. It still syncs and is backed up.
    var keepsSessionsTogether: Bool = false
    var tracksAwayFromMac: Bool = false
    /// Nil means the first occurrence, whose identity is the task's own UUID.
    /// A migration-time UUID() default would be shared by every existing row.
    var calendarOccurrenceID: UUID?

    // MARK: Image payload

    /// Relative filename inside the app's media directory.
    var mediaFilename: String?
    /// The local file is a cache; these bytes travel with the record in iCloud.
    @Attribute(.externalStorage) var mediaData: Data?
    var mediaWidth: Double = 0
    var mediaHeight: Double = 0
    var mediaCaption: String = ""

    init(
        kind: BlockKind = .paragraph,
        text: String = "",
        listID: UUID? = nil,
        parentID: UUID? = nil,
        sortIndex: Double = 0
    ) {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.text = text
        self.listID = listID
        self.parentID = parentID
        self.sortIndex = sortIndex
        self.createdAt = .now
        self.updatedAt = .now
    }
}

// MARK: - Derived accessors

extension Block {
    var isTrashed: Bool { trashID != nil }
    var trashMetadata: TrashMetadata? {
        trashMetadataData.flatMap { try? JSONDecoder().decode(TrashMetadata.self, from: $0) }
    }

    /// Repeating tasks retain task identity while recording each occurrence.
    var occurrenceID: UUID {
        get { calendarOccurrenceID ?? id }
        set { calendarOccurrenceID = newValue }
    }

    var kind: BlockKind {
        get { BlockKind(rawValue: kindRaw) ?? .paragraph }
        set { kindRaw = newValue.rawValue }
    }

    var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .none }
        set { priorityRaw = newValue.rawValue }
    }

    /// The one flag. A task starred, or given a priority by an older
    /// version, is flagged; clearing the flag clears both, and raising it
    /// stars the task.
    var isFlagged: Bool {
        get { isStarred || priorityRaw > TaskPriority.none.rawValue }
        set {
            isStarred = newValue
            if !newValue { priorityRaw = TaskPriority.none.rawValue }
        }
    }

    /// Someday: no day yet, on purpose. Setting it clears the day, its time
    /// and its evening; giving the task a day (through `when` or the store)
    /// clears it.
    var isSomeday: Bool {
        get { somedayChosen && dueDate == nil }
        set {
            somedayChosen = newValue
            guard newValue else { return }
            dueDate = nil
            includesTime = false
            eveningChosen = false
        }
    }

    /// The Someday view includes every unscheduled task. The explicit
    /// choice overrides an old day pick, while a calendar slot still counts.
    func belongsInSomeday(hasSlot: Bool = false) -> Bool {
        dueDate == nil && (isSomeday || selectedForDay == nil) && !hasSlot
    }

    /// Tonight: the evening of its day. Setting it on a task with no day
    /// plans it for this evening.
    var isEvening: Bool {
        get { eveningChosen && dueDate != nil }
        set {
            eveningChosen = newValue
            guard newValue else { return }
            somedayChosen = false
            if dueDate == nil { dueDate = Calendar.current.startOfDay(for: .now) }
        }
    }

    /// When the task is planned, as one value: its day, time, evening, or
    /// Someday. Setting it writes all four fields together.
    var when: TaskWhen {
        get { TaskWhen(date: dueDate, includesTime: includesTime, isEvening: isEvening, isSomeday: isSomeday) }
        set {
            dueDate = newValue.date
            includesTime = newValue.includesTime
            eveningChosen = newValue.isEvening
            somedayChosen = newValue.isSomeday
        }
    }

    /// Attribution lives in History. Keep useful sources, such as a link
    /// to an issue or the browser page, on the task itself.
    var inlineSource: TaskSource? {
        guard let source, source.kind != .agent else { return nil }
        return source
    }

    /// Where the task came from, if it was recorded.
    var source: TaskSource? {
        get { TaskSource.decode(sourceData) }
        set { sourceData = newValue?.jsonData }
    }

    var recurrence: Recurrence? {
        get { Recurrence.decode(recurrenceData) }
        set { recurrenceData = newValue?.jsonData }
    }

    var isTask: Bool { kind == .task }

    /// Text shown when the block is referenced from outside the editor.
    var displayTitle: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return kind == .image ? (mediaCaption.isEmpty ? "Image" : mediaCaption) : "Untitled"
    }

    var isOverdue: Bool {
        guard !isCompleted, let dueDate else { return false }
        return includesTime ? dueDate < .now : dueDate < Calendar.current.startOfDay(for: .now)
    }

    /// Finished at some point today — the set Today's "completed" group shows.
    var isCompletedToday: Bool {
        guard isCompleted, let completedAt else { return false }
        return Calendar.current.isDate(completedAt, inSameDayAs: .now)
    }

    /// Due today or already past — the set Today surfaces.
    var isDueOnOrBeforeToday: Bool {
        guard let dueDate else { return false }
        let calendar = Calendar.current
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) else { return false }
        return dueDate < tomorrow
    }

    func touch() { updatedAt = .now }

    // MARK: Ordering

    /// Soonest due first; undated tasks sink to the bottom.
    static func byDueDate(_ lhs: Block, _ rhs: Block) -> Bool {
        switch (lhs.dueDate, rhs.dueDate) {
        case let (left?, right?):
            return left == right ? lhs.isFlagged && !rhs.isFlagged : left < right
        case (nil, _?): return false
        case (_?, nil): return true
        case (nil, nil): return lhs.createdAt < rhs.createdAt
        }
    }

    /// Most recently finished first.
    static func byCompletionDate(_ lhs: Block, _ rhs: Block) -> Bool {
        (lhs.completedAt ?? .distantPast) > (rhs.completedAt ?? .distantPast)
    }

    // MARK: Copying

    /// Copies reusable content, excluding identity, tree position, and Inbox
    /// curation. An independent copy starts explicitly outside the queue.
    ///
    /// Kept on the model so "what a block contains" is defined once, rather
    /// than re-listed at each place that clones one.
    func copyPayload(from source: Block) {
        kindRaw = source.kindRaw
        text = source.text
        richData = source.richData
        isCollapsed = source.isCollapsed
        isCompleted = source.isCompleted
        completedAt = source.completedAt
        dueDate = source.dueDate
        includesTime = source.includesTime
        reminderAt = source.reminderAt
        isStarred = source.isStarred
        priorityRaw = source.priorityRaw
        deadline = source.deadline
        somedayChosen = source.somedayChosen
        eveningChosen = source.eveningChosen
        sourceData = source.sourceData
        recurrenceData = source.recurrenceData
        labelIDs = source.labelIDs
        note = source.note
        schedulingEstimateMinutes = source.schedulingEstimateMinutes
        keepsSessionsTogether = source.keepsSessionsTogether
        tracksAwayFromMac = source.tracksAwayFromMac
        mediaFilename = source.mediaFilename
        mediaData = source.mediaData
        mediaWidth = source.mediaWidth
        mediaHeight = source.mediaHeight
        mediaCaption = source.mediaCaption
    }
}

/// Optional urgency flag: a simple none/low/medium/high scale, used for
/// sorting and the checkbox's priority ring.
enum TaskPriority: Int, Codable, CaseIterable, Sendable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3

    var title: String {
        switch self {
        case .none: "No priority"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    /// What an open checkbox's accessibility value says: "Open", or "Open, high priority".
    var spokenState: String {
        switch self {
        case .none: "Open"
        case .high: "Open, high priority"
        case .medium: "Open, medium priority"
        case .low: "Open, low priority"
        }
    }

    /// The ring's dash pattern when colour mustn't carry priority alone
    /// (Differentiate Without Color on), on both apps' checkboxes:
    /// solid for high and none, long dashes for medium, dots for low, sized
    /// so a whole number of them goes round a ring `diameter` across.
    func ringDash(diameter: CGFloat) -> [CGFloat] {
        let circumference = CGFloat.pi * diameter
        switch self {
        case .none, .high: return []
        case .medium:
            let dash = circumference / 8
            return [dash * 0.62, dash * 0.38]
        case .low:
            let dot = circumference / 12
            return [dot * 0.35, dot * 0.65]
        }
    }
}
