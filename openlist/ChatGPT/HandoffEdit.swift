//
//  HandoffEdit.swift
//  openlist
//

import Foundation
import SwiftData

/// The review sheet can only append a note or insert checked task titles.
/// No model output selects a target, changes a date or marks anything done.
struct HandoffEdit {
    enum Placement: String, CaseIterable {
        case steps = "Steps under this task"
        case list = "Tasks in this list"
    }
    let request: TaskHandoff
    let result: HandoffDraft
    var placement: Placement
    var excluded: Set<Int>

    var titles: [String] { result.titles(excluding: excluded) }

    var label: String {
        if result.tasks.isEmpty { return result.selection.isEmpty ? "Added to note" : "Saved shortlist to note" }
        if placement == .steps { return titles.count == 1 ? "Added 1 step" : "Added \(titles.count) steps" }
        return titles.count == 1 ? "Added 1 task" : "Added \(titles.count) tasks"
    }

    var button: String {
        if !result.selection.isEmpty {
            return "Save \(result.selection.count) to note"
        }
        if result.tasks.isEmpty { return result.findings == nil ? "Append to note" : "Save all to note" }
        if titles.isEmpty { return placement == .steps ? "Add steps" : "Add tasks" }
        if placement == .steps { return titles.count == 1 ? "Add step" : "Add \(titles.count) steps" }
        return titles.count == 1 ? "Add task" : "Add \(titles.count) tasks"
    }
}

extension Store {
    func canHandOff(_ task: Block) -> Bool {
        task.isTask && !task.isTrashed && !task.isCompleted && list(id: task.listID)?.isEffectivelyArchived == false
            && !task.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func canAddHandoffSteps(_ task: Block) -> Bool {
        guard let listID = task.listID else { return false }
        if task.parentID == nil { return true }
        return BlockTree.ancestors(of: task, in: blocks(inList: listID)).count < OutlinePolicy.maximumDepth
    }

    /// Re-read both the target and its children. The user can keep working
    /// elsewhere, and sync can edit, move or remove a task during a turn.
    func handoffConflict(_ edit: HandoffEdit) -> String? {
        guard let task = block(id: edit.request.taskID), canHandOff(task), let listID = task.listID,
              listID == edit.request.listID, task.text == edit.request.title,
              edit.request.note == nil || edit.request.note == task.note else {
            return "The task changed. Review it and start a new handoff."
        }
        if edit.result.tasks.isEmpty {
            if edit.result.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Write a note to add." }
            let output = edit.result.noteToAppend
            if output.isEmpty { return "Choose the options to save again." }
            if task.note.hasSuffix(output) { return "That result is already in the note." }
        } else {
            if edit.placement == .steps, !canAddHandoffSteps(task) {
                return "This task can’t have another level of steps. Add these as separate tasks instead."
            }
            if edit.titles.isEmpty { return "Select at least one item to add." }
            guard edit.titles.allSatisfy({ !$0.isEmpty && $0.count <= 200 && !$0.contains(where: \.isNewline) }) else {
                return "Give each selected item a title of 1–200 characters on one line."
            }
            guard Set(edit.titles.map(HandoffDraft.key)).count == edit.titles.count else {
                return "Two selected items have the same title."
            }
            let parent = edit.placement == .steps ? task.id : nil
            let existing = children(of: parent, listID: listID).filter(\.isTask).map { HandoffDraft.key($0.text) }
            let keys = Set(existing + [HandoffDraft.key(task.text)])
            if let duplicate = edit.titles.first(where: { keys.contains(HandoffDraft.key($0)) }) {
                return "“\(duplicate)” is already here. Deselect it to continue."
            }
        }
        return nil
    }

    func applyHandoff(_ edit: HandoffEdit, undoManager: UndoManager?,
                      didRestore: (@MainActor (_ isRedo: Bool) -> Void)? = nil) -> Bool {
        guard !isSavingSuspended, handoffConflict(edit) == nil,
              let task = block(id: edit.request.taskID), let listID = task.listID else { return false }
        // Flush unrelated typing first. A failed agent save must roll back
        // only its own changes and must not register an Undo entry.
        if hasUnsavedChanges || persistenceError != nil { save() }
        guard persistenceError == nil, !hasUnsavedChanges else { return false }
        return undoableEditorEdit(in: listID, name: edit.label, undoManager: undoManager, didRestore: didRestore) {
            batch {
                if edit.result.tasks.isEmpty {
                    let prefix = task.note.isEmpty ? "" : task.note + "\n\n"
                    setNote(prefix + edit.result.noteToAppend, for: task)
                } else {
                    for title in edit.titles {
                        let item: Block
                        switch edit.placement {
                        case .steps: item = insertChild(text: title, of: task, at: .last)
                        case .list: item = appendBlock(text: title, to: DocumentContext(listID: listID))
                        }
                        item.source = .agent(edit.request.agent.rawValue)
                    }
                }
            }
            if persistenceError != nil {
                context.rollback()
                pendingActivity.removeAll()
                reportRolledBack("Couldn’t save the agent’s result. Try adding it again.")
                return false
            }
            return true
        }
    }
}
