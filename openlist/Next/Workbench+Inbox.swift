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
            workbench.commitFiling([(id, listID, when)], label: nil, trayText: "Filed to \(words)")
        }
    }

    /// S and the moon: the capture waits until tomorrow, out of the Inbox.
    func snoozeCapture(_ id: UUID, library: NextLibrary) {
        guard inboxLeaving[id] == nil, !isFilingAllCaptures, let task = store.block(id: id), !task.isCompleted else { return }
        let tomorrow = Store.snoozeDays(from: .now, calendar: NXFormat.calendar)[0].day
        leave(id, as: .snooze, library: library) { workbench in
            guard let task = workbench.store.block(id: id) else { return }
            workbench.edit([task], label: "Snoozed \(workbench.describe([task])) until tomorrow", icon: "moon.zzz", tone: .accent,
                           chip: false, trayText: "Snoozed until tomorrow", dwell: NXMotion.toastDwell) { task in
                workbench.store.snooze(task, until: tomorrow)
            }
            workbench.selectOnUndo(id)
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
            guard workbench.store.trashBlocks([task], undoManager: workbench.undoManager) else { return }
            workbench.undoManager?.setActionName(label)
            workbench.selectOnUndo(id)
            workbench.snap(label, icon: "trash", tone: .red, ids: [id], trayText: "Moved to Trash", dwell: NXMotion.toastDwell)
        }
    }

    /// "File all as suggested": every capture with a suggestion leaves for
    /// its list one after another, then all are filed as one step, which
    /// one Undo brings back.
    func fileAllCapturesAsSuggested(library: NextLibrary) {
        guard !isFilingAllCaptures, inboxLeaving.isEmpty else { return }
        let plan: [(id: UUID, listID: UUID, when: TaskWhen?)] = inboxCaptures(library).compactMap { task in
            library.inboxSuggestion(for: task).map { (task.id, $0.listID, $0.when) }
        }
        guard !plan.isEmpty else { return }
        isFilingAllCaptures = true
        let selected = focusID
        let step = style.slides ? Self.inboxFileAllStep : 0.04
        Task { @MainActor [weak self] in
            for (index, entry) in plan.enumerated() {
                guard let self else { return }
                if index > 0 { try? await Task.sleep(for: .seconds(step)) }
                withAnimation(NXMotion.state(self.style)) { self.inboxLeaving[entry.id] = .file }
            }
            try? await Task.sleep(for: .seconds(Self.inboxExitDuration))
            guard let self else { return }
            let count = plan.count
            self.commitFiling(plan, label: "Filed \(count == 1 ? "1 capture" : "\(count) captures") as suggested",
                              trayText: "Filed \(count) as suggested", reselect: selected)
            for entry in plan { self.inboxLeaving[entry.id] = nil }
            self.isFilingAllCaptures = false
        }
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
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self else { return }
            change(self)
            self.inboxLeaving[id] = nil
        }
    }

    /// Moves each capture to its list and plans the day it was filed for,
    /// as one Undo step that also brings the selection back to `reselect`
    /// (or the one capture filed).
    private func commitFiling(_ plan: [(id: UUID, listID: UUID, when: TaskWhen?)], label: String?, trayText: String,
                              reselect: UUID? = nil) {
        document?.commitLine()
        let tasks = plan.compactMap { store.block(id: $0.id) }.filter(\.isTask)
        guard !tasks.isEmpty else {
            for entry in plan { inboxLeaving[entry.id] = nil }
            return
        }
        separateUndoStep()
        let before = tasks.map(TaskFields.init)
        // One move per list, each its own entry in this step's group.
        for (listID, entries) in Dictionary(grouping: plan, by: \.listID) {
            let ids = entries.map(\.id).filter { id in tasks.contains { $0.id == id && $0.listID != listID } }
            guard !ids.isEmpty else { continue }
            do {
                _ = try store.moveSelection(ids, to: listID, undoManager: undoManager)
            } catch {
                if error is BulkActionError { store.refuse(error.localizedDescription) }
                else { store.actionError = error.localizedDescription }
            }
        }
        let planned = plan.filter { $0.when != nil }
        if !planned.isEmpty {
            store.batch {
                for entry in planned {
                    guard let task = store.block(id: entry.id), let when = entry.when, task.when != when else { continue }
                    store.applyWhen(when, to: task)
                }
            }
        }
        let ids = tasks.map(\.id)
        let after = ids.compactMap { store.block(id: $0) }.map(TaskFields.init)
        let name = label ?? "Filed \(describe(tasks)) to \(plan.first.flatMap { store.list(id: $0.listID) }?.displayTitle ?? "a list")"
        let selected = reselect ?? ids.first
        registerUndo(name, undo: { workbench in
            workbench.restore(before, over: after)
            if let selected { workbench.focusID = selected }
        }, redo: { workbench in
            workbench.restore(after, over: before)
        })
        snap(name, icon: "tray.and.arrow.up", tone: .accent, ids: ids, trayText: trayText, dwell: NXMotion.toastDwell)
        for listID in Set(plan.map(\.listID)) { pulse(list: listID) }
    }

    /// Adds to the step just registered that its Undo selects `id` again,
    /// once the capture is back in its row.
    private func selectOnUndo(_ id: UUID) {
        guard let undoManager else { return }
        let name = undoManager.undoActionName
        undoManager.registerUndo(withTarget: self) { workbench in
            MainActor.assumeIsolated {
                // Once the capture is back in its row, which a restore from
                // Trash takes a moment to bring.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if workbench.inboxLeaving[id] == nil { workbench.focusID = id }
                }
            }
        }
        undoManager.setActionName(name)
    }
}

extension Workbench {
    /// Opens a list page's task into its card (MacList), or closes it.
    func toggleExpanded(_ id: UUID) {
        focusID = id
        withAnimation(NXMotion.state(style)) { expandedTaskID = expandedTaskID == id ? nil : id }
    }
}
