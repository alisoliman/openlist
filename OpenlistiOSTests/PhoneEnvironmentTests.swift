//
//  PhoneEnvironmentTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import OpenlistiOS

/// The phone repeats the Mac's launch and sync steps: these are what keep
/// two devices' libraries convergent.
@MainActor
struct PhoneEnvironmentTests {
    @Test func bootstrapRunsOnceFromEitherTrigger() throws {
        let phone = try TestPhone(seeded: true, bootstrap: false)
        #expect(!phone.env.hasBootstrapped)
        // didFinishLaunching, then the first scene's task.
        phone.env.bootstrap()
        let blocks = try phone.container.mainContext.fetchCount(FetchDescriptor<Block>())
        let lists = phone.store.allLists(includeArchived: true).count
        phone.env.bootstrap()
        #expect(phone.env.hasBootstrapped)
        #expect(try phone.container.mainContext.fetchCount(FetchDescriptor<Block>()) == blocks)
        #expect(phone.store.allLists(includeArchived: true).count == lists)
        #expect(phone.store.allLists(includeArchived: true).filter(\.isSystemInbox).count == 1)
        #expect(phone.navigator.inboxListID == phone.store.inboxList()?.id)
    }

    /// What the share extension leaves in the App Group is filed as typed
    /// capture files it, once, with one Undo for all; an older share's link,
    /// kept as its note, is where it came from.
    @Test func sharesAreFiledIntoTheInboxOnce() throws {
        let phone = try TestPhone(seeded: true)
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("SharedCaptures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: container) }
        try SharedCaptures.append([SharedCapture(text: "Read the ryokan guide", note: "https://example.com/ryokan")],
                                  container: container)
        try SharedCaptures.append([SharedCapture(text: "Pack the rail pass @Weekend in Kyoto #travel"),
                                   SharedCapture(text: "", note: "https://example.com/onsen")], container: container)
        let inbox = try #require(phone.store.inboxList())
        let before = phone.store.blocks(inList: inbox.id).count
        phone.env.takeSharedCaptures(container: container)
        let guide = try #require(phone.task("Read the ryokan guide"))
        #expect(guide.listID == inbox.id && guide.note.isEmpty, "The link is where it came from, not a note too")
        #expect(guide.source?.kind == .shareSheet && guide.source?.url?.absoluteString == "https://example.com/ryokan",
                "A share keeps where it came from, its link read from an older share's note")
        let pass = try #require(phone.task("Pack the rail pass"))
        #expect(pass.listID == phone.list("Weekend in Kyoto")?.id && phone.store.labels(for: pass).map(\.name) == ["travel"])
        #expect(phone.task("https://example.com/onsen")?.listID == inbox.id, "A link alone goes by its address")
        #expect(phone.store.blocks(inList: inbox.id).count == before + 2)
        #expect(SharedCaptures.pending(container: container).isEmpty, "Each share is filed once")
        phone.env.takeSharedCaptures(container: container)
        #expect(phone.store.blocks(inList: inbox.id).count == before + 2)
        phone.env.actions.undoLatest()
        #expect(phone.task("Read the ryokan guide") == nil && phone.task("Pack the rail pass") == nil, "One Undo takes them all back")
    }

    /// PhoneNotify: a held reminder's Done and snoozes act on the task it
    /// was about, each with Undo, and leave a repeating task's next
    /// occurrence alone.
    @Test func reminderButtonsActOnTheirTask() async throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let now = TestClock.mockupNow
        let ten = try #require(calendar.date(bySettingHour: 10, minute: 0, second: 0, of: now))
        let task = try #require(phone.store.allLists().flatMap { phone.store.blocks(inList: $0.id) }
            .first { $0.isTask && !$0.isCompleted && $0.recurrence == nil })
        // The OS's side in memory, to read back the moment the handler returns,
        // as iOS may suspend a background launch then.
        let reminders = TestReminderClient(), deadlines = TestDeadlineClient()
        phone.store.notifications = NotificationService(
            reminders: ReminderRecovery(client: reminders, now: { now }),
            deadlines: DeadlineNotices(client: deadlines, defaults: phone.defaults, now: { now }))
        task.dueDate = ten
        task.includesTime = true
        task.reminderAt = nil
        task.deadline = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now))
        phone.store.save()
        func response(_ action: TaskNotificationAction, occurrence: UUID? = nil) -> TaskNotificationResponse {
            TaskNotificationResponse(kind: .action(action), taskID: task.id, occurrenceID: occurrence ?? task.occurrenceID,
                                     remindedAt: ten)
        }
        await phone.env.handleTaskNotification(response(.inOneHour))
        let minute = try #require(calendar.dateInterval(of: .minute, for: now)?.start)
        #expect(task.reminderAt == minute.addingTimeInterval(3_600) && task.dueDate == ten,
                "In 1 hour moves the reminder an hour on; the task keeps its time")
        #expect(reminders.requests[task.id]?.date == minute.addingTimeInterval(3_600),
                "the snoozed reminder is with the OS by the time the handler returns")
        phone.env.actions.undoLatest()
        #expect(task.reminderAt == nil, "Undo takes the snooze back")
        await phone.env.handleTaskNotification(response(.tomorrow))
        #expect(task.dueDate == calendar.date(byAdding: .day, value: 1, to: ten) && task.reminderAt == nil,
                "Tomorrow plans the task for tomorrow at the same time, which reminds")
        await phone.env.handleTaskNotification(response(.done, occurrence: UUID()))
        #expect(!task.isCompleted, "a button on an occurrence that has moved on leaves the task alone")
        // The fixture's other deadlines have notices of their own.
        let notice = "\(DeadlineNotice.prefix)\(task.id.uuidString)"
        #expect(deadlines.notices[notice] != nil, "(its deadline's notice set)")
        await phone.env.handleTaskNotification(response(.done))
        #expect(task.isCompleted, "Done completes it at once")
        #expect(deadlines.notices[notice] == nil && reminders.requests[task.id] == nil,
                "and its deadline notice and reminder are gone from the OS by the time the handler returns")
        #expect(NotificationService.categories.map(\.identifier).sorted()
                == [TaskNotificationCategory.deadline, TaskNotificationCategory.reminder, TaskNotificationCategory.eveningReminder].sorted(),
                "the iPhone registers only the task categories: planned work's nudges are the Mac's")
        #expect(NotificationService.categories.first { $0.identifier == TaskNotificationCategory.reminder }?.actions.map(\.title)
                == ["Done", "In 1 hour", "This evening", "Tomorrow"], "held, a reminder offers Done and the three snoozes")
    }

    @Test func seedsOnlyAnEmptyLibraryOnce() throws {
        let phone = try TestPhone(seeded: true)
        #expect(phone.env.settings.hasSeededSampleData)
        #expect(phone.list("Weekend in Kyoto") != nil)

        // A second launch of the same session finds content and seeds nothing.
        let again = PhoneEnvironment(context: phone.container.mainContext, sync: ICloudSyncMonitor(unavailableReason: "Tests"),
                                     libraryID: UUID(), settings: AppSettings(defaults: TestDefaults.make()),
                                     clock: TestClock.mockup, platform: .inert, calendarDefaults: TestDefaults.make())
        again.bootstrap()
        #expect(phone.store.allLists().filter { $0.title == "Weekend in Kyoto" }.count == 1)
    }

    @Test func anUnseededLibraryStaysEmpty() throws {
        let phone = try TestPhone(seeded: false)
        #expect(phone.store.allLists().filter { !$0.isSystemInbox }.isEmpty)
        #expect(try phone.savedTaskCount() == 0)
    }

    /// Sample data only ever goes into an isolated review session's empty
    /// library with iCloud off: anywhere else it would sync a copy up from
    /// every device.
    @Test func theFixtureNeedsAnEmptyLocalReviewLibrary() throws {
        // Held for the whole test: the store's context dies with its container.
        let library = try TestLibrary()
        func allowed(sync: Bool = false, session: String? = "Review", seeded: Bool = false) -> Bool {
            PhoneEnvironment.mayReceiveFixture(library.store, syncEnabled: sync, reviewSession: session, hasSeeded: seeded)
        }
        #expect(allowed())
        #expect(!allowed(sync: true))
        #expect(!allowed(session: nil))
        #expect(!allowed(seeded: true))

        let list = library.store.createList(title: "Groceries", icon: "🥕")
        #expect(!allowed())
        #expect(library.store.trashList(list))
        let inbox = try #require(library.store.inboxList())
        library.store.appendBlock(kind: .task, text: "Milk", to: DocumentContext(listID: inbox.id))
        library.store.save()
        #expect(!allowed())
    }

    /// Another device's Inbox arrives in an import: the older one wins, the
    /// phone's becomes an alias, and what was captured into it moves over.
    @Test func remoteChangeMergesASecondInbox() throws {
        let phone = try TestPhone()
        let store = phone.store
        let phoneInbox = try #require(store.inboxList())
        let capture = store.appendBlock(kind: .task, text: "Captured on the phone", to: DocumentContext(listID: phoneInbox.id))
        store.save()

        let macInbox = TaskList(title: "Inbox", icon: "📥", accent: .blue, isSystemInbox: true)
        macInbox.createdAt = phoneInbox.createdAt.addingTimeInterval(-86_400)
        macInbox.sortIndex = -1_000_000
        store.context.insert(macInbox)
        try store.context.save()
        #expect(store.allLists(includeArchived: true).filter { $0.isSystemInbox && $0.mergedIntoID == nil }.count == 2)

        phone.env.refreshAfterRemoteChange()

        let visible = store.allLists(includeArchived: true).filter { $0.isSystemInbox && $0.mergedIntoID == nil }
        #expect(visible.map(\.id) == [macInbox.id])
        #expect(phoneInbox.mergedIntoID == macInbox.id)
        #expect(store.inboxList()?.id == macInbox.id)
        #expect(phone.navigator.inboxListID == macInbox.id)
        #expect(capture.listID == macInbox.id)
        #expect(phone.env.remoteChangeCount == 1)
    }

    /// An iCloud account change can empty the local mirror, Inbox included;
    /// only bootstrap makes one, so the next merge runs it again.
    @Test func remoteChangeRestoresAPurgedInbox() throws {
        let phone = try TestPhone()
        let store = phone.store
        let inbox = try #require(store.inboxList())
        let section = try #require(store.defaultSection())
        let purgedID = inbox.id
        store.context.delete(inbox)
        store.context.delete(section)
        try store.context.save()
        #expect(store.inboxList() == nil)

        phone.env.refreshAfterRemoteChange()

        let restored = try #require(store.inboxList())
        #expect(restored.id != purgedID)
        #expect(store.defaultSection() != nil)
        #expect(phone.navigator.inboxListID == restored.id)
        #expect(store.allLists(includeArchived: true).filter(\.isSystemInbox).count == 1)
    }

    /// With iCloud off there is nothing for CloudKit's pushes to wake.
    @Test func aLocalLibraryNeverRegistersForPushes() throws {
        let recorder = RecordingPlatform()
        let phone = try TestPhone(platform: recorder.platform)
        #expect(phone.env.hasBootstrapped)
        #expect(!phone.env.sync.state.isEnabled)
        #expect(recorder.pushRegistrations == 0)
    }

    @Test func remoteChangeIsIgnoredBeforeBootstrap() throws {
        let phone = try TestPhone(bootstrap: false)
        phone.env.refreshAfterRemoteChange()
        #expect(phone.env.remoteChangeCount == 0)
    }

    /// A task trashed on the Mac leaves the stack it was open on.
    @Test func remoteChangeClosesScreensOnSomethingGone() throws {
        let phone = try TestPhone(seeded: true)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        let task = try #require(phone.task("Renew passports"))
        phone.navigator.show(.taskDetail(task.id), in: kyoto.id)
        #expect(phone.navigator.listsPath == [.list(kyoto.id), .taskDetail(task.id)])

        #expect(phone.store.trashBlocks([task]))
        phone.env.refreshAfterRemoteChange()
        #expect(phone.navigator.listsPath == [.list(kyoto.id)])
    }

    /// Core Data announces the phone's own saves as remote changes too. They
    /// refreshed everything as they were made, so only the screens are checked.
    @Test func anOwnSaveIsNoRemoteChange() throws {
        let phone = try TestPhone(seeded: true)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        let task = try #require(phone.task("Renew passports"))
        let page = PhoneRoute.taskDetail(task.id)
        phone.navigator.show(page, in: kyoto.id)
        // Past the Store, which closes the page of a task it takes away.
        phone.store.context.delete(task)
        try phone.store.context.save()
        #expect(phone.navigator.listsPath == [.list(kyoto.id), page])

        phone.env.refreshAfterRemoteChange(hasNews: false)

        #expect(phone.navigator.listsPath == [.list(kyoto.id)])
        #expect(phone.env.remoteChangeCount == 0)
    }

    /// Leaving the front writes what's dwelling and what's unsaved: iOS may
    /// end the app with no chance to ask.
    @Test func goingToTheBackgroundSavesEverything() async throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.complete([task])
        #expect(phone.env.actions.isClosing(task.id))
        #expect(!task.isCompleted)
        let draft = phone.store.appendBlock(kind: .task, text: "Unsaved line", to: DocumentContext(listID: task.listID!))
        #expect(phone.store.context.hasChanges)
        let saved = try phone.savedTaskCount()

        phone.env.sceneWillResignActive(toBackground: true)
        // The drain yields before its first save.
        await phone.env.backgroundSaveFinished()

        #expect(task.isCompleted)
        #expect(!phone.env.actions.isClosing(task.id))
        #expect(!phone.store.context.hasChanges)
        #expect(try phone.savedTaskCount() == saved + 1)
        #expect(draft.modelContext != nil)
        #expect(phone.env.backgroundSaveCount == 1)
        #expect(!phone.env.isActive)
    }

    /// The save runs in background time iOS lends the app, handed back once
    /// the drain is done so the app can be suspended.
    @Test func theBackgroundSaveBorrowsTimeAndGivesItBack() async throws {
        let recorder = RecordingPlatform()
        let phone = try TestPhone(seeded: true, platform: recorder.platform)
        let task = try #require(phone.task("Start Piranesi"))
        phone.store.setPriority(.low, for: task)
        phone.env.sceneWillResignActive(toBackground: true)
        #expect(recorder.backgroundTasksBegun == 1)
        await phone.env.backgroundSaveFinished()
        #expect(recorder.backgroundTasksEnded == 1)
        #expect(!phone.store.context.hasChanges)
    }

    /// Control Center or a call makes the scene inactive without leaving:
    /// what changed is saved there and then, a dwelling tick included.
    @Test func inactiveSavesWhatChanged() throws {
        let recorder = RecordingPlatform()
        let phone = try TestPhone(seeded: true, platform: recorder.platform)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.complete([task])
        let saved = try phone.savedTaskCount()
        phone.store.appendBlock(kind: .task, text: "Typed before the call", to: DocumentContext(listID: task.listID!))
        #expect(phone.store.context.hasChanges)

        phone.env.sceneWillResignActive(toBackground: false)

        #expect(task.isCompleted)
        #expect(!phone.store.context.hasChanges)
        #expect(try phone.savedTaskCount() == saved + 1)
        #expect(phone.env.backgroundSaveCount == 0)
        #expect(recorder.backgroundTasksBegun == 0)
        phone.env.sceneBecameActive()
        #expect(phone.env.isActive)
    }

    @Test func lifecycleHandlersRunAfterTheEnvironmentsOwnWork() throws {
        let phone = try TestPhone(bootstrap: false)
        var moments: [PhoneEnvironment.Lifecycle] = []
        phone.env.on(.bootstrapped) { moments.append(.bootstrapped) }
        phone.env.on(.remoteChange) { moments.append(.remoteChange) }
        phone.env.on(.becameActive) { moments.append(.becameActive) }
        phone.env.bootstrap()
        phone.env.refreshAfterRemoteChange()
        phone.env.sceneBecameActive()
        #expect(moments == [.bootstrapped, .remoteChange, .becameActive])
    }

    /// The calendar is installed before any task changes: completions and
    /// work sessions record this device's ID.
    @Test func theCalendarGivesTheStoreThisDevicesID() throws {
        let phone = try TestPhone()
        #expect(phone.store.calendarDeviceID?.isEmpty == false)
    }

    /// The fixture's session is carried on at launch rather than paused at
    /// its last heartbeat, as the Mac would.
    @Test func theFixturesWorkIsUnderWay() throws {
        let phone = try TestPhone(seeded: true)
        let session = try #require(phone.env.calendar.activeSession)
        #expect(session.title == "Draft Q3 OKRs")
        #expect(session.endedAt == nil)
    }
}
