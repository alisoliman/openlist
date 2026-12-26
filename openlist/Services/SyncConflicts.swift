//
//  SyncConflicts.swift
//  openlist
//
//  Sync conflicts (MacStates' "Changed on two devices"). SwiftData's
//  CloudKit sync keeps the last write: when another device's edit to a task
//  arrives before this device's own edit has gone up, the import writes
//  over it and the edit made here is lost without a word. This finds those
//  imports in the store's persistent history and keeps the version they
//  wrote over, so both can be offered.
//
//  What SwiftData's history can and can't say, and how each gap is filled:
//  - An import is a transaction whose author is the CloudKit mirroring
//    delegate's import (`importAuthor`); its `.update` changes name the
//    task, but history keeps no old values. So each save on this device
//    notes the title, day and note it wrote (`willCommit`), and that note is
//    the version an import can overwrite.
//  - History doesn't record exports. NSPersistentCloudKitContainer's export
//    events do: once an export that started after a save finishes, the edit
//    has gone up and an import after it is a later edit, not a conflict
//    (`exported(startedAt:container:)`, which reads the history first, so an
//    import that landed before the export is still found).
//  - A token history has pruned is refused; history from another store (a
//    restored library) reads as nothing. The log resets on both, keyed by
//    the store's identity.
//  - What's compared is the title, the day (with its time, evening or
//    Someday), the deadline and the note. The flag, labels and repeat
//    aren't: two devices' changes to those still keep the last.
//  - Neither history nor CloudKit says which device wrote a record, or
//    when. Each save stamps the tasks it changes with this device's kind and
//    the time (`Block.lastEditDevice`, `lastEditAt`), which sync carries, so
//    the version that came in can say "iPhone · 09:41".
//

import CoreData
import Foundation
import Observation
import SwiftData
#if os(iOS)
import UIKit
#endif

/// A task's title, day and note as one device had them, and which device
/// and when.
nonisolated struct TaskVersion: Codable, Equatable, Sendable {
    var title: String
    var note: String
    var dueDate: Date?
    var includesTime: Bool
    var somedayChosen: Bool
    var eveningChosen: Bool
    var deadline: Date?
    /// "iPhone", "iPad" or "Mac"; nil when the version came from an
    /// Openlist that doesn't say.
    var device: String?
    var at: Date

    @MainActor init(_ block: Block, device: String?, at: Date) {
        title = block.text
        note = block.note
        dueDate = block.dueDate
        includesTime = block.includesTime
        somedayChosen = block.somedayChosen
        eveningChosen = block.eveningChosen
        deadline = block.deadline
        self.device = device
        self.at = at
    }

    /// When it's planned.
    var when: TaskWhen {
        TaskWhen(date: dueDate, includesTime: includesTime, isEvening: eveningChosen && dueDate != nil,
                 isSomeday: somedayChosen && dueDate == nil)
    }

    /// Whether the title, day, deadline and note are the same as `other`'s,
    /// whoever wrote them.
    func sameContent(as other: TaskVersion) -> Bool {
        title == other.title && note == other.note && when == other.when && deadline == other.deadline
    }

    /// Writes the title, day and note onto `block`, the title through the
    /// store so its rich text follows. Saved by the batch it's called in.
    @MainActor func apply(to block: Block, store: Store) {
        store.setText(title, for: block)
        if block.note != note {
            block.note = note
            block.touch()
        }
        if block.when != when {
            block.when = when
            block.touch()
        }
        if block.deadline != deadline {
            block.deadline = deadline
            block.touch()
        }
    }
}

/// An edit made here that another device's edit wrote over.
nonisolated struct SyncConflict: Codable, Equatable, Identifiable, Sendable {
    /// Which of the two versions.
    enum Side: String, Codable, Sendable {
        /// What this device had, which the import wrote over.
        case local
        /// What came in from the other device: the task as it is now.
        case remote
    }

    var id = UUID()
    var taskID: UUID
    var local: TaskVersion
    var remote: TaskVersion
    var detectedAt: Date

    func version(_ side: Side) -> TaskVersion { side == .local ? local : remote }

    /// The two versions, older first, as the sheet lists them.
    var sides: [Side] { local.at <= remote.at ? [.local, .remote] : [.remote, .local] }
}

/// The words the sheet sets for a version: "iPhone · 09:41", "This Mac ·
/// 09:43", and its day: "Fri 11 · 10:00", "Sat 12".
nonisolated enum SyncConflictWords {
    static let title = "Changed on two devices"

    /// The device and time over a version.
    static func origin(_ conflict: SyncConflict, _ side: SyncConflict.Side, thisDevice: String,
                       calendar: Calendar = .current) -> String {
        let version = conflict.version(side)
        let device = side == .local ? "This \(thisDevice)" : (version.device ?? "Another device")
        return "\(device) · \(TaskWhen.clock(version.at, calendar: calendar))"
    }

    /// The day under a version, as a date rather than "Today", since the
    /// two may have been written on different days: "Fri 11 · 10:00",
    /// "Sat 12 · Evening", "Someday", "No date".
    static func day(_ version: TaskVersion, now: Date, calendar: Calendar = .current) -> String {
        let when = version.when
        if when.isSomeday { return "Someday" + deadlineText(version, now: now, calendar: calendar) }
        guard let date = when.date else { return "No date" + deadlineText(version, now: now, calendar: calendar) }
        let offset = TaskWhen.dayOffset(from: now, to: date, calendar: calendar)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        formatter.dateFormat = (-6...13).contains(offset) ? "EEE d" : sameYear ? "EEE d MMM" : "d MMM yyyy"
        var text = formatter.string(from: date)
        if when.isEvening { text += " · Evening" }
        if when.includesTime { text += " · " + TaskWhen.clock(date, calendar: calendar) }
        return text + deadlineText(version, now: now, calendar: calendar)
    }

    /// " · Due Sun 13" after the day, when the version has a deadline.
    private static func deadlineText(_ version: TaskVersion, now: Date, calendar: Calendar) -> String {
        guard let deadline = version.deadline else { return "" }
        return " · " + TaskDeadline.label(deadline, now: now, calendar: calendar)
    }

    /// VoiceOver's words for a version.
    static func spoken(_ conflict: SyncConflict, _ side: SyncConflict.Side, thisDevice: String, now: Date,
                       calendar: Calendar = .current) -> String {
        let version = conflict.version(side)
        var parts = [origin(conflict, side, thisDevice: thisDevice, calendar: calendar), version.title,
                     day(version, now: now, calendar: calendar)]
        if !version.note.isEmpty { parts.append("Note: \(version.note)") }
        return parts.joined(separator: ", ")
    }
}

/// This device's sync conflicts, kept on this device only (a JSON file in its
/// private Application Support, never in the library or iCloud) for a few
/// days, and the edits made here that haven't gone up to iCloud yet.
@Observable
@MainActor
final class SyncConflictLog {
    /// Conflicts waiting to be settled, oldest first.
    private(set) var conflicts: [SyncConflict] = []
    /// What the sheet is showing now, offered as Today or the task shows,
    /// and the version picked on it.
    var offered: SyncConflict.ID? {
        didSet { if offered != oldValue { picked = nil } }
    }
    var picked: SyncConflict.Side?
    /// Why the last Keep both or Keep selected couldn't be done; the
    /// conflict stays, with both versions.
    var settleError: String?

    /// The author of NSPersistentCloudKitContainer's import transactions.
    nonisolated static let importAuthor = "NSCloudKitMirroringDelegate.import"
    /// How long a conflict waits to be settled.
    nonisolated static let keptFor: TimeInterval = 3 * 86_400
    /// How long an edit that never went up is watched: a device offline for
    /// longer than this keeps its edits as its own.
    nonisolated static let watchedFor: TimeInterval = 14 * 86_400

    /// This device's kind, as a version names it.
    let device: String
    /// Whether this library syncs: with no iCloud, nothing comes in to write
    /// over an edit, and there's nothing to watch.
    var isWatching: Bool
    @ObservationIgnored private var pending: [UUID: TaskVersion] = [:]
    /// What the save under way would add to `pending`, once it's written.
    @ObservationIgnored private var staged: [UUID: TaskVersion] = [:]
    @ObservationIgnored private var token: DefaultHistoryToken?
    /// The store the token, the edits watched and the conflicts belong to
    /// (its NSStoreUUID): another one, a restored library, starts afresh.
    @ObservationIgnored private let store: String?
    /// Where history is read from the first time, before there's a token.
    @ObservationIgnored private var since: Date
    @ObservationIgnored private let fileURL: URL?

    private struct Saved: Codable {
        var conflicts: [SyncConflict]
        var pending: [UUID: TaskVersion]
        var token: DefaultHistoryToken?
        var since: Date
        var store: String?
    }

    /// `fileURL` nil keeps everything in memory only. `store` is the
    /// library's store identity (`storeIdentity(of:)`): a file saved for
    /// another is let go.
    init(device: String = SyncConflictLog.currentDevice, isWatching: Bool, fileURL: URL? = SyncConflictLog.defaultURL,
         store: String? = nil, now: Date = .now) {
        self.device = device
        self.isWatching = isWatching
        self.fileURL = fileURL
        self.store = store
        since = now
        if let fileURL, let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            if store == nil || saved.store == store {
                conflicts = saved.conflicts
                pending = saved.pending
                token = saved.token
                since = saved.since
            } else {
                // Another store's history, edits and tasks: a restored or
                // replaced library. Its token would read nothing here.
                persist()
            }
        }
        prune(now: now)
    }

    /// The store's identity, NSStoreUUID from its metadata, which its
    /// history transactions carry too; nil for one in memory.
    nonisolated static func storeIdentity(of container: ModelContainer) -> String? {
        guard let url = container.configurations.first?.url, FileManager.default.fileExists(atPath: url.path),
              let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        else { return nil }
        return metadata[NSStoreUUIDKey] as? String
    }

    /// `SyncConflicts.json` beside this device's private store files, apart
    /// for Openlist Dev and each review session.
    nonisolated static var defaultURL: URL {
        StoreLocation.privateDirectory.appendingPathComponent("SyncConflicts.json")
    }

    /// "Mac", "iPhone" or "iPad".
    static var currentDevice: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        "Mac"
        #endif
    }

    func conflict(for taskID: UUID) -> SyncConflict? { conflicts.last { $0.taskID == taskID } }
    func conflict(id: SyncConflict.ID?) -> SyncConflict? { conflicts.first { $0.id == id } }

    /// The edits made here that haven't gone up yet, for the checks.
    var watchedTaskIDs: Set<UUID> { Set(pending.keys) }
    /// How many history transactions the last read fetched, for the checks.
    @ObservationIgnored private(set) var lastReadCount = 0

    // MARK: Watching this device's edits

    /// Before a save on this device: stamps each task whose title, day,
    /// deadline or note it changes with this device and `now`, and, where the
    /// task already existed, stages what it now says, which `didCommit` keeps
    /// to check imports against until it has gone up. Reads what's saved from
    /// a second context, so it sees what the save changes.
    func willCommit(_ context: ModelContext, now: Date = Date()) {
        staged = [:]
        let tasks = (context.insertedModelsArray + context.changedModelsArray)
            .compactMap { $0 as? Block }
            .filter { $0.isTask && !$0.isDeleted }
        guard !tasks.isEmpty else { return }
        let ids = tasks.map(\.id)
        let reader = ModelContext(context.container)
        reader.autosaveEnabled = false
        let saved = (try? reader.fetch(FetchDescriptor<Block>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        let savedByID = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for task in tasks {
            let version = TaskVersion(task, device: device, at: now)
            if let original = savedByID[task.id] {
                guard !version.sameContent(as: TaskVersion(original, device: nil, at: now)) else { continue }
                if isWatching { staged[task.id] = version }
            }
            stamp(task, at: now)
        }
    }

    /// The save `willCommit` saw has been written, or failed: only a written
    /// edit is watched, so a save that failed can't make a conflict later.
    func didCommit(_ written: Bool) {
        defer { staged = [:] }
        guard written, !staged.isEmpty else { return }
        pending.merge(staged) { _, new in new }
        persist()
    }

    /// Marks `task` as changed on this device at `now`, as a copy made here is.
    func stamp(_ task: Block, at now: Date = Date()) {
        if task.lastEditDevice != device { task.lastEditDevice = device }
        task.lastEditAt = now
    }

    /// An export that started at `start` has finished: every edit saved
    /// before it has gone up, so an import that writes over it later is a
    /// later edit, not a conflict. History is read first: an import that
    /// landed before this, its remote change not yet handled, may have
    /// written over one of them.
    func exported(startedAt start: Date, container: ModelContainer?) {
        if let container, isWatching { readHistory(container) }
        let before = pending.count
        pending = pending.filter { $0.value.at > start }
        if pending.count != before { persist() }
    }

    // MARK: Finding conflicts

    /// Reads the store's history since the last read. Each import that
    /// changed a task this device changed, after that edit and before it went
    /// up, and left it saying something else, has written over the edit:
    /// a conflict, with the version noted here and the one that came in.
    /// Returns the conflicts it found.
    @discardableResult
    func readHistory(_ container: ModelContainer, now: Date = .now) -> [SyncConflict] {
        prune(now: now)
        // Nothing watched, as after most saves once they've gone up and
        // through a whole first sync: no import can write over anything. Read
        // on from now next time, rather than fetch what's passed.
        guard let earliest = pending.values.map(\.at).min() else {
            since = now
            if token != nil {
                token = nil
                persist()
            }
            return []
        }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        if let token {
            descriptor.predicate = #Predicate { $0.token > token }
        } else {
            // From the earliest edit watched, never further back: what came
            // before it can't have written over it, however long the idle
            // stretch before was.
            descriptor.predicate = #Predicate { $0.timestamp >= earliest }
        }
        let transactions: [DefaultHistoryTransaction]
        do {
            transactions = try context.fetchHistory(descriptor)
        } catch {
            // A token history has since pruned (historyTokenExpired), or
            // history that can't be read: read on from now rather than
            // never again. What was watched stays watched.
            token = nil
            since = now
            persist()
            return []
        }
        lastReadCount = transactions.count
        guard !transactions.isEmpty else { return [] }
        // The tasks watched, in one fetch, by their store identifiers: an
        // import's changes are looked up, not fetched one by one.
        let watched = Array(pending.keys)
        let tasks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { watched.contains($0.id) }))) ?? []
        let byIdentifier = Dictionary(tasks.map { ($0.persistentModelID, $0) }, uniquingKeysWith: { first, _ in first })
        var found: [SyncConflict] = []
        var changed = false
        for transaction in transactions {
            token = transaction.token
            guard transaction.author == Self.importAuthor, !pending.isEmpty else { continue }
            for change in transaction.changes {
                guard case let .update(update) = change,
                      let identifier = (update as? DefaultHistoryUpdate<Block>)?.changedPersistentIdentifier,
                      let task = byIdentifier[identifier],
                      let mine = pending[task.id],
                      // An edit made after the import wasn't written over.
                      mine.at <= transaction.timestamp else { continue }
                pending.removeValue(forKey: task.id)
                changed = true
                let theirs = TaskVersion(task, device: task.lastEditDevice, at: task.lastEditAt ?? transaction.timestamp)
                guard !theirs.sameContent(as: mine), !task.isTrashed, !task.isCompleted else { continue }
                let conflict = SyncConflict(taskID: task.id, local: mine, remote: theirs, detectedAt: now)
                conflicts.removeAll { $0.taskID == task.id }
                conflicts.append(conflict)
                found.append(conflict)
            }
        }
        // Written when what's watched or found changed; the token alone
        // isn't, as reading again from an older one finds nothing twice.
        if changed { persist() }
        return found
    }

    /// Adds a conflict as found, for review sessions and the checks.
    func add(_ conflict: SyncConflict) {
        conflicts.removeAll { $0.taskID == conflict.taskID }
        conflicts.append(conflict)
        persist()
    }

    /// A conflict left for later shows the task as it is when it's offered
    /// again, edits made since it was found included. One the person has
    /// settled by hand is dropped.
    func refresh(from store: Store) {
        for conflict in conflicts {
            guard let task = store.block(id: conflict.taskID) else { continue }
            let current = TaskVersion(task, device: task.lastEditDevice, at: task.lastEditAt ?? conflict.remote.at)
            if current.sameContent(as: conflict.local) {
                drop(conflict.id)
            } else if !current.sameContent(as: conflict.remote), let index = conflicts.firstIndex(where: { $0.id == conflict.id }) {
                conflicts[index].remote = current
                persist()
            }
        }
    }

    // MARK: Settling

    /// Keep selected: the task takes `side`'s title, day and note. Keep
    /// both: and a copy of it, just after it, takes the other's. Undo, when
    /// given, puts the task back as it was, takes the copy away and brings
    /// the conflict back. Returns whether it could.
    @discardableResult
    func settle(_ id: SyncConflict.ID, keeping side: SyncConflict.Side, both: Bool, store: Store,
                undoManager: UndoManager? = nil) -> Bool {
        guard let conflict = conflict(id: id) else { return false }
        guard let task = store.block(id: conflict.taskID) else {
            // Gone since: there's nothing left to settle.
            drop(id)
            return false
        }
        let before = TaskVersion(task, device: task.lastEditDevice, at: task.lastEditAt ?? .now)
        var copyID: UUID?
        // The copy first, which saves itself with its steps, labels and
        // source: it holds the task as it is, so if anything after fails,
        // neither version is lost, and the conflict stays.
        if both {
            do {
                copyID = try store.copyBlock(task, mode: .duplicate)
            } catch {
                settleError = "The task couldn’t be copied, so both versions are kept here. \(error.localizedDescription)"
                return false
            }
        }
        let copy = copyID.flatMap { store.block(id: $0) }
        guard copyID == nil || copy != nil else {
            settleError = "The copy couldn’t be found, so both versions are kept here."
            return false
        }
        // The other device's version is the task as it is now, never the words
        // it had when the conflict was found.
        store.batch {
            (side == .local ? conflict.local : before).apply(to: task, store: store)
            if let copy { (side == .local ? before : conflict.local).apply(to: copy, store: store) }
        }
        guard store.persistenceError == nil else {
            settleError = "Your choice couldn’t be saved, so both versions are kept here."
            return false
        }
        settleError = nil
        drop(id)
        if let undoManager {
            undoManager.registerUndo(withTarget: self) { log in
                store.batch {
                    if let copyID, let copy = store.block(id: copyID) { store.deleteBlock(copy) }
                    if let task = store.block(id: conflict.taskID) { before.apply(to: task, store: store) }
                }
                log.add(conflict)
            }
            undoManager.setActionName(both ? "Keep Both" : "Keep Selected")
        }
        return true
    }

    /// Forgets a conflict without changing the task.
    func drop(_ id: SyncConflict.ID) {
        conflicts.removeAll { $0.id == id }
        if offered == id { offered = nil }
        persist()
    }

    #if DEBUG
    /// A review session's conflict, as MacStates draws it: "Call the plumber
    /// about the boiler", on Today at 10:00 as the iPhone left it at 09:41,
    /// over this device's "…and the window" for tomorrow at 09:43. The task
    /// is added to `listTitle`'s list (Inbox when there's none) if missing.
    func addReviewConflict(store: Store, listTitle: String = "Home", now: Date = .now, calendar: Calendar = .current) {
        let title = "Call the plumber about the boiler"
        let kind = BlockKind.task.rawValue
        let today = calendar.startOfDay(for: now)
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? now
        }
        let existing = (try? store.context.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.kindRaw == kind && $0.text == title && $0.trashID == nil })))?.first
        let task: Block
        if let existing {
            task = existing
        } else {
            let list = store.allLists().first { $0.displayTitle == listTitle } ?? store.inboxList()
            guard let list else { return }
            task = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
        }
        task.when = TaskWhen(date: at(10, 0), includesTime: true)
        task.lastEditDevice = "iPhone"
        task.lastEditAt = at(9, 41)
        store.save()
        var mine = TaskVersion(task, device: device, at: at(9, 43))
        mine.title = title + " and the window"
        mine.dueDate = calendar.date(byAdding: .day, value: 1, to: today)
        mine.includesTime = false
        add(SyncConflict(taskID: task.id, local: mine, remote: TaskVersion(task, device: "iPhone", at: at(9, 41)),
                         detectedAt: now))
    }
    #endif

    // MARK: Keeping

    /// Delete everything: no version of a task that's gone is kept.
    func forgetAll() {
        conflicts = []
        pending = [:]
        offered = nil
        persist()
    }

    /// Lets go of what's past its time, in the file as well: it holds titles
    /// and notes.
    private func prune(now: Date) {
        let kept = conflicts.filter { now.timeIntervalSince($0.detectedAt) <= Self.keptFor }
        let watched = pending.filter { now.timeIntervalSince($0.value.at) <= Self.watchedFor }
        guard kept.count != conflicts.count || watched.count != pending.count else { return }
        conflicts = kept
        pending = watched
        persist()
    }

    private func persist() {
        guard let fileURL else { return }
        let saved = Saved(conflicts: conflicts, pending: pending, token: token, since: since, store: store)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
