//
//  Workbench+Inbox.swift
//  openlist
//
//  The Inbox's actions (MacInbox): file a capture where it's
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
    /// Gone some other way, as another device filed it: it only fades.
    case gone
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

    /// A selection has no single suggested destination: number every list.
    /// On a single capture Return already names the suggested list.
    func numberedDestinations(for task: Block, library: NextLibrary) -> [TaskList] {
        let suggested = selection.isEmpty ? library.inboxSuggestion(for: task)?.listID : nil
        return Array(library.destinations.filter { $0.id != suggested }.prefix(9))
    }

    /// The same number on the card and the keyboard files the same rows.
    func fileNumberedCapture(_ digit: Int, library: NextLibrary) {
        let captures = inboxCaptures(library).filter { inboxLeaving[$0.id] == nil }
        guard !isFilingAllCaptures,
              let open = captures.first(where: { $0.id == focusID }) ?? captures.first(where: { selection.contains($0.id) }) else { return }
        focusID = open.id
        let lists = numberedDestinations(for: open, library: library)
        guard lists.indices.contains(digit - 1) else { return }
        let list = lists[digit - 1]
        pressInboxKey(String(digit))
        if selection.isEmpty {
            fileCapture(open.id, into: list.id, when: nil, library: library)
        } else {
            let plan = captures.filter { selection.contains($0.id) }.map { NXFiling($0, into: list.id) }
            let ids = plan.map(\.id)
            guard !ids.isEmpty else { return }
            let name = list.displayTitle
            let next = Self.neighbour(of: open.id, leaving: Set(ids), in: captures.map(\.id))
            withAnimation(NXMotion.state(style)) {
                if selection.contains(open.id) { focusID = next }
                selection = []
                for id in ids { inboxLeaving[id] = .file }
            }
            let key = UUID()
            inboxWork[key] = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Self.inboxExitDuration))
                guard let self, !Task.isCancelled else { return }
                self.commitFiling(plan, trayText: { "Filed \($0) to \(name)" })
                for id in ids { self.inboxLeaving[id] = nil }
                self.inboxWork[key] = nil
            }
        }
    }

    /// Whether Return and the ink button have something to file: the open
    /// capture's suggestion, or with a selection any selected capture's.
    func canFileAsSuggested(_ id: UUID?, library: NextLibrary) -> Bool {
        if selection.isEmpty {
            return id.flatMap { store.block(id: $0) }.flatMap { library.inboxSuggestion(for: $0) } != nil
        }
        return inboxCaptures(library).contains { selection.contains($0.id) && library.inboxSuggestion(for: $0) != nil }
    }

    /// The moon and S: tomorrow for the capture, or for the selection, as
    /// the key does with one.
    func snoozeCaptures(_ id: UUID, library: NextLibrary) {
        if selection.isEmpty { snoozeCapture(id, library: library) } else { snooze(targetIDs, until: Self.snoozeDays()[0].day) }
    }

    /// The bin and ⌫: the capture, or the selection, as the key does.
    func trashCaptures(_ id: UUID, library: NextLibrary) {
        if selection.isEmpty { trashCapture(id, library: library) } else { trash(targetIDs) }
    }

    /// Return and the card's ink button act on the same captures.
    func fileAsSuggested(_ id: UUID, library: NextLibrary) {
        if selection.isEmpty {
            fileCaptureAsSuggested(id, library: library)
        } else {
            fileAllCapturesAsSuggested(library: library, among: selection)
        }
    }

    /// Files a single capture where it's suggested.
    func fileCaptureAsSuggested(_ id: UUID, library: NextLibrary) {
        guard let task = store.block(id: id), let suggestion = library.inboxSuggestion(for: task) else { return }
        fileCapture(id, into: suggestion.listID, when: suggestion.when, library: library)
    }

    /// Files the capture into `listID`, planned for `when` when there is
    /// one, as one step: "Filed to Home · Mon 7". The next capture takes
    /// the selection as this one leaves toward its list.
    func fileCapture(_ id: UUID, into listID: UUID, when: TaskWhen?, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, let list = store.list(id: listID) else { return }
        guard let task = store.block(id: id) else { return }
        let entry = NXFiling(task, into: listID, when: when)
        let words = InboxSuggestion(listID: listID, listTitle: list.displayTitle, when: when).label()
        leave(id, as: .file, library: library) { workbench in
            workbench.commitFiling([entry], trayText: { _ in "Filed to \(words)" })
        }
    }

    /// S and the moon: the capture waits until tomorrow, out of the Inbox.
    func snoozeCapture(_ id: UUID, library: NextLibrary, untilNextWeek: Bool = false) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, let task = store.block(id: id), !task.isCompleted else { return }
        let day = Self.snoozeDays()[untilNextWeek ? 2 : 0].day
        let until = untilNextWeek ? "next week" : "tomorrow"
        leave(id, as: .snooze, library: library) { workbench in
            guard let task = workbench.store.block(id: id), !task.isCompleted else { return }
            let label = "Snoozed \(workbench.describe([task])) until \(until)"
            // A line being written elsewhere is its own step, not part of the snooze's.
            workbench.document?.commitLine()
            // The snooze, its log entry and the reselection its Undo makes, as one step.
            workbench.separateUndoStep()
            workbench.undoManager?.beginUndoGrouping()
            workbench.edit([task], label: label, icon: "moon.zzz", tone: .accent,
                           chip: false, trayText: "Snoozed until \(until)", dwell: NXMotion.toastDwell) { task in
                workbench.store.snooze(task, until: day)
            }
            workbench.registerReturning([id], label: label)
            workbench.undoManager?.endUndoGrouping()
        }
    }

    /// ⌫ and the bin: the capture goes to Trash, with Undo.
    func trashCapture(_ id: UUID, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, store.block(id: id) != nil else { return }
        leave(id, as: .trash, library: library) { workbench in
            guard let task = workbench.store.block(id: id) else { return }
            workbench.document?.commitLine()
            let label = "Moved \(workbench.describe([task])) to Trash"
            // Trashed under a step of its own, which the one Undo step plays
            // back; a refusal says why itself and leaves no step or toast.
            let trash = UndoManager()
            trash.groupsByEvent = false
            trash.beginUndoGrouping()
            let trashed = workbench.store.trashBlocks([task], undoManager: trash)
            trash.endUndoGrouping()
            guard trashed else { return }
            workbench.hints.record(.trash)
            let undoManager = workbench.undoManager
            workbench.separateUndoStep()
            undoManager?.beginUndoGrouping()
            workbench.registerUndo(label, undo: { workbench in
                if trash.canUndo { trash.undo() }
                if workbench.store.block(id: id).map({ $0.trashID == nil }) == true { workbench.inboxReturning = [id] }
            }, redo: { _ in
                if trash.canRedo { trash.redo() }
            })
            workbench.snap(label, icon: "trash", tone: .red, ids: [id], trayText: "Moved to Trash", dwell: NXMotion.toastDwell)
            undoManager?.endUndoGrouping()
        }
    }

    /// "File all as suggested": every capture with a suggestion leaves for
    /// its list one after another, then all are filed as one step, which
    /// one Undo brings back. Keys and clicks on the Inbox wait for it.
    func fileAllCapturesAsSuggested(library: NextLibrary, among selectionIDs: Set<UUID>? = nil) {
        guard !isFilingAllCaptures, inboxLeaving.isEmpty else { return }
        let plan: [NXFiling] = inboxCaptures(library).compactMap { task in
            guard selectionIDs?.contains(task.id) != false else { return nil }
            return library.inboxSuggestion(for: task).map { NXFiling(task, into: $0.listID, when: $0.when) }
        }
        guard !plan.isEmpty else { return }
        isFilingAllCaptures = true
        // A selection's or focused capture's keys and commands (⌘A, ⌘K) would
        // act on captures mid-way: both go.
        selection = []
        focusID = nil
        let step = style.slides ? Self.inboxFileAllStep : 0.04
        let key = UUID()
        inboxWork[key] = Task { @MainActor [weak self] in
            defer { self?.inboxWork[key] = nil }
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
            if self.navigator.route == .inbox, self.focusID == nil {
                self.focusID = self.visibleIDs.first { id in !plan.contains { $0.id == id } }
            }
        }
    }

    /// Stops every capture on its way out and every File all, as the
    /// library they act on goes (`resetLibrary`).
    func cancelInboxWork() {
        inboxWork.values.forEach { $0.cancel() }
        inboxWork = [:]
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
        let key = UUID()
        inboxWork[key] = Task { @MainActor [weak self] in
            defer { self?.inboxWork[key] = nil }
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            change(self)
            self.inboxLeaving[id] = nil
        }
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
        let before = tasks.map(TaskFields.init)
        let origins = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.listID) })
        let moves = UndoManager()
        moves.groupsByEvent = false
        moves.beginUndoGrouping()
        var moved: [NXFiling] = []
        for (listID, entries) in Dictionary(grouping: plan, by: \.listID) {
            // The exit animation left time for a completion, edit or filing elsewhere.
            let ids = entries.compactMap { entry -> UUID? in
                guard let task = store.block(id: entry.id), task.isTask, task.trashID == nil, !task.isCompleted,
                      closing[entry.id] == nil, task.updatedAt == entry.updatedAt, task.listID != listID,
                      store.list(id: task.listID)?.isSystemInbox == true else { return nil }
                return entry.id
            }
            guard !ids.isEmpty else { continue }
            do {
                let roots = try store.moveSelection(ids, to: listID, undoManager: moves)
                moved += entries.filter { roots.contains($0.id) }
            } catch {
                if error is BulkActionError { store.refuse(error.localizedDescription) }
                else { store.actionError = error.localizedDescription }
            }
        }
        moves.endUndoGrouping()
        let skipped = plan.count - moved.count
        guard !moved.isEmpty else {
            if plan.count > 1 { showTray("Skipped \(skipped) captures", icon: "tray") }
            return
        }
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
        // The fields, the moves and the log's entry, as one step: its Undo
        // takes the moves back first, and puts back the days only of the
        // captures that went back, as its Redo files again only those.
        let destinations = Dictionary(uniqueKeysWithValues: moved.map { ($0.id, $0.listID) })
        separateUndoStep()
        undoManager?.beginUndoGrouping()
        registerUndo(name, undo: { workbench in
            if moves.canUndo { moves.undo() }
            let back = Set(ids.filter { id in workbench.store.block(id: id).map { $0.listID == origins[id] ?? nil } == true })
            workbench.restore(fieldsBefore.filter { back.contains($0.id) }, over: after.filter { back.contains($0.id) })
            workbench.inboxReturning = back
        }, redo: { workbench in
            if moves.canRedo { moves.redo() }
            let again = Set(ids.filter { id in workbench.store.block(id: id).map { $0.listID == destinations[id] } == true })
            workbench.restore(after.filter { again.contains($0.id) }, over: fieldsBefore.filter { again.contains($0.id) })
        })
        let message = skipped == 0 ? trayText(ids.count) : "Filed \(ids.count), skipped \(skipped)"
        snap(name, icon: "tray.and.arrow.up", tone: .accent, ids: ids, trayText: message, dwell: NXMotion.toastDwell)
        undoManager?.endUndoGrouping()
        for listID in Set(moved.map(\.listID)) { pulse(list: listID) }
    }
}

extension Workbench {
    /// Adds to the step being made that its Undo brings `ids` back to be
    /// selected as they return to the Inbox, and its Redo's Undo again.
    func registerReturning(_ ids: Set<UUID>, label: String) {
        registerUndo(label, undo: { workbench in workbench.inboxReturning = ids }, redo: { _ in })
    }
}

/// A capture to file: where, and for when.
private struct NXFiling {
    let id: UUID
    let updatedAt: Date
    let listID: UUID
    let when: TaskWhen?

    init(_ task: Block, into listID: UUID, when: TaskWhen? = nil) {
        id = task.id
        updatedAt = task.updatedAt
        self.listID = listID
        self.when = when
    }
}

extension Workbench {
    /// Opens a list page's task into its card (MacList), or closes it.
    func toggleExpanded(_ id: UUID) {
        focusID = id
        withAnimation(NXMotion.state(style)) { expandedTaskID = expandedTaskID == id ? nil : id }
    }
}
