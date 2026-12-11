import Foundation
import SwiftData

/// Sync conflicts found from the store's persistent history
/// (`SyncConflictLog`), between two simulated devices: this Mac's store and
/// an iPhone's, each with its own log. CloudKit's part is played by `sync`,
/// which writes one device's task into the other's store from a context
/// authored as NSPersistentCloudKitContainer's import, as the mirroring
/// delegate does; `exported` plays a finished export.
@main struct SyncConflictChecks {
    @MainActor static var count = 0

    @MainActor static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
        count += 1
    }

    /// One device: its own store on disk, its Store and its conflict log.
    @MainActor final class Device {
        let container: ModelContainer
        let store: Store
        let log: SyncConflictLog
        let logURL: URL

        init(_ name: String, in folder: URL, watching: Bool = true) throws {
            let url = folder.appendingPathComponent("\(name).store")
            container = try AppPersistence.open(at: url, iCloudUnavailableReason: "Simulated device").container
            store = Store(context: container.mainContext)
            store.bootstrap()
            logURL = folder.appendingPathComponent("\(name)-SyncConflicts.json")
            log = SyncConflictLog(device: name, isWatching: watching, fileURL: logURL)
            store.willCommit = { [log] in log.willCommit($0) }
        }

        func task(_ id: UUID) -> Block? { store.block(id: id) }
    }

    /// CloudKit bringing `id` from `from` into `to`: every field sync carries
    /// for a task's title, day and note, and the stamp, written by an
    /// import-authored context, as one import transaction.
    @MainActor static func sync(_ id: UUID, from: Device, to: Device) throws {
        guard let source = from.task(id) else { preconditionFailure("No task to sync") }
        let importer = ModelContext(to.container)
        importer.author = SyncConflictLog.importAuthor
        importer.autosaveEnabled = false
        let target: Block
        if let existing = try importer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first {
            target = existing
        } else {
            target = Block(kind: .task, text: source.text)
            target.id = id
            importer.insert(target)
        }
        target.text = source.text
        target.richData = source.richData
        target.note = source.note
        target.dueDate = source.dueDate
        target.includesTime = source.includesTime
        target.somedayChosen = source.somedayChosen
        target.eveningChosen = source.eveningChosen
        // Each simulated device keeps its own Inbox: the task files into it.
        target.listID = to.store.inboxList()?.id
        target.lastEditDevice = source.lastEditDevice
        target.lastEditAt = source.lastEditAt
        try importer.save()
        // The main context reads the store again, as after a real import.
        to.store.context.processPendingChanges()
    }

    /// A moment strictly later than the last, so history's order and the
    /// edits' times agree to the millisecond.
    static func tick() { Thread.sleep(forTimeInterval: 0.02) }

    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        try conflictFromTheOtherDevice(in: folder.appendingPathComponent("conflict"))
        try noConflictOnceExported(in: folder.appendingPathComponent("exported"))
        try noConflictForTheSameWords(in: folder.appendingPathComponent("same"))
        try noConflictForAnEditAfterTheImport(in: folder.appendingPathComponent("later"))
        try noConflictFromThisDevice(in: folder.appendingPathComponent("local"))
        try nothingWatchedWithoutSync(in: folder.appendingPathComponent("unsynced"))
        try settling(in: folder.appendingPathComponent("settle"))
        try keptOnThisDevice(in: folder.appendingPathComponent("kept"))
        try words()
        print("Sync conflict checks passed (\(count) checks)")
    }

    /// Both devices have the task. This Mac changes it and, before that goes
    /// up, the iPhone's change to it comes in and writes over it.
    @MainActor static func pair(in folder: URL) throws -> (mac: Device, phone: Device, id: UUID) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mac = try Device("Mac", in: folder)
        let phone = try Device("iPhone", in: folder)
        let inbox = mac.store.inboxList()!
        let task = Block(kind: .task, text: "Call the landlord about the boiler", listID: inbox.id)
        mac.store.context.insert(task)
        mac.store.save()
        mac.log.exported(startedAt: Date())
        try sync(task.id, from: mac, to: phone)
        _ = phone.log.readHistory(phone.container)
        _ = mac.log.readHistory(mac.container)
        return (mac, phone, task.id)
    }

    @MainActor static func conflictFromTheOtherDevice(in folder: URL) throws {
        let (mac, phone, id) = try pair(in: folder)
        let friday = Calendar.current.startOfDay(for: Date()).addingTimeInterval(36_000)
        // 09:41 on the iPhone: a time on Friday; it goes up.
        tick()
        let theirs = phone.task(id)!
        phone.store.setText("Call the landlord about the boiler", for: theirs)
        theirs.when = TaskWhen(date: friday, includesTime: true)
        phone.store.save()
        check(theirs.lastEditDevice == "iPhone" && theirs.lastEditAt != nil, "A save stamps the device and time on the task it changes")
        phone.log.exported(startedAt: Date())
        check(phone.log.watchedTaskIDs.isEmpty, "An export finished after an edit stops watching it")
        // 09:43 on this Mac, not yet gone up: a longer title on Saturday.
        tick()
        let mine = mac.task(id)!
        mac.store.setText("Call the landlord about the boiler and the window", for: mine)
        mine.when = .day(friday.addingTimeInterval(86_400))
        mac.store.save()
        check(mac.log.watchedTaskIDs == [id], "An edit not yet gone up is watched")
        let macVersion = TaskVersion(mine, device: "Mac", at: Date())
        // The iPhone's change comes in and writes over this Mac's.
        tick()
        try sync(id, from: phone, to: mac)
        check(mac.task(id)?.text == "Call the landlord about the boiler", "The import wrote over this Mac's title, as CloudKit's last write does")
        let found = mac.log.readHistory(mac.container)
        check(found.count == 1 && mac.log.conflicts.count == 1, "The overwrite is found in the history: one conflict")
        let conflict = mac.log.conflicts[0]
        check(conflict.taskID == id, "The conflict is the task's")
        check(conflict.local.sameContent(as: macVersion) && conflict.local.device == "Mac",
              "This Mac's version, which the import wrote over, is kept with its title, day and note")
        check(conflict.local.title == "Call the landlord about the boiler and the window" && !conflict.local.when.includesTime,
              "…as this Mac had it")
        check(conflict.remote.title == "Call the landlord about the boiler" && conflict.remote.when.includesTime
              && conflict.remote.device == "iPhone" && conflict.remote.at == theirs.lastEditAt,
              "The version that came in says which device and when it was written there")
        check(conflict.sides == [.remote, .local], "The sheet lists the older version first: the iPhone's, then this Mac's")
        check(SyncConflictWords.origin(conflict, .local, thisDevice: "Mac").hasPrefix("This Mac · ")
              && SyncConflictWords.origin(conflict, .remote, thisDevice: "Mac").hasPrefix("iPhone · "),
              "The versions say \"This Mac · 09:43\" and \"iPhone · 09:41\"")
        check(mac.log.watchedTaskIDs.isEmpty, "A conflict found stops watching the edit")
        check(mac.log.readHistory(mac.container).isEmpty && mac.log.conflicts.count == 1,
              "Reading the history again finds nothing new: it reads on from where it stopped")
        check(phone.log.readHistory(phone.container).isEmpty, "The other device, whose edit won, has no conflict")
    }

    @MainActor static func noConflictOnceExported(in folder: URL) throws {
        let (mac, phone, id) = try pair(in: folder)
        tick()
        mac.store.setText("Mac's words", for: mac.task(id)!)
        mac.store.save()
        tick()
        mac.log.exported(startedAt: Date())
        tick()
        phone.store.setText("iPhone's words", for: phone.task(id)!)
        phone.store.save()
        try sync(id, from: phone, to: mac)
        check(mac.log.readHistory(mac.container).isEmpty,
              "An import after this Mac's edit went up is a later edit, not a conflict")
    }

    @MainActor static func noConflictForTheSameWords(in folder: URL) throws {
        let (mac, phone, id) = try pair(in: folder)
        tick()
        phone.store.setText("Both said this", for: phone.task(id)!)
        phone.store.save()
        tick()
        mac.store.setText("Both said this", for: mac.task(id)!)
        mac.store.save()
        tick()
        try sync(id, from: phone, to: mac)
        check(mac.log.readHistory(mac.container).isEmpty, "An import that leaves the task saying what this Mac said is no conflict")
        check(mac.log.watchedTaskIDs.isEmpty, "…and the edit isn't watched any more")
    }

    @MainActor static func noConflictForAnEditAfterTheImport(in folder: URL) throws {
        let (mac, phone, id) = try pair(in: folder)
        tick()
        phone.store.setText("iPhone's words", for: phone.task(id)!)
        phone.store.save()
        tick()
        try sync(id, from: phone, to: mac)
        tick()
        mac.store.setText("Mac's later words", for: mac.task(id)!)
        mac.store.save()
        check(mac.log.readHistory(mac.container).isEmpty, "An edit made here after the import wasn't written over")
        check(mac.log.watchedTaskIDs == [id], "…and stays watched until it goes up")
    }

    @MainActor static func noConflictFromThisDevice(in folder: URL) throws {
        let (mac, _, id) = try pair(in: folder)
        tick()
        mac.store.setText("Typed in the window", for: mac.task(id)!)
        mac.store.save()
        tick()
        // A widget's or extension's write on this device: no import author.
        let other = ModelContext(mac.container)
        other.author = "widget"
        let task = try other.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first!
        task.text = "Changed by a widget"
        try other.save()
        check(mac.log.readHistory(mac.container).isEmpty, "Only an import from another device makes a conflict")
    }

    @MainActor static func nothingWatchedWithoutSync(in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mac = try Device("Mac", in: folder, watching: false)
        let task = Block(kind: .task, text: "Local only", listID: mac.store.inboxList()!.id)
        mac.store.context.insert(task)
        mac.store.save()
        mac.store.setText("Still local", for: task)
        mac.store.save()
        check(mac.log.watchedTaskIDs.isEmpty, "With no iCloud, edits aren't watched")
        check(task.lastEditDevice == "Mac", "…but are still stamped, for when sync comes on")
    }

    @MainActor static func settling(in folder: URL) throws {
        // Keep selected: this Mac's version.
        do {
            let (mac, phone, id) = try pair(in: folder.appendingPathComponent("selected"))
            try makeConflict(mac: mac, phone: phone, id: id)
            let conflict = mac.log.conflicts[0]
            let undo = UndoManager()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            check(mac.log.settle(conflict.id, keeping: .local, both: false, store: mac.store, undoManager: undo),
                  "Keep selected settles the conflict")
            undo.endUndoGrouping()
            let task = mac.task(id)!
            check(task.text == "Mac's longer title" && task.note == "Mac's note", "The task takes the selected version")
            check(mac.log.conflicts.isEmpty, "A settled conflict is gone")
            check(mac.log.watchedTaskIDs == [id], "Keeping this Mac's version is an edit to go up, watched as one")
            undo.undo()
            check(mac.task(id)?.text == "iPhone's title" && mac.log.conflicts.count == 1,
                  "Undo puts the task back and brings the conflict back")
        }
        // Keep both: the task keeps the iPhone's, a copy takes this Mac's.
        do {
            let (mac, phone, id) = try pair(in: folder.appendingPathComponent("both"))
            try makeConflict(mac: mac, phone: phone, id: id)
            let conflict = mac.log.conflicts[0]
            let before = Set(mac.store.blocks(inList: mac.store.inboxList()!.id).filter(\.isTask).map(\.id))
            let undo = UndoManager()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            check(mac.log.settle(conflict.id, keeping: .remote, both: true, store: mac.store, undoManager: undo),
                  "Keep both settles the conflict")
            undo.endUndoGrouping()
            let tasks = mac.store.blocks(inList: mac.store.inboxList()!.id).filter(\.isTask)
            let copies = tasks.filter { !before.contains($0.id) }
            check(mac.task(id)?.text == "iPhone's title" && mac.task(id)?.note == "", "Keep both keeps the selected version on the task")
            check(copies.count == 1 && copies[0].text == "Mac's longer title" && copies[0].note == "Mac's note",
                  "…and duplicates it with the other version")
            undo.undo()
            check(mac.store.block(id: copies[0].id) == nil && mac.log.conflicts.count == 1,
                  "Undo takes the copy away and brings the conflict back")
        }
    }

    @MainActor static func makeConflict(mac: Device, phone: Device, id: UUID) throws {
        tick()
        phone.store.setText("iPhone's title", for: phone.task(id)!)
        phone.store.save()
        tick()
        let mine = mac.task(id)!
        mac.store.setText("Mac's longer title", for: mine)
        mac.store.setNote("Mac's note", for: mine)
        mac.store.save()
        tick()
        try sync(id, from: phone, to: mac)
        check(mac.log.readHistory(mac.container).count == 1, "The overwrite makes a conflict")
    }

    @MainActor static func keptOnThisDevice(in folder: URL) throws {
        let (mac, phone, id) = try pair(in: folder)
        try makeConflict(mac: mac, phone: phone, id: id)
        let reopened = SyncConflictLog(device: "Mac", isWatching: true, fileURL: mac.logURL)
        check(reopened.conflicts == mac.log.conflicts, "Conflicts are kept on this device, in its own file")
        check(reopened.readHistory(mac.container).isEmpty, "…with where the history was read to, so none is found twice")
        let later = Date().addingTimeInterval(SyncConflictLog.keptFor + 60)
        let expired = SyncConflictLog(device: "Mac", isWatching: true, fileURL: mac.logURL, now: later)
        check(expired.conflicts.isEmpty, "A conflict is kept for a few days, then let go")
    }

    @MainActor static func words() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        calendar.locale = Locale(identifier: "en_GB")
        let now = ISO8601DateFormatter().date(from: "2026-12-11T08:00:00Z")!
        let friday = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now)!
        let saturday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        func version(_ when: TaskWhen, at hour: Int, minute: Int, device: String?) -> TaskVersion {
            let container = try! ModelContainer(for: Block.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let block = Block(kind: .task, text: "Call")
            container.mainContext.insert(block)
            block.when = when
            return TaskVersion(block, device: device, at: calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)!)
        }
        let conflict = SyncConflict(taskID: UUID(),
                                    local: version(.day(saturday, calendar: calendar), at: 9, minute: 43, device: "Mac"),
                                    remote: version(TaskWhen(date: friday, includesTime: true), at: 9, minute: 41, device: "iPhone"),
                                    detectedAt: now)
        check(SyncConflictWords.origin(conflict, .remote, thisDevice: "Mac", calendar: calendar) == "iPhone · 09:41", "iPhone · 09:41")
        check(SyncConflictWords.origin(conflict, .local, thisDevice: "Mac", calendar: calendar) == "This Mac · 09:43", "This Mac · 09:43")
        check(SyncConflictWords.day(conflict.remote, now: now, calendar: calendar) == "Fri 11 · 10:00", "Fri 11 · 10:00, not Today")
        check(SyncConflictWords.day(conflict.local, now: now, calendar: calendar) == "Sat 12", "Sat 12")
        var unknown = conflict
        unknown.remote.device = nil
        check(SyncConflictWords.origin(unknown, .remote, thisDevice: "Mac", calendar: calendar).hasPrefix("Another device · "),
              "A version from an Openlist that doesn't say its device")
        check(SyncConflictWords.day(version(.someday, at: 9, minute: 0, device: nil), now: now, calendar: calendar) == "Someday", "Someday")
    }
}
