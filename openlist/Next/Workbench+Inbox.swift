//
//  Workbench+Inbox.swift
//  openlist
//
//  The 2030 Inbox's actions (MacInbox): file a capture where it's
//  suggested or into another list, snooze it until tomorrow, move it to
//  Trash, or file them all as suggested. Each is one Undo step with the
//  toast's words ("Filed to Home · Mon 7") for four seconds; the capture
//  leaves its row first and the next one takes the selection.
//

import SwiftUI

/// Which way a capture leaves the Inbox.
enum NXInboxExit: Equatable {
    /// Toward the list it's filed into, in the sidebar to the left.
    case file
    /// Down and away, until tomorrow.
    case snooze
    /// Shrinking into Trash.
    case trash
}

/// A key the Inbox took, for its legend to press.
struct NXInboxKeyPress: Equatable {
    let id = UUID()
    /// The legend's cap: "↑", "↓", "↵", "1"…"9", "D", "S".
    let cap: String
}

extension Workbench {
    /// How long a capture takes to leave its row before it's filed, and
    /// between captures when they're all filed.
    static let inboxExitDuration = 0.22
    static let inboxFileAllStep = 0.12

    /// The Inbox's captures in order, as its page lists them.
    func inboxCaptures(_ library: NextLibrary) -> [Block] {
        library.inboxQueue(self)
    }

    /// Notes a key the Inbox took, so its legend presses it.
    func pressInboxKey(_ cap: String) {
        inboxKeyPress = NXInboxKeyPress(cap: cap)
    }

    /// Files the capture where it's suggested (↵ and its ink button).
    func fileCaptureAsSuggested(_ id: UUID, library: NextLibrary) {
        guard let task = store.block(id: id), let suggestion = library.inboxSuggestion(for: task) else { return }
        fileCapture(id, into: suggestion.listID, when: suggestion.when, library: library)
    }

    /// Files the capture into `listID`, planned for `when` when there is
    /// one, as one step: "Filed to Home · Mon 7". The next capture takes
    /// the selection as this one leaves toward its list.
    func fileCapture(_ id: UUID, into listID: UUID, when: TaskWhen?, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, let list = store.list(id: listID) else { return }
        let words = InboxSuggestion(listID: listID, listTitle: list.displayTitle, when: when).label()
        leave(id, as: .file, library: library) { workbench in
            workbench.commitFiling([NXFiling(id: id, listID: listID, when: when)], trayText: { _ in "Filed to \(words)" })
        }
    }

    /// S and the moon: the capture waits until tomorrow, out of the Inbox.
    func snoozeCapture(_ id: UUID, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, let task = store.block(id: id), !task.isCompleted else { return }
        let tomorrow = Store.snoozeDays(from: .now, calendar: NXFormat.calendar)[0].day
        leave(id, as: .snooze, library: library) { workbench in
            guard let task = workbench.store.block(id: id), !task.isCompleted else { return }
            workbench.inboxReturning = [id]
            workbench.edit([task], label: "Snoozed \(workbench.describe([task])) until tomorrow", icon: "moon.zzz", tone: .accent,
                           chip: false, trayText: "Snoozed until tomorrow", dwell: NXMotion.toastDwell) { task in
                workbench.store.snooze(task, until: tomorrow)
            }
        }
    }

    /// ⌫ and the bin: the capture goes to Trash, with Undo.
    func trashCapture(_ id: UUID, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, store.block(id: id) != nil else { return }
        leave(id, as: .trash, library: library) { workbench in
            guard let task = workbench.store.block(id: id) else { return }
            workbench.document?.commitLine()
            workbench.separateUndoStep()
            let label = "Moved \(workbench.describe([task])) to Trash"
            // A refusal says why itself, and leaves no Undo or toast.
            guard workbench.store.trashBlocks([task], undoManager: workbench.undoManager) else { return }
            workbench.undoManager?.setActionName(label)
            workbench.inboxReturning = [id]
            workbench.snap(label, icon: "trash", tone: .red, ids: [id], trayText: "Moved to Trash", dwell: NXMotion.toastDwell)
        }
    }

    /// "File all as suggested": every capture with a suggestion leaves for
    /// its list one after another, then all are filed as one step, which
    /// one Undo brings back. Keys and clicks on the Inbox wait for it.
    func fileAllCapturesAsSuggested(library: NextLibrary) {
        guard !isFilingAllCaptures, inboxLeaving.isEmpty else { return }
        let plan: [NXFiling] = inboxCaptures(library).compactMap { task in
            library.inboxSuggestion(for: task).map { NXFiling(id: task.id, listID: $0.listID, when: $0.when) }
        }
        guard !plan.isEmpty else { return }
        isFilingAllCaptures = true
        let step = style.slides ? Self.inboxFileAllStep : 0.04
        inboxWork.append(Task { @MainActor [weak self] in
            for (index, entry) in plan.enumerated() {
                if index > 0 { try? await Task.sleep(for: .seconds(step)) }
                guard let self, !Task.isCancelled else { return }
                withAnimation(NXMotion.state(self.style)) { self.inboxLeaving[entry.id] = .file }
            }
            try? await Task.sleep(for: .seconds(Self.inboxExitDuration))
            guard let self, !Task.isCancelled else { return }
            self.commitFiling(plan, label: { count in "Filed \(count == 1 ? "1 capture" : "\(count) captures") as suggested" },
                              trayText: { count in "Filed \(count) as suggested" })
            for entry in plan { self.inboxLeaving[entry.id] = nil }
            self.isFilingAllCaptures = false
        })
    }

    /// Stops every capture on its way out and every File all, as the
    /// library they act on goes (`resetLibrary`).
    func cancelInboxWork() {
        inboxWork.forEach { $0.cancel() }
        inboxWork = []
        inboxLeaving = [:]
        inboxReturning = []
        isFilingAllCaptures = false
    }

    // MARK: Steps

    /// Starts `id` leaving its row, moves the selection on to the next
    /// capture, and makes the change once it has gone.
    private func leave(_ id: UUID, as exit: NXInboxExit, library: NextLibrary, then change: @escaping @MainActor (Workbench) -> Void) {
        let rows = inboxCaptures(library).map(\.id).filter { inboxLeaving[$0] == nil }
        let next = Self.neighbour(of: id, leaving: [id], in: rows)
        withAnimation(NXMotion.state(style)) {
            inboxLeaving[id] = exit
            if focusID == id || focusID == nil { focusID = next }
        }
        selection.remove(id)
        let delay = style.slides ? Self.inboxExitDuration : 0.15
        inboxWork.removeAll { $0.isCancelled }
        inboxWork.append(Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            change(self)
            self.inboxLeaving[id] = nil
        })
    }

    /// Moves each capture to its list and plans the day it was filed for, as
    /// one Undo step: the moves are made under a step of their own, which
    /// that step's Undo and Redo play. Only what moved is planned, counted
    /// and said; a move refused says why, and with nothing moved there's no
    /// step and no toast. `label` and `trayText` are given the count moved.
    private func commitFiling(_ plan: [NXFiling], label: ((Int) -> String)? = nil,
                              trayText: @escaping (Int) -> String) {
        document?.commitLine()
        let tasks = plan.compactMap { store.block(id: $0.id) }.filter(\.isTask)
        guard !tasks.isEmpty, let undoManager else { return }
        let before = tasks.map(TaskFields.init)
        let moves = UndoManager()
        moves.groupsByEvent = false
        moves.beginUndoGrouping()
        var moved: [NXFiling] = []
        for (listID, entries) in Dictionary(grouping: plan, by: \.listID) {
            let ids = entries.map(\.id).filter { id in tasks.contains { $0.id == id && $0.listID != listID } }
            guard !ids.isEmpty else { continue }
            do {
                _ = try store.moveSelection(ids, to: listID, undoManager: moves)
                moved += entries.filter { ids.contains($0.id) }
            } catch {
                if error is BulkActionError { store.refuse(error.localizedDescription) }
                else { store.actionError = error.localizedDescription }
            }
        }
        moves.endUndoGrouping()
        guard !moved.isEmpty else { return }
        let planned = moved.filter { $0.when != nil }
        if !planned.isEmpty {
            store.batch {
                for entry in planned {
                    guard let task = store.block(id: entry.id), let when = entry.when, task.when != when else { continue }
                    store.applyWhen(when, to: task)
                }
            }
        }
        let movedTasks = tasks.filter { task in moved.contains { $0.id == task.id } }
        let ids = movedTasks.map(\.id)
        let fieldsBefore = before.filter { ids.contains($0.id) }
        let after = ids.compactMap { store.block(id: $0) }.map(TaskFields.init)
        let name = label?(ids.count)
            ?? "Filed \(describe(movedTasks)) to \(moved.first.flatMap { store.list(id: $0.listID) }?.displayTitle ?? "a list")"
        // The fields, the moves and the log's entry, as one step.
        separateUndoStep()
        undoManager.beginUndoGrouping()
        registerUndo(name, undo: { workbench in
            workbench.restore(fieldsBefore, over: after)
            if moves.canUndo { moves.undo() }
            workbench.inboxReturning = Set(ids)
        }, redo: { workbench in
            if moves.canRedo { moves.redo() }
            workbench.restore(after, over: fieldsBefore)
        })
        snap(name, icon: "tray.and.arrow.up", tone: .accent, ids: ids, trayText: trayText(ids.count), dwell: NXMotion.toastDwell)
        undoManager.endUndoGrouping()
        for listID in Set(moved.map(\.listID)) { pulse(list: listID) }
    }
}

/// A capture to file: where, and for when.
struct NXFiling: Equatable {
    var id: UUID
    var listID: UUID
    var when: TaskWhen?
}

extension Workbench {
    /// A list composer's text as a task at the end of `listID`, read as
    /// capture reads it, with the Undo and log entry Today's composer's
    /// `addFromComposer` gives its own.
    @discardableResult
    func addFromComposer(_ text: String, toList listID: UUID) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !captureOpen else { return false }
        captureText = trimmed
        captureListID = listID
        captureForToday = false
        captureLabelID = nil
        spokenTasks = []
        captureNote = ""
        captureAssist = CaptureAssist()
        return createFromCapture(keepOpen: true) != nil
    }

    /// Opens a list page's task into its card (MacList), or closes it.
    func toggleExpanded(_ id: UUID) {
        focusID = id
        withAnimation(NXMotion.state(style)) { expandedTaskID = expandedTaskID == id ? nil : id }
    }
}
