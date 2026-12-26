//
//  AgentChangeLog.swift
//  openlist
//

import Foundation
import Observation
import SwiftData

/// A task as an agent's change found or left it: what undoing the change
/// needs to put back.
struct AgentTaskState: Codable, Equatable {
    var title: String
    var note: String
    var dueDate: Date?
    var includesTime: Bool
    var somedayChosen: Bool
    var eveningChosen: Bool
    var deadline: Date?
    var reminderAt: Date?
    var isStarred: Bool
    var priorityRaw: Int
    var recurrenceData: Data?
    var labelIDs: [UUID]
    var listID: UUID?
    var parentID: UUID?
    var isCompleted: Bool
    /// When it was done; absent from changes recorded before it was kept.
    var completedAt: Date?
    var selectedForDay: Date?
    var deferredUntil: Date?
    var estimateMinutes: Int
    var occurrenceID: UUID

    @MainActor init(_ block: Block) {
        title = block.text
        note = block.note
        dueDate = block.dueDate
        includesTime = block.includesTime
        somedayChosen = block.somedayChosen
        eveningChosen = block.eveningChosen
        deadline = block.deadline
        reminderAt = block.reminderAt
        isStarred = block.isStarred
        priorityRaw = block.priorityRaw
        recurrenceData = block.recurrenceData
        labelIDs = block.labelIDs
        listID = block.listID
        parentID = block.parentID
        isCompleted = block.isCompleted
        completedAt = block.completedAt
        selectedForDay = block.selectedForDay
        deferredUntil = block.deferredUntil
        estimateMinutes = block.schedulingEstimateMinutes
        occurrenceID = block.occurrenceID
    }

    /// When the task was planned, as the review's "Today → Tue 8" shows it.
    var when: TaskWhen {
        TaskWhen(date: dueDate, includesTime: includesTime, isEvening: eveningChosen && dueDate != nil,
                 isSomeday: somedayChosen && dueDate == nil)
    }

    /// Whether only when it's planned, or where it is, differs from `other`:
    /// a move, as against an edit.
    func differsOnlyInPlace(from other: AgentTaskState) -> Bool {
        var mine = self, theirs = other
        for state in [\AgentTaskState.dueDate, \.selectedForDay, \.deferredUntil, \.reminderAt] as [WritableKeyPath<AgentTaskState, Date?>] {
            mine[keyPath: state] = nil
            theirs[keyPath: state] = nil
        }
        mine.includesTime = false; theirs.includesTime = false
        mine.somedayChosen = false; theirs.somedayChosen = false
        mine.eveningChosen = false; theirs.eveningChosen = false
        mine.listID = nil; theirs.listID = nil
        mine.parentID = nil; theirs.parentID = nil
        return mine == theirs
    }
}

/// One thing an agent did to a task through MCP, with what undoing it needs.
struct AgentChange: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        /// Created it. Undo takes it away.
        case added
        /// Re-dated it, or moved it to another list. Undo puts it back.
        case moved
        /// Changed its title, note, flag, labels, deadline or repeat.
        case edited
        /// Completed it (a repeat rolled on). Undo reopens it.
        case completed
        /// Moved it to Trash. Undo restores it.
        case trashed

        /// The review's verb: "added", "moved", "edited", "completed", "trashed".
        var verb: String { rawValue }
    }

    var id = UUID()
    var kind: Kind
    var taskID: UUID
    /// The task's title when the agent last changed it.
    var title: String
    /// The MCP client's name, "Claude".
    var agent: String
    var at: Date
    /// Before the agent's first change in this review; nil for an added task.
    var before: AgentTaskState?
    /// After its latest change; nil once trashed.
    var after: AgentTaskState?
    /// For a task changed and then trashed, as the agent had left it, so Undo
    /// takes back those changes too.
    var afterEdits: AgentTaskState?
    /// The Trash group a trashed task went into, which Undo restores.
    var trashID: UUID?
    /// The completion records and history the agent's change made, which
    /// Undo takes away, so a completion undone leaves nothing behind.
    var completionRecordIDs: [UUID]?
    var eventIDs: [UUID]?
    /// Subtasks a completion ticked or reset, as they were, for Undo.
    var subtasksBefore: [UUID: AgentTaskState]?
    /// And as the agent left them, so Undo takes back only what it changed
    /// and keeps what the person has done to them since.
    var subtasksAfter: [UUID: AgentTaskState]?
    /// The calendar slots the agent's change removed, for Undo to put back.
    var removedSlots: [CompletionPlacementState]?

    /// When the task was planned before and after, for a row's "Today → Tue 8".
    var whenBefore: TaskWhen? { before?.when }
    var whenAfter: TaskWhen? { after?.when }
}

/// Pending changes from local clients in the order they arrived.
struct AgentReview: Equatable {
    let changes: [AgentChange]

    /// The agents named, in the order they first acted.
    var agents: [String] {
        changes.map(\.agent).reduce(into: []) { names, name in if !names.contains(name) { names.append(name) } }
    }

    /// When the latest change was made, for "2 min ago".
    var latest: Date? { changes.map(\.at).max() }

    private var counts: [(AgentChange.Kind, Int)] {
        AgentChange.Kind.allCases.compactMap { kind in
            let count = changes.count { $0.kind == kind }
            return count > 0 ? (kind, count) : nil
        }
    }

    /// A compact summary on Today, independent of the number or length
    /// of client names. The full summary is available on demand.
    var breakdown: String { counts.map { "\($1) \($0.verb)" }.joined(separator: " · ") }

    var summary: String {
        let clauses = counts.enumerated().map { index, entry in
            index == 0 ? "\(entry.0.verb) \(entry.1) \(entry.1 == 1 ? "task" : "tasks")" : "\(entry.0.verb) \(entry.1)"
        }
        let who = ListFormatter.localizedString(byJoining: agents.isEmpty ? ["An agent"] : agents)
        return clauses.isEmpty ? "" : "\(who) \(ListFormatter.localizedString(byJoining: clauses))"
    }
}

/// The Mac's record of what MCP agents changed, kept on this Mac only (a
/// JSON file in its private Application Support, never in the library or
/// iCloud), until the review is kept or undone. Each change can be undone
/// on its own, or all of them together.
@Observable
@MainActor
final class AgentChangeLog {
    private(set) var changes: [AgentChange] = []
    /// Why the last Undo couldn't be done in full; nil after one that was.
    private(set) var undoError: String?
    @ObservationIgnored private let store: Store
    @ObservationIgnored private let fileURL: URL?

    /// `fileURL` nil keeps the log in memory only.
    init(store: Store, fileURL: URL? = AgentChangeLog.defaultURL) {
        self.store = store
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([AgentChange].self, from: data) {
            changes = saved
        }
    }

    /// `AgentChanges.json` beside this Mac's private store files, apart for
    /// Openlist Dev and each review session.
    nonisolated static var defaultURL: URL {
        StoreLocation.privateDirectory.appendingPathComponent("AgentChanges.json")
    }

    /// The pending review, nil when there's nothing to review.
    var review: AgentReview? { changes.isEmpty ? nil : AgentReview(changes: changes) }

    /// The change recorded for a task, for History and Undo.
    func change(for taskID: UUID) -> AgentChange? { changes.last { $0.taskID == taskID } }

    // MARK: Recording

    /// Records what `agent` did to the task `taskID`: `before` as it was
    /// (nil when it was just added) and `after` as it is (nil when it went
    /// to Trash, into `trashID`). Changes to the same task fold into one:
    /// an added task stays added, and otherwise the strongest kind wins,
    /// from its first state to its last.
    func record(_ kind: AgentChange.Kind, taskID: UUID, title: String, agent: String, before: AgentTaskState?,
                after: AgentTaskState?, trashID: UUID? = nil, completionRecordIDs: [UUID] = [], eventIDs: [UUID] = [],
                subtasksBefore: [UUID: AgentTaskState] = [:], subtasksAfter: [UUID: AgentTaskState] = [:],
                removedSlots: [CompletionPlacementState] = [], at now: Date = .now) {
        defer { save() }
        guard let index = changes.lastIndex(where: { $0.taskID == taskID }) else {
            changes.append(AgentChange(kind: kind, taskID: taskID, title: title, agent: agent, at: now,
                                       before: before, after: after, trashID: trashID,
                                       completionRecordIDs: completionRecordIDs, eventIDs: eventIDs,
                                       subtasksBefore: subtasksBefore, subtasksAfter: subtasksAfter,
                                       removedSlots: removedSlots))
            return
        }
        var change = changes.remove(at: index)
        // Added, then trashed: nothing is left to review.
        if change.kind == .added, kind == .trashed { return }
        if change.kind != .added, Self.strength(kind) >= Self.strength(change.kind) { change.kind = kind }
        if kind == .trashed { change.afterEdits = change.after ?? change.afterEdits }
        change.after = after
        change.title = title
        change.at = now
        change.trashID = trashID ?? change.trashID
        change.completionRecordIDs = (change.completionRecordIDs ?? []) + completionRecordIDs
        change.eventIDs = (change.eventIDs ?? []) + eventIDs
        // The first state each subtask was in is the one to go back to.
        change.subtasksBefore = subtasksBefore.merging(change.subtasksBefore ?? [:]) { _, first in first }
        // And the last the agent left it in.
        change.subtasksAfter = (change.subtasksAfter ?? [:]).merging(subtasksAfter) { _, latest in latest }
        change.removedSlots = (change.removedSlots ?? []) + removedSlots
        // Changed and changed back (Today → Tue → Today): nothing to review.
        if change.kind != .added, change.kind != .trashed, let before = change.before, before == after,
           change.completionRecordIDs?.isEmpty != false, change.removedSlots?.isEmpty != false {
            return
        }
        changes.append(change)
    }

    private static func strength(_ kind: AgentChange.Kind) -> Int {
        switch kind {
        case .edited: 0
        case .moved: 1
        case .completed: 2
        case .added: 3
        case .trashed: 4
        }
    }

    // MARK: Reviewing

    /// Keep: the review is done, nothing changes.
    func keep() {
        changes.removeAll()
        undoError = nil
        save()
    }

    /// Undoes one change: an added task goes (erased if it's still as the
    /// agent made it, else to Trash), a moved or edited one gets back the
    /// fields the agent changed, a completed one reopens (a repeat goes
    /// back to the occurrence it was on), a trashed one comes back as it was
    /// before the agent's first change. Returns whether it could.
    @discardableResult
    func undo(_ id: UUID) -> Bool {
        guard let index = changes.firstIndex(where: { $0.id == id }) else { return false }
        let change = changes[index]
        let done = apply(change)
        if done {
            changes.remove(at: index)
            undoError = nil
        } else {
            undoError = "“\(change.title)” could not be put back. It may have changed or been deleted since."
        }
        save()
        return done
    }

    /// Undoes every change, newest first. Returns how many it could; any it
    /// couldn't stay for review.
    @discardableResult
    func undoAll() -> Int {
        var undone = 0
        for change in changes.reversed() where undo(change.id) { undone += 1 }
        return undone
    }

    private func apply(_ change: AgentChange) -> Bool {
        switch change.kind {
        case .added:
            // Gone already, to Trash or for good: nothing to take back.
            guard let task = store.block(id: change.taskID) else { return true }
            if store.discardCapturedTask(id: task.id) != nil { return true }
            return store.trashBlocks([task])
        case .trashed:
            if store.block(id: change.taskID) == nil {
                guard let trashID = change.trashID ?? store.blockIncludingTrash(id: change.taskID)?.trashID,
                      store.restoreTrash(ids: [trashID]) else { return false }
            }
            guard let edited = change.after ?? change.afterEdits else { return true }
            return takeBack(change, from: edited)
        case .moved, .edited, .completed:
            return takeBack(change, from: change.after)
        }
    }

    /// Takes the agent's edits back as though they never happened: the fields
    /// it changed `from` how it left them, its completion records and history
    /// gone, and no history for the Undo itself. One save.
    private func takeBack(_ change: AgentChange, from after: AgentTaskState?) -> Bool {
        guard let task = store.block(id: change.taskID), let before = change.before else { return false }
        store.withoutLogging {
            store.batch {
                restore(before, over: after ?? AgentTaskState(task), on: task)
                for (id, state) in change.subtasksBefore ?? [:] {
                    guard let subtask = store.block(id: id) else { continue }
                    restore(state, over: change.subtasksAfter?[id] ?? AgentTaskState(subtask), on: subtask)
                }
                let records = Set(change.completionRecordIDs ?? [])
                if !records.isEmpty {
                    for record in store.completionRecords() where records.contains(record.id) { store.context.delete(record) }
                }
                let events = change.eventIDs ?? []
                if !events.isEmpty, let saved = try? store.context.fetch(FetchDescriptor<ActivityEvent>(
                    predicate: #Predicate { events.contains($0.id) })) {
                    for event in saved { store.context.delete(event) }
                }
                putBack(change.removedSlots ?? [])
            }
        }
        return store.persistenceError == nil
    }

    /// Puts removed calendar slots back for each task still on the occurrence
    /// they were for, unless it has been given another slot since.
    private func putBack(_ slots: [CompletionPlacementState]) {
        for (id, removed) in Dictionary(grouping: slots, by: \.taskID) {
            guard let task = store.block(id: id), !task.isCompleted,
                  !store.placements(taskID: id).contains(where: { $0.occurrenceID == task.occurrenceID }) else { continue }
            for slot in removed where slot.occurrenceID == task.occurrenceID { slot.insert(in: store) }
        }
    }

    /// Puts back each field `before` has that `after` doesn't, which the
    /// agent changed, leaving anything else as it is now.
    private func restore(_ before: AgentTaskState, over after: AgentTaskState, on task: Block) {
        func put<Value: Equatable>(_ field: KeyPath<AgentTaskState, Value>, _ write: (Value) -> Void) {
            if before[keyPath: field] != after[keyPath: field] { write(before[keyPath: field]) }
        }
        put(\.title) { store.setText($0, for: task) }
        put(\.note) { store.setNote($0, for: task) }
        put(\.dueDate) { task.dueDate = $0 }
        put(\.includesTime) { task.includesTime = $0 }
        put(\.somedayChosen) { task.somedayChosen = $0 }
        put(\.eveningChosen) { task.eveningChosen = $0 }
        put(\.deadline) { task.deadline = $0 }
        put(\.reminderAt) { task.reminderAt = $0 }
        put(\.isStarred) { task.isStarred = $0 }
        put(\.priorityRaw) { task.priorityRaw = $0 }
        put(\.recurrenceData) { task.recurrenceData = $0 }
        // A label deleted since stays gone.
        put(\.labelIDs) { ids in
            let labels = Set(store.allLabels().map(\.id))
            task.labelIDs = store.resolvedLabelIDs(ids).filter(labels.contains)
        }
        put(\.selectedForDay) { task.selectedForDay = $0 }
        put(\.deferredUntil) { task.deferredUntil = $0 }
        put(\.estimateMinutes) { task.schedulingEstimateMinutes = $0 }
        put(\.occurrenceID) { task.occurrenceID = $0 }
        // Done or not, and when, exactly as it was: no new completion.
        put(\.isCompleted) { task.isCompleted = $0 }
        put(\.completedAt) { task.completedAt = $0 }
        if before.listID != after.listID || before.parentID != after.parentID, let listID = before.listID,
           let list = store.list(id: listID) {
            if let parentID = before.parentID, store.block(id: parentID)?.listID == listID {
                _ = store.move(task, toParent: parentID, above: nil, in: listID)
            } else {
                store.moveToList(task, list: list)
            }
        }
        task.touch()
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if changes.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
            } else {
                try JSONEncoder().encode(changes).write(to: fileURL, options: [.atomic])
            }
        } catch {
            undoError = "The agent changes could not be saved on this Mac. \(error.localizedDescription)"
        }
    }
}
