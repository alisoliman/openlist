import AppKit
import CloudKit
import CoreData
import SQLite3
import SwiftData

@main struct SyncChecks {
    @MainActor static var count = 0

    @MainActor static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
        count += 1
    }

    @MainActor static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let phase = CommandLine.arguments[3]
        let media = MediaStore.shared
        if phase == "cleanup" {
            let folder = media.url(for: "sentinel").deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            guard folder.lastPathComponent == "Openlist-Review-\(ReviewSession.identifier!)" else {
                preconditionFailure("Refusing cleanup outside the fixture media directory")
            }
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            return
        }

        let loaded = try AppPersistence.open(at: url, iCloudUnavailableReason: "Offline regression fixture")
        let store = Store(context: loaded.container.mainContext)
        let list = store.allLists().first { $0.title == "Existing local list" }!
        let task = store.blocks(inList: list.id).first(where: \.isTask)!
        let image = store.blocks(inList: list.id).first { $0.kind == .image }!
        let attachment = store.attachments(for: task.id).first!

        if phase == "migrate" {
            check(store.allLists().count == 2, "Upgrade reuses the old store rather than creating an empty store")
            check(image.mediaData == nil && attachment.contentData == nil, "New asset fields migrate as optional values")
            check(list.completedVisibilityRaw == nil && list.completedVisibility == .hide, "Completed visibility migrates as optional and preserves legacy hidden lists")
            check(store.inboxList()?.completedVisibility == .inherit, "Legacy Inbox continues to inherit the global default")
            check(list.mergedIntoID == nil && store.defaultSection()?.mergedIntoID == nil, "System aliases are additive optional fields")
            let imageBytes = try media.readFile(filename: "legacy.png")
            let fileBytes = try media.readFile(filename: "legacy.bin")
            store.prepareForSync()
            check(store.syncPreparationError == nil && store.persistenceError == nil, "Legacy media backfill succeeds")
            check(image.mediaData == imageBytes && attachment.contentData == fileBytes, "Every legacy file is copied into synced attributes")
            check(media.fileContents(filename: "legacy.png") == imageBytes && media.fileContents(filename: "legacy.bin") == fileBytes, "Migration retains source files")
            store.prepareForSync()
            check(store.allLists().count == 2 && store.attachments(for: task.id).count == 1, "Repeated migration is idempotent")
            try validateSchema(at: url)
            try validateSystemRecords(store: store)
            try validateUndoAfterInboxMerge()
            try validateCyclicDeletion()
            try validateLateArrivals()
            validateRemoteDrafts()
            validateConcurrentTreeChanges()
            validateState()
            try await validateTypingSaves()
            try validateImportWhileTyping(in: url.deletingLastPathComponent())
            try await validateOfflineDebounce()
            try await validateDiagnosticCheckpoints(in: url.deletingLastPathComponent())
            try await validateRemoteNotification(store: store)
            try await validateOutsideWrites(in: url.deletingLastPathComponent())
            store.save()
        } else if phase == "reopen" {
            check(list.completedVisibility == .hide, "Legacy hidden preference survives separate-process reopening")
            check(image.mediaData != nil && attachment.contentData?.count == 2 * 1024 * 1024, "Synced asset bytes survive a separate-process restart")
            check(task.text == "Legacy task" && task.note == "A note written before iCloud", "Original text and notes survive migration")
            check(task.richData == Data(#"{\rtf1\ansi Legacy \b task\b0}"#.utf8), "RTF survives migration byte-for-byte")
            check(task.recurrence?.frequency == .weekly && task.priority == .high && task.isStarred, "Recurrence, priority and stars are preserved")
            check(task.includesTime && task.dueDate == Date(timeIntervalSince1970: 2_100_000_000) && task.reminderAt != nil, "Due dates and reminders are preserved")
            check(task.labelIDs == store.allLabels().map(\.id) && image.parentID == task.id, "Labels and nested block references are preserved")
            check(store.recentActivity().contains { $0.blockID == task.id && $0.listID == list.id }, "Activity survives migration")
            try validateDownloadedMedia(store: store, list: list, task: task, image: image, attachment: attachment, folder: url.deletingLastPathComponent())
            try validateUnreadableStore(in: url.deletingLastPathComponent())
            store.save()
            check(store.persistenceError == nil, "All verification edits save durably")
        } else {
            preconditionFailure("Unknown test phase")
        }
        print("Passed \(count) iCloud checks (\(phase))")
    }

    @MainActor static func validateSchema(at url: URL) throws {
        let model = NSManagedObjectModel.makeManagedObjectModel(for: [
            TaskList.self, Block.self, SidebarSection.self, TaskLabel.self, Attachment.self, ActivityEvent.self, WorkSession.self, CompletionRecord.self, SchedulePlacement.self
        ])!
        for entity in model.entities {
            check(entity.uniquenessConstraints.isEmpty, "\(entity.name!) has no CloudKit-incompatible uniqueness constraints")
            for attribute in entity.attributesByName.values {
                check(attribute.isOptional || attribute.defaultValue != nil, "\(entity.name!).\(attribute.name) is optional or has a default")
            }
            check(entity.relationshipsByName.values.allSatisfy(\.isOptional), "All relationships are optional")
        }
        check(model.entitiesByName["Block"]?.attributesByName["mediaData"]?.allowsExternalBinaryDataStorage == true, "Images use external binary storage")
        check(model.entitiesByName["Attachment"]?.attributesByName["contentData"]?.allowsExternalBinaryDataStorage == true, "Attachments use external binary storage")
        let cloud = AppPersistence.configuration(at: url, iCloudEnabled: true)
        let local = AppPersistence.configuration(at: url, iCloudEnabled: false)
        check(cloud.url == local.url && local.url == url, "Local and cloud configurations share the original URL")
        check(cloud.cloudKitContainerIdentifier == ICloudConfiguration.containerIdentifier, "Cloud mode explicitly chooses the private Openlist container")
        check(local.cloudKitContainerIdentifier == nil, "Offline configurations have no CloudKit container")
        check(ICloudConfiguration.unavailableReason?.contains("isolated") == true, "Review fixtures cannot connect to iCloud")
    }

    @MainActor static func validateSystemRecords(store: Store) throws {
        let oldInboxID = store.inboxList()!.id
        let oldSectionID = store.defaultSection()!.id
        store.inboxList()!.title = "Personal capture"
        store.defaultSection()!.title = "Personal lists"
        let freshInbox = TaskList(title: "Inbox", isSystemInbox: true)
        freshInbox.createdAt = store.inboxList()!.createdAt.addingTimeInterval(1000)
        let freshSection = SidebarSection(title: "My lists", isDefault: true)
        freshSection.createdAt = store.defaultSection()!.createdAt.addingTimeInterval(1000)
        store.context.insert(freshInbox)
        store.context.insert(freshSection)
        store.prepareForSync()
        check(store.inboxList()?.id == oldInboxID && store.inboxList()?.title == "Personal capture", "A fresh Mac's default Inbox does not replace an existing customized Inbox")
        check(store.defaultSection()?.id == oldSectionID && store.defaultSection()?.title == "Personal lists", "A fresh default section does not replace the user's existing section")
        store.rename(freshSection, to: freshSection.title)
        check(store.defaultSection()?.title == "Personal lists", "Committing an untouched stale section title cannot overwrite the canonical title")
        store.rename(freshSection, to: "Renamed from a stale section")
        check(store.defaultSection()?.title == "Renamed from a stale section", "Edits through a section alias reach the canonical record")
        let incoming = TaskList(title: "Inbox", isSystemInbox: true)
        incoming.id = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        incoming.createdAt = .distantPast
        let incomingSection = SidebarSection(title: "My lists", isDefault: true)
        incomingSection.id = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        incomingSection.createdAt = .distantPast
        let localTask = Block(kind: .task, text: "Local offline capture", listID: oldInboxID)
        let remoteTask = Block(kind: .task, text: "Remote offline capture", listID: incoming.id)
        let event = ActivityEvent(kind: .created, title: localTask.text, blockID: localTask.id, listID: oldInboxID)
        let ordinary = SidebarSection(title: "My lists")
        store.context.insert(incoming)
        store.context.insert(incomingSection)
        store.context.insert(localTask)
        store.context.insert(remoteTask)
        store.context.insert(event)
        store.context.insert(ordinary)
        store.prepareForSync()
        check(store.allLists().filter(\.isSystemInbox).count == 1 && store.inboxList()?.id == incoming.id, "Concurrent Inboxes converge to one deterministic visible Inbox")
        check(localTask.listID == incoming.id && remoteTask.listID == incoming.id, "Both Macs' tasks are retained")
        check(event.listID == incoming.id, "Activity references follow the canonical Inbox")
        check(store.list(id: oldInboxID)?.id == incoming.id, "Old Inbox links resolve through the retained alias")
        check(store.allSections().filter(\.isDefault).count == 1 && store.defaultSection()?.id == incomingSection.id, "Default sections converge")
        check(store.allSections().contains { $0.id == ordinary.id }, "Same-name user-created sections are not merged")

        let late = Block(kind: .task, text: "Arrived in a later batch", listID: oldInboxID)
        store.context.insert(late)
        let lateList = store.createList(title: "Late list")
        lateList.sectionID = oldSectionID
        store.prepareForSync()
        check(late.listID == incoming.id && lateList.sectionID == incomingSection.id, "Later imports referencing old system records are repaired")
        store.bootstrap()
        check(store.blocks(inList: incoming.id).count == 3, "Repeated bootstrap preserves every capture without duplicating the Inbox")
        let raw = try store.context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.isSystemInbox }))
        check(raw.count == 3, "Aliases are retained, not deleted before dependent records arrive")
        let oldInbox = raw.first { $0.id == oldInboxID }!
        store.rename(oldInbox, to: "Updated through the old Inbox")
        check(store.inboxList()?.title == "Updated through the old Inbox", "A stale Inbox header edits the canonical record, not its hidden alias")
        let captured = store.appendBlock(text: "Captured from an old editor", to: .init(listID: oldInboxID))
        check(captured.listID == incoming.id, "An editor holding a pre-sync Inbox ID writes to the canonical Inbox")
        store.move(list: lateList, toSection: oldSectionID, above: nil)
        check(lateList.sectionID == incomingSection.id, "A stale sidebar drag target resolves to the canonical section")
        check(store.blocks(inList: oldInboxID).contains { $0.id == captured.id }, "An old Inbox reference reads canonical content")

        let isolated = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let otherStore = Store(context: isolated.mainContext)
        let alias = TaskList(title: "Inbox", isSystemInbox: true)
        alias.id = oldInboxID
        alias.mergedIntoID = incoming.id
        let waiting = Block(kind: .task, text: "Waiting for its list", listID: oldInboxID)
        otherStore.context.insert(alias)
        otherStore.context.insert(waiting)
        otherStore.bootstrap()
        check(otherStore.inboxList() == nil && waiting.listID == incoming.id, "An alias arriving before its target is not promoted or replaced")
        let winner = TaskList(title: "Inbox", isSystemInbox: true)
        winner.id = incoming.id
        winner.createdAt = .distantPast
        otherStore.context.insert(winner)
        otherStore.bootstrap()
        check(otherStore.inboxList()?.id == incoming.id && otherStore.blocks(inList: incoming.id).count == 1, "Out-of-order target arrival restores visibility without losing the task")

        // Reset in the middle of a first sync: a task whose Inbox hasn't
        // arrived, one whose list hasn't, and a file whose task hasn't.
        let partial = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let resetting = Store(context: partial.mainContext)
        let early = TaskList(title: "Inbox", isSystemInbox: true)
        early.mergedIntoID = UUID()
        resetting.context.insert(early)
        resetting.context.insert(Block(kind: .task, text: "Before its Inbox", listID: early.id))
        resetting.context.insert(Block(kind: .task, text: "Before its list", listID: UUID()))
        resetting.context.insert(Attachment(blockID: UUID(), filename: "before-its-task.pdf", displayName: "Before its task.pdf",
                                            contentType: "application/pdf", byteCount: 0))
        resetting.bootstrap()
        check(resetting.inboxList() == nil && resetting.permanentlyResetLibrary(), "Delete everything finishes before the Inbox has arrived")
        let left = try [resetting.context.fetchCount(FetchDescriptor<Block>()), resetting.context.fetchCount(FetchDescriptor<Attachment>()),
                        resetting.context.fetchCount(FetchDescriptor<ActivityEvent>())]
        check(left == [0, 0, 0],
              "Delete everything takes what arrived before the list or task it belongs to, and keeps no history of it")
    }

    @MainActor static func validateUndoAfterInboxMerge() throws {
        let container = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let store = Store(context: container.mainContext)
        store.context.autosaveEnabled = false
        store.bootstrap()
        let originalInbox = store.inboxList()!
        let task = store.appendBlock(text: "Deleted before Inbox convergence", to: .init(listID: originalInbox.id))
        let taskID = task.id
        store.save()
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        store.undoableEditorEdit(in: originalInbox.id, name: "Delete task", undoManager: undo) {
            store.deleteBlock(task)
        }
        undo.endUndoGrouping()
        store.save()

        let canonical = TaskList(title: "Existing Inbox", isSystemInbox: true)
        canonical.createdAt = originalInbox.createdAt.addingTimeInterval(-1000)
        store.context.insert(canonical)
        store.prepareForSync()
        check(originalInbox.mergedIntoID == canonical.id, "Undo fixture retains the original Inbox as an alias")
        undo.undo()
        check(store.block(id: taskID)?.listID == canonical.id, "Undo resolves a deleted task's pre-merge Inbox ID")
        check(store.blocks(inList: canonical.id).map(\.id) == [taskID], "The restored task is visible in the canonical Inbox")
        undo.redo()
        check(store.block(id: taskID) == nil, "Redo still removes the task after Inbox convergence")
        undo.undo()

        undo.beginUndoGrouping()
        let added = store.undoableEditorEdit(in: Set([originalInbox.id, canonical.id]), name: "Edit merged Inbox", undoManager: undo) {
            store.appendBlock(text: "Captured through an alias", to: .init(listID: originalInbox.id))
        }
        let addedID = added.id
        undo.endUndoGrouping()
        store.save()
        undo.undo()
        check(store.block(id: addedID) == nil && store.block(id: taskID) != nil, "A snapshot containing both Inbox IDs deduplicates canonical content")
        undo.redo()
        check(store.block(id: addedID)?.listID == canonical.id, "Redo through an alias preserves canonical ownership")
    }

    @MainActor static func validateCyclicDeletion() throws {
        let container = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let store = Store(context: container.mainContext)
        store.bootstrap()
        let inbox = store.inboxList()!
        let first = Block(kind: .task, text: "First cyclic task", listID: inbox.id)
        let second = Block(kind: .task, text: "Second cyclic task", listID: inbox.id, parentID: first.id)
        first.parentID = second.id
        let retained = Block(kind: .task, text: "Not selected", listID: inbox.id)
        for block in [first, second, retained] { store.context.insert(block) }
        store.save()
        store.trashBlocks([first, second])
        check(store.blocks(inList: inbox.id).map(\.id) == [retained.id], "Selecting both sides of a projected cycle trashes them without skipping both roots")

        let orphan = Block(kind: .task, text: "Missing imported parent", listID: inbox.id, parentID: UUID())
        let child = Block(kind: .task, text: "Orphan's child", listID: inbox.id, parentID: orphan.id)
        for block in [orphan, child] { store.context.insert(block) }
        store.save()
        store.permanentlyResetLibrary()
        check(store.blocks(inList: inbox.id).isEmpty && (try? store.trashEntries())?.isEmpty == true,
              "Delete everything removes orphaned Inbox subtrees as well as stored roots")
    }

    /// Records can arrive after the list they name was merged or trashed.
    /// Each kind joins what it belongs to, and finding them reads nothing
    /// else in the library.
    @MainActor static func validateLateArrivals() throws {
        let container = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let store = Store(context: container.mainContext)
        store.bootstrap()
        let inboxID = store.inboxList()!.id
        let merged = TaskList(title: "Inbox", isSystemInbox: true), mergedID = merged.id
        merged.createdAt = .distantFuture
        store.context.insert(merged)
        let homeID = store.createList(title: "Home").id
        let kept = store.appendBlock(kind: .task, text: "Unrelated", to: .init(listID: homeID)), keptID = kept.id
        let movedID = store.appendBlock(kind: .task, text: "Moved to the deleted list", to: .init(listID: homeID)).id
        let parent = store.createList(title: "Deleted list"), parentID = parent.id
        let childID = store.createChildList(in: parent)!.id
        store.trashList(parent)
        store.prepareForSync()

        // An import writes past the store's context, as this one does.
        let importer = ModelContext(container)
        importer.autosaveEnabled = false
        @discardableResult func arrive(_ text: String, in listID: UUID?) -> Block {
            let task = Block(kind: .task, text: text, listID: listID)
            importer.insert(task)
            return task
        }
        /// Each task's list and Trash item, as saved.
        func places() throws -> [String: [UUID?]] {
            let reader = ModelContext(container)
            return Dictionary(uniqueKeysWithValues: try reader.fetch(FetchDescriptor<Block>()).map { ($0.text, [$0.listID, $0.trashID]) })
        }
        arrive("Merged Inbox", in: mergedID)
        let deleted = arrive("Merged Inbox, deleted", in: mergedID), deletedID = deleted.id
        deleted.trashID = deletedID
        let entry = ActivityEvent(kind: .created, title: "Merged Inbox", listID: mergedID), entryID = entry.id
        importer.insert(entry)
        arrive("Deleted list", in: parentID)
        arrive("Nested list", in: childID)
        let lateList = TaskList(title: "Late list"), lateListID = lateList.id
        lateList.parentListID = childID
        importer.insert(lateList)
        arrive("Late list", in: lateListID)
        try importer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == movedID })).first!.listID = parentID
        let unknownID = UUID()
        arrive("No list", in: nil)
        arrive("Before its list", in: unknownID)
        try importer.save()
        store.prepareForSync()
        var saved = try places()
        check(store.syncPreparationError == nil && store.persistenceError == nil, "Late arrivals are put in place without an error")
        check(saved["Merged Inbox"] == [inboxID, nil] && saved["Merged Inbox, deleted"] == [inboxID, deletedID],
              "Late tasks of a merged Inbox join the Inbox that stayed, in Trash or not")
        let entries = try ModelContext(container).fetchCount(FetchDescriptor<ActivityEvent>(predicate: #Predicate { $0.id == entryID && $0.listID == inboxID }))
        check(entries == 1, "Late history of a merged Inbox joins the Inbox that stayed")
        check(saved["Deleted list"] == [parentID, parentID] && saved["Nested list"] == [childID, parentID],
              "Late tasks of a list in Trash, or of one under it, join its Trash item")
        let joined = try ModelContext(container).fetchCount(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == lateListID && $0.trashID == parentID }))
        check(joined == 1 && saved["Late list"] == [lateListID, parentID],
              "A late list under one in Trash joins its Trash item with its tasks")
        check(saved["Moved to the deleted list"] == [parentID, parentID], "A task another device moved to a list in Trash joins its Trash item")
        check(saved["No list"] == [nil, nil] && saved["Before its list"] == [unknownID, nil] && saved["Unrelated"] == [homeID, nil],
              "Tasks with no list, or one that hasn't arrived, stay as they are")

        // What this device changed but hasn't saved counts as it stands.
        let leavingID = arrive("Moved out here", in: parentID).id
        try importer.save()
        store.context.insert(Block(kind: .task, text: "Added here", listID: childID))
        try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == leavingID })).first!.listID = homeID
        store.prepareForSync()
        saved = try places()
        check(saved["Added here"] == [childID, parentID] && saved["Moved out here"] == [homeID, nil],
              "Changes that aren't saved yet decide which tasks join a list's Trash item")

        // Nothing empties Trash but the user.
        let metadata = try JSONEncoder().encode(TrashMetadata(deletedAt: .now, listTitle: "Old list", parentTitle: nil, labels: []))
        var lastID = parentID
        for _ in 0..<2_000 {
            let list = TaskList(title: "Old list")
            lastID = list.id
            list.trashID = lastID
            list.trashMetadataData = metadata
            importer.insert(list)
        }
        arrive("Among thousands", in: lastID)
        try importer.save()
        store.prepareForSync()
        saved = try places()
        check(saved["Among thousands"] == [lastID, lastID], "A late task finds its list among thousands in Trash")

        // A fetch gives a row held here its newest saved values, so a held
        // row that still has its old ones wasn't read.
        let late = arrive("Held", in: mergedID), lateID = late.id
        try importer.save()
        let heldLate = try store.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == lateID })).first!
        let heldEntry = store.recentActivity().first { $0.blockID == keptID }!, heldEntryID = heldEntry.id
        check(heldLate.note.isEmpty && kept.note.isEmpty && heldEntry.detail.isEmpty, "The rows held here start without the change")
        late.note = "Newer"
        try importer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == keptID })).first!.note = "Newer"
        try importer.fetch(FetchDescriptor<ActivityEvent>(predicate: #Predicate { $0.id == heldEntryID })).first!.detail = "Newer"
        try importer.save()
        check(kept.note.isEmpty && heldEntry.detail.isEmpty, "A row held here keeps its old values until something reads it")
        store.prepareForSync()
        check(heldLate.note == "Newer" && heldLate.listID == inboxID, "A sync refresh reads the task it has to move")
        check(kept.note.isEmpty && heldEntry.detail.isEmpty, "A sync refresh reads no unrelated task or history")
        check(store.block(id: keptID)?.note == "Newer", "An unrelated task's change shows once something reads it")

        // A page, an Undo or a field being typed in can hold a line from
        // before an import, and an edit to it saves the whole line.
        let erasing = arrive("Deleted there", in: homeID), erasingID = erasing.id
        let words = Block(kind: .paragraph, text: "Written there", listID: homeID), wordsID = words.id
        importer.insert(words)
        try importer.save()
        let heldTask = store.block(id: erasingID)!, heldLine = store.block(id: wordsID)!
        erasing.trashID = erasingID
        words.text = "Written there again"
        try importer.save()
        check(!heldTask.isTrashed && heldLine.text == "Written there", "The task and the line held here start without the change")
        let own = ObjectIdentifier(store.context)
        nonisolated(unsafe) var told = 0
        let watch = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { note in
            if let context = note.object as? ModelContext, ObjectIdentifier(context) != own { told += 1 }
        }
        store.readAgain()
        NotificationCenter.default.removeObserver(watch)
        check(told == 1, "As something else writes, every query on screen reads again, as after another context's save")
        store.setNote("Typed here", for: heldTask)
        heldLine.isCollapsed = true
        store.save()
        saved = try places()
        check(saved["Deleted there"] == [homeID, erasingID], "A task another device deleted stays in Trash when a page still saves a note to it")
        check(saved["Written there again"] == [homeID, nil], "A line's new words stay when an edit here saves it")
    }

    /// With iCloud on, typing is saved before long without a pause too.
    @MainActor static func validateTypingSaves() async throws {
        let container = try ModelContainer(for: AppPersistence.schema, configurations: [
            ModelConfiguration(schema: AppPersistence.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        ])
        let store = Store(context: container.mainContext)
        store.savesWhileTyping = true
        store.bootstrap()
        let line = store.appendBlock(kind: .paragraph, text: "", to: .init(listID: store.inboxList()!.id))
        store.save()
        let start = ContinuousClock.now
        while store.hasUnsavedChanges || line.text.isEmpty, start.duration(to: .now) < .seconds(6) {
            store.setPlainText(line, line.text + "a")
            store.scheduleSave(after: .seconds(1))
            try await Task.sleep(for: .milliseconds(100))
        }
        check(!store.hasUnsavedChanges, "Typing without a pause is saved while it goes on")
    }

    /// A title still being typed hasn't been saved, so an ordinary fetch
    /// can't refresh the other fields when the same task changes elsewhere.
    @MainActor static func validateImportWhileTyping(in folder: URL) throws {
        let url = folder.appendingPathComponent("Typing.store")
        let container = try AppPersistence.open(at: url, iCloudUnavailableReason: "Offline fixture").container
        let store = Store(context: container.mainContext)
        store.savesWhileTyping = true
        store.bootstrap()
        let document = DocumentContext(listID: store.inboxList()!.id)
        let day = Date(timeIntervalSince1970: 2_100_000_000)
        for change in ["note", "date", "done", "trash"] {
            let task = store.appendBlock(kind: .task, text: "Call", to: document)
            store.save()
            let id = task.id
            let request = FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })
            store.setContent(task, attributed: NSAttributedString(string: "Call the"))
            store.scheduleSave(after: .seconds(1))
            let writer = ModelContext(container)
            writer.author = "NSCloudKitMirroringDelegate.import"
            let other = try writer.fetch(request).first!
            switch change {
            case "note": other.note = "Monday"
            case "date": other.dueDate = day; other.includesTime = true
            case "done": other.isCompleted = true; other.completedAt = day
            default: other.trashID = id; other.trashMetadataData = Data([1, 2])
            }
            try writer.save()
            store.readAgain()
            store.setContent(task, attributed: NSAttributedString(string: "Call the plumber"))
            try store.persistChanges()
            let reader = ModelContext(container)
            let saved = try reader.fetch(request).first!
            check(saved.text == "Call the plumber", "The title typed here survives an imported \(change)")
            switch change {
            case "note": check(saved.note == "Monday", "The imported note survives typing")
            case "date": check(saved.dueDate == day && saved.includesTime, "The imported time survives typing")
            case "done": check(saved.isCompleted && saved.completedAt == day, "The imported completion survives typing")
            default: check(saved.trashID == id && saved.trashMetadataData == Data([1, 2]), "Typing leaves the task in Trash")
            }
        }
        // The editor can move on to a second title before either is saved.
        let first = store.appendBlock(kind: .task, text: "First", to: document)
        let task = store.appendBlock(kind: .task, text: "Before", to: document)
        store.save()
        let id = task.id
        let firstID = first.id
        store.setText("First edit", for: first)
        store.setText("After", for: task)
        let writer = ModelContext(container)
        let other = try writer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first!
        other.note = "Imported"
        let otherFirst = try writer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == firstID })).first!
        otherFirst.deadline = day
        try writer.save()
        store.readAgain()
        task.isFlagged = true
        first.note = "Also changed here"
        try store.persistChanges()
        let reader = ModelContext(container)
        let saved = try reader.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first!
        let savedFirst = try reader.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == firstID })).first!
        check(savedFirst.text == "First edit" && savedFirst.note == "Also changed here" && savedFirst.deadline == day,
              "A pending title and note on the first task keep an imported deadline")
        check(saved.text == "After" && saved.isFlagged && saved.note == "Imported",
              "A pending title and flag on the second task keep an imported note")

        // A failed save may have brought an imported note into the live
        // model. On retry it still belongs to the other writer.
        var failOnce = true
        let retry = Store(context: ModelContext(container)) { context in
            if failOnce { failOnce = false; throw CocoaError(.fileWriteUnknown) }
            try context.save()
        }
        retry.savesWhileTyping = true
        let request = FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })
        let pending = try retry.context.fetch(request).first!
        retry.setPlainText(pending, "Retry")
        let remote = ModelContext(container)
        let imported = try remote.fetch(request).first!
        imported.note = "First import"
        try remote.save()
        retry.save()
        check(retry.persistenceError != nil && pending.note == "First import", "The failed save has seen the first import")
        imported.note = "Newer import"
        try remote.save()
        try retry.persistChanges()
        let readback = ModelContext(container)
        let retried = try readback.fetch(request).first!
        check(retried.text == "Retry" && retried.note == "Newer import", "Retry keeps the newest import and the typed title")
    }

    @MainActor static func validateRemoteDrafts() {
        let trim: (String) -> String = { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var draft = SyncedTextDraft()
        draft.reset(to: "Original title")
        draft.receive("Remote title")
        check(draft.value == "Remote title" && draft.editedValue(normalize: trim) == nil, "An untouched title draft follows a remote update without writing it back")
        draft.value = "Local edit"
        draft.receive("Newer remote title")
        check(draft.value == "Local edit" && draft.editedValue(normalize: trim) == "Local edit", "Incoming changes do not discard a dirty title draft")
        draft.value = draft.original
        check(draft.editedValue(normalize: trim) == nil, "Reverting a draft to its baseline cannot overwrite a newer remote title on blur")
        draft.reset(to: "Newer remote title")
        draft.value += "  "
        check(draft.editedValue(normalize: trim) == nil, "Whitespace-only draft changes cannot overwrite a remote title")
        draft.reset(to: "Label")
        draft.value = "#Label"
        check(draft.editedValue(normalize: TaskLabel.normalize) == nil, "Labels compare drafts using their own normalization")
        draft.value = "#Renamed"
        check(draft.editedValue(normalize: TaskLabel.normalize) == "Renamed", "Real label edits still commit normalized names")
        draft.reset(to: "Renamed")
        draft.receive("Remote after submit")
        check(draft.value == "Remote after submit" && draft.editedValue(normalize: trim) == nil, "Submitting a draft resets its baseline for subsequent remote updates")
    }

    @MainActor static func validateDownloadedMedia(store: Store, list: TaskList, task: Block, image: Block, attachment: Attachment, folder: URL) throws {
        let imageBytes = image.mediaData!
        let fileBytes = attachment.contentData!
        let imageID = image.id, taskID = task.id
        MediaStore.shared.delete(filename: image.mediaFilename!)
        MediaStore.shared.delete(filename: attachment.filename)
        check(MediaStore.shared.fileContents(filename: attachment.filename) == nil, "Downloaded fixture has no local attachment cache")
        check(MediaStore.shared.image(named: image.mediaFilename!, data: image.mediaData) != nil, "Downloaded image renders directly from synced bytes")
        let openedURL = try attachment.fileURL()
        let openedBytes = try Data(contentsOf: openedURL)
        check(openedBytes == fileBytes, "Opening a downloaded attachment recreates exact bytes")
        let duplicate = store.duplicateList(list)
        let clonedImage = store.blocks(inList: duplicate.id).first { $0.kind == .image }!
        check(clonedImage.mediaData == imageBytes && clonedImage.mediaFilename != image.mediaFilename, "Duplicate preserves synced image bytes with independent file ownership")
        let clonedTask = store.blocks(inList: duplicate.id).first(where: \.isTask)!
        check(store.attachments(for: clonedTask.id).first?.contentData == fileBytes, "Duplicate preserves synced attachment bytes")
        let destination = folder.appendingPathComponent("Downloaded.md")
        try MarkdownExporter.write(list: list, store: store, to: destination)
        let markdown = try String(contentsOf: destination, encoding: .utf8)
        check(markdown.contains("Downloaded.assets/") && !markdown.contains("file:///"), "Downloaded media exports as a portable package")
        let assetFolder = folder.appendingPathComponent("Downloaded.assets", isDirectory: true)
        let exportedBytes = try Data(contentsOf: assetFolder.appendingPathComponent("Original document.bin"))
        check(exportedBytes == fileBytes, "Portable export includes the full downloaded attachment")

        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        store.undoableEditorEdit(in: list.id, name: "Delete synced task", undoManager: undo) { store.deleteBlock(task) }
        undo.endUndoGrouping()
        undo.undo()
        check(store.block(id: imageID)?.mediaData == imageBytes, "Undo restores synced image bytes")
        check(store.attachments(for: taskID).first?.contentData == fileBytes, "Undo restores synced attachment bytes")

        let missing = Attachment(blockID: taskID, filename: "missing.bin", displayName: "Missing", contentType: "application/octet-stream", byteCount: 1)
        store.context.insert(missing)
        store.prepareForSync()
        check(store.syncPreparationError?.contains("1 file(s)") == true && missing.contentData == nil, "Missing legacy files surface an error, not empty uploaded data")
        try MediaStore.shared.restoreFile(Data([1]), filename: missing.filename)
        store.prepareForSync()
        check(store.syncPreparationError == nil && missing.contentData == Data([1]), "Backfill can be retried after a missing file is restored")
        let source = folder.appendingPathComponent("new-import.txt")
        try Data("new imported content".utf8).write(to: source)
        let imported = try MediaStore.shared.importFile(at: source)
        check(imported.data == Data("new imported content".utf8) && imported.byteCount == imported.data.count, "New imports carry the exact bytes needed for immediate sync")
        do {
            _ = try MediaStore.shared.materialize(filename: "../outside.bin", data: Data([1]))
            check(false, "Path traversal must not materialize a cloud asset")
        } catch let error as CocoaError where error.code == .fileReadInvalidFileName {}
    }

    @MainActor static func validateUnreadableStore(in folder: URL) throws {
        let broken = folder.appendingPathComponent("Unreadable.store")
        let sentinel = Data("not a SQLite database".utf8)
        try sentinel.write(to: broken)
        do {
            _ = try AppPersistence.open(at: broken, iCloudUnavailableReason: "Offline fixture")
            check(false, "An unreadable store must not produce a success-shaped fallback")
        } catch {
            let preserved = try Data(contentsOf: broken)
            check(preserved == sentinel, "Unreadable store remains intact and startup throws")
        }
    }

    @MainActor static func validateState() {
        let delegate = OpenlistApplicationDelegate()
        var launched = false
        delegate.onDidLaunch = { launched = true }
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        check(launched, "App launch starts initialization without relying on a main-window task")
        var state = ICloudSyncState()
        check(state.isEnabled && state.account == .checking, "Default initialization enables account checking")
        let localOnly = ICloudSyncState(unavailableReason: "Offline fixture")
        check(!localOnly.isEnabled && localOnly.title == "Local only" && localOnly.detail == "Offline fixture", "Explicit initialization preserves the local-only reason across supported toolchains")
        state.account = .available
        check(state.title == "iCloud available" && state.lastUpload == nil, "Account availability alone is not reported as a successful sync")
        let upload = UUID(), download = UUID()
        state.begin(.upload, id: upload)
        state.begin(.download, id: download)
        state.finish(.download, id: download, at: Date(timeIntervalSince1970: 1), error: nil)
        check(state.title == "Syncing with iCloud" && state.lastUpload == nil, "A download does not complete a pending upload")
        state.finish(.upload, id: upload, at: Date(timeIntervalSince1970: 2), error: "iCloud storage is full")
        state.finish(.download, id: UUID(), at: Date(timeIntervalSince1970: 3), error: nil)
        check(state.hasProblem && state.detail.contains("storage is full") && state.lastUpload == nil, "An unrelated successful download cannot hide an upload failure")
        state.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 4), error: nil)
        check(!state.hasProblem && state.lastUpload == Date(timeIntervalSince1970: 4), "A successful upload clears its own failure")
        state.begin(.upload, id: upload)
        check(state.activeOperations.isEmpty, "A delayed duplicate start cannot make a finished operation look active")
        state.accountChanged()
        check(state.lastUpload == nil && state.lastDownload == nil && state.account == .checking, "Switching Apple Accounts clears the previous account's transfer status")
        state.account = .signedOut
        check(state.hasProblem && state.detail.contains("Local changes are kept"), "Signed-out state explains local preservation")
        state.unavailableReason = "Review fixture"
        state.finish(.upload, id: UUID(), at: .now, error: nil)
        check(state.title == "Local only" && state.lastUpload == nil, "Disabled sync cannot report cloud activity")
        let quota = NSError(domain: CKErrorDomain, code: CKError.Code.quotaExceeded.rawValue)
        let partial = NSError(domain: CKErrorDomain, code: CKError.Code.partialFailure.rawValue, userInfo: [
            CKPartialErrorsByItemIDKey: ["fixture": quota]
        ])
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134060, userInfo: ["encounteredErrors": [partial]])
        check(ICloudError.message(for: wrapped).contains("storage is full"), "Nested CloudKit quota errors have an actionable message")
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        check(ICloudError.message(for: offline).contains("retry automatically"), "Network timeouts explain automatic retry")
        let unauthorized = NSError(domain: CKErrorDomain, code: CKError.Code.missingEntitlement.rawValue)
        check(ICloudError.message(for: unauthorized).contains("signing profile"), "Missing capabilities explain the signing requirement")
        let busy = NSError(domain: CKErrorDomain, code: CKError.Code.partialFailure.rawValue, userInfo: [
            CKPartialErrorsByItemIDKey: ["fixture": NSError(domain: CKErrorDomain, code: CKError.Code.zoneBusy.rawValue)]
        ])
        let unreachable = NSError(domain: CKErrorDomain, code: CKError.Code.networkUnavailable.rawValue)
        check(ICloudError.isTransient(offline) && ICloudError.isTransient(busy) && ICloudError.isTransient(unreachable),
              "Being offline, or iCloud being busy, is retried by CloudKit rather than reported")
        check(!ICloudError.isTransient(wrapped) && !ICloudError.isTransient(unauthorized),
              "A full iCloud or a build without the capability still needs attention")
        var waiting = ICloudSyncState()
        waiting.account = .available
        waiting.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 5), error: nil)
        waiting.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 6), error: ICloudError.message(for: unreachable), isTransient: true)
        check(!waiting.hasProblem && waiting.title == "iCloud available" && waiting.lastUpload == Date(timeIntervalSince1970: 5),
              "An upload that failed offline raises no warning and isn't counted as a transfer")
        waiting.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 7), error: "iCloud storage is full")
        waiting.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 8), error: ICloudError.message(for: busy), isTransient: true)
        check(waiting.hasProblem && waiting.detail.contains("storage is full"), "A later attempt that failed only for now leaves a real failure reported")
        check(ICloudError.isNetwork(unreachable) && ICloudError.isNetwork(offline) && !ICloudError.isNetwork(busy)
              && !ICloudError.isNetwork(wrapped), "Only a missing network counts as offline, not a busy or full iCloud")
        var away = ICloudSyncState()
        away.account = .available
        check(!away.isOffline, "With a network, sync isn't offline")
        away.isNetworkReachable = false
        check(away.isOffline && away.title == "Offline" && away.detail == ICloudSyncState.offlineLine && !away.hasProblem,
              "With no network path, sync is Offline, said as the quiet line, not as a problem")
        away.isNetworkReachable = true
        away.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 9), error: ICloudError.message(for: unreachable),
                    isTransient: true, isNetwork: true)
        check(away.isOffline && !away.hasProblem, "A transfer that failed for want of the network is offline, though the path is up")
        away.finish(.download, id: UUID(), at: Date(timeIntervalSince1970: 10), error: nil)
        check(!away.isOffline, "A transfer that goes through is back online")
        away.isNetworkReachable = false
        away.account = .signedOut
        check(!away.isOffline && away.hasProblem, "Signed out is a problem of its own, not offline")
        check(!ICloudSyncState(unavailableReason: "Local").isOffline, "A library that doesn't sync is never offline")
        let cancelled = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        let badResponse = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse)
        let lost = NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost)
        check(!ICloudError.isNetwork(cancelled) && !ICloudError.isNetwork(badResponse) && ICloudError.isNetwork(lost),
              "Only a lost or missing connection is offline, not a cancelled request or a bad response")
        var back = ICloudSyncState()
        back.account = .available
        back.finish(.upload, id: UUID(), at: Date(timeIntervalSince1970: 11), error: ICloudError.message(for: unreachable),
                    isTransient: true, isNetwork: true)
        back.isNetworkReachable = false
        back.networkRecovered()
        check(back.isOffline, "Without a path, iCloud answering doesn't make it online")
        back.isNetworkReachable = true
        back.networkRecovered()
        check(!back.isOffline, "With a path and iCloud answering, it's online before a transfer goes through")
    }

    @MainActor static func validateOfflineDebounce() async throws {
        let monitor = ICloudSyncMonitor(unavailableReason: nil, watchesNetwork: false)
        monitor.offlineDelay = .milliseconds(300)
        monitor.state.account = .available
        monitor.state.isNetworkReachable = false
        check(!monitor.isOffline, "Offline doesn't show the moment the path goes")
        monitor.state.isNetworkReachable = true
        try await Task.sleep(for: .milliseconds(500))
        check(!monitor.isOffline, "A blip shorter than the delay never shows")
        monitor.state.isNetworkReachable = false
        let deadline = ContinuousClock.now + .seconds(3)
        while !monitor.isOffline, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        check(monitor.isOffline, "Offline for longer than the delay shows")
        monitor.state.isNetworkReachable = true
        check(!monitor.isOffline, "Back online goes at once")
    }

    @MainActor static func validateConcurrentTreeChanges() {
        let first = Block(kind: .task, text: "First concurrent move")
        first.id = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let second = Block(kind: .task, text: "Second concurrent move")
        second.id = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        first.parentID = second.id
        second.parentID = first.id
        check(BlockTree.flatten([second, first]).map(\.id) == [first.id, second.id], "Concurrent cyclic moves remain visible in deterministic order")
        check(BlockTree.flatten([first, second]).map(\.id) == [first.id, second.id], "Cycle projection is independent of import order")
        check(BlockTree.descendants(of: first.id, in: [first, second]).map(\.id) == [second.id], "Cyclic imports cannot make descendant traversal loop")
        let cyclicIndex = BlockTree.childIndex(of: [first, second])
        check(cyclicIndex[nil]?.map(\.id) == [first.id] && cyclicIndex[first.id]?.map(\.id) == [second.id] && cyclicIndex[second.id] == nil,
              "Cyclic imports index as one tree, so counting task progress cannot recurse forever")
        check(first.parentID == second.id && second.parentID == first.id, "Cycle projection never rewrites synced parent fields")
        let delayedParent = Block(kind: .paragraph, text: "Arrives later")
        let child = Block(kind: .task, text: "Already downloaded", parentID: delayedParent.id)
        check(BlockTree.flatten([child]).map(\.id) == [child.id], "A child stays visible while its parent is missing")
        check(BlockTree.flatten([child, delayedParent]).map(\.id) == [delayedParent.id, child.id], "A later parent restores the intended outline without rewriting data")
        first.parentID = nil
        second.parentID = nil
        first.createdAt = .distantPast
        second.createdAt = .distantPast
        check(BlockTree.children(of: nil, in: [second, first]).map(\.id) == [first.id, second.id], "Equal ordering positions and timestamps have a stable UUID tiebreaker")
    }

    @MainActor static func validateDiagnosticCheckpoints(in folder: URL) async throws {
        let url = folder.appendingPathComponent("DiagnosticCheckpoints.json")
        let checkpoints = try CloudSyncCheckpoints(at: url)
        var imports = 0
        try await checkpoints.perform("verify:imported") { imports += 1 }
        let resumed = try CloudSyncCheckpoints(at: url)
        try await resumed.perform("verify:imported") { imports += 1 }
        check(imports == 1 && resumed.contains("verify:imported"), "A resumed diagnostic skips the durably verified import before retrying deletion")
        do {
            try await resumed.perform("verify:deleted") { throw CocoaError(.fileReadUnknown) }
            check(false, "A failed diagnostic operation must remain retryable")
        } catch {
            check(!resumed.contains("verify:deleted"), "A failed deletion cannot be checkpointed as complete")
        }
        let retried = try CloudSyncCheckpoints(at: url)
        var deletions = 0
        try await retried.perform("verify:deleted") { deletions += 1 }
        let finished = try CloudSyncCheckpoints(at: url)
        check(deletions == 1 && finished.contains("verify:imported") && finished.contains("verify:deleted"), "Successful retry retains both verified stages across process-style reloads")

        let blockedParent = folder.appendingPathComponent("NotADirectory")
        try Data([0]).write(to: blockedParent)
        let unwritable = try CloudSyncCheckpoints(at: blockedParent.appendingPathComponent("Checkpoint.json"))
        do {
            try unwritable.record("complete")
            check(false, "Checkpoint persistence failure must not report completion")
        } catch {
            check(!unwritable.contains("complete"), "An unwritten checkpoint never becomes success-shaped in memory")
        }
        try Data("invalid JSON".utf8).write(to: url)
        do {
            _ = try CloudSyncCheckpoints(at: url)
            check(false, "A corrupt checkpoint must not restart a destructive diagnostic silently")
        } catch is DecodingError {}
    }

    @MainActor static func validateRemoteNotification(store: Store) async throws {
        let task = store.appendBlock(kind: .task, text: "Remote reminder fixture", to: .init(listID: store.inboxList()!.id))
        let taskID = task.id
        task.includesTime = true
        task.dueDate = .now.addingTimeInterval(3600)
        store.save()
        store.refreshAllReminders()
        check(NotificationService.shared.scheduled.contains(taskID), "Fixture reminder is scheduled before a remote completion")
        let publisher = WidgetSnapshotPublisher(store: store)
        let before = publisher.buildSnapshot()
        let imported = ModelContext(store.context.container)
        let importedTask = try imported.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == taskID })).first!
        importedTask.isCompleted = true
        importedTask.completedAt = .now
        try imported.save()
        let monitor = ICloudSyncMonitor(unavailableReason: nil)
        var refreshes = 0
        var snapshot: WidgetSnapshot?
        // The app plans the calendar and counts the menu bar's ring from here.
        var announced = 0
        store.onDidSave = { announced += 1 }
        defer { store.onDidSave = nil }
        monitor.onRemoteChange = { _ in
            store.context.processPendingChanges()
            store.prepareForSync()
            snapshot = publisher.buildSnapshot()
            refreshes += 1
        }
        NotificationCenter.default.post(name: .NSPersistentStoreRemoteChange, object: nil)
        NotificationCenter.default.post(name: .NSPersistentStoreRemoteChange, object: nil)
        try await Task.sleep(for: .milliseconds(900))
        check(refreshes == 1, "Remote-store notifications trigger one coalesced refresh")
        check(store.block(id: taskID)?.isCompleted == true, "Remote completion is visible to the primary store")
        check(!NotificationService.shared.scheduled.contains(taskID), "Remote completion cancels an already scheduled local reminder")
        check(announced == 1, "…and the plan and the menu bar hear of it, with nothing to save")
        check(snapshot?.totalOpenCount == before.totalOpenCount - 1, "Remote completion refreshes the widget's open task count")
        check(!NotificationService.shared.scheduled.isEmpty, "Imported task reminders are rebuilt")
        let disabled = ICloudSyncMonitor(unavailableReason: "Review fixture")
        var disabledRefreshes = 0
        disabled.onRemoteChange = { _ in disabledRefreshes += 1 }
        NotificationCenter.default.post(name: .NSPersistentStoreRemoteChange, object: nil)
        try await Task.sleep(for: .milliseconds(900))
        check(disabledRefreshes == 0, "Isolated review mode ignores cloud notifications")
        if let task = store.block(id: taskID) { store.deleteBlock(task) }
    }

    /// Sync refreshes after another writer's change. Core Data announces the
    /// Store's own saves too, and they, CloudKit's notes on an upload and
    /// coming to the front are no news.
    @MainActor static func validateOutsideWrites(in folder: URL) async throws {
        let url = folder.appendingPathComponent("OutsideWrites.store")
        let container = try AppPersistence.open(at: url, iCloudUnavailableReason: "Offline fixture").container
        let store = Store(context: container.mainContext)
        let outside = OutsideWrites(apartFrom: store.context)
        store.bootstrap()
        let inbox = store.inboxList()!
        let importAuthor = "NSCloudKitMirroringDelegate.import"
        func save(_ text: String) {
            inbox.summary = text
            store.save()
        }
        func write(as author: String?) throws {
            let writer = ModelContext(container)
            writer.author = author
            writer.insert(Block(kind: .task, text: "Written elsewhere"))
            try writer.save()
        }
        /// A look once sync's pause has passed.
        func arrived() -> Bool { outside.arrived(now: .now.addingTimeInterval(ICloudSyncMonitor.pause)) }
        check(arrived(), "The first look has nothing to go by, so the app refreshes")
        save("Written here")
        check(!arrived(), "The Store's own save is no news")
        check(!arrived(), "Nor is nothing at all")
        for author in [importAuthor, "NSCloudKitMirroringDelegate.setup", "NSCloudKitMirroringDelegate.reset", "openlist.1", nil] {
            try write(as: author)
            save("After \(author ?? "it")")
            check(arrived(), "A write by \(author ?? "a context with no name") is news, an own save after it or not")
            check(!arrived(), "…once")
        }
        // Asked as of before the write, so a stalled runner can't make it old.
        let before = Date.now
        try write(as: importAuthor)
        check(outside.arrived(now: before) && arrived() && !arrived(), "A write too new to have been announced is read again when it is")
        for author in ["NSCloudKitMirroringDelegate.export", "NSCloudKitMirroringDelegate.event"] {
            try write(as: author)
            check(!arrived(), "CloudKit's notes on an upload (\(author)) are no news")
        }
        for line in 1..<OutsideWrites.limit { save("Line \(line)") }
        check(!arrived(), "A long run of own saves is no news")
        for line in 2..<OutsideWrites.limit { save("Line \(line)") }
        try write(as: importAuthor)
        check(arrived(), "An import at the end of one is found")
        for line in 0..<OutsideWrites.limit { save("Line \(line)") }
        check(arrived(), "A run longer than a look reads is a refresh rather than a guess")

        // What sync hears, from Core Data's own notifications.
        let monitor = ICloudSyncMonitor(unavailableReason: nil, watchesNetwork: false)
        monitor.hasNews = { outside.arrived() || store.awaitsRefresh }
        var answers: [Bool] = []
        monitor.onRemoteChange = { answers.append($0) }
        func hears(_ change: () throws -> Void) async throws -> Bool? {
            answers = []
            try change()
            for _ in 0..<1000 where answers.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            return answers.first
        }
        func comeToTheFront() { NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil) }
        let own = try await hears { save("With sync on") }
        check(own == false, "Core Data announces an own save, and sync has no news")
        let imported = try await hears { try write(as: importAuthor) }
        check(imported == true, "It announces an import, and sync has news")
        let front = try await hears { comeToTheFront() }
        check(front == false, "Coming to the front with nothing new is no news on the Mac")
        let held = store.appendBlock(kind: .paragraph, text: "Before", to: DocumentContext(listID: inbox.id))
        store.save()
        let unread = OutsideWrites(apartFrom: store.context, pause: 0)
        _ = unread.arrived()
        monitor.onImported = { if unread.arrived() { store.readAgain() } }
        let id = held.id
        let writer = ModelContext(container)
        let line = try writer.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })).first!
        line.text = "Away"
        try writer.save()
        // Come back on the same turn, before any queued notification.
        check(held.text == "Before", "The writer has changed a line still held here")
        comeToTheFront()
        check(held.text == "Away", "Coming back reads a held line even without a remote-change notification")
        monitor.catchesUpInFront = true
        let suspended = try await hears { comeToTheFront() }
        check(suspended == true, "On iPhone and iPad, whose app was suspended meanwhile, it is")
        monitor.catchesUpInFront = false
        store.persistenceError = "Your latest changes could not be saved."
        let failed = try await hears { comeToTheFront() }
        check(failed == true, "A save that failed is tried again as the app comes to the front")
        store.persistenceError = nil

        // A history that can't be read, then one pruned past the last look.
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        func rename(_ table: String, to name: String) -> Bool {
            sqlite3_exec(database, "ALTER TABLE \(table) RENAME TO \(name)", nil, nil, nil) == SQLITE_OK
        }
        check(sqlite3_open(url.path, &database) == SQLITE_OK && rename("ATRANSACTION", to: "HIDDEN"), "The fixture's history is out of reach")
        check(arrived(), "A history that can't be read can't say, so the app refreshes")
        check(rename("HIDDEN", to: "ATRANSACTION"), "The history is back")
        save("With its history back")
        check(!arrived(), "…and a look reads on from where the last one ended")
        let pruner = ModelContext(container)
        let last = try pruner.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).last!.token
        try pruner.deleteHistory(HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.token <= last }))
        save("After pruning")
        check(arrived(), "A look from before the history was pruned can't say, so the app refreshes")
        save("After that")
        check(!arrived(), "…and looks on from there")
    }
}
