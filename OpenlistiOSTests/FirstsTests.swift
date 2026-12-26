//
//  FirstsTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// First launch, New list, All done, Today at the largest text sizes, and
/// what the Share sheet's card hands the app.
@MainActor
struct FirstsTests {
    // MARK: First launch

    @Test func welcomesANewLibraryOnceAndNeverOneThatHoldsSomething() throws {
        let new = try TestPhone()
        #expect(new.env.showsWelcome, "A library with nothing but its Inbox is new")
        new.env.finishWelcome()
        #expect(!new.env.showsWelcome && new.env.settings.hasWelcomed)
        #expect(new.navigator.tab == .today, "Skipping hands over to Today")

        let seeded = try TestPhone(seeded: true)
        #expect(!seeded.env.showsWelcome, "The fixture's library isn't new")
        #expect(seeded.env.settings.hasWelcomed, "Nor will it be once emptied")
        #expect(PhoneEnvironment.isNewLibrary(new.store))
        _ = new.store.createList(title: "Garden")
        #expect(!PhoneEnvironment.isNewLibrary(new.store), "A list made isn't a new library")
    }

    /// Signed in to iCloud on a new device or after a reinstall, the
    /// library may be on its way: First launch waits for the first import,
    /// shows if it brings nothing, never if it brings the library, and goes
    /// if the library arrives while it's up.
    @Test func welcomeOpensTodayCaptureWithoutCreatingAnExampleTask() throws {
        let phone = try TestPhone()
        phone.env.finishWelcome(addingTask: true)
        #expect(!phone.env.showsWelcome && phone.env.settings.hasWelcomed)
        #expect(phone.navigator.tab == .today)
        guard case .capture(let request) = phone.navigator.sheet else {
            Issue.record("The first task should open in Capture")
            return
        }
        #expect(request.dueToday)
        #expect(PhoneEnvironment.isNewLibrary(phone.store))
        phone.navigator.sheet = nil
        phone.env.settleWelcome()
        #expect(!phone.env.showsWelcome)
        #expect(PhoneEnvironment.isNewLibrary(phone.store))
    }

    @Test func firstLaunchWaitsForICloudsFirstImport() throws {
        let pending = try TestPhone(bootstrap: false)
        pending.store.bootstrap()
        pending.env.settleWelcome(awaitingImport: true)
        #expect(!pending.env.showsWelcome && !pending.env.settings.hasWelcomed, "Nothing decided while the import is pending")
        pending.env.settleWelcome(awaitingImport: false)
        #expect(pending.env.showsWelcome, "The import brought nothing: a new library")

        let restored = try TestPhone(bootstrap: false)
        restored.store.bootstrap()
        restored.env.settleWelcome(awaitingImport: true)
        _ = restored.store.createList(title: "Garden")
        restored.env.settleWelcome(awaitingImport: false)
        #expect(!restored.env.showsWelcome && restored.env.settings.hasWelcomed, "The import brought the library")
        restored.env.settleWelcome(awaitingImport: false)
        #expect(!restored.env.showsWelcome, "Nor later")

        let arriving = try TestPhone()
        #expect(arriving.env.showsWelcome, "No iCloud: decided at once")
        _ = arriving.store.createList(title: "Garden")
        arriving.env.refreshAfterRemoteChange()
        #expect(!arriving.env.showsWelcome && arriving.env.settings.hasWelcomed, "The library arriving puts it away")
    }

    // MARK: New list

    @Test func newListSuggestsAColourNoListWearsAndMakesItInThePickedOne() throws {
        let phone = try TestPhone()
        #expect(NewListSheet.suggestedColour(besides: phone.store.allLists()) == .green, "As the artboard's Garden")
        let garden = try #require(phone.env.actions.createList(named: " Garden ", accent: .pink))
        #expect(garden.displayTitle == "Garden" && garden.accent == .pink)
        let lists = phone.store.allLists()
        #expect(NewListSheet.suggestedColour(besides: lists) == .green, "Pink is worn, green isn't")
        _ = phone.env.actions.createList(named: "Allotment")
        #expect(phone.list("Allotment")?.accent == .green, "Without a pick, the suggestion")
        #expect(NewListSheet.colours.count == 8 && Set(NewListSheet.colours).count == 8)

        let inside = try #require(phone.env.actions.createList(named: "Seeds", under: garden, accent: .brown))
        #expect(inside.parentListID == garden.id && inside.accent == .brown)
        phone.env.tray.performAction()
        #expect(phone.list("Seeds") == nil, "Undo takes a list just made back out")
        let inherited = try #require(phone.env.actions.createList(named: "Bulbs", under: garden))
        #expect(inherited.accent == .pink, "Without a pick, a list inside wears its parent's colour")

        // A parent in a colour that isn't one of the eight keeps it picked, first.
        #expect(NewListSheet.offeredColours(starting: .red) == [.red] + NewListSheet.colours)
        #expect(NewListSheet.offeredColours(starting: .green) == NewListSheet.colours)
    }

    // MARK: All done

    @Test func tomorrowCountsWhatTomorrowsTodayWillHold() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = TestClock.calendar
        let now = phone.env.now
        let tasks = phone.store.tasksInOutlineOrder()
        let today = TodayTasks(tasks: tasks, now: now, calendar: calendar)
        for task in today.main + today.tonight { phone.store.complete(task, now: now) }
        // The ryokan; its subtask tonight was today's.
        #expect(TodayTasks.tomorrowCount(in: phone.store.tasksInOutlineOrder(), now: now, calendar: calendar) == 1)
        #expect(TodayAllDone.tomorrowLine(1) == "Tomorrow has 1 task.")
        #expect(TodayAllDone.tomorrowLine(4) == "Tomorrow has 4 tasks.")
        #expect(TodayAllDone.tomorrowLine(0) == nil, "No line when tomorrow holds nothing")
    }

    // MARK: Largest text

    @Test func todaysRowsSayTheirListUnderTheTitleUnlessATimeSaysEnough() {
        let late = OLTrailing.due(CompactText.Due(text: "Yesterday", tone: .late, dayOffset: -1))
        let timed = OLTrailing.due(CompactText.Due(text: "16:30", tone: .today, dayOffset: 0), hasTime: true)
        let slot = OLTrailing.text("14:00", tone: .due)
        #expect(PhoneTaskRow.saysList(context: .today, trailing: nil, large: true))
        #expect(PhoneTaskRow.saysList(context: .today, trailing: late, large: true))
        #expect(PhoneTaskRow.saysList(context: .today, trailing: .deadline("Due today"), large: true))
        #expect(!PhoneTaskRow.saysList(context: .today, trailing: timed, large: true))
        #expect(!PhoneTaskRow.saysList(context: .today, trailing: slot, large: true))
        #expect(!PhoneTaskRow.saysList(context: .today, trailing: nil, large: false), "Only at the largest sizes")
        #expect(!PhoneTaskRow.saysList(context: .list, trailing: nil, large: true), "A list's page is its list")
    }

    // MARK: Share

    @Test func aSharedPageBecomesReadItsTitle() {
        #expect(SharedCapture.title(words: "", pageTitle: "Designing calm software", hasLink: true)
            == "Read: Designing calm software")
        #expect(SharedCapture.title(words: "Designing calm software", pageTitle: "Designing calm software", hasLink: true)
            == "Read: Designing calm software")
        #expect(SharedCapture.title(words: "the bit about defaults", pageTitle: "Designing calm software", hasLink: true)
            == "the bit about defaults", "Words chosen are the task")
        #expect(SharedCapture.title(words: "Buy milk", pageTitle: nil, hasLink: false) == "Buy milk")
    }

    /// A share leaves the queue only once its task is saved: one that
    /// couldn't be waits for the next time, and is filed then, once.
    @Test func aShareStaysQueuedUntilItsTaskIsSaved() throws {
        var failing = false
        let phone = try TestPhone(seeded: true, commitContext: { context in
            if failing { throw CocoaError(.fileWriteNoPermission) }
            try context.save()
        })
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("SharedCaptures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: container) }
        let share = SharedCapture(text: "Read: Designing calm software", url: URL(string: "https://essays.example.com/calm-software"))
        try SharedCaptures.append([share, SharedCapture(text: "  ")], container: container)
        failing = true
        phone.env.takeSharedCaptures(container: container)
        #expect(phone.task("Read: Designing calm software") == nil)
        #expect(SharedCaptures.pending(container: container).map(\.id) == [share.id],
                "Unsaved, it stays; one with nothing to file goes")
        failing = false
        phone.env.takeSharedCaptures(container: container)
        #expect(phone.task("Read: Designing calm software") != nil)
        #expect(SharedCaptures.pending(container: container).isEmpty, "Saved, it's out of the queue")
        phone.env.takeSharedCaptures(container: container)
        let inbox = try #require(phone.store.inboxList())
        #expect(phone.store.blocks(inList: inbox.id).count { $0.text == "Read: Designing calm software" } == 1, "Filed once")
    }

    @Test func aShareGoesToTheListAndDayItsChipsChose() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = TestClock.calendar
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("SharedCaptures-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: container) }
        let reading = try #require(phone.list("Reading"))
        let sharedAt = phone.env.now
        let page = URL(string: "https://essays.example.com/calm-software")!
        try SharedCaptures.append([
            SharedCapture(text: "Read: Designing calm software", sharedAt: sharedAt, url: page,
                          pageTitle: "Designing calm software", day: .someday),
            SharedCapture(text: "Read: The quiet web", sharedAt: sharedAt, url: page, pageTitle: "The quiet web",
                          listID: reading.id, day: .tomorrow),
            SharedCapture(text: "Read the long essay", sharedAt: sharedAt, day: .tonight),
            SharedCapture(text: "Call the gallery friday", sharedAt: sharedAt, day: .someday),
        ], container: container)
        phone.env.takeSharedCaptures(container: container)

        let calm = try #require(phone.task("Read: Designing calm software"))
        #expect(calm.listID == phone.store.inboxList()?.id && calm.isSomeday && calm.dueDate == nil)
        #expect(calm.source?.kind == .shareSheet && calm.source?.url == page && calm.source?.title == "Designing calm software")
        #expect(calm.note.isEmpty, "The page is where it came from, not a note")

        let quiet = try #require(phone.task("Read: The quiet web"))
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: sharedAt))
        #expect(quiet.listID == reading.id && quiet.dueDate == tomorrow && !quiet.isSomeday)

        let tonight = try #require(phone.task("Read the long essay"))
        #expect(tonight.isEvening && tonight.dueDate == calendar.startOfDay(for: sharedAt))

        let gallery = try #require(phone.task("Call the gallery"))
        #expect(!gallery.isSomeday && gallery.dueDate != nil, "A day typed in the words wins over the chip's Someday")
    }
}
