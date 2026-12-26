//
//  StateFeedbackTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// What the screens say at their edges: a library still arriving from
/// iCloud, an empty list, a save that failed, a failure said once, Find
/// with nothing found, and triage's kept cards.
@MainActor
struct StateFeedbackTests {
    private func library(_ phone: TestPhone) throws -> NextLibrary {
        let task = BlockKind.task.rawValue
        let tasks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.trashID == nil && $0.kindRaw == task }))
        return NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                           labels: phone.store.allLabels(), tasks: tasks)
    }

    // MARK: The first import

    @Test func settingsDistinguishAccountAccessFromATransferAndKeepErrorsVisible() {
        var state = ICloudSyncState()
        let now = TestClock.mockupNow
        #expect(SyncWords(state, now: now).short == "Checking…")
        state.account = .available
        #expect(SyncWords(state, now: now).short == "On")

        let id = UUID()
        state.begin(.download, id: id)
        #expect(SyncWords(state, now: now).short == "Syncing…")
        state.finish(.download, id: id, at: now, error: nil)
        let synced = SyncWords(state, now: now)
        #expect(synced.short == "Synced")
        #expect(synced.detail.hasPrefix("Last synced"))

        state.finish(.upload, id: UUID(), at: now, error: "Storage full")
        let failed = SyncWords(state, now: now)
        #expect(failed.short == "Needs attention")
        #expect(failed.detail.contains("Storage full"))
        #expect(failed.detail.contains(synced.detail))
    }

    @Test func theFirstImportIsAwaitedOnlyUntilSomethingComesDown() {
        var state = ICloudSyncState()
        #expect(state.isAwaitingFirstImport, "Checking the account")
        state.account = .available
        let download = UUID()
        state.begin(.download, id: download)
        #expect(state.isAwaitingFirstImport, "Still on its way")
        state.finish(.download, id: download, at: TestClock.mockupNow, error: nil)
        #expect(!state.isAwaitingFirstImport)

        var offline = ICloudSyncState()
        offline.account = .available
        offline.begin(.download, id: download)
        offline.finish(.download, id: download, at: TestClock.mockupNow, error: "The network is offline.")
        #expect(!offline.isAwaitingFirstImport, "A failed download isn't on its way")

        var setup = ICloudSyncState()
        setup.account = .available
        setup.begin(.setup, id: download)
        setup.finish(.setup, id: download, at: TestClock.mockupNow, error: "No container.")
        #expect(!setup.isAwaitingFirstImport, "Nothing comes once setup has failed")

        var signedOut = ICloudSyncState()
        signedOut.account = .signedOut
        #expect(!signedOut.isAwaitingFirstImport)
        #expect(!ICloudSyncState(unavailableReason: "Local only.").isAwaitingFirstImport)
    }

    @Test func onlyAnEmptyLibraryWaitsForTheImport() throws {
        let phone = try TestPhone()
        let empty = try library(phone)
        #expect(empty.isEmptyLibrary, "The Inbox alone is empty")
        #expect(!phone.env.awaitsFirstImport(empty), "Sync is off")
        phone.env.sync.state.unavailableReason = nil
        #expect(phone.env.awaitsFirstImport(empty))

        phone.store.createList(title: "Garden")
        let withList = try library(phone)
        #expect(!withList.isEmptyLibrary)
        #expect(!phone.env.awaitsFirstImport(withList))

        let seeded = try TestPhone(seeded: true)
        seeded.env.sync.state.unavailableReason = nil
        #expect(!seeded.env.awaitsFirstImport(try library(seeded)))
    }

    // MARK: Empty states

    @Test func listCardsTellAnEmptyListFromOneAllDone() throws {
        let phone = try TestPhone(seeded: true)
        let garden = phone.store.createList(title: "Garden")
        let reading = try #require(phone.list("Reading"))
        #expect(try library(phone).cardDetail(for: garden) == "No tasks")
        phone.container.mainContext.insert(Block(kind: .paragraph, text: "South-facing balcony", listID: garden.id, sortIndex: 1))
        #expect(try library(phone).cardDetail(for: garden) == "No tasks", "A notes-only list still has content")
        #expect(try library(phone).cardDetail(for: reading) == "2 open")
        for title in ["Finish The Overstory", "Start Piranesi"] {
            phone.store.toggleCompletion(try #require(phone.task(title)), now: TestClock.mockupNow)
        }
        #expect(try library(phone).cardDetail(for: reading) == "All done")
    }

    @Test func findWithNothingOpenCanStillFindItDone() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let pool = lib.tasksInOutlineOrder(blocks: try phone.container.mainContext.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.trashID == nil })))
        func results(_ query: String) -> [String] {
            FindScreen.results(for: query, language: lib.findQuery, pool: pool, now: phone.env.now,
                               calendar: phone.env.settings.calendar).map(\.displayTitle)
        }
        #expect(results("#travel kasuga").isEmpty)
        #expect(results("#travel kasuga done") == ["Reply to Kasuga about the tatami room"])
        #expect(results("#travel zebra done").isEmpty)
    }

    // MARK: Failures

    @Test func aChangeTheSaveLostIsntReportedDone() throws {
        let failing = try FailingLibrary()
        let store = failing.store, actions = failing.actions
        let task = try store.saveCapture(CaptureSnapshot(title: "Water the herbs"), destinationID: nil)
        failing.savesFail = true
        actions.edit([task], "Starred “Water the herbs”", icon: "star") { store.toggleStar($0) }
        #expect(store.persistenceError != nil)
        #expect(actions.tray.message == nil, "Nothing says it was starred")
        #expect(actions.haptics.lastPlayed == .error)
        let list = store.createList(title: "Garden")
        actions.rename(list, to: "Yard")
        #expect(actions.tray.message == nil, "Nor that it was renamed")

        // The notice's Try again saves what was kept, and the next change
        // is reported as usual.
        failing.savesFail = false
        store.save()
        #expect(store.persistenceError == nil)
        #expect(task.isStarred)
        actions.edit([task], "Unstarred “Water the herbs”", icon: "star") { store.toggleStar($0) }
        #expect(actions.tray.message?.text == "Unstarred “Water the herbs”")
    }

    /// A step whose save fails isn't done: perform says so, so Move all
    /// leaves the morning card up (no `morningSettled`, no `leavingCard`)
    /// and Filing the card; nothing is offered to undo, and the haptic is
    /// the error's.
    @Test func aStepWhoseSaveFailsIsntDone() throws {
        let failing = try FailingLibrary()
        let store = failing.store, actions = failing.actions
        let task = try store.saveCapture(CaptureSnapshot(title: "Water the herbs"), destinationID: nil)
        failing.savesFail = true
        let done = actions.perform("Moved 1 task to today") { changes in
            !store.setWhen(.someday, for: [task], undoManager: changes).isEmpty
        }
        #expect(!done)
        #expect(store.persistenceError != nil)
        #expect(actions.tray.message == nil, "Nothing says it moved")
        #expect(actions.latest == nil, "Nothing is offered to undo")
        #expect(actions.haptics.lastPlayed == .error)
    }

    /// If filing, dating, snoozing or trashing fails to save, the card
    /// stays in its queue. Each failure shows once in the tray and leaves
    /// nothing to undo or retry.
    @Test func filingDecisionsWhoseSaveFailsArentMade() throws {
        let failure = SaveFailure()
        let phone = try TestPhone(seeded: true) { context in
            if failure.isOn { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        let env = phone.env, store = phone.store
        let capture = try #require(phone.task("Look into a standing desk for the study"))
        let undated = try #require(phone.task("Start Piranesi"))
        let home = try #require(phone.list("Home"))
        let inbox = capture.listID
        let tomorrow = TaskWhen.tomorrow(now: env.now, calendar: env.settings.calendar)
        let day = try #require(tomorrow.date)
        func inInbox() throws -> Bool {
            try library(phone).inboxQueue(triage: env.triage, closing: [], now: env.now).contains { $0.id == capture.id }
        }
        func inNoDate() throws -> Bool {
            let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
            return try library(phone).undatedQueue(blocks: blocks, triage: env.undatedTriage, closing: [], now: env.now)
                .contains { $0.id == undated.id }
        }
        store.save()
        #expect(try inInbox() && inNoDate())
        #expect(capture.dueDate == nil && undated.dueDate == nil)
        #expect(!store.hasUnsavedChanges)
        let changed = (capture.updatedAt, undated.updatedAt)
        // With saves failing: not made, said once, and both cards as they were.
        func decide(_ what: Comment, says words: String, _ decision: () -> Bool) throws {
            env.tray.dismiss()
            env.haptics.play(.selection)
            failure.isOn = true
            #expect(!decision(), what)
            #expect(env.tray.message?.tone == .danger, what)
            #expect(env.tray.message?.text.hasPrefix(words) == true, "\(env.tray.message?.text ?? "nothing") says \(words)")
            #expect(env.tray.message.map { !env.tray.isActionAvailable(for: $0.id) } == true, "Nothing to undo: \(what)")
            #expect(store.persistenceError == nil && store.actionError == nil, "Said once, in the tray: \(what)")
            #expect(env.haptics.lastPlayed == .error, what)
            #expect(!store.hasUnsavedChanges, "Put back, nothing to save: \(what)")
            #expect(capture.updatedAt == changed.0 && undated.updatedAt == changed.1, what)
            #expect(capture.listID == inbox && capture.dueDate == nil && capture.deferredUntil == nil, what)
            #expect(undated.dueDate == nil && undated.deferredUntil == nil, what)
            #expect(try inInbox(), what)
            #expect(try inNoDate(), what)
            #expect(env.triage.finished.isEmpty && env.triage.later.isEmpty && env.triage.scheduled.isEmpty, what)
            #expect(env.undatedTriage.finished.isEmpty, what)
        }
        // One after another, nothing saved between them.
        try decide("Moved", says: "The selected items could not be changed.") {
            TriageDecider(env: env, mode: .inbox).file(capture, as: TriageDraft(listID: home.id))
        }
        try decide("Dated", says: "Couldn’t date “Look into a standing desk for the study”.") {
            TriageDecider(env: env, mode: .inbox).file(capture, as: TriageDraft(when: tomorrow))
        }
        try decide("No date dated", says: "Couldn’t date “Start Piranesi”.") {
            TriageDecider(env: env, mode: .undated).date(undated, as: tomorrow)
        }
        try decide("Snoozed", says: "Couldn’t snooze “Look into a standing desk for the study”.") {
            TriageDecider(env: env, mode: .inbox).snooze(capture, until: day)
        }
        try decide("No date snoozed", says: "Couldn’t snooze “Start Piranesi”.") {
            TriageDecider(env: env, mode: .undated).snooze(undated, until: day)
        }
        try decide("No date trashed", says: "Content could not be moved to Trash.") {
            TriageDecider(env: env, mode: .undated).trash(undated)
        }
        #expect(undated.trashID == nil && store.trashError == nil)
        failure.isOn = false
        #expect(!store.hasUnsavedChanges)
    }

    /// With a save already failing and changes waiting, Filing's decisions
    /// leave it to the notice and its Try again: no tray, the error's
    /// haptic, the card as it was. Each failure counts, so a notice
    /// dismissed for the same words shows again.
    @Test func aFilingDecisionBehindAFailedSaveIsLeftToTheNotice() throws {
        let failure = SaveFailure()
        let phone = try TestPhone(seeded: true) { context in
            if failure.isOn { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        let env = phone.env, store = phone.store
        let capture = try #require(phone.task("Look into a standing desk for the study"))
        let home = try #require(phone.list("Home"))
        let inbox = capture.listID
        let tomorrow = TaskWhen.tomorrow(now: env.now, calendar: env.settings.calendar)
        let day = try #require(tomorrow.date)
        store.save()
        failure.isOn = true
        store.toggleStar(capture)
        #expect(store.persistenceErrorIsRetryable, "A change waiting, to try again")
        var failed = store.failedSaves
        func decide(_ what: Comment, _ decision: () -> Bool) {
            env.tray.dismiss()
            env.haptics.play(.selection)
            #expect(!decision(), what)
            #expect(env.tray.message == nil, "No tray: \(what)")
            #expect(env.haptics.lastPlayed == .error, what)
            #expect(env.notice?.retriesSave == true, "The notice's Try again stays: \(what)")
            #expect(store.failedSaves > failed, "Counted: \(what)")
            failed = store.failedSaves
        }
        decide("Moved") { TriageDecider(env: env, mode: .inbox).file(capture, as: TriageDraft(listID: home.id)) }
        decide("Dated") { TriageDecider(env: env, mode: .inbox).file(capture, as: TriageDraft(when: tomorrow)) }
        decide("Snoozed") { TriageDecider(env: env, mode: .inbox).snooze(capture, until: day) }
        // Try again saves the change that was waiting, and only that.
        failure.isOn = false
        store.save()
        #expect(store.persistenceError == nil)
        #expect(capture.isStarred && capture.listID == inbox && capture.dueDate == nil && capture.deferredUntil == nil)
        #expect(env.triage.finished.isEmpty && env.triage.later.isEmpty && env.triage.scheduled.isEmpty)
    }

    /// Moved, but its day's save failing: the move stands, with its Undo,
    /// the tray says the day wasn't kept, and the day is put back.
    @Test func aMoveStandsWhenItsDayIsntKept() throws {
        let failure = SaveFailure()
        var saves = 0
        let phone = try TestPhone(seeded: true) { context in
            saves += 1
            if failure.isOn, saves > 1 { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        let env = phone.env
        let capture = try #require(phone.task("Look into a standing desk for the study"))
        let home = try #require(phone.list("Home"))
        let inbox = capture.listID
        let tomorrow = TaskWhen.tomorrow(now: env.now, calendar: env.settings.calendar)
        env.store.save()
        saves = 0
        failure.isOn = true
        #expect(env.actions.file(capture, to: home, when: tomorrow))
        failure.isOn = false
        #expect(capture.listID == home.id && capture.dueDate == nil)
        #expect(env.tray.message?.text == "Moved “Look into a standing desk for the study” to Home; couldn’t date it")
        #expect(env.store.persistenceError == nil, "Said once, in the tray")
        env.tray.performAction()
        #expect(capture.listID == inbox)
    }

    @Test func aFailedSaveIsTheNoticesWithTryAgain() throws {
        let phone = try TestPhone(seeded: true)
        phone.store.persistenceError = "Couldn’t save your latest changes."
        #expect(phone.env.notice?.retriesSave == true)
        #expect(phone.env.notice?.clears == nil)
        // One put back has nothing to try again, and Dismiss clears it.
        phone.store.reportRolledBack("The list could not be moved.")
        let rolledBack = try #require(phone.env.notice)
        #expect(!rolledBack.retriesSave && rolledBack.clears == .persistenceError)
        phone.env.dismiss(rolledBack)
        #expect(phone.store.persistenceError == nil)
        phone.store.persistenceError = nil
        phone.store.trashError = "Couldn’t erase that. Try again."
        #expect(phone.env.notice?.retriesSave == false)
    }

    @Test func aFailureSaidInTheTrayIsntSaidAgainByTheNotice() throws {
        let failing = try FailingLibrary()
        let task = try failing.store.saveCapture(CaptureSnapshot(title: "Water the herbs"), destinationID: nil)
        failing.savesFail = true
        #expect(!failing.actions.trash([task]))
        #expect(failing.actions.tray.message?.text.hasPrefix("Content could not be moved to Trash") == true)
        #expect(failing.store.trashError == nil, "The tray said it; the notice doesn't again")
    }

    // MARK: Triage

    @Test func keptCardsAreReadFromTheirTasksDates() throws {
        let phone = try TestPhone(seeded: true)
        let later = try #require(phone.task("Send Jun the photos from Nara"))
        let dated = try #require(phone.task("Renew passports"))
        let due = try #require(dated.dueDate)
        let session = TriageSession()
        session.keep(later.id)
        session.schedule(dated.id, due: due)
        #expect(try library(phone).kept(by: session) == [later.id, dated.id])
        // Its date changed since, by Undo say: back on the queue.
        session.schedule(dated.id, due: due.addingTimeInterval(86_400))
        #expect(try library(phone).kept(by: session) == [later.id])
    }
}

/// A library whose saves fail while `savesFail` is on, as on a full disk,
/// with the phone's actions over it.
@MainActor
private final class FailingLibrary {
    let container: ModelContainer
    let store: Store
    let actions: PhoneActions
    private let failure: SaveFailure

    var savesFail: Bool {
        get { failure.isOn }
        set { failure.isOn = newValue }
    }

    init() throws {
        let failure = SaveFailure()
        self.failure = failure
        container = try TestLibrary.makeContainer()
        store = Store(context: container.mainContext) { context in
            if failure.isOn { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        }
        store.bootstrap()
        let defaults = TestDefaults.make()
        actions = PhoneActions(store: store, settings: AppSettings(defaults: defaults),
                               calendar: CalendarCoordinator(store: store, defaults: defaults), clock: TestClock.mockup)
    }
}

private final class SaveFailure {
    var isOn = false
}
