//
//  Store+Capture.swift
//  openlist
//

import Foundation
import SwiftData

/// What an interactive capture saves: the title, and the date, repeat,
/// labels, priority and estimate its tokens named, as the capture card's
/// chips previewed them, and a note written with it. Building one never
/// creates model records.
struct CaptureSnapshot {
    var title: String
    var date: Date?
    var includesTime = false
    var recurrence: Recurrence?
    var labels: [String] = []
    var priority: TaskPriority = .none
    /// Minutes of work the task takes; 0 leaves it on each device's default.
    var estimateMinutes = 0
    /// The note under the title, as the capture's note line or a shared
    /// link wrote it; empty for none.
    var note = ""
    /// "someday": Someday, with no `date`.
    var isSomeday = false
    /// "tonight": the evening of `date`.
    var isEvening = false
    /// A `!` token (or a priority, which reads as the flag).
    var isFlagged = false
    /// The day it must be done by, apart from `date`.
    var deadline: Date?
    /// Where it came from: the Share sheet, voice, quick capture, an agent.
    var source: TaskSource?
}

/// Where in its list's document a capture without a heading goes.
enum CaptureSpot: Equatable {
    /// At the end, where capture always adds.
    case end
    /// The document's first line, as a new task opened at the top of a page.
    case start
    /// Straight after this line and what's under it, at its level, as a new
    /// task opened under a row; at the end when that line isn't in the list.
    case after(UUID)
}

extension Store {
    /// Save a capture atomically. Failure rolls back only this capture;
    /// existing editor changes are flushed before starting the transaction.
    /// A heading places the task after its own rows, before any subheading.
    /// Without a heading, capture goes where `spot` says: by default it
    /// appends to the document and opens its end.
    func saveCapture(_ snapshot: CaptureSnapshot, destinationID: UUID?, selectedForDay: Date? = nil,
                     headingID: UUID? = nil, spot: CaptureSpot = .end, calendar: Calendar = .current) throws -> Block {
        guard !snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CaptureError.emptyTitle
        }
        try persistChanges()
        let requestedList = list(id: destinationID)
        let destination = headingID == nil ? requestedList ?? inboxList() : requestedList
        guard let destination, !destination.isEffectivelyArchived else {
            if headingID != nil { throw CaptureError.unavailableSection }
            throw CaptureError.unavailableDestination
        }
        isSavingSuspended = true
        defer { isSavingSuspended = false }
        do {
            let block: Block
            let folded: [Block]
            if let headingID {
                let roots = children(of: nil, listID: destination.id)
                guard destination.id == destinationID,
                      let index = roots.firstIndex(where: { $0.id == headingID && $0.parentID == nil }),
                      BlockTree.sectionLevel(of: roots[index].kind) != nil else {
                    throw CaptureError.unavailableSection
                }
                let heading = roots[index]
                let directRows = roots.dropFirst(index + 1).prefix { BlockTree.sectionLevel(of: $0.kind) == nil }
                let anchor = directRows.last(where: { $0.parentID == nil }) ?? heading
                block = insertBlock(kind: .task, after: anchor)
                folded = heading.isCollapsed ? [heading] : []
            } else if case let .after(id) = spot, let anchor = self.block(id: id), anchor.listID == destination.id,
                      anchor.trashID == nil {
                folded = []
                block = insertBlock(kind: .task, after: anchor)
            } else if spot == .start, let first = children(of: nil, listID: destination.id).first {
                folded = []
                block = insertBlock(kind: .task, before: first)
            } else {
                folded = foldedSections(atEndOf: destination.id)
                block = appendBlock(kind: .task, to: DocumentContext(listID: destination.id))
            }
            for heading in folded {
                heading.isCollapsed = false
                heading.touch()
            }
            setPlainText(block, snapshot.title)
            block.dueDate = snapshot.date
            block.selectedForDay = selectedForDay.map { calendar.startOfDay(for: $0) }
            block.includesTime = snapshot.includesTime
            block.somedayChosen = snapshot.isSomeday && snapshot.date == nil
            block.eveningChosen = snapshot.isEvening && snapshot.date != nil
            block.deadline = snapshot.deadline.map { calendar.startOfDay(for: $0) }
            block.source = snapshot.source
            if snapshot.isFlagged { block.isStarred = true }
            block.recurrence = snapshot.recurrence?.anchored(to: snapshot.date)
            block.labelIDs = snapshot.labels.compactMap { findOrCreateLabel(named: $0)?.id }
            block.priority = snapshot.priority
            // Within the calendar's four-week limit, as `setTaskEstimate` keeps it.
            block.schedulingEstimateMinutes = max(0, min(60 * 24 * 28, snapshot.estimateMinutes))
            // Trailing space and blank lines go, as a note written in place commits.
            block.note = snapshot.note.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            log(.created, title: block.displayTitle, block: block, list: destination)
            try persistChanges()
            scheduleReminderIfNeeded(for: block)
            return block
        } catch {
            context.rollback()
            pendingActivity.removeAll()
            throw error
        }
    }

    /// The folded top-level headings whose sections run to the end of the
    /// list's document, where a capture goes: the last one's, and each of a
    /// higher level above it.
    func foldedSections(atEndOf listID: UUID) -> [Block] {
        let rows = BlockTree.flatten(blocks(inList: listID), respectCollapse: false)
        return BlockTree.sections(in: rows).compactMap { id, section in
            guard section.endIndex == rows.endIndex, let heading = rows.first(where: { $0.id == id })?.block,
                  heading.isCollapsed else { return nil }
            return heading
        }
    }

    enum CaptureError: LocalizedError {
        case emptyTitle, unavailableDestination, unavailableSection
        var errorDescription: String? {
            switch self {
            case .emptyTitle: "Enter a task title before adding it."
            case .unavailableDestination: "That list is unavailable. Choose Inbox or another active list."
            case .unavailableSection: "That section is no longer available in this list."
            }
        }
    }

    // MARK: - Taking back a creation

    /// Undo of a capture: erases the new task as though it was never added,
    /// with no Trash entry, reminder or history left behind, and returns what
    /// `restoreDiscardedTask` needs to bring the same task back. Returns nil
    /// and leaves the task alone once it holds more than its own fields
    /// (subtasks, files, a calendar plan, work or a completion), which only
    /// Trash may take.
    func discardCapturedTask(id: UUID) -> BackupBlock? {
        guard let block = block(id: id), block.isTask, block.mediaFilename == nil, attachments(for: id).isEmpty,
              (try? context.fetchCount(FetchDescriptor<Block>(predicate: #Predicate { $0.parentID == id }))) == 0,
              (try? context.fetchCount(FetchDescriptor<SchedulePlacement>(predicate: #Predicate { $0.taskID == id }))) == 0,
              (try? context.fetchCount(FetchDescriptor<WorkSession>(predicate: #Predicate { $0.taskID == id }))) == 0,
              (try? context.fetchCount(FetchDescriptor<CompletionRecord>(predicate: #Predicate { $0.taskID == id }))) == 0
        else { return nil }
        // Edits still waiting are saved first, so a failure takes back only this.
        guard (try? persistChanges()) != nil else { return nil }
        let snapshot = BackupBlock(block)
        do {
            // Its creation event goes too, and the deletion logs nothing.
            try withoutLogging {
                for event in try context.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate { $0.blockID == id })) {
                    context.delete(event)
                }
                context.delete(block)
                try persistChanges()
            }
        } catch {
            context.rollback()
            pendingActivity.removeAll()
            return nil
        }
        permanentlyErasedBlockIDs.insert(id)
        onEditorBlocksRemoved?([id])
        return snapshot
    }

    /// Redo of a discarded capture: the same task, identity and fields, back
    /// where it was, logged as created again. A list that has gone since
    /// leaves it in Inbox.
    @discardableResult
    func restoreDiscardedTask(_ snapshot: BackupBlock) -> Block? {
        let id = snapshot.id
        guard (try? context.fetchCount(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id }))) == 0,
              let destination = list(id: snapshot.listID) ?? inboxList(),
              (try? persistChanges()) != nil else { return nil }
        let block = snapshot.model()
        block.listID = destination.id
        if block.parentID.flatMap({ self.block(id: $0) })?.listID != destination.id { block.parentID = nil }
        block.labelIDs = resolvedLabelIDs(snapshot.labelIDs)
        context.insert(block)
        do {
            try persistChanges()
        } catch {
            context.rollback()
            if block.modelContext != nil { context.delete(block) }
            pendingActivity.removeAll()
            return nil
        }
        permanentlyErasedBlockIDs.remove(id)
        return block
    }

    /// Undo of New list: erases the list with no Trash entry while it is still
    /// empty, and returns what `restoreDiscardedList` needs to bring it back.
    /// Returns nil and leaves the list alone once it has content, child lists
    /// or a cover, which only Trash may take.
    func discardCreatedList(id: UUID) -> BackupTaskList? {
        guard let list = list(id: id), list.id == id, !list.isSystemInbox, list.coverFilename == nil,
              (try? context.fetchCount(FetchDescriptor<Block>(predicate: #Predicate { $0.listID == id }))) == 0,
              (try? context.fetchCount(FetchDescriptor<TaskList>(predicate: #Predicate {
                  $0.parentListID == id || $0.mergedIntoID == id
              }))) == 0
        else { return nil }
        guard (try? persistChanges()) != nil else { return nil }
        let snapshot = BackupTaskList(list)
        do {
            let events = try context.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate {
                $0.listID == id && $0.blockID == nil
            }))
            for event in events { context.delete(event) }
            context.delete(list)
            try persistChanges()
        } catch {
            context.rollback()
            pendingActivity.removeAll()
            return nil
        }
        return snapshot
    }

    /// Redo of a discarded New list: the same list back in its section, or
    /// the default one if that section has gone since.
    @discardableResult
    func restoreDiscardedList(_ snapshot: BackupTaskList) -> TaskList? {
        let id = snapshot.id
        guard (try? context.fetchCount(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == id }))) == 0,
              (try? persistChanges()) != nil else { return nil }
        let list = snapshot.model()
        if let sectionID = list.sectionID, !allSections().contains(where: { $0.id == resolvedSectionID(sectionID) }) {
            list.sectionID = defaultSection()?.id
        }
        if list.parentListID.flatMap({ self.list(id: $0) }) == nil { list.parentListID = nil }
        context.insert(list)
        log(.listCreated, title: list.displayTitle, list: list)
        do {
            try persistChanges()
        } catch {
            context.rollback()
            if list.modelContext != nil { context.delete(list) }
            pendingActivity.removeAll()
            return nil
        }
        return list
    }

    // MARK: - Batching

    /// Runs `body` with saving suspended, then saves once.
    ///
    /// Bulk edits otherwise open one transaction — and fire one widget
    /// refresh — per block touched.
    func batch(_ body: () -> Void) {
        let wasSuspended = isSavingSuspended
        isSavingSuspended = true
        body()
        isSavingSuspended = wasSuspended
        save()
    }

    /// A capture line written over a task that already exists, as triage's
    /// edit line writes it: a title takes the task's place, the date, repeat,
    /// priority and estimate it names replace the task's, and its labels
    /// join the task's. What the line doesn't name stays as it was, so a line
    /// of tokens alone only adds to the task. One save; returns whether
    /// anything changed.
    @discardableResult
    func applyCapture(_ snapshot: CaptureSnapshot, to block: Block) -> Bool {
        guard block.isTask, block.trashID == nil else { return false }
        func fields() -> (Date?, Bool, Data?, [UUID], Int, Int) {
            (block.dueDate, block.includesTime, block.recurrenceData, block.labelIDs, block.priorityRaw,
             block.schedulingEstimateMinutes)
        }
        func plan() -> (Bool, Bool, Bool, Date?) { (block.somedayChosen, block.eveningChosen, block.isStarred, block.deadline) }
        let text = block.text, before = fields(), planned = plan()
        batch {
            let title = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != block.text { setText(title, for: block) }
            if let date = snapshot.date {
                setDueDate(date, includesTime: snapshot.includesTime, for: block)
                if snapshot.isEvening { block.eveningChosen = true }
            } else if snapshot.isSomeday, !block.isSomeday {
                block.isSomeday = true
                block.reminderAt = nil
                block.touch()
            }
            if snapshot.isFlagged, !block.isFlagged { block.isStarred = true; block.touch() }
            if let deadline = snapshot.deadline.map({ Calendar.current.startOfDay(for: $0) }), deadline != block.deadline {
                block.deadline = deadline
                block.touch()
            }
            if let rule = snapshot.recurrence { setRecurrence(rule, for: block) }
            for name in snapshot.labels {
                if let label = findOrCreateLabel(named: name) { addLabel(label, to: block) }
            }
            if snapshot.priority != .none { setPriority(snapshot.priority, for: block) }
            if snapshot.estimateMinutes > 0 { setTaskEstimate(snapshot.estimateMinutes, for: block) }
        }
        return text != block.text || before != fields() || planned != plan()
    }
}
