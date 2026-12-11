import Foundation
import SwiftData

// Version 7 explicitly lists every persisted field. Adding a model field requires
// updating this contract and the schema-coverage regression before shipping.
// Computed presentation state and SwiftData implementation details are excluded.

nonisolated struct BackupTaskList: Codable, Equatable, Sendable {
    var id: UUID
    var parentListID: UUID?
    var trashID: UUID?
    var trashMetadataData: Data?
    var title: String
    var icon: String
    var accentRaw: String
    var summary: String
    var coverFilename: String?
    var coverData: Data?
    var coverMetadataData: Data?
    var coverPresentationRaw: String?
    var isSystemInbox: Bool
    var mergedIntoID: UUID?
    var sortIndex: Double
    var sidebarIndex: Double
    var sectionID: UUID?
    var isPinned: Bool
    var isArchived: Bool
    var sortingRaw: String
    var showsCompleted: Bool
    var completedVisibilityRaw: String?
    var availabilityCategoryRaw: String
    var createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date?
    /// Version 7: a meeting's notes waiting in the Inbox, and the meeting.
    /// Absent from older backups, which decode them as none.
    var inboxWaitingSince: Date?
    var meetingData: Data?

    @MainActor init(_ value: TaskList) {
        id = value.id
        parentListID = value.parentListID
        trashID = value.trashID
        trashMetadataData = value.trashMetadataData
        title = value.title
        icon = value.icon
        accentRaw = value.accentRaw
        summary = value.summary
        coverFilename = value.coverFilename
        coverData = value.coverData
        coverMetadataData = value.coverMetadataData
        coverPresentationRaw = value.coverPresentationRaw
        isSystemInbox = value.isSystemInbox
        mergedIntoID = value.mergedIntoID
        sortIndex = value.sortIndex
        sidebarIndex = value.sidebarIndex
        sectionID = value.sectionID
        isPinned = value.isPinned
        isArchived = value.isArchived
        sortingRaw = value.sortingRaw
        showsCompleted = value.showsCompleted
        completedVisibilityRaw = value.completedVisibilityRaw
        availabilityCategoryRaw = value.availabilityCategoryRaw
        createdAt = value.createdAt
        updatedAt = value.updatedAt
        lastOpenedAt = value.lastOpenedAt
        inboxWaitingSince = value.inboxWaitingSince
        meetingData = value.meetingData
    }

    @MainActor func model() -> TaskList {
        let value = TaskList()
        value.id = id
        value.parentListID = parentListID
        value.trashID = trashID
        value.trashMetadataData = trashMetadataData
        value.title = title
        value.icon = icon
        value.accentRaw = accentRaw
        value.summary = summary
        value.coverFilename = coverFilename
        value.coverData = coverData
        value.coverMetadataData = coverMetadataData
        value.coverPresentationRaw = coverPresentationRaw
        value.isSystemInbox = isSystemInbox
        value.mergedIntoID = mergedIntoID
        value.sortIndex = sortIndex
        value.sidebarIndex = sidebarIndex
        value.sectionID = sectionID
        value.isPinned = isPinned
        value.isArchived = isArchived
        value.sortingRaw = sortingRaw
        value.showsCompleted = showsCompleted
        value.completedVisibilityRaw = completedVisibilityRaw
        value.availabilityCategoryRaw = availabilityCategoryRaw
        value.createdAt = createdAt
        value.updatedAt = updatedAt
        value.lastOpenedAt = lastOpenedAt
        value.inboxWaitingSince = inboxWaitingSince
        value.meetingData = meetingData
        return value
    }

    /// Every field a version 6 backup has is required as before; the version
    /// 7 fields are optional, so an older backup reads as no meeting.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        parentListID = try container.decodeIfPresent(UUID.self, forKey: .parentListID)
        trashID = try container.decodeIfPresent(UUID.self, forKey: .trashID)
        trashMetadataData = try container.decodeIfPresent(Data.self, forKey: .trashMetadataData)
        title = try container.decode(String.self, forKey: .title)
        icon = try container.decode(String.self, forKey: .icon)
        accentRaw = try container.decode(String.self, forKey: .accentRaw)
        summary = try container.decode(String.self, forKey: .summary)
        coverFilename = try container.decodeIfPresent(String.self, forKey: .coverFilename)
        coverData = try container.decodeIfPresent(Data.self, forKey: .coverData)
        coverMetadataData = try container.decodeIfPresent(Data.self, forKey: .coverMetadataData)
        coverPresentationRaw = try container.decodeIfPresent(String.self, forKey: .coverPresentationRaw)
        isSystemInbox = try container.decode(Bool.self, forKey: .isSystemInbox)
        mergedIntoID = try container.decodeIfPresent(UUID.self, forKey: .mergedIntoID)
        sortIndex = try container.decode(Double.self, forKey: .sortIndex)
        sidebarIndex = try container.decode(Double.self, forKey: .sidebarIndex)
        sectionID = try container.decodeIfPresent(UUID.self, forKey: .sectionID)
        isPinned = try container.decode(Bool.self, forKey: .isPinned)
        isArchived = try container.decode(Bool.self, forKey: .isArchived)
        sortingRaw = try container.decode(String.self, forKey: .sortingRaw)
        showsCompleted = try container.decode(Bool.self, forKey: .showsCompleted)
        completedVisibilityRaw = try container.decodeIfPresent(String.self, forKey: .completedVisibilityRaw)
        availabilityCategoryRaw = try container.decode(String.self, forKey: .availabilityCategoryRaw)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        inboxWaitingSince = try container.decodeIfPresent(Date.self, forKey: .inboxWaitingSince)
        meetingData = try container.decodeIfPresent(Data.self, forKey: .meetingData)
    }

    /// Whether any version 7 field holds a value, which an older backup can't.
    var hasVersion7Fields: Bool { inboxWaitingSince != nil || meetingData != nil }
}

nonisolated struct BackupBlock: Codable, Equatable, Sendable {
    var id: UUID
    var trashID: UUID?
    var trashMetadataData: Data?
    var kindRaw: String
    var text: String
    var richData: Data?
    var sortIndex: Double
    var listID: UUID?
    var parentID: UUID?
    var isCollapsed: Bool
    var createdAt: Date
    var updatedAt: Date
    var isCompleted: Bool
    var completedAt: Date?
    var dueDate: Date?
    var includesTime: Bool
    var reminderAt: Date?
    var isStarred: Bool
    var priorityRaw: Int
    /// Version 6: deadline, Someday, Tonight and source. Absent from older
    /// backups, which decode them as none.
    var deadline: Date?
    var somedayChosen: Bool
    var eveningChosen: Bool
    var sourceData: Data?
    /// Which device last changed the title, day or note, and when (sync
    /// conflicts). Absent from older backups, which decode them as unknown.
    var lastEditDevice: String?
    var lastEditAt: Date?
    var recurrenceData: Data?
    var labelIDs: [UUID]
    var note: String
    var inboxMembershipData: Data?
    var schedulingEstimateMinutes: Int
    var selectedForDay: Date?
    var deferredUntil: Date?
    var keepsSessionsTogether: Bool
    var tracksAwayFromMac: Bool
    var calendarOccurrenceID: UUID?
    var mediaFilename: String?
    var mediaData: Data?
    var mediaWidth: Double
    var mediaHeight: Double
    var mediaCaption: String

    @MainActor init(_ value: Block) {
        id = value.id
        trashID = value.trashID
        trashMetadataData = value.trashMetadataData
        kindRaw = value.kindRaw
        text = value.text
        richData = value.richData
        sortIndex = value.sortIndex
        listID = value.listID
        parentID = value.parentID
        isCollapsed = value.isCollapsed
        createdAt = value.createdAt
        updatedAt = value.updatedAt
        isCompleted = value.isCompleted
        completedAt = value.completedAt
        dueDate = value.dueDate
        includesTime = value.includesTime
        reminderAt = value.reminderAt
        isStarred = value.isStarred
        priorityRaw = value.priorityRaw
        deadline = value.deadline
        somedayChosen = value.somedayChosen
        eveningChosen = value.eveningChosen
        sourceData = value.sourceData
        lastEditDevice = value.lastEditDevice
        lastEditAt = value.lastEditAt
        recurrenceData = value.recurrenceData
        labelIDs = value.labelIDs
        note = value.note
        inboxMembershipData = value.inboxMembershipData
        schedulingEstimateMinutes = value.schedulingEstimateMinutes
        selectedForDay = value.selectedForDay
        deferredUntil = value.deferredUntil
        keepsSessionsTogether = value.keepsSessionsTogether
        tracksAwayFromMac = value.tracksAwayFromMac
        calendarOccurrenceID = value.calendarOccurrenceID
        mediaFilename = value.mediaFilename
        mediaData = value.mediaData
        mediaWidth = value.mediaWidth
        mediaHeight = value.mediaHeight
        mediaCaption = value.mediaCaption
    }

    @MainActor func model() -> Block {
        let value = Block()
        value.id = id
        value.trashID = trashID
        value.trashMetadataData = trashMetadataData
        value.kindRaw = kindRaw
        value.text = text
        value.richData = richData
        value.sortIndex = sortIndex
        value.listID = listID
        value.parentID = parentID
        value.isCollapsed = isCollapsed
        value.createdAt = createdAt
        value.updatedAt = updatedAt
        value.isCompleted = isCompleted
        value.completedAt = completedAt
        value.dueDate = dueDate
        value.includesTime = includesTime
        value.reminderAt = reminderAt
        value.isStarred = isStarred
        value.priorityRaw = priorityRaw
        value.deadline = deadline
        value.somedayChosen = somedayChosen
        value.eveningChosen = eveningChosen
        value.sourceData = sourceData
        value.lastEditDevice = lastEditDevice
        value.lastEditAt = lastEditAt
        value.recurrenceData = recurrenceData
        value.labelIDs = labelIDs
        value.note = note
        value.inboxMembershipData = inboxMembershipData
        value.schedulingEstimateMinutes = schedulingEstimateMinutes
        value.selectedForDay = selectedForDay
        value.deferredUntil = deferredUntil
        value.keepsSessionsTogether = keepsSessionsTogether
        value.tracksAwayFromMac = tracksAwayFromMac
        value.calendarOccurrenceID = calendarOccurrenceID
        value.mediaFilename = mediaFilename
        value.mediaData = mediaData
        value.mediaWidth = mediaWidth
        value.mediaHeight = mediaHeight
        value.mediaCaption = mediaCaption
        return value
    }
}

nonisolated extension BackupBlock {
    /// Every field a version 5 backup has is required as before; the version
    /// 6 fields are optional, so an older backup reads as no deadline, not
    /// Someday, not Tonight and no source.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        trashID = try container.decodeIfPresent(UUID.self, forKey: .trashID)
        trashMetadataData = try container.decodeIfPresent(Data.self, forKey: .trashMetadataData)
        kindRaw = try container.decode(String.self, forKey: .kindRaw)
        text = try container.decode(String.self, forKey: .text)
        richData = try container.decodeIfPresent(Data.self, forKey: .richData)
        sortIndex = try container.decode(Double.self, forKey: .sortIndex)
        listID = try container.decodeIfPresent(UUID.self, forKey: .listID)
        parentID = try container.decodeIfPresent(UUID.self, forKey: .parentID)
        isCollapsed = try container.decode(Bool.self, forKey: .isCollapsed)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        includesTime = try container.decode(Bool.self, forKey: .includesTime)
        reminderAt = try container.decodeIfPresent(Date.self, forKey: .reminderAt)
        isStarred = try container.decode(Bool.self, forKey: .isStarred)
        priorityRaw = try container.decode(Int.self, forKey: .priorityRaw)
        deadline = try container.decodeIfPresent(Date.self, forKey: .deadline)
        somedayChosen = try container.decodeIfPresent(Bool.self, forKey: .somedayChosen) ?? false
        eveningChosen = try container.decodeIfPresent(Bool.self, forKey: .eveningChosen) ?? false
        sourceData = try container.decodeIfPresent(Data.self, forKey: .sourceData)
        lastEditDevice = try container.decodeIfPresent(String.self, forKey: .lastEditDevice)
        lastEditAt = try container.decodeIfPresent(Date.self, forKey: .lastEditAt)
        recurrenceData = try container.decodeIfPresent(Data.self, forKey: .recurrenceData)
        labelIDs = try container.decode([UUID].self, forKey: .labelIDs)
        note = try container.decode(String.self, forKey: .note)
        inboxMembershipData = try container.decodeIfPresent(Data.self, forKey: .inboxMembershipData)
        schedulingEstimateMinutes = try container.decode(Int.self, forKey: .schedulingEstimateMinutes)
        selectedForDay = try container.decodeIfPresent(Date.self, forKey: .selectedForDay)
        deferredUntil = try container.decodeIfPresent(Date.self, forKey: .deferredUntil)
        keepsSessionsTogether = try container.decode(Bool.self, forKey: .keepsSessionsTogether)
        tracksAwayFromMac = try container.decode(Bool.self, forKey: .tracksAwayFromMac)
        calendarOccurrenceID = try container.decodeIfPresent(UUID.self, forKey: .calendarOccurrenceID)
        mediaFilename = try container.decodeIfPresent(String.self, forKey: .mediaFilename)
        mediaData = try container.decodeIfPresent(Data.self, forKey: .mediaData)
        mediaWidth = try container.decode(Double.self, forKey: .mediaWidth)
        mediaHeight = try container.decode(Double.self, forKey: .mediaHeight)
        mediaCaption = try container.decode(String.self, forKey: .mediaCaption)
    }

    /// Whether any version 6 field holds a value, which an older backup can't.
    var hasVersion6Fields: Bool { deadline != nil || somedayChosen || eveningChosen || sourceData != nil }
}

nonisolated struct BackupSidebarSection: Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var sortIndex: Double
    var isCollapsed: Bool
    var isDefault: Bool
    var mergedIntoID: UUID?
    var createdAt: Date

    @MainActor init(_ value: SidebarSection) {
        id = value.id
        title = value.title
        sortIndex = value.sortIndex
        isCollapsed = value.isCollapsed
        isDefault = value.isDefault
        mergedIntoID = value.mergedIntoID
        createdAt = value.createdAt
    }

    @MainActor func model() -> SidebarSection {
        let value = SidebarSection(title: "")
        value.id = id
        value.title = title
        value.sortIndex = sortIndex
        value.isCollapsed = isCollapsed
        value.isDefault = isDefault
        value.mergedIntoID = mergedIntoID
        value.createdAt = createdAt
        return value
    }
}

nonisolated struct BackupTaskLabel: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var accentRaw: String
    var sortIndex: Double
    var createdAt: Date

    @MainActor init(_ value: TaskLabel) {
        id = value.id
        name = value.name
        accentRaw = value.accentRaw
        sortIndex = value.sortIndex
        createdAt = value.createdAt
    }

    @MainActor func model() -> TaskLabel {
        let value = TaskLabel(name: "")
        value.id = id
        value.name = name
        value.accentRaw = accentRaw
        value.sortIndex = sortIndex
        value.createdAt = createdAt
        return value
    }
}

nonisolated struct BackupAttachment: Codable, Equatable, Sendable {
    var id: UUID
    var blockID: UUID?
    var filename: String
    var contentData: Data?
    var displayName: String
    var contentType: String
    var byteCount: Int
    var sortIndex: Double
    var createdAt: Date

    @MainActor init(_ value: Attachment) {
        id = value.id
        blockID = value.blockID
        filename = value.filename
        contentData = value.contentData
        displayName = value.displayName
        contentType = value.contentType
        byteCount = value.byteCount
        sortIndex = value.sortIndex
        createdAt = value.createdAt
    }

    @MainActor func model() -> Attachment {
        let value = Attachment(blockID: UUID(), filename: "", displayName: "", contentType: "", byteCount: 0)
        value.id = id
        value.blockID = blockID
        value.filename = filename
        value.contentData = contentData
        value.displayName = displayName
        value.contentType = contentType
        value.byteCount = byteCount
        value.sortIndex = sortIndex
        value.createdAt = createdAt
        return value
    }
}

nonisolated struct BackupActivityEvent: Codable, Equatable, Sendable {
    var id: UUID
    var kindRaw: String
    var timestamp: Date
    var title: String
    var detail: String
    var blockID: UUID?
    var listID: UUID?
    var listTitle: String
    var listIcon: String
    var changeData: Data?

    @MainActor init(_ value: ActivityEvent) {
        id = value.id
        kindRaw = value.kindRaw
        timestamp = value.timestamp
        title = value.title
        detail = value.detail
        blockID = value.blockID
        listID = value.listID
        listTitle = value.listTitle
        listIcon = value.listIcon
        changeData = value.changeData
    }

    @MainActor func model() -> ActivityEvent {
        let value = ActivityEvent(kind: .created, title: "")
        value.id = id
        value.kindRaw = kindRaw
        value.timestamp = timestamp
        value.title = title
        value.detail = detail
        value.blockID = blockID
        value.listID = listID
        value.listTitle = listTitle
        value.listIcon = listIcon
        value.changeData = changeData
        return value
    }
}

nonisolated struct BackupWorkSession: Codable, Equatable, Sendable {
    var id: UUID
    var taskID: UUID
    var occurrenceID: UUID
    var listID: UUID?
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var lastHeartbeatAt: Date
    var deviceID: String
    var correctedMinutes: Double?
    var pauseReason: String?
    var plannedIntervalsData: Data?

    @MainActor init(_ value: WorkSession) {
        id = value.id
        taskID = value.taskID
        occurrenceID = value.occurrenceID
        listID = value.listID
        title = value.title
        startedAt = value.startedAt
        endedAt = value.endedAt
        lastHeartbeatAt = value.lastHeartbeatAt
        deviceID = value.deviceID
        correctedMinutes = value.correctedMinutes
        pauseReason = value.pauseReason
        plannedIntervalsData = value.plannedIntervalsData
    }

    @MainActor func model() -> WorkSession {
        let value = WorkSession(task: Block(), deviceID: "")
        value.id = id
        value.taskID = taskID
        value.occurrenceID = occurrenceID
        value.listID = listID
        value.title = title
        value.startedAt = startedAt
        value.endedAt = endedAt
        value.lastHeartbeatAt = lastHeartbeatAt
        value.deviceID = deviceID
        value.correctedMinutes = correctedMinutes
        value.pauseReason = pauseReason
        value.plannedIntervalsData = plannedIntervalsData
        return value
    }
}

nonisolated struct BackupCompletionRecord: Codable, Equatable, Sendable {
    var id: UUID
    var taskID: UUID
    var occurrenceID: UUID
    var listID: UUID?
    var title: String
    var completedAt: Date
    var dueDate: Date?
    var estimateMinutes: Int
    var wasRecurring: Bool
    var plannedIntervalsData: Data?

    @MainActor init(_ value: CompletionRecord) {
        id = value.id
        taskID = value.taskID
        occurrenceID = value.occurrenceID
        listID = value.listID
        title = value.title
        completedAt = value.completedAt
        dueDate = value.dueDate
        estimateMinutes = value.estimateMinutes
        wasRecurring = value.wasRecurring
        plannedIntervalsData = value.plannedIntervalsData
    }

    @MainActor func model() -> CompletionRecord {
        let value = CompletionRecord(task: Block())
        value.id = id
        value.taskID = taskID
        value.occurrenceID = occurrenceID
        value.listID = listID
        value.title = title
        value.completedAt = completedAt
        value.dueDate = dueDate
        value.estimateMinutes = estimateMinutes
        value.wasRecurring = wasRecurring
        value.plannedIntervalsData = plannedIntervalsData
        return value
    }
}

nonisolated struct BackupSchedulePlacement: Codable, Equatable, Sendable {
    var id: UUID
    var taskID: UUID
    var occurrenceID: UUID
    var start: Date
    var end: Date
    var isPinned: Bool

    @MainActor init(_ value: SchedulePlacement) {
        id = value.id
        taskID = value.taskID
        occurrenceID = value.occurrenceID
        start = value.start
        end = value.end
        isPinned = value.isPinned
    }

    @MainActor func model() -> SchedulePlacement {
        let value = SchedulePlacement(task: Block(), start: .now, end: .now)
        value.id = id
        value.taskID = taskID
        value.occurrenceID = occurrenceID
        value.start = start
        value.end = end
        value.isPinned = isPinned
        return value
    }
}
